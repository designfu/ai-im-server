-module(im_health_handler).
-behaviour(cowboy_handler).

-moduledoc """
Cowboy handler for the health endpoint.
Returns a static JSON payload used by probes.
""".

-export([init/2]).

-doc "Cowboy request callback for `GET /health`.".
init(Req0, State) ->
    Req = cowboy_req:reply(200, #{
        <<"content-type">> => <<"application/json">>
    }, <<"{\"status\":\"ok\"}">>, Req0),
    {ok, Req, State}.
