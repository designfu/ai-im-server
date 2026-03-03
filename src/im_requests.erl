-module(im_requests).

-export([send/2, respond/3, list_for_user/1, list_for_user/3]).

-include("im_records.hrl").

send(FromHandle, ToHandle) ->
    with_users(FromHandle, ToHandle, fun(FromUser, ToUser) ->
        maybe_create_request(FromUser, ToUser)
    end).

respond(RequestId, ActorHandle, Action) ->
    case im_users:get_by_handle(ActorHandle) of
        {ok, #{user_id := ActorUserId}} ->
            Fun = fun() ->
                case mnesia:read(contact_request, RequestId, write) of
                    [] ->
                        {error, not_found};
                    [#contact_request{status = Status}] when Status =/= pending ->
                        {error, invalid_state};
                    [#contact_request{to_user_id = ToUserId}] when ToUserId =/= ActorUserId ->
                        {error, not_recipient};
                    [Request] ->
                        apply_action(Request, Action)
                end
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            maybe_notify_request_updated(RequestId, Result),
            Result;
        {error, not_found} ->
            {error, user_not_found}
    end.

list_for_user(Handle, Direction, Status) ->
    case im_users:get_by_handle(Handle) of
        {ok, #{user_id := UserId}} ->
            Fun = fun() ->
                Results = mnesia:foldl(
                    fun(#contact_request{} = Request, Acc) ->
                        case include_request(Request, UserId, Direction, Status) of
                            true -> [request_to_map(Request) | Acc];
                            false -> Acc
                        end
                    end,
                    [],
                    contact_request
                ),
                {ok, lists:reverse(Results)}
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        {error, not_found} ->
            {error, user_not_found}
    end.

list_for_user(Handle) ->
    list_for_user(Handle, both, any).

maybe_create_request(FromUser, ToUser) ->
    #{user_id := FromUserId} = FromUser,
    #{user_id := ToUserId} = ToUser,
    #{handle := FromHandle} = FromUser,
    #{handle := ToHandle} = ToUser,
    case FromUserId =:= ToUserId of
        true ->
            {error, invalid_target};
        false ->
            case im_blocks:is_blocked_between(FromUserId, ToUserId) of
                true ->
                    {error, blocked};
                false ->
                    case im_conversations:get_between(FromHandle, ToHandle) of
                        {ok, _} -> {error, already_contacts};
                        {error, not_found} ->
                            Result = create_pending_or_auto_accept(FromUserId, ToUserId),
                            maybe_notify_request_created(Result, FromHandle, ToHandle),
                            Result
                    end
            end
    end.

create_pending_or_auto_accept(FromUserId, ToUserId) ->
    Pair = pair_key(FromUserId, ToUserId),
    Fun = fun() ->
        Existing = mnesia:index_read(contact_request, Pair, #contact_request.pair_key),
        handle_existing_requests(Existing, FromUserId, ToUserId, Pair)
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

handle_existing_requests([], FromUserId, ToUserId, Pair) ->
    RequestId = im_id:next(contact_request),
    Now = now_ms(),
    Request = #contact_request{
        id = RequestId,
        from_user_id = FromUserId,
        to_user_id = ToUserId,
        pair_key = Pair,
        status = pending,
        created_at = Now,
        updated_at = Now
    },
    mnesia:write(Request),
    {ok, #{request_id => RequestId, status => pending}};
handle_existing_requests(Existing, FromUserId, ToUserId, _) ->
    case lists:filter(fun(#contact_request{status = pending}) -> true; (_) -> false end, Existing) of
        [] ->
            {error, request_exists};
        [#contact_request{from_user_id = ToUserId, to_user_id = FromUserId} = ReversePending | _] ->
            accept_request_tx(ReversePending);
        [_ | _] ->
            {error, request_exists}
    end.

accept_request_tx(#contact_request{} = Request) ->
    Updated = Request#contact_request{status = accepted, updated_at = now_ms()},
    mnesia:write(Updated),
    FromUserId = Request#contact_request.from_user_id,
    ToUserId = Request#contact_request.to_user_id,
    {ok, #{handle := FromHandle}} = user_by_id_tx(FromUserId),
    {ok, #{handle := ToHandle}} = user_by_id_tx(ToUserId),
    ConversationKey = im_conversations:key_for(FromHandle, ToHandle),
    {ok, _} = ensure_conversation_tx(ConversationKey, FromUserId, ToUserId),
    #{request_id => Request#contact_request.id, status => accepted, conversation_key => ConversationKey}.

ensure_conversation_tx(Key, FromUserId, ToUserId) ->
    case mnesia:read(conversation, Key, write) of
        [#conversation{}] ->
            {ok, Key};
        [] ->
            {HandleA, HandleB} = Key,
            {A, B} = sort_user_ids(FromUserId, ToUserId),
            Conversation = #conversation{
                key = Key,
                user_a_id = A,
                user_b_id = B,
                user_a_handle = HandleA,
                user_b_handle = HandleB,
                created_at = now_ms()
            },
            mnesia:write(Conversation),
            {ok, Key}
    end.

apply_action(Request, accept) ->
    accept_request_tx(Request);
apply_action(Request, reject) ->
    Updated = Request#contact_request{status = rejected, updated_at = now_ms()},
    mnesia:write(Updated),
    {ok, request_to_map(Updated)};
apply_action(Request, cancel) ->
    Updated = Request#contact_request{status = canceled, updated_at = now_ms()},
    mnesia:write(Updated),
    {ok, request_to_map(Updated)};
apply_action(_, _) ->
    {error, invalid_action}.

with_users(FromHandle, ToHandle, Fun) ->
    case {im_users:get_by_handle(FromHandle), im_users:get_by_handle(ToHandle)} of
        {{ok, FromUser}, {ok, ToUser}} -> Fun(FromUser, ToUser);
        _ -> {error, user_not_found}
    end.

include_request(#contact_request{from_user_id = FromId, to_user_id = ToId, status = ReqStatus}, UserId, Direction, Status) ->
    DirectionMatch = case Direction of
        incoming -> ToId =:= UserId;
        outgoing -> FromId =:= UserId;
        both -> ToId =:= UserId orelse FromId =:= UserId
    end,
    StatusMatch = case Status of
        any -> true;
        _ -> ReqStatus =:= Status
    end,
    DirectionMatch andalso StatusMatch.

pair_key(A, B) when A =< B -> {A, B};
pair_key(A, B) -> {B, A}.

sort_user_ids(A, B) when A =< B -> {A, B};
sort_user_ids(A, B) -> {B, A}.

user_by_id_tx(UserId) ->
    case mnesia:read(user, UserId, read) of
        [#user{id = Id, handle = Handle, full_name = FullName, created_at = CreatedAt}] ->
            {ok, #{user_id => Id, handle => Handle, full_name => FullName, created_at => CreatedAt}};
        [] ->
            {error, user_not_found}
    end.

request_to_map(#contact_request{id = Id, from_user_id = FromUserId, to_user_id = ToUserId,
                                status = Status, created_at = CreatedAt, updated_at = UpdatedAt}) ->
    #{request_id => Id,
      from_user_id => FromUserId,
      to_user_id => ToUserId,
      status => Status,
      created_at => CreatedAt,
      updated_at => UpdatedAt}.

now_ms() ->
    erlang:system_time(millisecond).

maybe_notify_request_created({ok, #{status := pending} = Data}, FromHandle, ToHandle) ->
    RequestId = maps:get(request_id, Data),
    Payload = #{
        request_id => RequestId,
        handle => FromHandle,
        from_handle => FromHandle,
        to_handle => ToHandle
    },
    im_ws_hub:notify_handle(ToHandle, <<"request_received">>, Payload);
maybe_notify_request_created({ok, #{status := accepted} = Data}, FromHandle, ToHandle) ->
    maybe_notify_request_updated_pair(Data, FromHandle, ToHandle);
maybe_notify_request_created(_, _, _) ->
    ok.

maybe_notify_request_updated(RequestId, {ok, Data}) ->
    case request_handles(RequestId) of
        {ok, FromHandle, ToHandle} ->
            maybe_notify_request_updated_pair(Data#{request_id => RequestId}, FromHandle, ToHandle);
        _ ->
            ok
    end;
maybe_notify_request_updated(_RequestId, _) ->
    ok.

maybe_notify_request_updated_pair(Data, FromHandle, ToHandle) ->
    Base = maps:without([status], Data#{from_handle => FromHandle, to_handle => ToHandle}),
    im_ws_hub:notify_handle(
        FromHandle,
        <<"request_updated">>,
        Base#{handle => ToHandle}
    ),
    im_ws_hub:notify_handle(
        ToHandle,
        <<"request_updated">>,
        Base#{handle => FromHandle}
    ).

request_handles(RequestId) ->
    case mnesia:dirty_read(contact_request, RequestId) of
        [#contact_request{from_user_id = FromUserId, to_user_id = ToUserId}] ->
            case {im_users:get_by_id(FromUserId), im_users:get_by_id(ToUserId)} of
                {{ok, #{handle := FromHandle}}, {ok, #{handle := ToHandle}}} ->
                    {ok, FromHandle, ToHandle};
                _ ->
                    error
            end;
        _ ->
            error
    end.
