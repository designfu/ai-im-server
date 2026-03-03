-module(im_ws_hub).
-behaviour(gen_server).

-export([start_link/0, register/2, unregister/1, notify_handle/3, notify_handles/3]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

register(Handle, Pid) ->
    gen_server:call(?MODULE, {register, normalize_handle(Handle), Pid}).

unregister(Pid) ->
    gen_server:call(?MODULE, {unregister, Pid}).

notify_handle(Handle, Type, Payload) ->
    gen_server:cast(?MODULE, {notify_handle, normalize_handle(Handle), Type, Payload}).

notify_handles(Handles, Type, Payload) ->
    Normalized = [normalize_handle(H) || H <- Handles],
    gen_server:cast(?MODULE, {notify_handles, Normalized, Type, Payload}).

init([]) ->
    {ok, #{by_handle => #{}, by_pid => #{}}}.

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

handle_cast({notify_handle, Handle, Type, Payload}, State) ->
    notify(Handle, Type, Payload, State),
    {noreply, State};
handle_cast({notify_handles, Handles, Type, Payload}, State) ->
    lists:foreach(fun(H) -> notify(H, Type, Payload, State) end, ordsets:from_list(Handles)),
    {noreply, State};
handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info({'DOWN', _Ref, process, Pid, _Reason}, State) ->
    {noreply, remove_pid(Pid, State)};
handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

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
