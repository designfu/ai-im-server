-module(im_requests).

-moduledoc """
Contact request workflow keyed by `{from_handle, to_handle}`.
Supports send/respond/list operations and websocket notifications.
""".

-export([send/2, respond/4, list_for_user/1]).

-include("im_records.hrl").

-doc "Creates a pending request or auto-accepts a reverse pending request.".
send(FromHandle, ToHandle) ->
    case normalize_pair(FromHandle, ToHandle) of
        {ok, From, To} when From =/= To ->
            case {im_users:get_by_handle(From), im_users:get_by_handle(To)} of
                {{ok, _}, {ok, _}} ->
                    case im_blocks:is_blocked_between(From, To) of
                        true ->
                            {error, blocked};
                        false ->
                            case im_conversations:get_between(From, To) of
                                {ok, _} ->
                                    {error, already_contacts};
                                {error, not_found} ->
                                    Result = create_pending_or_auto_accept(From, To),
                                    maybe_notify_request_created(Result, From, To),
                                    Result
                            end
                    end;
                _ ->
                    {error, user_not_found}
            end;
        {ok, _, _} ->
            {error, invalid_target};
        Error ->
            Error
    end.

-doc "Applies request action (`accept|reject|cancel`) by actor.".
respond(FromHandle, ToHandle, ActorHandle, Action) ->
    case normalize_triplet(FromHandle, ToHandle, ActorHandle) of
        {ok, From, To, Actor} ->
            Fun = fun() ->
                Key = {From, To},
                case mnesia:read(contact_request, Key, write) of
                    [] ->
                        {error, not_found};
                    [#contact_request{status = Status}] when Status =/= pending ->
                        {error, invalid_state};
                    [Request] ->
                        case actor_allowed(Request, Actor, Action) of
                            ok -> apply_action(Request, Action);
                            Error -> Error
                        end
                end
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            maybe_notify_request_updated({From, To}, Action, Result),
            Result;
        _ ->
            {error, user_not_found}
    end.

-doc "Lists all requests involving the provided handle.".
list_for_user(Handle) ->
    case normalize_handle(Handle) of
        {ok, Normalized} ->
            case im_users:get_by_handle(Normalized) of
                {ok, _} ->
                    Fun = fun() ->
                        Results = mnesia:foldl(
                            fun(#contact_request{} = Request, Acc) ->
                                case involves_handle(Request, Normalized) of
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
                _ ->
                    {error, user_not_found}
            end;
        _ ->
            {error, user_not_found}
    end.

create_pending_or_auto_accept(From, To) ->
    Pair = pair_key(From, To),
    Fun = fun() ->
        Existing = mnesia:index_read(contact_request, Pair, #contact_request.pair_key),
        handle_existing_requests(Existing, From, To, Pair)
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

handle_existing_requests([], From, To, Pair) ->
    create_pending_request(From, To, Pair);
handle_existing_requests(Existing, From, To, _) ->
    case lists:filter(fun(#contact_request{status = pending}) -> true; (_) -> false end, Existing) of
        [] ->
            {error, request_exists};
        [#contact_request{from_handle = To, to_handle = From} = ReversePending | _] ->
            accept_request_tx(ReversePending);
        [_ | _] ->
            {error, request_exists}
    end.

create_pending_request(From, To, Pair) ->
    Key = {From, To},
    Now = now_ms(),
    Request = #contact_request{
        key = Key,
        from_handle = From,
        to_handle = To,
        pair_key = Pair,
        status = pending,
        created_at = Now,
        updated_at = Now
    },
    mnesia:write(Request),
    {ok, request_to_map(Request)}.

accept_request_tx(#contact_request{} = Request) ->
    Updated = Request#contact_request{status = accepted, updated_at = now_ms()},
    mnesia:write(Updated),
    From = Request#contact_request.from_handle,
    To = Request#contact_request.to_handle,
    {ok, _} = im_conversations:ensure_for_pair(From, To),
    (request_to_map(Updated))#{
        conversation_key => im_conversations:key_for(From, To)
    }.

apply_action(Request, accept) ->
    {ok, accept_request_tx(Request)};
apply_action(Request, reject) ->
    Deleted = deleted_request_map(Request, now_ms()),
    mnesia:delete({contact_request, Request#contact_request.key}),
    {ok, Deleted};
apply_action(Request, cancel) ->
    Deleted = deleted_request_map(Request, now_ms()),
    mnesia:delete({contact_request, Request#contact_request.key}),
    {ok, Deleted};
apply_action(_, _) ->
    {error, invalid_action}.

actor_allowed(#contact_request{from_handle = From}, Actor, cancel) ->
    case Actor =:= From of
        true -> ok;
        false -> {error, not_initiator}
    end;
actor_allowed(#contact_request{to_handle = To}, Actor, _Action) ->
    case Actor =:= To of
        true -> ok;
        false -> {error, not_recipient}
    end.

involves_handle(#contact_request{from_handle = From, to_handle = To}, Handle) ->
    From =:= Handle orelse To =:= Handle.

pair_key(A, B) when A =< B -> {A, B};
pair_key(A, B) -> {B, A}.

request_to_map(#contact_request{key = {From, To},
                                from_handle = From,
                                to_handle = To,
                                status = Status,
                                created_at = CreatedAt,
                                updated_at = UpdatedAt}) ->
    #{from_handle => From,
      to_handle => To,
      status => Status,
      created_at => CreatedAt,
      updated_at => UpdatedAt}.

deleted_request_map(#contact_request{from_handle = From,
                                     to_handle = To,
                                     created_at = CreatedAt}, UpdatedAt) ->
    #{from_handle => From,
      to_handle => To,
      deleted => true,
      created_at => CreatedAt,
      updated_at => UpdatedAt}.

now_ms() ->
    erlang:system_time(millisecond).

maybe_notify_request_created({ok, #{status := pending} = Data}, From, To) ->
    Payload = (maps:without([status], Data))#{handle => From},
    im_ws_hub:notify_handle(To, <<"request_received">>, Payload);
maybe_notify_request_created({ok, #{status := accepted} = Data}, From, To) ->
    maybe_notify_request_updated_pair(Data, From, To);
maybe_notify_request_created(_, _, _) ->
    ok.

maybe_notify_request_updated({From, To}, cancel, {ok, Data}) ->
    Base = maps:without([status], Data),
    im_ws_hub:notify_handle(To, <<"request_updated">>, Base#{handle => From});
maybe_notify_request_updated({From, To}, _Action, {ok, Data}) ->
    maybe_notify_request_updated_pair(Data, From, To);
maybe_notify_request_updated(_, _, _) ->
    ok.

maybe_notify_request_updated_pair(Data, From, To) ->
    Base = maps:without([status], Data),
    im_ws_hub:notify_handle(From, <<"request_updated">>, Base#{handle => To}).

normalize_pair(A, B) ->
    case {normalize_handle(A), normalize_handle(B)} of
        {{ok, NA}, {ok, NB}} -> {ok, NA, NB};
        _ -> {error, user_not_found}
    end.

normalize_triplet(A, B, C) ->
    case {normalize_handle(A), normalize_handle(B), normalize_handle(C)} of
        {{ok, NA}, {ok, NB}, {ok, NC}} -> {ok, NA, NB, NC};
        _ -> {error, user_not_found}
    end.

normalize_handle(H) when is_binary(H) ->
    {ok, string:lowercase(binary_to_list(H))};
normalize_handle(H) when is_list(H) ->
    {ok, string:lowercase(H)};
normalize_handle(_) ->
    error.
