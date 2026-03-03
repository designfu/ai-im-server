## Domain Model

### User
Fields:
- `handle` (PK, normalized lowercase string)
- `full_name` (binary, max 80 bytes)
- `created_at` (unix epoch ms)

Rules:
- Handle regex: `^[a-zA-Z0-9_.]+$`
- Handle length: `3..32`
- Uniqueness is case-insensitive because stored key is lowercase.

### Block Relation
Fields:
- `key` (PK tuple): `{blocker_handle, blocked_handle}`
- `blocker_handle`
- `blocked_handle`
- `created_at`

Behavior:
- Block is directional for storage (`A -> B`) but enforcement checks both directions.
- `is_blocked_between(A,B)` is true if `A->B` or `B->A` exists.
- On block creation, pending requests for unordered pair are deleted.
- Deleting pending requests emits `request_updated` to request initiator only.

### Contact Request
Fields:
- `key` (PK): `{from_handle, to_handle}`
- `from_handle` (initiator)
- `to_handle` (recipient)
- `pair_key`: `{min_handle, max_handle}`
- `status`: `pending | accepted`
- `created_at`
- `updated_at`

Lifecycle:
- `send(from,to)`
  - creates `pending` if pair has no existing pending request.
  - auto-accepts reverse pending (`to->from`) when found.
- `respond(..., accept)`
  - recipient only.
  - transitions `pending -> accepted`.
  - ensures conversation exists.
- `respond(..., reject)`
  - recipient only.
  - deletes request row (no `rejected` state retained).
- `respond(..., cancel)`
  - initiator only.
  - deletes request row (no `canceled` state retained).

Constraints:
- At most one live pending request per unordered pair.
- Accepted rows can exist historically and are returned by request listing.

### Conversation
Fields:
- `key` (PK): `{min_handle, max_handle}`
- `user_a_handle`
- `user_b_handle`
- `user_a_latest_delivered_at | user_b_latest_delivered_at`
- `user_a_latest_received_at | user_b_latest_received_at`
- `user_a_latest_read_at | user_b_latest_read_at`
- `created_at`

Timestamp semantics:
- `latest_delivered_at`:
  - updated for sending handle when server accepts a message.
- `latest_received_at`:
  - updated for downloading handle when download returns non-empty list.
- `latest_read_at`:
  - updated for reader handle from client-supplied `read_at` timestamp.

### Message
Fields:
- `id` (monotonic integer via `im_id:next(message)`)
- `conversation_key`
- `sender_handle`
- `body` (`1..4096` bytes)
- `delivered_at` (server timestamp)
- `client_msg_id` (optional idempotency key)

Queue semantics:
- Stored when accepted by server.
- Returned only to the non-sender participant on download.
- Deleted once returned in download response.

### Message Idempotency
Fields:
- `key`: `{sender_handle, client_msg_id}`
- `message_id`

Behavior:
- Re-send with same key returns existing queued message when still present.
- If original message was already downloaded/deleted, send creates a new row.

### Error Envelope
```json
{
  "error": {
    "code": "<error_code>",
    "message": "<message>"
  }
}
```
