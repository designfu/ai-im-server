## Domain Model

### User
- `id`: monotonic integer
- `handle`: string, unique case-insensitive (stored lowercase)
- `full_name`: profile display name (binary, max 80 bytes)
- `created_at`: unix epoch milliseconds

Handle rules:
- chars: `a-z`, `0-9`, `_`, `.`
- length: `3..32`

### Block Relation
- `id`: monotonic integer
- `blocker_user_id`
- `blocked_user_id`
- `created_at`

Effects:
- if A blocks B (or B blocks A), backend denies:
  - profile access between A and B
  - new contact requests between A and B
  - messages between A and B
  - handle-search visibility between A and B

### Contact Request
- `id`: monotonic integer
- `from_user_id`
- `to_user_id`
- `pair_key`: `{min_user_id, max_user_id}`
- `status`: `pending | accepted | rejected | canceled`
- `created_at`
- `updated_at`

Constraints:
- At most one pending request per unordered pair.
- Recipient can accept/reject.

### Conversation
- `key`: sorted handle pair tuple
- `user_a_id`
- `user_b_id`
- `user_a_handle`
- `user_b_handle`
- `latest_delivered_at` (nullable)
- `latest_read_at` (nullable)
- `created_at`

Rule:
- Created when request becomes accepted.
- One conversation per unordered handle pair.
- Key format: `{min(handle_a, handle_b), max(handle_a, handle_b)}`.

### Message
- `id`: monotonic integer
- `conversation_key`
- `sender_user_id`
- `body` (`<= 4096` chars)
- `sent_at`
- `client_msg_id` (nullable idempotency key)

Storage semantics:
- Message rows are deleted once downloaded by recipient client.
- One client per handle is assumed.

### Idempotency
- `client_msg_id + sender_user_id` tracked via `message_idempotency` table.

### Errors
```json
{
  "error": {
    "code": "handle_taken",
    "message": "Handle already exists"
  }
}
```
