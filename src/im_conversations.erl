-module(im_conversations).

-moduledoc """
Conversation state keyed by sorted handle pair.
Stores latest delivered/received/read timestamps per participant handle.
""".

-export([ensure_for_pair/2, get_between/2, list_for_user/1,
         touch_delivery/2, touch_received/2, touch_read/3, key_for/2]).

-include("im_records.hrl").

-doc "Ensures a conversation exists for the unordered handle pair.".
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

-doc "Fetches the conversation for an unordered handle pair.".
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

-doc "Lists all conversations for a handle.".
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

-doc "Updates latest delivered timestamp for the specified participant handle.".
touch_delivery(ConversationKey, Handle) ->
    touch_timestamp(ConversationKey, Handle, delivery, now_ms()).

-doc "Updates latest received timestamp for the specified participant handle.".
touch_received(ConversationKey, Handle) ->
    touch_timestamp(ConversationKey, Handle, received, now_ms()).

-doc "Sets latest read timestamp for the specified participant handle.".
touch_read(ConversationKey, Handle, ReadAt) ->
    touch_timestamp(ConversationKey, Handle, read, ReadAt).

touch_timestamp(ConversationKey, Handle, Kind, Timestamp) ->
    Normalized = normalize_handle(Handle),
    Fun = fun() ->
        case mnesia:read(conversation, ConversationKey, write) of
            [#conversation{user_a_handle = A, user_b_handle = B} = Conversation] ->
                Updated = case {Normalized, Kind} of
                    {A, delivery} -> Conversation#conversation{user_a_latest_delivered_at = Timestamp};
                    {A, received} -> Conversation#conversation{user_a_latest_received_at = Timestamp};
                    {A, read} -> Conversation#conversation{user_a_latest_read_at = Timestamp};
                    {B, delivery} -> Conversation#conversation{user_b_latest_delivered_at = Timestamp};
                    {B, received} -> Conversation#conversation{user_b_latest_received_at = Timestamp};
                    {B, read} -> Conversation#conversation{user_b_latest_read_at = Timestamp};
                    _ -> forbidden
                end,
                case Updated of
                    forbidden ->
                        {error, forbidden};
                    _ ->
                        mnesia:write(Updated),
                        {ok, conversation_to_map(Updated)}
                end;
            [] ->
                {error, not_found}
        end
    end,
    {atomic, Result} = mnesia:transaction(Fun),
    Result.

-doc "Builds canonical sorted conversation key `{MinHandle, MaxHandle}`.".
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
                                  user_a_latest_delivered_at = UserALatestDeliveredAt,
                                  user_a_latest_received_at = UserALatestReceivedAt,
                                  user_a_latest_read_at = UserALatestReadAt,
                                  user_b_latest_delivered_at = UserBLatestDeliveredAt,
                                  user_b_latest_received_at = UserBLatestReceivedAt,
                                  user_b_latest_read_at = UserBLatestReadAt,
                                  created_at = CreatedAt}) ->
    #{conversation_key => Key,
      user_a_handle => HandleA,
      user_b_handle => HandleB,
      user_a_latest_delivered_at => UserALatestDeliveredAt,
      user_a_latest_received_at => UserALatestReceivedAt,
      user_a_latest_read_at => UserALatestReadAt,
      user_b_latest_delivered_at => UserBLatestDeliveredAt,
      user_b_latest_received_at => UserBLatestReceivedAt,
      user_b_latest_read_at => UserBLatestReadAt,
      created_at => CreatedAt}.

normalize_handle(H) when is_binary(H) ->
    string:lowercase(binary_to_list(H));
normalize_handle(H) when is_list(H) ->
    string:lowercase(H).

now_ms() ->
    erlang:system_time(millisecond).
