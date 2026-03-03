-module(im_messages).

-moduledoc """
Message send/download/read operations for 1:1 conversations.
Messages are removed from storage when downloaded by the recipient.
""".

-export([send/4, download/4, mark_read/2, mark_read/3, latest_message_delivered_at/1]).

-include("im_records.hrl").

-doc "Sends a message between handles, optionally idempotent by `ClientMsgId`.".
send(FromHandle, ToHandle, Body, ClientMsgId) ->
    case validate_body(Body) of
        ok ->
            case normalize_pair(FromHandle, ToHandle) of
                {ok, From, To} ->
                    case {im_users:get_by_handle(From), im_users:get_by_handle(To)} of
                        {{ok, _}, {ok, _}} ->
                            do_send(From, To, Body, ClientMsgId);
                        _ ->
                            {error, user_not_found}
                    end;
                Error ->
                    Error
            end;
        Error -> Error
    end.

-doc "Downloads and consumes queued messages for a conversation and reader.".
download(ConversationKey, DownloaderHandle, Limit, BeforeMessageId) ->
    case normalize_handle(DownloaderHandle) of
        {ok, Downloader} ->
            case im_users:get_by_handle(Downloader) of
                {ok, _} ->
                    MaxItems = max(1, Limit),
                    Fun = fun() ->
                        case validate_conversation_access(ConversationKey, Downloader) of
                            ok ->
                                Selected = select_downloadable_messages(
                                    ConversationKey, Downloader, BeforeMessageId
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
                    maybe_touch_received_timestamp(ConversationKey, Downloader, Result);
                _ ->
                    {error, user_not_found}
            end;
        _ ->
            {error, user_not_found}
    end.

-doc "Legacy overload; returns `missing_fields` (timestamp is required).".
mark_read(ConversationKey, ReaderHandle) ->
    _ = ConversationKey,
    _ = ReaderHandle,
    {error, missing_fields}.

-doc "Marks latest read for the reader using an explicit timestamp.".
mark_read(ConversationKey, ReaderHandle, ReadAt) ->
    case normalize_handle(ReaderHandle) of
        {ok, Reader} ->
            case im_users:get_by_handle(Reader) of
                {ok, _} ->
                    case validate_mark_read_input(ConversationKey, Reader, ReadAt) of
                        ok ->
                            Result = im_conversations:touch_read(ConversationKey, Reader, ReadAt),
                            maybe_notify_message_read(ConversationKey, Reader, Result),
                            Result;
                        Error -> Error
                    end;
                _ ->
                    {error, user_not_found}
            end;
        _ ->
            {error, user_not_found}
    end.

-doc "Returns the most recent message `delivered_at` in a conversation queue.".
latest_message_delivered_at(ConversationKey) ->
    Fun = fun() ->
        Latest = mnesia:foldl(
            fun(#message{conversation_key = MsgKey, delivered_at = DeliveredAt}, Acc)
                  when MsgKey =:= ConversationKey ->
                    max(DeliveredAt, Acc);
               (#message{}, Acc) ->
                    Acc
            end,
            0,
            message
        ),
        case Latest of
            0 -> {error, not_found};
            _ -> {ok, Latest}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

do_send(From, To, Body, ClientMsgId) ->
    case im_blocks:is_blocked_between(From, To) of
        true ->
            {error, blocked};
        false ->
            case im_conversations:get_between(From, To) of
                {error, not_found} ->
                    {error, not_allowed_no_accepted_request};
                {ok, #{conversation_key := ConversationKey}} ->
                    Result = send_in_tx(ConversationKey, From, Body, ClientMsgId),
                    maybe_touch_delivered_timestamp(ConversationKey, From, Result),
                    maybe_notify_message_new(From, To, Result),
                    Result
            end
    end.

send_in_tx(ConversationKey, SenderHandle, Body, ClientMsgId) ->
    Fun = fun() ->
        case maybe_existing_idempotent(SenderHandle, ClientMsgId) of
            {ok, ExistingMessage} ->
                {ok, ExistingMessage};
            not_found ->
                MessageId = im_id:next(message),
                DeliveredAt = now_ms(),
                Message = #message{
                    id = MessageId,
                    conversation_key = ConversationKey,
                    sender_handle = SenderHandle,
                    body = Body,
                    delivered_at = DeliveredAt,
                    client_msg_id = ClientMsgId
                },
                mnesia:write(Message),
                maybe_store_idempotency(SenderHandle, ClientMsgId, MessageId),
                {ok, message_to_map(Message)}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

select_downloadable_messages(ConversationKey, DownloaderHandle, BeforeMessageId) ->
    mnesia:foldl(
        fun(#message{} = Message, Acc) ->
            case downloadable(Message, ConversationKey, DownloaderHandle, BeforeMessageId) of
                true -> [Message | Acc];
                false -> Acc
            end
        end,
        [],
        message
    ).

downloadable(#message{conversation_key = ConversationKey, sender_handle = Sender, id = Id},
             ConversationKey, DownloaderHandle, BeforeMessageId) ->
    Sender =/= DownloaderHandle andalso before_window(Id, BeforeMessageId);
downloadable(_, _, _, _) ->
    false.

before_window(_Id, undefined) -> true;
before_window(Id, BeforeMessageId) -> Id < BeforeMessageId.

validate_conversation_access(ConversationKey, Handle) ->
    case mnesia:read(conversation, ConversationKey, read) of
        [#conversation{user_a_handle = A, user_b_handle = B}] ->
            case Handle =:= A orelse Handle =:= B of
                true -> ok;
                false -> {error, forbidden}
            end;
        [] ->
            {error, not_found}
    end.

validate_conversation_access_outside_tx(ConversationKey, Handle) ->
    Fun = fun() -> validate_conversation_access(ConversationKey, Handle) end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

validate_mark_read_input(ConversationKey, Handle, ReadAt) when is_integer(ReadAt), ReadAt > 0 ->
    validate_conversation_access_outside_tx(ConversationKey, Handle);
validate_mark_read_input(_, _, _) ->
    {error, invalid_timestamp}.

maybe_touch_received_timestamp(_ConversationKey, _Downloader, {ok, []} = Result) ->
    Result;
maybe_touch_received_timestamp(ConversationKey, Downloader, {ok, Messages}) when is_list(Messages) ->
    Received = im_conversations:touch_received(ConversationKey, Downloader),
    maybe_notify_message_received(ConversationKey, Downloader, Received),
    {ok, Messages};
maybe_touch_received_timestamp(_ConversationKey, _Downloader, Error) ->
    Error.

maybe_touch_delivered_timestamp(ConversationKey, RecipientHandle, {ok, _Message} = Result) ->
    _Delivery = im_conversations:touch_delivery(ConversationKey, RecipientHandle),
    Result;
maybe_touch_delivered_timestamp(_ConversationKey, _RecipientHandle, Error) ->
    Error.

maybe_existing_idempotent(_, undefined) ->
    not_found;
maybe_existing_idempotent(_, <<>>) ->
    not_found;
maybe_existing_idempotent(SenderHandle, ClientMsgId) ->
    Key = {SenderHandle, ClientMsgId},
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
maybe_store_idempotency(SenderHandle, ClientMsgId, MessageId) ->
    Key = {SenderHandle, ClientMsgId},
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

take_last(List, N) ->
    Length = length(List),
    case Length =< N of
        true -> List;
        false -> lists:nthtail(Length - N, List)
    end.

message_to_map(#message{id = Id,
                        conversation_key = ConversationKey,
                        sender_handle = SenderHandle,
                        body = Body,
                        delivered_at = DeliveredAt,
                        client_msg_id = ClientMsgId}) ->
    #{message_id => Id,
      conversation_key => ConversationKey,
      sender_handle => SenderHandle,
      body => Body,
      delivered_at => DeliveredAt,
      client_msg_id => ClientMsgId,
      status => sent}.

to_binary(Value) when is_binary(Value) -> Value;
to_binary(Value) when is_list(Value) -> unicode:characters_to_binary(Value).

normalize_handle(H) when is_binary(H) ->
    {ok, string:lowercase(binary_to_list(H))};
normalize_handle(H) when is_list(H) ->
    {ok, string:lowercase(H)};
normalize_handle(_) ->
    {error, user_not_found}.

normalize_pair(A, B) ->
    case {normalize_handle(A), normalize_handle(B)} of
        {{ok, NA}, {ok, NB}} -> {ok, NA, NB};
        _ -> {error, user_not_found}
    end.

now_ms() ->
    erlang:system_time(millisecond).

maybe_notify_message_new(_From, _To, {error, _}) ->
    ok;
maybe_notify_message_new(From, To, {ok, Message}) ->
    Payload = #{
        message_id => maps:get(message_id, Message),
        conversation_key => maps:get(conversation_key, Message),
        handle => From,
        from_handle => From,
        to_handle => To
    },
    im_ws_hub:notify_handle(To, <<"message_new">>, Payload);
maybe_notify_message_new(_, _, _) ->
    ok.

maybe_notify_message_received(_ConversationKey, _Downloader, {error, _}) ->
    ok;
maybe_notify_message_received(ConversationKey, Downloader, {ok, _Conversation}) ->
    Sender = other_participant(ConversationKey, Downloader),
    Payload = #{conversation_key => ConversationKey, handle => Downloader},
    im_ws_hub:notify_handle(Sender, <<"message_received">>, Payload);
maybe_notify_message_received(_, _, _) ->
    ok.

maybe_notify_message_read(_ConversationKey, _Reader, {error, _}) ->
    ok;
maybe_notify_message_read(ConversationKey, Reader, {ok, _Conversation}) ->
    Other = other_participant(ConversationKey, Reader),
    Payload = #{conversation_key => ConversationKey, handle => Reader},
    im_ws_hub:notify_handle(Other, <<"message_read">>, Payload);
maybe_notify_message_read(_, _, _) ->
    ok.

handles_from_key({A, B}) ->
    {A, B}.

other_participant(ConversationKey, Handle) ->
    {A, B} = handles_from_key(ConversationKey),
    case Handle of
        A -> B;
        _ -> A
    end.
