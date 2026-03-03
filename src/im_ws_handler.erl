-module(im_ws_handler).
-behaviour(cowboy_websocket).

-moduledoc """
Push-only websocket endpoint.
Clients subscribe by handle and receive server-side event envelopes.
""".

-export([init/2]).
-export([websocket_init/1, websocket_handle/2, websocket_info/2, terminate/3]).

-define(HEARTBEAT_MS, 60000).

-doc "Upgrades an HTTP request to websocket when `handle` query param is present.".
init(Req0, _State) ->
    Qs = cowboy_req:parse_qs(Req0),
    case lists:keyfind(<<"handle">>, 1, Qs) of
        {_, HandleBin} when HandleBin =/= <<>> ->
            Handle = string:lowercase(binary_to_list(HandleBin)),
            State = #{handle => Handle},
            {cowboy_websocket, Req0, State};
        _ ->
            Req = cowboy_req:reply(400, #{<<"content-type">> => <<"application/json">>},
                                   <<"{\"error\":\"missing_handle\"}">>, Req0),
            {ok, Req, #{}}
    end.

-doc false.
websocket_init(#{handle := Handle} = State) ->
    ok = im_ws_hub:register(Handle, self()),
    {StateWithHeartbeat, _Ref} = schedule_heartbeat(State),
    Reply = envelope(<<"welcome">>, #{<<"mode">> => <<"push_only">>}),
    {[{text, jsx:encode(Reply)}], StateWithHeartbeat};
websocket_init(State) ->
    {ok, State}.

-doc false.
websocket_handle({text, <<"ping">>}, State) ->
    {[{text, jsx:encode(envelope(<<"pong">>, #{}))}], State};
websocket_handle({text, _Payload}, State) ->
    {[{text, jsx:encode(error_envelope(<<"unsupported_request">>))}], State};
websocket_handle(_Frame, State) ->
    {ok, State}.

-doc false.
websocket_info({push, Type, Payload}, State) ->
    Reply = envelope(Type, to_json_value(Payload)),
    {[{text, jsx:encode(Reply)}], State};
websocket_info(heartbeat_tick, State) ->
    {NextState, _Ref} = schedule_heartbeat(State),
    Reply = envelope(<<"heartbeat">>, #{<<"server_ts">> => erlang:system_time(millisecond)}),
    {[{text, jsx:encode(Reply)}], NextState};
websocket_info(_Info, State) ->
    {ok, State}.

-doc false.
terminate(_Reason, _Req, #{handle := _Handle} = State) ->
    maybe_cancel_heartbeat(State),
    ok = im_ws_hub:unregister(self()),
    ok;
terminate(_Reason, _Req, State) ->
    maybe_cancel_heartbeat(State),
    ok.

envelope(Type, Payload) ->
    #{<<"type">> => Type, <<"payload">> => to_json_value(Payload)}.

error_envelope(Code) ->
    #{<<"type">> => <<"error">>, <<"error">> => #{<<"code">> => Code}}.

to_json_value(Value) when is_map(Value) ->
    maps:from_list([{json_key(K), to_json_value(V)} || {K, V} <- maps:to_list(Value)]);
to_json_value(Value) when is_tuple(Value) ->
    [to_json_value(V) || V <- tuple_to_list(Value)];
to_json_value(Value) when is_list(Value) ->
    case is_charlist(Value) of
        true -> unicode:characters_to_binary(Value);
        false -> [to_json_value(V) || V <- Value]
    end;
to_json_value(Value) when is_atom(Value) ->
    case Value of
        true -> true;
        false -> false;
        null -> null;
        _ -> erlang:atom_to_binary(Value, utf8)
    end;
to_json_value(Value) ->
    Value.

json_key(Key) when is_binary(Key) -> Key;
json_key(Key) when is_atom(Key) -> erlang:atom_to_binary(Key, utf8);
json_key(Key) -> to_json_value(Key).

is_charlist([]) -> true;
is_charlist([H | T]) when is_integer(H), H >= 0, H =< 1114111 -> is_charlist(T);
is_charlist(_) -> false.

schedule_heartbeat(State) ->
    maybe_cancel_heartbeat(State),
    Ref = erlang:send_after(?HEARTBEAT_MS, self(), heartbeat_tick),
    {State#{heartbeat_ref => Ref}, Ref}.

maybe_cancel_heartbeat(State) when is_map(State) ->
    case maps:get(heartbeat_ref, State, undefined) of
        undefined -> ok;
        Ref -> erlang:cancel_timer(Ref), ok
    end;
maybe_cancel_heartbeat(_) ->
    ok.
