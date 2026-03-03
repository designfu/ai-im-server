-module(im_console).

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
    mark_latest_read/2,
    mark_latest_read/3,
    pending_requests_for/1
]).

ensure_started() ->
    application:ensure_all_started(im).

register(Handle) ->
    im_users:register(Handle).

register(Handle, FullName) ->
    im_users:register(Handle, FullName).

update_profile(Handle, FullName) ->
    im_users:update_profile(Handle, FullName).

send_request(FromHandle, ToHandle) ->
    im_requests:send(FromHandle, ToHandle).

approve_request(RecipientHandle, SenderHandle) ->
    respond_request(RecipientHandle, SenderHandle, accept).

reject_request(RecipientHandle, SenderHandle) ->
    respond_request(RecipientHandle, SenderHandle, reject).

send_message(FromHandle, ToHandle, Body) ->
    im_messages:send(FromHandle, ToHandle, Body, undefined).

send_message(FromHandle, ToHandle, Body, ClientMsgId) ->
    im_messages:send(FromHandle, ToHandle, Body, ClientMsgId).

download_messages(ReaderHandle, HandleA, HandleB, Limit) ->
    Key = im_conversations:key_for(HandleA, HandleB),
    im_messages:download(Key, ReaderHandle, Limit, undefined).

mark_latest_read(ReaderHandle, PeerHandle) ->
    mark_latest_read(ReaderHandle, ReaderHandle, PeerHandle).

mark_latest_read(ReaderHandle, HandleA, HandleB) ->
    Key = im_conversations:key_for(HandleA, HandleB),
    im_messages:mark_read(Key, ReaderHandle).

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
