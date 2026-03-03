-module(im_console).

-moduledoc """
Convenience wrapper functions for interactive Erlang shell usage.
Mirrors core request/message/profile operations with handle-based inputs.
""".

-export([
    ensure_started/0,
    register/1,
    register/2,
    update_profile/2,
    send_request/2,
    approve_request/2,
    reject_request/2,
    send_message/3,
    send_message/4,
    download_messages/4,
    force_latest_received/2,
    force_latest_received/3,
    mark_latest_read/2,
    mark_latest_read/3,
    pending_requests_for/1
]).

-doc "Ensures the `im` OTP application is started.".
ensure_started() ->
    application:ensure_all_started(im).

-doc "Registers a handle with default empty full name.".
register(Handle) ->
    im_users:register(Handle).

-doc "Registers a handle with full name.".
register(Handle, FullName) ->
    im_users:register(Handle, FullName).

-doc "Updates profile full name for a handle.".
update_profile(Handle, FullName) ->
    im_users:update_profile(Handle, FullName).

-doc "Sends a contact request from one handle to another.".
send_request(FromHandle, ToHandle) ->
    im_requests:send(FromHandle, ToHandle).

-doc "Approves sender request as recipient.".
approve_request(RecipientHandle, SenderHandle) ->
    respond_request(RecipientHandle, SenderHandle, accept).

-doc "Rejects sender request as recipient.".
reject_request(RecipientHandle, SenderHandle) ->
    respond_request(RecipientHandle, SenderHandle, reject).

-doc "Sends message without explicit idempotency key.".
send_message(FromHandle, ToHandle, Body) ->
    im_messages:send(FromHandle, ToHandle, Body, undefined).

-doc "Sends message with explicit idempotency key.".
send_message(FromHandle, ToHandle, Body, ClientMsgId) ->
    im_messages:send(FromHandle, ToHandle, Body, ClientMsgId).

-doc "Downloads pending messages for reader in a handle pair conversation.".
download_messages(ReaderHandle, HandleA, HandleB, Limit) ->
    Key = im_conversations:key_for(HandleA, HandleB),
    im_messages:download(Key, ReaderHandle, Limit, undefined).

-doc "Force-updates latest received marker for receiver against peer.".
force_latest_received(ReceiverHandle, PeerHandle) ->
    force_latest_received(ReceiverHandle, ReceiverHandle, PeerHandle).

-doc "Force-updates latest received marker for receiver in explicit conversation pair.".
force_latest_received(ReceiverHandle, HandleA, HandleB) ->
    Key = im_conversations:key_for(HandleA, HandleB),
    im_conversations:touch_received(Key, ReceiverHandle).

-doc "Marks latest read for reader vs peer.".
mark_latest_read(ReaderHandle, PeerHandle) ->
    mark_latest_read(ReaderHandle, ReaderHandle, PeerHandle).

-doc "Marks latest read for reader in explicit handle pair conversation.".
mark_latest_read(ReaderHandle, HandleA, HandleB) ->
    Key = im_conversations:key_for(HandleA, HandleB),
    case im_messages:latest_message_delivered_at(Key) of
        {ok, DeliveredAt} ->
            im_messages:mark_read(Key, ReaderHandle, DeliveredAt);
        Error ->
            Error
    end.

-doc "Lists only pending requests involving the handle.".
pending_requests_for(Handle) ->
    case im_requests:list_for_user(Handle) of
        {ok, Requests} ->
            {ok, [R || R <- Requests, maps:get(status, R, undefined) =:= pending]};
        Error ->
            Error
    end.

respond_request(RecipientHandle, SenderHandle, Action) ->
    case {im_users:get_by_handle(SenderHandle), im_users:get_by_handle(RecipientHandle)} of
        {{error, not_found}, _} ->
            {error, user_not_found};
        {_, {error, not_found}} ->
            {error, user_not_found};
        {{ok, _}, {ok, _}} ->
            im_requests:respond(SenderHandle, RecipientHandle, RecipientHandle, Action)
    end.
