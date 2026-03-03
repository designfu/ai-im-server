## Mnesia Schema

Node model:
- Single Erlang node.
- Tables created as `disc_copies` on `node()` (with `ram_copies` fallback when needed).

## Tables

### `id_counter` (`set`)
Attributes:
- `name`
- `value`

Usage:
- Monotonic counters (currently message ids).

### `user` (`set`)
Attributes:
- `handle` (PK)
- `full_name`
- `created_at`

Indexes:
- none

### `contact_request` (`set`)
Attributes:
- `key` (PK)
- `from_handle`
- `to_handle`
- `pair_key`
- `status`
- `created_at`
- `updated_at`

Indexes:
- `from_handle`
- `to_handle`
- `pair_key`

Notes:
- `key = {from_handle, to_handle}`
- `pair_key = {min_handle, max_handle}` for unordered pair checks.

### `conversation` (`set`)
Attributes:
- `key` (PK)
- `user_a_handle`
- `user_b_handle`
- `user_a_latest_delivered_at`
- `user_a_latest_received_at`
- `user_a_latest_read_at`
- `user_b_latest_delivered_at`
- `user_b_latest_received_at`
- `user_b_latest_read_at`
- `created_at`

Indexes:
- `user_a_handle`
- `user_b_handle`

Defaults:
- all `latest_*` fields default to `undefined` until first update.

### `message` (`ordered_set`)
Attributes:
- `id` (PK)
- `conversation_key`
- `sender_handle`
- `body`
- `delivered_at`
- `client_msg_id`

Indexes:
- `conversation_key`

Notes:
- Queue-like transient storage.
- Rows are deleted after recipient download.

### `message_idempotency` (`set`)
Attributes:
- `key` (PK)
- `message_id`

Indexes:
- none

Notes:
- `key = {sender_handle, client_msg_id}`.

### `block_relation` (`set`)
Attributes:
- `key` (PK)
- `blocker_handle`
- `blocked_handle`
- `created_at`

Indexes:
- `blocker_handle`
- `blocked_handle`

## Bootstrap and Lifecycle
- `im_db:setup/0`
  1. starts Mnesia if needed
  2. creates missing tables
  3. waits up to 10 seconds for table availability
- `im_db:reset/0` clears all application tables.
