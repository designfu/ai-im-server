-record(user, {
    id,
    handle,
    full_name = <<>>,
    created_at
}).

-record(contact_request, {
    id,
    from_user_id,
    to_user_id,
    pair_key,
    status,
    created_at,
    updated_at
}).

-record(conversation, {
    key,
    user_a_id,
    user_b_id,
    user_a_handle,
    user_b_handle,
    latest_delivered_at = undefined,
    latest_read_at = undefined,
    created_at
}).

-record(message, {
    id,
    conversation_key,
    sender_user_id,
    body,
    sent_at,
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
    id,
    blocker_user_id,
    blocked_user_id,
    created_at
}).
