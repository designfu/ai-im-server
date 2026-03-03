-module(im_api_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, #{action := Action}) ->
    Method = cowboy_req:method(Req0),
    handle(Action, Method, Req0).

handle(users_register, <<"POST">>, Req0) ->
    with_json_body(Req0, fun(Body, Req) ->
        Handle = body_get(Body, <<"handle">>, undefined),
        FullName = body_get(Body, <<"full_name">>, <<>>),
        respond_result(Req, im_users:register(Handle, FullName), 201)
    end);
handle(users_update_profile, <<"PATCH">>, Req0) ->
    Handle = cowboy_req:binding(handle, Req0),
    with_json_body(Req0, fun(Body, Req) ->
        FullName = body_get(Body, <<"full_name">>, undefined),
        respond_result(Req, im_users:update_profile(Handle, FullName), 200)
    end);
handle(users_by_handle, <<"GET">>, Req0) ->
    Handle = cowboy_req:binding(handle, Req0),
    Query = parse_qs_map(Req0),
    Requester = maps:get(<<"requester_handle">>, Query, undefined),
    Result = case Requester of
        undefined -> im_users:get_by_handle(Handle);
        _ -> im_users:get_profile(Requester, Handle)
    end,
    respond_result(Req0, Result, 200);
handle(users_search, <<"GET">>, Req0) ->
    Query = parse_qs_map(Req0),
    Requester = maps:get(<<"requester_handle">>, Query, undefined),
    SearchQ = maps:get(<<"q">>, Query, <<>>),
    Limit = parse_int(maps:get(<<"limit">>, Query, <<"20">>), 20),
    Result = case Requester of
        undefined -> {error, missing_fields};
        _ -> im_users:search(Requester, SearchQ, Limit)
    end,
    respond_result(Req0, Result, 200);
handle(blocks, <<"POST">>, Req0) ->
    with_json_body(Req0, fun(Body, Req) ->
        Blocker = body_get(Body, <<"blocker_handle">>, undefined),
        Blocked = body_get(Body, <<"blocked_handle">>, undefined),
        respond_result(Req, im_blocks:block(Blocker, Blocked), 200)
    end);
handle(blocks, <<"DELETE">>, Req0) ->
    with_json_body(Req0, fun(Body, Req) ->
        Blocker = body_get(Body, <<"blocker_handle">>, undefined),
        Blocked = body_get(Body, <<"blocked_handle">>, undefined),
        respond_result(Req, im_blocks:unblock(Blocker, Blocked), 200)
    end);
handle(requests, <<"POST">>, Req0) ->
    with_json_body(Req0, fun(Body, Req) ->
        From = body_get(Body, <<"from_handle">>, undefined),
        To = body_get(Body, <<"to_handle">>, undefined),
        respond_result(Req, im_requests:send(From, To), 201)
    end);
handle(requests, <<"GET">>, Req0) ->
    Query = parse_qs_map(Req0),
    Handle = maps:get(<<"handle">>, Query, undefined),
    Result = case Handle of
        undefined -> {error, missing_fields};
        _ -> normalize_request_result(im_requests:list_for_user(Handle))
    end,
    respond_result(Req0, Result, 200);
handle(requests_respond, <<"POST">>, Req0) ->
    RequestIdBin = cowboy_req:binding(request_id, Req0),
    RequestId = parse_int(RequestIdBin, -1),
    with_json_body(Req0, fun(Body, Req) ->
        Actor = body_get(Body, <<"actor_handle">>, undefined),
        Action = parse_action(body_get(Body, <<"action">>, undefined)),
        respond_result(Req, normalize_request_result(im_requests:respond(RequestId, Actor, Action)), 200)
    end);
handle(messages_send, <<"POST">>, Req0) ->
    with_json_body(Req0, fun(Body, Req) ->
        From = body_get(Body, <<"from_handle">>, undefined),
        To = body_get(Body, <<"to_handle">>, undefined),
        Msg = body_get(Body, <<"body">>, undefined),
        ClientMsgId = body_get(Body, <<"client_msg_id">>, undefined),
        respond_result(Req, im_messages:send(From, To, Msg, ClientMsgId), 201)
    end);
handle(conversations_list, <<"GET">>, Req0) ->
    Query = parse_qs_map(Req0),
    Handle = maps:get(<<"handle">>, Query, undefined),
    Result = case Handle of
        undefined ->
            {error, missing_fields};
        _ ->
            case im_users:get_by_handle(Handle) of
                {ok, #{user_id := UserId}} -> im_conversations:list_for_user(UserId);
                {error, _} -> {error, user_not_found}
            end
    end,
    respond_result(Req0, Result, 200);
handle(conversations_download, <<"GET">>, Req0) ->
    HandleA = cowboy_req:binding(handle_a, Req0),
    HandleB = cowboy_req:binding(handle_b, Req0),
    Query = parse_qs_map(Req0),
    Reader = maps:get(<<"handle">>, Query, undefined),
    Limit = parse_int(maps:get(<<"limit">>, Query, <<"50">>), 50),
    Before = parse_optional_int(maps:get(<<"before">>, Query, undefined)),
    Key = im_conversations:key_for(HandleA, HandleB),
    Result = case Reader of
        undefined -> {error, missing_fields};
        _ -> im_messages:download(Key, Reader, Limit, Before)
    end,
    respond_result(Req0, Result, 200);
handle(conversations_read, <<"POST">>, Req0) ->
    HandleA = cowboy_req:binding(handle_a, Req0),
    HandleB = cowboy_req:binding(handle_b, Req0),
    Key = im_conversations:key_for(HandleA, HandleB),
    with_json_body(Req0, fun(Body, Req) ->
        Reader = body_get(Body, <<"reader_handle">>, undefined),
        respond_result(Req, im_messages:mark_read(Key, Reader), 200)
    end);
handle(_Action, _Method, Req0) ->
    reply_json(Req0, 405, error_body(invalid_method)).

with_json_body(Req0, Fun) ->
    case cowboy_req:read_body(Req0) of
        {ok, <<>>, Req} ->
            reply_json(Req, 400, error_body(invalid_json));
        {ok, RawBody, Req} ->
            case decode_body(RawBody) of
                {ok, Body} ->
                    Fun(Body, Req);
                error ->
                    reply_json(Req, 400, error_body(invalid_json))
            end
    end.

respond_result(Req0, {ok, Data}, SuccessCode) ->
    reply_json(Req0, SuccessCode, to_json_value(Data));
respond_result(Req0, Data, SuccessCode) when is_map(Data); is_list(Data) ->
    reply_json(Req0, SuccessCode, to_json_value(Data));
respond_result(Req0, {error, Code}, _SuccessCode) ->
    reply_json(Req0, status_for_error(Code), error_body(Code));
respond_result(Req0, _Other, _SuccessCode) ->
    reply_json(Req0, 500, error_body(internal_error)).

reply_json(Req0, Status, Body) ->
    Req = cowboy_req:reply(Status, #{<<"content-type">> => <<"application/json">>},
                           jsx:encode(Body, []), Req0),
    {ok, Req, #{}}.

error_body(Code) ->
    #{<<"error">> => #{
        <<"code">> => erlang:atom_to_binary(Code, utf8),
        <<"message">> => message_for(Code)
    }}.

message_for(invalid_method) -> <<"Invalid HTTP method">>;
message_for(invalid_json) -> <<"Invalid JSON body">>;
message_for(missing_fields) -> <<"Missing required fields">>;
message_for(Code) -> erlang:atom_to_binary(Code, utf8).

status_for_error(Code) when Code =:= blocked;
                           Code =:= not_recipient;
                           Code =:= forbidden;
                           Code =:= not_allowed_no_accepted_request ->
    403;
status_for_error(Code) when Code =:= handle_taken;
                           Code =:= request_exists;
                           Code =:= already_contacts;
                           Code =:= invalid_state ->
    409;
status_for_error(Code) when Code =:= not_found;
                           Code =:= user_not_found;
                           Code =:= requester_not_found ->
    404;
status_for_error(Code) when Code =:= invalid_handle;
                           Code =:= invalid_full_name;
                           Code =:= body_too_long;
                           Code =:= empty_body;
                           Code =:= invalid_body;
                           Code =:= invalid_action;
                           Code =:= invalid_target;
                           Code =:= missing_fields ->
    400;
status_for_error(_) ->
    500.

parse_qs_map(Req) ->
    lists:foldl(
        fun({K, V}, Acc) -> Acc#{K => V} end,
        #{},
        cowboy_req:parse_qs(Req)
    ).

parse_int(undefined, Default) ->
    Default;
parse_int(Bin, Default) when is_binary(Bin) ->
    try binary_to_integer(Bin) of
        N -> N
    catch
        _:_ -> Default
    end;
parse_int(Val, _Default) when is_integer(Val) ->
    Val;
parse_int(_, Default) ->
    Default.

parse_optional_int(undefined) -> undefined;
parse_optional_int(Bin) -> parse_int(Bin, undefined).

parse_action(<<"accept">>) -> accept;
parse_action(<<"reject">>) -> reject;
parse_action(<<"cancel">>) -> cancel;
parse_action(accept) -> accept;
parse_action(reject) -> reject;
parse_action(cancel) -> cancel;
parse_action(Other) -> Other.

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

normalize_object(Value) when is_map(Value) ->
    Value;
normalize_object(List) when is_list(List) ->
    case lists:all(fun(Elem) -> is_tuple(Elem) andalso tuple_size(Elem) =:= 2 end, List) of
        true -> maps:from_list(List);
        false -> throw(invalid_json)
    end;
normalize_object(_) ->
    throw(invalid_json).

decode_body(RawBody) ->
    try
        Decoded = jsx:decode(RawBody, [return_maps]),
        {ok, normalize_object(Decoded)}
    catch
        _:_ -> error
    end.

body_get(Body, KeyBin, Default) when is_map(Body) ->
    AtomKey = erlang:binary_to_atom(KeyBin, utf8),
    ListKey = binary_to_list(KeyBin),
    case maps:find(KeyBin, Body) of
        {ok, V} -> V;
        error ->
            case maps:find(AtomKey, Body) of
                {ok, V2} -> V2;
                error ->
                    case maps:find(ListKey, Body) of
                        {ok, V3} -> V3;
                        error -> Default
                    end
            end
    end.

normalize_request_result({ok, Requests}) when is_list(Requests) ->
    {ok, [request_public_map(R) || R <- Requests]};
normalize_request_result({ok, Request}) when is_map(Request) ->
    {ok, request_public_map(Request)};
normalize_request_result(Other) ->
    Other.

request_public_map(Request) ->
    FromUserId = maps:get(from_user_id, Request, undefined),
    ToUserId = maps:get(to_user_id, Request, undefined),
    FromHandle = user_handle(FromUserId),
    ToHandle = user_handle(ToUserId),
    Base = maps:without([from_user_id, to_user_id], Request),
    WithFrom = case FromHandle of
        undefined -> Base;
        _ -> Base#{from_handle => FromHandle}
    end,
    case ToHandle of
        undefined -> WithFrom;
        _ -> WithFrom#{to_handle => ToHandle}
    end.

user_handle(undefined) ->
    undefined;
user_handle(UserId) ->
    case im_users:get_by_id(UserId) of
        {ok, #{handle := Handle}} -> Handle;
        _ -> undefined
    end.
