## Domain Model

### User
- `id`: monotonic integer
- `handle`: string, unique case-insensitive (stored lowercase)
- `created_at`: unix epoch milliseconds

Handle rules:
- chars: `a-z`, `0-9`, `_`, `.`
- length: `3..32`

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
- `id`: monotonic integer
- `user_a_id`
- `user_b_id`
- `pair_key`
- `created_at`

Rule:
- Created when request becomes accepted.
- One conversation per unordered pair.

### Message
- `id`: monotonic integer
- `conversation_id`
- `sender_user_id`
- `body` (`<= 4096` chars)
- `sent_at`
- `delivered_at` (nullable)
- `read_at` (nullable)
- `client_msg_id` (nullable idempotency key)

### Idempotency
- `client_msg_id + sender_user_id` unique via separate idempotency table.
- Re-sending with same key returns existing message.

### Errors
```json
{
  "error": {
    "code": "handle_taken",
    "message": "Handle already exists"
  }
}
```
