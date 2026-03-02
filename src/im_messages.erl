-module(im_messages).

-export([send/4, list/3, mark_read/3]).

-include("im_records.hrl").

send(FromHandle, ToHandle, Body, ClientMsgId) ->
    case validate_body(Body) of
        ok ->
            with_users(FromHandle, ToHandle, fun(FromUser, ToUser) ->
                do_send(FromUser, ToUser, Body, ClientMsgId)
            end);
        Error -> Error
    end.

list(ConversationId, Limit, BeforeMessageId) ->
    MaxItems = max(1, Limit),
    Fun = fun() ->
        Messages = mnesia:foldl(
            fun(#message{} = Message, Acc) ->
                case message_in_window(Message, ConversationId, BeforeMessageId) of
                    true -> [message_to_map(Message) | Acc];
                    false -> Acc
                end
            end,
            [],
            message
        ),
        Sorted = lists:sort(fun(A, B) -> maps:get(message_id, A) =< maps:get(message_id, B) end, Messages),
        {ok, take_last(Sorted, MaxItems)}
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

mark_read(ConversationId, ReaderHandle, UpToMessageId) ->
    case im_users:get_by_handle(ReaderHandle) of
        {ok, #{user_id := ReaderUserId}} ->
            ReadAt = now_ms(),
            Fun = fun() ->
                UpdatedCount = mnesia:foldl(
                    fun(#message{} = Message, Count) ->
                        case should_mark_read(Message, ConversationId, ReaderUserId, UpToMessageId) of
                            true ->
                                mnesia:write(Message#message{read_at = ReadAt}),
                                Count + 1;
                            false -> Count
                        end
                    end,
                    0,
                    message
                ),
                {ok, #{conversation_id => ConversationId,
                       read_up_to => UpToMessageId,
                       read_at => ReadAt,
                       updated_count => UpdatedCount}}
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        {error, not_found} ->
            {error, user_not_found}
    end.

do_send(FromUser, ToUser, Body, ClientMsgId) ->
    #{user_id := FromUserId} = FromUser,
    #{user_id := ToUserId} = ToUser,
    case im_conversations:get_between(FromUserId, ToUserId) of
        {error, not_found} ->
            {error, not_allowed_no_accepted_request};
        {ok, #{conversation_id := ConversationId}} ->
            send_in_tx(ConversationId, FromUserId, Body, ClientMsgId)
    end.

send_in_tx(ConversationId, FromUserId, Body, ClientMsgId) ->
    Fun = fun() ->
        case maybe_existing_idempotent(FromUserId, ClientMsgId) of
            {ok, ExistingMessage} ->
                {ok, ExistingMessage};
            not_found ->
                MessageId = im_id:next(message),
                SentAt = now_ms(),
                Message = #message{
                    id = MessageId,
                    conversation_id = ConversationId,
                    sender_user_id = FromUserId,
                    body = Body,
                    sent_at = SentAt,
                    client_msg_id = ClientMsgId
                },
                mnesia:write(Message),
                maybe_store_idempotency(FromUserId, ClientMsgId, MessageId),
                {ok, message_to_map(Message)}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

maybe_existing_idempotent(_, undefined) ->
    not_found;
maybe_existing_idempotent(_, <<>>) ->
    not_found;
maybe_existing_idempotent(FromUserId, ClientMsgId) ->
    Key = {FromUserId, ClientMsgId},
    case mnesia:read(message_idempotency, Key, read) of
        [#message_idempotency{message_id = MessageId}] ->
            case mnesia:read(message, MessageId, read) of
                [Message] -> {ok, message_to_map(Message)};
                [] -> not_found
            end;
        [] -> not_found
    end.

maybe_store_idempotency(_, undefined, _) -> ok;
maybe_store_idempotency(_, <<>>, _) -> ok;
maybe_store_idempotency(FromUserId, ClientMsgId, MessageId) ->
    Key = {FromUserId, ClientMsgId},
    mnesia:write(#message_idempotency{key = Key, message_id = MessageId}),
    ok.

validate_body(Body) when is_list(Body); is_binary(Body) ->
    Bin = to_binary(Body),
    case byte_size(Bin) of
        Size when Size =< 0 -> {error, empty_body};
        Size when Size > 4096 -> {error, body_too_long};
        _ -> ok
    end;
validate_body(_) ->
    {error, invalid_body}.

with_users(FromHandle, ToHandle, Fun) ->
    case {im_users:get_by_handle(FromHandle), im_users:get_by_handle(ToHandle)} of
        {{ok, FromUser}, {ok, ToUser}} -> Fun(FromUser, ToUser);
        _ -> {error, user_not_found}
    end.

message_in_window(#message{conversation_id = ConversationId, id = MessageId}, ConversationId, undefined) ->
    MessageId > 0;
message_in_window(#message{conversation_id = ConversationId, id = MessageId}, ConversationId, BeforeMessageId) ->
    MessageId < BeforeMessageId;
message_in_window(_, _, _) ->
    false.

should_mark_read(#message{conversation_id = ConversationId, sender_user_id = SenderUserId,
                          id = MessageId, read_at = ReadAt}, ConversationId, ReaderUserId, UpToMessageId) ->
    SenderUserId =/= ReaderUserId andalso MessageId =< UpToMessageId andalso ReadAt =:= undefined;
should_mark_read(_, _, _, _) ->
    false.

take_last(List, N) ->
    Length = length(List),
    case Length =< N of
        true -> List;
        false -> lists:nthtail(Length - N, List)
    end.

message_to_map(#message{id = Id,
                        conversation_id = ConversationId,
                        sender_user_id = SenderUserId,
                        body = Body,
                        sent_at = SentAt,
                        delivered_at = DeliveredAt,
                        read_at = ReadAt,
                        client_msg_id = ClientMsgId}) ->
    #{message_id => Id,
      conversation_id => ConversationId,
      sender_user_id => SenderUserId,
      body => Body,
      sent_at => SentAt,
      delivered_at => DeliveredAt,
      read_at => ReadAt,
      client_msg_id => ClientMsgId,
      status => message_status(DeliveredAt, ReadAt)}.

message_status(undefined, undefined) -> sent;
message_status(_, undefined) -> delivered;
message_status(_, _) -> read.

to_binary(Value) when is_binary(Value) -> Value;
to_binary(Value) when is_list(Value) -> unicode:characters_to_binary(Value).

now_ms() ->
    erlang:system_time(millisecond).
