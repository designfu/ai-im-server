-module(im_conversations).

-export([ensure_for_pair/4, get_between/2, list_for_user/1, touch_delivery/1, touch_read/1, key_for/2]).

-include("im_records.hrl").

ensure_for_pair(UserAId, UserBId, HandleA, HandleB) ->
    Key = key_for(HandleA, HandleB),
    Fun = fun() ->
        ensure_for_pair_tx(Key, UserAId, UserBId)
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

list_for_user(UserId) ->
    Fun = fun() ->
        Matches = mnesia:foldl(
            fun(#conversation{} = Conversation, Acc) ->
                case Conversation#conversation.user_a_id =:= UserId orelse
                     Conversation#conversation.user_b_id =:= UserId of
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

ensure_for_pair_tx(Key, UserAId, UserBId) ->
    case mnesia:read(conversation, Key, write) of
        [Conversation] ->
            {ok, conversation_to_map(Conversation)};
        [] ->
            {HandleA, HandleB} = Key,
            {AId, BId} = sort_user_ids(UserAId, UserBId),
            Conversation = #conversation{
                key = Key,
                user_a_id = AId,
                user_b_id = BId,
                user_a_handle = HandleA,
                user_b_handle = HandleB,
                created_at = now_ms()
            },
            mnesia:write(Conversation),
            {ok, conversation_to_map(Conversation)}
    end.

key_for(HandleA, HandleB) when is_binary(HandleA), is_binary(HandleB) ->
    key_for(binary_to_list(HandleA), binary_to_list(HandleB));
key_for(HandleA, HandleB) ->
    case HandleA =< HandleB of
        true -> {HandleA, HandleB};
        false -> {HandleB, HandleA}
    end.

sort_user_ids(UserAId, UserBId) when UserAId =< UserBId -> {UserAId, UserBId};
sort_user_ids(UserAId, UserBId) -> {UserBId, UserAId}.

conversation_to_map(#conversation{key = Key,
                                  user_a_id = A,
                                  user_b_id = B,
                                  user_a_handle = HandleA,
                                  user_b_handle = HandleB,
                                  latest_delivered_at = LatestDeliveredAt,
                                  latest_read_at = LatestReadAt,
                                  created_at = CreatedAt}) ->
    #{conversation_key => Key,
      user_a_id => A,
      user_b_id => B,
      user_a_handle => HandleA,
      user_b_handle => HandleB,
      latest_delivered_at => LatestDeliveredAt,
      latest_read_at => LatestReadAt,
      created_at => CreatedAt}.

now_ms() ->
    erlang:system_time(millisecond).
