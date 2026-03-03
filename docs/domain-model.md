## Domain Model

### User
- `handle` (primary key): string, unique case-insensitive (stored lowercase)
- `full_name`: profile display name (binary, max 80 bytes)
- `created_at`: unix epoch milliseconds

Handle rules:
- chars: `a-z`, `0-9`, `_`, `.`
- length: `3..32`

### Block Relation
- `key` (primary key): `{blocker_handle, blocked_handle}`
- `blocker_handle`
- `blocked_handle`
- `created_at`

Effects when A blocks B (or B blocks A):
- profile access denied between A and B
- new contact requests denied between A and B
- pending contact requests between the pair are transitioned to `rejected`
- message sending denied between A and B
- handle search: blocker is hidden from blocked, but blocked remains visible to blocker

### Contact Request
- `key` (primary key): `{from_handle, to_handle}`
- `from_handle`
- `to_handle`
- `pair_key`: `{min_handle, max_handle}`
- `status`: `pending | accepted | rejected | canceled`
- `created_at`
- `updated_at`

Constraints:
- At most one pending request per unordered handle pair.
- Recipient (`to_handle`) is the actor for request transitions.
- Accepting a request creates (or reuses) the conversation for the pair.

### Conversation
- `key` (primary key): sorted handle pair tuple
- `user_a_handle`
- `user_b_handle`
- `user_a_latest_delivered_at` (nullable)
- `user_a_latest_received_at` (nullable)
- `user_a_latest_read_at` (nullable)
- `user_b_latest_delivered_at` (nullable)
- `user_b_latest_received_at` (nullable)
- `user_b_latest_read_at` (nullable)
- `created_at`

Rules:
- Created when a request is accepted.
- One conversation per unordered handle pair.
- Key format: `{min(handle_a, handle_b), max(handle_a, handle_b)}`.
- Read markers are updated with client-provided timestamps.
- Delivered markers are server-set for the sending handle when a message is accepted.
- Received markers are server-set when a client downloads messages.

### Message
- `id`: monotonic integer
- `conversation_key`
- `sender_handle`
- `body` (`1..4096` bytes)
- `delivered_at`
- `client_msg_id` (nullable idempotency key)

Storage semantics:
- Message rows are deleted once downloaded by recipient client.
- One client per handle is assumed.

### Idempotency
- `client_msg_id + sender_handle` tracked via `message_idempotency` table.

### Error Shape
```json
{
  "error": {
    "code": "handle_taken",
    "message": "handle_taken"
  }
}
```
