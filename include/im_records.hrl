-record(user, {
    handle,
    full_name = <<>>,
    created_at
}).

-record(contact_request, {
    key,
    from_handle,
    to_handle,
    pair_key,
    status,
    created_at,
    updated_at
}).

-record(conversation, {
    key,
    user_a_handle,
    user_b_handle,
    user_a_latest_delivered_at = undefined,
    user_a_latest_received_at = undefined,
    user_a_latest_read_at = undefined,
    user_b_latest_delivered_at = undefined,
    user_b_latest_received_at = undefined,
    user_b_latest_read_at = undefined,
    created_at
}).

-record(message, {
    id,
    conversation_key,
    sender_handle,
    body,
    delivered_at,
    client_msg_id = undefined
}).

-record(message_idempotency, {
    key,
    message_id
}).

-record(id_counter, {
    name,
    value
}).

-record(block_relation, {
    key,
    blocker_handle,
    blocked_handle,
    created_at
}).
