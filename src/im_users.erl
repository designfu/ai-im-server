-module(im_users).
-compile({no_auto_import, [register/2]}).

-export([register/1, register/2, update_profile/2, get_by_handle/1, get_by_id/1, get_profile/2, search/3]).

-include("im_records.hrl").

register(Handle) ->
    register(Handle, <<>>).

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

update_profile(Handle, FullName) ->
    case validate_full_name(FullName) of
        ok ->
            Normalized = normalize_handle(Handle),
            Fun = fun() ->
                case mnesia:index_read(user, Normalized, #user.handle) of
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

get_by_handle(Handle) ->
    Normalized = normalize_handle(Handle),
    Fun = fun() ->
        case mnesia:index_read(user, Normalized, #user.handle) of
            [User] -> {ok, user_to_map(User)};
            [] -> {error, not_found}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

get_by_id(UserId) ->
    Fun = fun() ->
        case mnesia:read(user, UserId, read) of
            [User] -> {ok, user_to_map(User)};
            [] -> {error, not_found}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

get_profile(RequesterHandle, TargetHandle) ->
    case {get_by_handle(RequesterHandle), get_by_handle(TargetHandle)} of
        {{ok, #{user_id := RequesterId}}, {ok, #{user_id := TargetId}}} ->
            case im_blocks:is_blocked_between(RequesterId, TargetId) of
                true -> {error, blocked};
                false -> get_by_handle(TargetHandle)
            end;
        {{error, _}, _} ->
            {error, requester_not_found};
        {_, {error, _}} ->
            {error, not_found}
    end.

search(RequesterHandle, Query, Limit) ->
    case get_by_handle(RequesterHandle) of
        {ok, #{user_id := RequesterId}} ->
            BlockedIds = im_blocks:list_blocked_ids(RequesterId),
            NormalizedQuery = normalize_handle(Query),
            MaxItems = max(1, Limit),
            Fun = fun() ->
                Matches = mnesia:foldl(
                    fun(#user{id = UserId, handle = Handle} = User, Acc) ->
                        case include_search_result(UserId, Handle, RequesterId, BlockedIds, NormalizedQuery) of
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
        case mnesia:index_read(user, NormalizedHandle, #user.handle) of
            [] ->
                Id = im_id:next(user),
                CreatedAt = now_ms(),
                User = #user{
                    id = Id,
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

include_search_result(UserId, Handle, RequesterId, BlockedIds, NormalizedQuery) ->
    UserId =/= RequesterId andalso
    not ordsets:is_element(UserId, BlockedIds) andalso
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

user_to_map(#user{id = Id, handle = Handle, full_name = FullName, created_at = CreatedAt}) ->
    #{user_id => Id, handle => Handle, full_name => FullName, created_at => CreatedAt}.

now_ms() ->
    erlang:system_time(millisecond).
