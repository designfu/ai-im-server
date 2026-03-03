-module(im_id).

-export([next/1]).

-include("im_records.hrl").

next(Name) ->
    case mnesia:is_transaction() of
        true ->
            next_tx(Name);
        false ->
            {atomic, Id} = mnesia:transaction(fun() -> next_tx(Name) end),
            Id
    end.

next_tx(Name) ->
    case mnesia:read(id_counter, Name, write) of
        [] ->
            mnesia:write(#id_counter{name = Name, value = 2}),
            1;
        [#id_counter{value = Value} = Counter] ->
            mnesia:write(Counter#id_counter{value = Value + 1}),
            Value
    end.
