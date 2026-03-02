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
          attributes => [id, handle, created_at],
          indexes => [handle]},
        #{name => contact_request,
          type => set,
          attributes => [id, from_user_id, to_user_id, pair_key, status, created_at, updated_at],
          indexes => [pair_key]},
        #{name => conversation,
          type => set,
          attributes => [id, user_a_id, user_b_id, pair_key, created_at],
          indexes => [pair_key]},
        #{name => message,
          type => ordered_set,
          attributes => [id, conversation_id, sender_user_id, body, sent_at, delivered_at, read_at, client_msg_id],
          indexes => [conversation_id]},
        #{name => message_idempotency,
          type => set,
          attributes => [key, message_id],
          indexes => []}
    ].
