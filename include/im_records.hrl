-record(user, {
    id,
    handle,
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
    id,
    user_a_id,
    user_b_id,
    pair_key,
    created_at
}).

-record(message, {
    id,
    conversation_id,
    sender_user_id,
    body,
    sent_at,
    delivered_at = undefined,
    read_at = undefined,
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
