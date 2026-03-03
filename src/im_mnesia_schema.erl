-module(im_mnesia_schema).

-moduledoc """
Canonical Mnesia table definitions for the IM backend.
Used by bootstrapping/setup code and documentation.
""".

-export([table_definitions/0]).

-doc "Returns a list of table definition maps.".
table_definitions() ->
    [
        #{name => id_counter,
          type => set,
          attributes => [name, value],
          indexes => []},
        #{name => user,
          type => set,
          attributes => [handle, full_name, created_at],
          indexes => []},
        #{name => contact_request,
          type => set,
          attributes => [key, from_handle, to_handle, pair_key, status, created_at, updated_at],
          indexes => [from_handle, to_handle, pair_key]},
        #{name => conversation,
          type => set,
          attributes => [key, user_a_handle, user_b_handle,
                         user_a_latest_delivered_at, user_a_latest_received_at, user_a_latest_read_at,
                         user_b_latest_delivered_at, user_b_latest_received_at, user_b_latest_read_at,
                         created_at],
          indexes => [user_a_handle, user_b_handle]},
        #{name => message,
          type => ordered_set,
          attributes => [id, conversation_key, sender_handle, body, delivered_at, client_msg_id],
          indexes => [conversation_key]},
        #{name => message_idempotency,
          type => set,
          attributes => [key, message_id],
          indexes => []},
        #{name => block_relation,
          type => set,
          attributes => [key, blocker_handle, blocked_handle, created_at],
          indexes => [blocker_handle, blocked_handle]}
    ].
