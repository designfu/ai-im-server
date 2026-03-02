-module(im_conversations).

-export([ensure_for_pair/2, get_between/2, list_for_user/1]).

-include("im_records.hrl").

ensure_for_pair(UserAId, UserBId) ->
    Pair = pair_key(UserAId, UserBId),
    Fun = fun() ->
        case mnesia:index_read(conversation, Pair, #conversation.pair_key) of
            [Conversation] -> {ok, conversation_to_map(Conversation)};
            [] ->
                Id = im_id:next(conversation),
                CreatedAt = now_ms(),
                {A, B} = Pair,
                Conversation = #conversation{
                    id = Id,
                    user_a_id = A,
                    user_b_id = B,
                    pair_key = Pair,
                    created_at = CreatedAt
                },
                mnesia:write(Conversation),
                {ok, conversation_to_map(Conversation)}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

get_between(UserAId, UserBId) ->
    Pair = pair_key(UserAId, UserBId),
    Fun = fun() ->
        case mnesia:index_read(conversation, Pair, #conversation.pair_key) of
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

pair_key(A, B) when A =< B -> {A, B};
pair_key(A, B) -> {B, A}.

conversation_to_map(#conversation{id = Id, user_a_id = A, user_b_id = B, created_at = CreatedAt}) ->
    #{conversation_id => Id, user_a_id => A, user_b_id => B, created_at => CreatedAt}.

now_ms() ->
    erlang:system_time(millisecond).
