-module(im_app).
-behaviour(application).

-export([start/2, stop/1]).

start(_StartType, _StartArgs) ->
    im_db:setup(),
    im_sup:start_link().

stop(_State) ->
    ok.
