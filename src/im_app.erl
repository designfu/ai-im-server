-module(im_app).
-behaviour(application).

-moduledoc """
OTP application entrypoint.
Initializes database state and starts the supervision tree.
""".

-export([start/2, stop/1]).

-doc "Application start callback.".
start(_StartType, _StartArgs) ->
    im_db:setup(),
    im_sup:start_link().

-doc "Application stop callback.".
stop(_State) ->
    ok.
