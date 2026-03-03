-module(im_sup).
-behaviour(supervisor).

-moduledoc """
Top-level supervisor for websocket hub and HTTP listener workers.
""".

-export([start_link/0, init/1]).

-doc "Starts the supervisor process.".
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-doc "Supervisor callback returning child specifications.".
init([]) ->
    Children = [
        #{
            id => im_ws_hub,
            start => {im_ws_hub, start_link, []},
            restart => permanent,
            shutdown => 5000,
            type => worker,
            modules => [im_ws_hub]
        },
        #{
            id => im_http_listener,
            start => {im_http_listener, start_link, []},
            restart => permanent,
            shutdown => 5000,
            type => worker,
            modules => [im_http_listener]
        }
    ],
    {ok, {{one_for_one, 5, 10}, Children}}.
