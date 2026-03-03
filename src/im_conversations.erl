-module(im_conversations).

-export([ensure_for_pair/2, get_between/2, list_for_user/1, touch_delivery/1, touch_read/1, key_for/2]).

-include("im_records.hrl").

ensure_for_pair(HandleA, HandleB) ->
    Key = key_for(HandleA, HandleB),
    Fun = fun() ->
        case mnesia:read(conversation, Key, write) of
            [Conversation] ->
                {ok, conversation_to_map(Conversation)};
            [] ->
                {A, B} = Key,
                Conversation = #conversation{
                    key = Key,
                    user_a_handle = A,
                    user_b_handle = B,
                    created_at = now_ms()
                },
                mnesia:write(Conversation),
                {ok, conversation_to_map(Conversation)}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

get_between(HandleA, HandleB) ->
    Key = key_for(HandleA, HandleB),
    Fun = fun() ->
        case mnesia:read(conversation, Key, read) of
            [Conversation] -> {ok, conversation_to_map(Conversation)};
            [] -> {error, not_found}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

list_for_user(Handle) ->
    Normalized = normalize_handle(Handle),
    Fun = fun() ->
        Matches = mnesia:foldl(
            fun(#conversation{} = Conversation, Acc) ->
                case Conversation#conversation.user_a_handle =:= Normalized orelse
                     Conversation#conversation.user_b_handle =:= Normalized of
                    true -> [conversation_to_map(Conversation) | Acc];
                    false -> Acc
                end
            end,
            [],
            conversation
        ),
        {ok, lists:reverse(Matches)}
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

touch_delivery(ConversationKey) ->
    touch_timestamp(ConversationKey, delivery).

touch_read(ConversationKey) ->
    touch_timestamp(ConversationKey, read).

touch_timestamp(ConversationKey, Kind) ->
    Fun = fun() ->
        case mnesia:read(conversation, ConversationKey, write) of
            [Conversation] ->
                Now = now_ms(),
                Updated = case Kind of
                    delivery -> Conversation#conversation{latest_delivered_at = Now};
                    read -> Conversation#conversation{latest_read_at = Now}
                end,
                mnesia:write(Updated),
                {ok, conversation_to_map(Updated)};
            [] ->
                {error, not_found}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

key_for(HandleA, HandleB) ->
    A = normalize_handle(HandleA),
    B = normalize_handle(HandleB),
    case A =< B of
        true -> {A, B};
        false -> {B, A}
    end.

conversation_to_map(#conversation{key = Key,
                                  user_a_handle = HandleA,
                                  user_b_handle = HandleB,
                                  latest_delivered_at = LatestDeliveredAt,
                                  latest_read_at = LatestReadAt,
                                  created_at = CreatedAt}) ->
    #{conversation_key => Key,
      user_a_handle => HandleA,
      user_b_handle => HandleB,
      latest_delivered_at => LatestDeliveredAt,
      latest_read_at => LatestReadAt,
      created_at => CreatedAt}.

normalize_handle(H) when is_binary(H) ->
    string:lowercase(binary_to_list(H));
normalize_handle(H) when is_list(H) ->
    string:lowercase(H).

now_ms() ->
    erlang:system_time(millisecond).
