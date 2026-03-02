-module(im_mnesia_schema).

-export([table_definitions/0]).

table_definitions() ->
    [
        #{name => id_counter,
          type => set,
          attributes => [name, value],
          indexes => []},
        #{name => user,
          type => set,
          attributes => [id, handle, full_name, created_at],
          indexes => [handle]},
        #{name => contact_request,
          type => set,
          attributes => [id, from_user_id, to_user_id, pair_key, status, created_at, updated_at],
          indexes => [pair_key]},
        #{name => conversation,
          type => set,
          attributes => [key, user_a_id, user_b_id, user_a_handle, user_b_handle, latest_delivered_at, latest_read_at, created_at],
          indexes => [user_a_id, user_b_id, user_a_handle, user_b_handle]},
        #{name => message,
          type => ordered_set,
          attributes => [id, conversation_key, sender_user_id, body, sent_at, client_msg_id],
          indexes => [conversation_key]},
        #{name => message_idempotency,
          type => set,
          attributes => [key, message_id],
          indexes => []},
        #{name => block_relation,
          type => set,
          attributes => [id, blocker_user_id, blocked_user_id, created_at],
          indexes => [blocker_user_id, blocked_user_id]}
    ].
