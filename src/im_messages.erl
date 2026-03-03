-module(im_messages).

-export([send/4, download/4, mark_read/2, mark_read/3]).

-include("im_records.hrl").

send(FromHandle, ToHandle, Body, ClientMsgId) ->
    case validate_body(Body) of
        ok ->
            with_users(FromHandle, ToHandle, fun(FromUser, ToUser) ->
                do_send(FromUser, ToUser, Body, ClientMsgId)
            end);
        Error -> Error
    end.

download(ConversationKey, DownloaderHandle, Limit, BeforeMessageId) ->
    case im_users:get_by_handle(DownloaderHandle) of
        {ok, #{user_id := DownloaderUserId}} ->
            MaxItems = max(1, Limit),
            Fun = fun() ->
                case validate_conversation_access(ConversationKey, DownloaderUserId) of
                    ok ->
                        Selected = select_downloadable_messages(
                            ConversationKey, DownloaderUserId, BeforeMessageId
                        ),
                        Sorted = lists:sort(
                            fun(A, B) -> A#message.id =< B#message.id end,
                            Selected
                        ),
                        Taken = take_last(Sorted, MaxItems),
                        lists:foreach(
                            fun(#message{id = MessageId}) ->
                                mnesia:delete({message, MessageId})
                            end,
                            Taken
                        ),
                        {ok, lists:map(fun message_to_map/1, Taken)};
                    Error ->
                        Error
                end
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            maybe_touch_delivery_timestamp(ConversationKey, Result);
        {error, not_found} ->
            {error, user_not_found}
    end.

mark_read(ConversationKey, ReaderHandle) ->
    case im_users:get_by_handle(ReaderHandle) of
        {ok, #{user_id := ReaderUserId}} ->
            case validate_conversation_access_outside_tx(ConversationKey, ReaderUserId) of
                ok ->
                    Result = im_conversations:touch_read(ConversationKey),
                    maybe_notify_conversation_status(ConversationKey, Result),
                    Result;
                Error -> Error
            end;
        {error, not_found} ->
            {error, user_not_found}
    end.

mark_read(ConversationKey, ReaderHandle, _UpToMessageId) ->
    mark_read(ConversationKey, ReaderHandle).

do_send(FromUser, ToUser, Body, ClientMsgId) ->
    #{user_id := FromUserId} = FromUser,
    #{user_id := ToUserId} = ToUser,
    #{handle := FromHandle} = FromUser,
    #{handle := ToHandle} = ToUser,
    case im_blocks:is_blocked_between(FromUserId, ToUserId) of
        true ->
            {error, blocked};
        false ->
            case im_conversations:get_between(FromHandle, ToHandle) of
                {error, not_found} ->
                    {error, not_allowed_no_accepted_request};
                {ok, #{conversation_key := ConversationKey}} ->
                    Result = send_in_tx(ConversationKey, FromUserId, Body, ClientMsgId),
                    maybe_notify_message(FromHandle, ToHandle, Result),
                    Result
            end
    end.

send_in_tx(ConversationKey, FromUserId, Body, ClientMsgId) ->
    Fun = fun() ->
        case maybe_existing_idempotent(FromUserId, ClientMsgId) of
            {ok, ExistingMessage} ->
                {ok, ExistingMessage};
            not_found ->
                MessageId = im_id:next(message),
                SentAt = now_ms(),
                Message = #message{
                    id = MessageId,
                    conversation_key = ConversationKey,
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

select_downloadable_messages(ConversationKey, DownloaderUserId, BeforeMessageId) ->
    mnesia:foldl(
        fun(#message{} = Message, Acc) ->
            case downloadable(Message, ConversationKey, DownloaderUserId, BeforeMessageId) of
                true -> [Message | Acc];
                false -> Acc
            end
        end,
        [],
        message
    ).

downloadable(#message{conversation_key = ConversationKey, sender_user_id = SenderId, id = Id},
             ConversationKey, DownloaderUserId, BeforeMessageId) ->
    SenderId =/= DownloaderUserId andalso before_window(Id, BeforeMessageId);
downloadable(_, _, _, _) ->
    false.

before_window(_Id, undefined) -> true;
before_window(Id, BeforeMessageId) -> Id < BeforeMessageId.

validate_conversation_access(ConversationKey, UserId) ->
    case mnesia:read(conversation, ConversationKey, read) of
        [#conversation{user_a_id = A, user_b_id = B}] ->
            case UserId =:= A orelse UserId =:= B of
                true -> ok;
                false -> {error, forbidden}
            end;
        [] ->
            {error, not_found}
    end.

validate_conversation_access_outside_tx(ConversationKey, UserId) ->
    Fun = fun() -> validate_conversation_access(ConversationKey, UserId) end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

maybe_touch_delivery_timestamp(_ConversationKey, {ok, []} = Result) ->
    Result;
maybe_touch_delivery_timestamp(ConversationKey, {ok, Messages}) when is_list(Messages) ->
    Delivery = im_conversations:touch_delivery(ConversationKey),
    maybe_notify_conversation_status(ConversationKey, Delivery),
    {ok, Messages};
maybe_touch_delivery_timestamp(_ConversationKey, Error) ->
    Error.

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

take_last(List, N) ->
    Length = length(List),
    case Length =< N of
        true -> List;
        false -> lists:nthtail(Length - N, List)
    end.

message_to_map(#message{id = Id,
                        conversation_key = ConversationKey,
                        sender_user_id = SenderUserId,
                        body = Body,
                        sent_at = SentAt,
                        client_msg_id = ClientMsgId}) ->
    #{message_id => Id,
      conversation_key => ConversationKey,
      sender_user_id => SenderUserId,
      body => Body,
      sent_at => SentAt,
      client_msg_id => ClientMsgId,
      status => sent}.

to_binary(Value) when is_binary(Value) -> Value;
to_binary(Value) when is_list(Value) -> unicode:characters_to_binary(Value).

now_ms() ->
    erlang:system_time(millisecond).

maybe_notify_message(_FromHandle, _ToHandle, {error, _}) ->
    ok;
maybe_notify_message(FromHandle, ToHandle, {ok, Message}) ->
    Payload = #{
        message_id => maps:get(message_id, Message),
        conversation_key => maps:get(conversation_key, Message),
        handle => FromHandle,
        from_handle => FromHandle,
        to_handle => ToHandle
    },
    im_ws_hub:notify_handle(ToHandle, <<"message_new">>, Payload);
maybe_notify_message(_FromHandle, _ToHandle, _) ->
    ok.

maybe_notify_conversation_status(ConversationKey, {ok, Conversation}) ->
    {HandleA, HandleB} = handles_from_key(ConversationKey),
    _ = Conversation,
    Base = #{conversation_key => ConversationKey},
    im_ws_hub:notify_handle(
        HandleA,
        <<"conversation_status_updated">>,
        Base#{handle => HandleB}
    ),
    im_ws_hub:notify_handle(
        HandleB,
        <<"conversation_status_updated">>,
        Base#{handle => HandleA}
    );
maybe_notify_conversation_status(_ConversationKey, _) ->
    ok.

handles_from_key({A, B}) ->
    {A, B}.
