-module(im_ws_hub).
-behaviour(gen_server).

-moduledoc """
In-memory websocket subscription hub keyed by handle.
Dispatches push events to connected websocket processes.
""".

-export([start_link/0, register/2, unregister/1, notify_handle/3, notify_handles/3]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Starts the websocket hub process.".
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Registers websocket process `Pid` for `Handle`.".
register(Handle, Pid) ->
    gen_server:call(?MODULE, {register, normalize_handle(Handle), Pid}).

-doc "Unregisters websocket process `Pid`.".
unregister(Pid) ->
    gen_server:call(?MODULE, {unregister, Pid}).

-doc "Sends one push payload to all connections registered for a handle.".
notify_handle(Handle, Type, Payload) ->
    gen_server:cast(?MODULE, {notify_handle, normalize_handle(Handle), Type, Payload}).

-doc "Sends one push payload to all connections registered for handles in list.".
notify_handles(Handles, Type, Payload) ->
    Normalized = [normalize_handle(H) || H <- Handles],
    gen_server:cast(?MODULE, {notify_handles, Normalized, Type, Payload}).

-doc false.
init([]) ->
    {ok, #{by_handle => #{}, by_pid => #{}}}.

-doc false.
handle_call({register, Handle, Pid}, _From, State) ->
    erlang:monitor(process, Pid),
    ByHandle0 = maps:get(by_handle, State),
    Pids = maps:get(Handle, ByHandle0, []),
    ByHandle = ByHandle0#{Handle => ordsets:add_element(Pid, ordsets:from_list(Pids))},
    ByPid0 = maps:get(by_pid, State),
    ByPid = ByPid0#{Pid => Handle},
    {reply, ok, State#{by_handle => ByHandle, by_pid => ByPid}};
handle_call({unregister, Pid}, _From, State) ->
    {reply, ok, remove_pid(Pid, State)};
handle_call(_Req, _From, State) ->
    {reply, ok, State}.

-doc false.
handle_cast({notify_handle, Handle, Type, Payload}, State) ->
    notify(Handle, Type, Payload, State),
    {noreply, State};
handle_cast({notify_handles, Handles, Type, Payload}, State) ->
    lists:foreach(fun(H) -> notify(H, Type, Payload, State) end, ordsets:from_list(Handles)),
    {noreply, State};
handle_cast(_Msg, State) ->
    {noreply, State}.

-doc false.
handle_info({'DOWN', _Ref, process, Pid, _Reason}, State) ->
    {noreply, remove_pid(Pid, State)};
handle_info(_Info, State) ->
    {noreply, State}.

-doc false.
terminate(_Reason, _State) ->
    ok.

-doc false.
code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

notify(Handle, Type, Payload, State) ->
    ByHandle = maps:get(by_handle, State),
    Pids = maps:get(Handle, ByHandle, []),
    lists:foreach(fun(Pid) -> Pid ! {push, Type, Payload} end, Pids).

remove_pid(Pid, State) ->
    ByPid0 = maps:get(by_pid, State),
    case maps:take(Pid, ByPid0) of
        error ->
            State;
        {Handle, ByPid} ->
            ByHandle0 = maps:get(by_handle, State),
            Pids0 = maps:get(Handle, ByHandle0, []),
            Pids = ordsets:del_element(Pid, ordsets:from_list(Pids0)),
            ByHandle = case Pids of
                [] -> maps:remove(Handle, ByHandle0);
                _ -> ByHandle0#{Handle => Pids}
            end,
            State#{by_pid => ByPid, by_handle => ByHandle}
    end.

normalize_handle(H) when is_binary(H) ->
    string:lowercase(binary_to_list(H));
normalize_handle(H) when is_list(H) ->
    string:lowercase(H).
