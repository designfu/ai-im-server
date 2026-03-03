-module(im_http_listener).
-behaviour(gen_server).

-export([start_link/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

init([]) ->
    Port = application:get_env(im, port, 8080),
    Dispatch = cowboy_router:compile([
        {'_', [
            {"/health", im_health_handler, #{}},
            {"/ws", im_ws_handler, #{}},
            {"/api/v1/users/register", im_api_handler, #{action => users_register}},
            {"/api/v1/users/:handle/profile", im_api_handler, #{action => users_update_profile}},
            {"/api/v1/users/by-handle/:handle", im_api_handler, #{action => users_by_handle}},
            {"/api/v1/users/search", im_api_handler, #{action => users_search}},
            {"/api/v1/blocks", im_api_handler, #{action => blocks}},
            {"/api/v1/requests", im_api_handler, #{action => requests}},
            {"/api/v1/requests/:request_id/respond", im_api_handler, #{action => requests_respond}},
            {"/api/v1/messages", im_api_handler, #{action => messages_send}},
            {"/api/v1/conversations", im_api_handler, #{action => conversations_list}},
            {"/api/v1/conversations/:handle_a/:handle_b/download", im_api_handler, #{action => conversations_download}},
            {"/api/v1/conversations/:handle_a/:handle_b/read", im_api_handler, #{action => conversations_read}}
        ]}
    ]),
    {ok, _} = cowboy:start_clear(im_http_listener, [{port, Port}], #{
        env => #{dispatch => Dispatch}
    }),
    {ok, #{port => Port}}.

handle_call(_Request, _From, State) ->
    {reply, ok, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok = cowboy:stop_listener(im_http_listener),
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.
