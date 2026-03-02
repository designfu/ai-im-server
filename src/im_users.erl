-module(im_users).

-export([register/1, get_by_handle/1]).

-include("im_records.hrl").

register(Handle) when is_list(Handle); is_binary(Handle) ->
    case validate_handle(Handle) of
        ok -> register_normalized(normalize_handle(Handle));
        Error -> Error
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

register_normalized(Normalized) ->
    Fun = fun() ->
        case mnesia:index_read(user, Normalized, #user.handle) of
            [] ->
                Id = im_id:next(user),
                CreatedAt = now_ms(),
                User = #user{id = Id, handle = Normalized, created_at = CreatedAt},
                mnesia:write(User),
                {ok, user_to_map(User)};
            _ ->
                {error, handle_taken}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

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

normalize_handle(Handle) ->
    string:lowercase(binary_to_list(to_binary(Handle))).

to_binary(Value) when is_binary(Value) -> Value;
to_binary(Value) when is_list(Value) -> unicode:characters_to_binary(Value).

user_to_map(#user{id = Id, handle = Handle, created_at = CreatedAt}) ->
    #{user_id => Id, handle => Handle, created_at => CreatedAt}.

now_ms() ->
    erlang:system_time(millisecond).
