-module(im_users).
-compile({no_auto_import, [register/2]}).

-moduledoc """
User/profile domain operations keyed by normalized handle.
Provides registration, profile reads/updates, and handle search.
""".

-export([register/1, register/2, update_profile/2, get_by_handle/1, get_profile/2, search/3]).

-include("im_records.hrl").

-doc "Registers a new handle with an empty full name.".
register(Handle) ->
    register(Handle, <<>>).

-doc "Registers a new handle and full name.".
register(Handle, FullName) when is_list(Handle); is_binary(Handle) ->
    case validate_handle(Handle) of
        ok ->
            case validate_full_name(FullName) of
                ok -> register_normalized(normalize_handle(Handle), FullName);
                Error -> Error
            end;
        Error ->
            Error
    end.

-doc "Updates full name for an existing handle.".
update_profile(Handle, FullName) ->
    case validate_full_name(FullName) of
        ok ->
            Normalized = normalize_handle(Handle),
            Fun = fun() ->
                case mnesia:read(user, Normalized, write) of
                    [User] ->
                        Updated = User#user{full_name = normalize_full_name(FullName)},
                        mnesia:write(Updated),
                        {ok, user_to_map(Updated)};
                    [] ->
                        {error, not_found}
                end
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        Error ->
            Error
    end.

-doc "Fetches a user profile by handle.".
get_by_handle(Handle) ->
    Normalized = normalize_handle(Handle),
    Fun = fun() ->
        case mnesia:read(user, Normalized, read) of
            [User] -> {ok, user_to_map(User)};
            [] -> {error, not_found}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

-doc "Fetches a target profile with block checks from requester perspective.".
get_profile(RequesterHandle, TargetHandle) ->
    case {get_by_handle(RequesterHandle), get_by_handle(TargetHandle)} of
        {{ok, #{handle := Requester}}, {ok, #{handle := Target}}} ->
            case im_blocks:is_blocked_between(Requester, Target) of
                true -> {error, blocked};
                false -> get_by_handle(TargetHandle)
            end;
        {{error, _}, _} ->
            {error, requester_not_found};
        {_, {error, _}} ->
            {error, not_found}
    end.

-doc "Searches profiles by partial handle while excluding blocked users.".
search(RequesterHandle, Query, Limit) ->
    case get_by_handle(RequesterHandle) of
        {ok, #{handle := Requester}} ->
            BlockersResult = im_blocks:list_blockers_of(Requester),
            Blockers = case BlockersResult of
                {ok, Handles} -> ordsets:from_list(Handles);
                _ -> []
            end,
            NormalizedQuery = normalize_handle(Query),
            MaxItems = max(1, Limit),
            Fun = fun() ->
                Matches = mnesia:foldl(
                    fun(#user{handle = Handle} = User, Acc) ->
                        case include_search_result(Handle, Requester, Blockers, NormalizedQuery) of
                            true -> [user_to_map(User) | Acc];
                            false -> Acc
                        end
                    end,
                    [],
                    user
                ),
                Sorted = lists:sort(
                    fun(A, B) -> maps:get(handle, A) =< maps:get(handle, B) end,
                    Matches
                ),
                {ok, lists:sublist(Sorted, MaxItems)}
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        {error, _} ->
            {error, requester_not_found}
    end.

register_normalized(NormalizedHandle, FullName) ->
    Fun = fun() ->
        case mnesia:read(user, NormalizedHandle, write) of
            [] ->
                CreatedAt = now_ms(),
                User = #user{
                    handle = NormalizedHandle,
                    full_name = normalize_full_name(FullName),
                    created_at = CreatedAt
                },
                mnesia:write(User),
                {ok, user_to_map(User)};
            _ ->
                {error, handle_taken}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

include_search_result(Handle, Requester, BlockedHandles, NormalizedQuery) ->
    Handle =/= Requester andalso
    not ordsets:is_element(Handle, BlockedHandles) andalso
    contains_partial(Handle, NormalizedQuery).

contains_partial(Handle, Query) ->
    case Query of
        [] -> true;
        _ ->
            case string:find(Handle, Query) of
                nomatch -> false;
                _ -> true
            end
    end.

validate_handle(Handle) ->
    Bin = to_binary(Handle),
    case byte_size(Bin) of
        Size when Size < 3; Size > 32 ->
            {error, invalid_handle};
        _ ->
            case re:run(Bin, "^[a-zA-Z0-9_.]+$", [{capture, none}]) of
                match -> ok;
                nomatch -> {error, invalid_handle}
            end
    end.

validate_full_name(FullName) when is_list(FullName); is_binary(FullName) ->
    Bin = to_binary(FullName),
    case byte_size(Bin) =< 80 of
        true -> ok;
        false -> {error, invalid_full_name}
    end;
validate_full_name(_) ->
    {error, invalid_full_name}.

normalize_handle(Handle) ->
    string:lowercase(binary_to_list(to_binary(Handle))).

normalize_full_name(FullName) ->
    to_binary(FullName).

to_binary(Value) when is_binary(Value) -> Value;
to_binary(Value) when is_list(Value) -> unicode:characters_to_binary(Value).

user_to_map(#user{handle = Handle, full_name = FullName, created_at = CreatedAt}) ->
    #{handle => Handle, full_name => FullName, created_at => CreatedAt}.

now_ms() ->
    erlang:system_time(millisecond).
