-module(im_blocks).

-export([block/2, unblock/2, is_blocked_between/2, list_blocked_ids/1]).

-include("im_records.hrl").

block(BlockerHandle, BlockedHandle) ->
    case {im_users:get_by_handle(BlockerHandle), im_users:get_by_handle(BlockedHandle)} of
        {{ok, #{user_id := BlockerId}}, {ok, #{user_id := BlockedId}}} when BlockerId =/= BlockedId ->
            Fun = fun() ->
                case exists_block(BlockerId, BlockedId) of
                    true ->
                        {ok, #{status => blocked}};
                    false ->
                        BlockId = im_id:next(block_relation),
                        Now = now_ms(),
                        mnesia:write(#block_relation{
                            id = BlockId,
                            blocker_user_id = BlockerId,
                            blocked_user_id = BlockedId,
                            created_at = Now
                        }),
                        {ok, #{status => blocked}}
                end
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        {{ok, _}, {ok, _}} ->
            {error, invalid_target};
        _ ->
            {error, user_not_found}
    end.

unblock(BlockerHandle, BlockedHandle) ->
    case {im_users:get_by_handle(BlockerHandle), im_users:get_by_handle(BlockedHandle)} of
        {{ok, #{user_id := BlockerId}}, {ok, #{user_id := BlockedId}}} ->
            Fun = fun() ->
                delete_block_relation(BlockerId, BlockedId),
                {ok, #{status => unblocked}}
            end,
            {atomic, Result} = mnesia:transaction(Fun),
            Result;
        _ ->
            {error, user_not_found}
    end.

is_blocked_between(UserAId, UserBId) ->
    Fun = fun() ->
        exists_block(UserAId, UserBId) orelse exists_block(UserBId, UserAId)
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

list_blocked_ids(UserId) ->
    Fun = fun() ->
        mnesia:foldl(
            fun(#block_relation{blocker_user_id = Blocker, blocked_user_id = Blocked}, Acc) ->
                case Blocker =:= UserId orelse Blocked =:= UserId of
                    true -> [other_user_id(UserId, Blocker, Blocked) | Acc];
                    false -> Acc
                end
            end,
            [],
            block_relation
        )
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    ordsets:from_list(Result).

exists_block(BlockerId, BlockedId) ->
    mnesia:foldl(
        fun(#block_relation{blocker_user_id = B, blocked_user_id = D}, Found) ->
            Found orelse (B =:= BlockerId andalso D =:= BlockedId)
        end,
        false,
        block_relation
    ).

delete_block_relation(BlockerId, BlockedId) ->
    Relations = mnesia:foldl(
        fun(#block_relation{id = Id, blocker_user_id = B, blocked_user_id = D}, Acc) ->
            case B =:= BlockerId andalso D =:= BlockedId of
                true -> [Id | Acc];
                false -> Acc
            end
        end,
        [],
        block_relation
    ),
    lists:foreach(fun(Id) -> mnesia:delete({block_relation, Id}) end, Relations).

other_user_id(UserId, Blocker, Blocked) when UserId =:= Blocker -> Blocked;
other_user_id(_, Blocker, _) -> Blocker.

now_ms() ->
    erlang:system_time(millisecond).
