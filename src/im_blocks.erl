-module(im_blocks).

-moduledoc """
Blocking relationships between handles.
Blocking denies profile access, requests, and messaging across the pair.
""".

-export([block/2, unblock/2, is_blocked_between/2, list_blocked_handles/1, list_blocked_by/1, list_blockers_of/1]).

-include("im_records.hrl").

-doc "Creates a block relation from `BlockerHandle` to `BlockedHandle`.".
block(BlockerHandle, BlockedHandle) ->
    case normalize_pair(BlockerHandle, BlockedHandle) of
        {ok, Blocker, Blocked} when Blocker =/= Blocked ->
            case {im_users:get_by_handle(Blocker), im_users:get_by_handle(Blocked)} of
                {{ok, _}, {ok, _}} ->
                    Fun = fun() ->
                        Key = {Blocker, Blocked},
                        RejectedUpdates = reject_pending_requests(Blocker, Blocked),
                        case mnesia:read(block_relation, Key, write) of
                            [_] ->
                                {ok, RejectedUpdates};
                            [] ->
                                mnesia:write(#block_relation{
                                    key = Key,
                                    blocker_handle = Blocker,
                                    blocked_handle = Blocked,
                                    created_at = now_ms()
                                }),
                                {ok, RejectedUpdates}
                        end
                    end,
                    {atomic, Result} = mnesia:transaction(Fun),
                    maybe_notify_request_updates(Result),
                    {ok, #{status => blocked}};
                _ ->
                    {error, user_not_found}
            end;
        {ok, _, _} ->
            {error, invalid_target};
        Error ->
            Error
    end.

-doc "Removes an existing block relation.".
unblock(BlockerHandle, BlockedHandle) ->
    case normalize_pair(BlockerHandle, BlockedHandle) of
        {ok, Blocker, Blocked} ->
            Fun = fun() ->
                mnesia:delete({block_relation, {Blocker, Blocked}}),
                {ok, #{status => unblocked}}
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        Error ->
            Error
    end.

-doc "Returns `true` when either side has blocked the other.".
is_blocked_between(HandleA, HandleB) ->
    case normalize_pair(HandleA, HandleB) of
        {ok, A, B} ->
            Fun = fun() ->
                has_block(A, B) orelse has_block(B, A)
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        _ ->
            false
    end.

-doc "Lists handles blocked by or blocking the given handle.".
list_blocked_handles(Handle) ->
    case normalize_handle(Handle) of
        {ok, Normalized} ->
            Fun = fun() ->
                mnesia:foldl(
                    fun(#block_relation{blocker_handle = Blocker, blocked_handle = Blocked}, Acc) ->
                        case Blocker =:= Normalized orelse Blocked =:= Normalized of
                            true -> [other_handle(Normalized, Blocker, Blocked) | Acc];
                            false -> Acc
                        end
                    end,
                    [],
                    block_relation
                )
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            ordsets:from_list(Result);
        _ ->
            []
    end.

-doc "Lists handles that are blocked by the given handle.".
list_blocked_by(Handle) ->
    case normalize_handle(Handle) of
        {ok, Normalized} ->
            case im_users:get_by_handle(Normalized) of
                {ok, _} ->
                    Fun = fun() ->
                        Handles = mnesia:foldl(
                            fun(#block_relation{blocker_handle = Blocker, blocked_handle = Blocked}, Acc) ->
                                case Blocker =:= Normalized of
                                    true -> [Blocked | Acc];
                                    false -> Acc
                                end
                            end,
                            [],
                            block_relation
                        ),
                        {ok, lists:sort(Handles)}
                    end,
                    {atomic, Result} = mnesia:transaction(Fun),
                    Result;
                _ ->
                    {error, user_not_found}
            end;
        _ ->
            {error, user_not_found}
    end.

-doc "Lists handles that have blocked the given handle.".
list_blockers_of(Handle) ->
    case normalize_handle(Handle) of
        {ok, Normalized} ->
            case im_users:get_by_handle(Normalized) of
                {ok, _} ->
                    Fun = fun() ->
                        Handles = mnesia:foldl(
                            fun(#block_relation{blocker_handle = Blocker, blocked_handle = Blocked}, Acc) ->
                                case Blocked =:= Normalized of
                                    true -> [Blocker | Acc];
                                    false -> Acc
                                end
                            end,
                            [],
                            block_relation
                        ),
                        {ok, lists:sort(Handles)}
                    end,
                    {atomic, Result} = mnesia:transaction(Fun),
                    Result;
                _ ->
                    {error, user_not_found}
            end;
        _ ->
            {error, user_not_found}
    end.

has_block(Blocker, Blocked) ->
    case mnesia:read(block_relation, {Blocker, Blocked}, read) of
        [_] -> true;
        [] -> false
    end.

other_handle(Handle, Blocker, Blocked) when Handle =:= Blocker -> Blocked;
other_handle(_, Blocker, _) -> Blocker.

reject_pending_requests(HandleA, HandleB) ->
    PairKey = pair_key(HandleA, HandleB),
    Requests = mnesia:index_read(contact_request, PairKey, #contact_request.pair_key),
    lists:foldl(
        fun(#contact_request{status = pending} = Request, Acc) ->
                UpdatedAt = now_ms(),
                Deleted = deleted_request_map(Request, UpdatedAt),
                mnesia:delete({contact_request, Request#contact_request.key}),
                [Deleted | Acc];
           (_, Acc) ->
                Acc
        end,
        [],
        Requests
    ).

deleted_request_map(#contact_request{from_handle = From,
                                     to_handle = To,
                                     created_at = CreatedAt}, UpdatedAt) ->
    #{from_handle => From,
      to_handle => To,
      deleted => true,
      created_at => CreatedAt,
      updated_at => UpdatedAt}.

maybe_notify_request_updates({ok, RejectedUpdates}) when is_list(RejectedUpdates) ->
    lists:foreach(fun notify_request_updated/1, RejectedUpdates),
    ok;
maybe_notify_request_updates(_) ->
    ok.

notify_request_updated(#{from_handle := From, to_handle := To} = Data) ->
    Base = maps:without([status], Data),
    im_ws_hub:notify_handle(From, <<"request_updated">>, Base#{handle => To});
notify_request_updated(_) ->
    ok.

pair_key(A, B) when A =< B -> {A, B};
pair_key(A, B) -> {B, A}.

normalize_pair(A, B) ->
    case {normalize_handle(A), normalize_handle(B)} of
        {{ok, NA}, {ok, NB}} -> {ok, NA, NB};
        _ -> {error, user_not_found}
    end.

normalize_handle(H) when is_binary(H) ->
    {ok, string:lowercase(binary_to_list(H))};
normalize_handle(H) when is_list(H) ->
    {ok, string:lowercase(H)};
normalize_handle(_) ->
    error.

now_ms() ->
    erlang:system_time(millisecond).
