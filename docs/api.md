## HTTP + WebSocket API Reference

Base HTTP path: `/api/v1`

## Route Map
- `GET /health`
- `POST /api/v1/users/register`
- `PATCH /api/v1/users/:handle/profile`
- `GET /api/v1/users/by-handle/:handle`
- `GET /api/v1/users/search`
- `POST /api/v1/blocks`
- `GET /api/v1/blocks`
- `DELETE /api/v1/blocks`
- `POST /api/v1/requests`
- `GET /api/v1/requests`
- `POST /api/v1/requests/respond`
- `POST /api/v1/messages`
- `GET /api/v1/conversations`
- `GET /api/v1/conversations/:handle_a/:handle_b/download`
- `POST /api/v1/conversations/:handle_a/:handle_b/read`
- `GET /ws?handle=<handle>`

Unsupported method on valid route returns `405`:

```json
{
  "error": {
    "code": "invalid_method",
    "message": "Invalid HTTP method"
  }
}
```

## Common HTTP Conventions

### Error Envelope
All non-2xx responses:

```json
{
  "error": {
    "code": "<error_code>",
    "message": "<message>"
  }
}
```

### Common Error Codes
- `400`: `invalid_json`, `missing_fields`, `invalid_handle`, `invalid_full_name`, `body_too_long`, `empty_body`, `invalid_body`, `invalid_timestamp`, `invalid_action`, `invalid_target`
- `403`: `blocked`, `not_recipient`, `not_initiator`, `forbidden`, `not_allowed_no_accepted_request`
- `404`: `not_found`, `user_not_found`, `requester_not_found`
- `409`: `handle_taken`, `request_exists`, `already_contacts`, `invalid_state`
- `500`: `internal_error`

### Enum Values
- Request `action` values: `accept`, `reject`, `cancel`
- Request `status` values (persisted rows): `pending`, `accepted`
- Message `status` value: `sent`

## Health

### `GET /health`
Success `200`:

```json
{ "status": "ok" }
```

## Users

### `POST /users/register`
Registers a handle and optional profile name.

Request fields:
- `handle` (required, string)
- `full_name` (optional, string, default empty)

Validation:
- handle regex: `^[a-zA-Z0-9_.]+$`
- handle length: `3..32`
- uniqueness is case-insensitive (stored lowercase)
- `full_name` max 80 bytes

Request example:

```json
{ "handle": "alice", "full_name": "Alice Chen" }
```

Success `201`:

```json
{ "handle": "alice", "full_name": "Alice Chen", "created_at": 1770000000000 }
```

Errors:
- `400 invalid_json`
- `400 invalid_handle`
- `400 invalid_full_name`
- `409 handle_taken`

### `PATCH /users/:handle/profile`
Updates `full_name` for an existing handle.

Path params:
- `handle` (required)

Request fields:
- `full_name` (required, string)

Request example:

```json
{ "full_name": "Alice C." }
```

Success `200`:

```json
{ "handle": "alice", "full_name": "Alice C.", "created_at": 1770000000000 }
```

Errors:
- `400 invalid_json`
- `400 invalid_full_name`
- `404 not_found`

### `GET /users/by-handle/:handle`
Returns profile by handle.

Path params:
- `handle` (required)

Query params:
- `requester_handle` (optional)
  - if provided, block checks are applied between requester and target

Success `200`:

```json
{ "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
```

Errors:
- `403 blocked`
- `404 requester_not_found`
- `404 not_found`

### `GET /users/search`
Partial-handle search.

Query params:
- `requester_handle` (required)
- `q` (optional, default empty string)
- `limit` (optional integer, default `20`, effective minimum `1`)

Behavior:
- requester is excluded from results
- users who have blocked requester are excluded
- users requester has blocked are still included

Success `200`:

```json
[
  { "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
]
```

Errors:
- `400 missing_fields`
- `404 requester_not_found`

## Blocks

### `POST /blocks`
Creates (or ensures) block relation.

Request fields:
- `blocker_handle` (required)
- `blocked_handle` (required)

Request example:

```json
{ "blocker_handle": "alice", "blocked_handle": "bob" }
```

Success `200`:

```json
{ "status": "blocked" }
```

Behavior notes:
- blocking self is invalid
- pending requests for pair are deleted
- each deleted pending request emits `request_updated` only to that request initiator

Errors:
- `400 invalid_json`
- `400 invalid_target`
- `404 user_not_found`

### `GET /blocks`
Lists handles blocked by `handle`.

Query params:
- `handle` (required)

Success `200`:

```json
["bob", "charlie"]
```

Errors:
- `400 missing_fields`
- `404 user_not_found`

### `DELETE /blocks`
Deletes block relation.

Request fields:
- `blocker_handle` (required)
- `blocked_handle` (required)

Request example:

```json
{ "blocker_handle": "alice", "blocked_handle": "bob" }
```

Success `200`:

```json
{ "status": "unblocked" }
```

Behavior notes:
- operation is idempotent for existing/missing relation
- no request state is reopened on unblock

Errors:
- `400 invalid_json`
- `404 user_not_found`

## Contact Requests

### `POST /requests`
Creates request or auto-accepts reverse pending request.

Request fields:
- `from_handle` (required)
- `to_handle` (required)

Request example:

```json
{ "from_handle": "alice", "to_handle": "bob" }
```

Success `201` (new pending):

```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "status": "pending",
  "created_at": 1770000000100,
  "updated_at": 1770000000100
}
```

Success `201` (reverse pending auto-accepted):

```json
{
  "from_handle": "bob",
  "to_handle": "alice",
  "status": "accepted",
  "created_at": 1770000000100,
  "updated_at": 1770000000200,
  "conversation_key": ["alice", "bob"]
}
```

Behavior notes:
- self-target request is invalid
- blocked pairs are denied
- if conversation already exists, returns `already_contacts`
- `request_received` push sent only when a new pending row is created

Errors:
- `400 invalid_target`
- `403 blocked`
- `404 user_not_found`
- `409 request_exists`
- `409 already_contacts`

### `GET /requests`
Lists all existing request rows involving a handle.

Query params:
- `handle` (required)

Includes:
- incoming and outgoing rows
- statuses: `pending`, `accepted`

Excludes:
- rejected/canceled rows (those are deleted)

Success `200`:

```json
[
  {
    "from_handle": "alice",
    "to_handle": "bob",
    "status": "pending",
    "created_at": 1770000000100,
    "updated_at": 1770000000100
  },
  {
    "from_handle": "charlie",
    "to_handle": "alice",
    "status": "accepted",
    "created_at": 1770000000200,
    "updated_at": 1770000000300
  }
]
```

Errors:
- `400 missing_fields`
- `404 user_not_found`

### `POST /requests/respond`
Applies action to a `pending` request.

Request fields:
- `from_handle` (required)
- `to_handle` (required)
- `actor_handle` (required)
- `action` (required enum):
  - `accept`
  - `reject`
  - `cancel`

Actor rules:
- `accept` / `reject`: actor must equal `to_handle` (recipient)
- `cancel`: actor must equal `from_handle` (initiator)

Request example:

```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "actor_handle": "bob",
  "action": "accept"
}
```

Success `200` (`accept`):

```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "status": "accepted",
  "created_at": 1770000000100,
  "updated_at": 1770000000900,
  "conversation_key": ["alice", "bob"]
}
```

Success `200` (`reject`):

```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "deleted": true,
  "created_at": 1770000000100,
  "updated_at": 1770000000900
}
```

Success `200` (`cancel`):

```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "deleted": true,
  "created_at": 1770000000100,
  "updated_at": 1770000000900
}
```

State rules:
- only `pending` can be acted on
- `reject` and `cancel` delete row (no terminal persisted state)

Errors:
- `400 invalid_json`
- `400 invalid_action`
- `403 not_recipient`
- `403 not_initiator`
- `404 user_not_found`
- `404 not_found`
- `409 invalid_state`

## Messages

### `POST /messages`
Sends a message inside an accepted contact pair conversation.

Request fields:
- `from_handle` (required)
- `to_handle` (required)
- `body` (required string, 1..4096 bytes)
- `client_msg_id` (optional string, idempotency key)

Request example:

```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "body": "Hi",
  "client_msg_id": "a1b2c3"
}
```

Success `201`:

```json
{
  "message_id": 901,
  "conversation_key": ["alice", "bob"],
  "sender_handle": "alice",
  "body": "Hi",
  "delivered_at": 1770000000123,
  "client_msg_id": "a1b2c3",
  "status": "sent"
}
```

Behavior notes:
- updates sender handle `latest_delivered_at` in conversation
- sends `message_new` WS event to recipient
- idempotency returns existing queued message if same sender + `client_msg_id` still exists

Errors:
- `400 invalid_json`
- `400 invalid_body`
- `400 empty_body`
- `400 body_too_long`
- `403 blocked`
- `403 not_allowed_no_accepted_request`
- `404 user_not_found`

## Conversations

### `GET /conversations`
Lists conversations involving a handle.

Query params:
- `handle` (required)

Success `200`:

```json
[
  {
    "conversation_key": ["alice", "bob"],
    "user_a_handle": "alice",
    "user_b_handle": "bob",
    "user_a_latest_delivered_at": 1770000000500,
    "user_a_latest_received_at": 1770000000700,
    "user_a_latest_read_at": 1770000000900,
    "user_b_latest_delivered_at": 1770000000800,
    "user_b_latest_received_at": 1770000000950,
    "user_b_latest_read_at": 1770000000999,
    "created_at": 1770000000001
  }
]
```

Errors:
- `400 missing_fields`
- `404 user_not_found`

### `GET /conversations/:handle_a/:handle_b/download`
Downloads queued inbound messages for `handle` and deletes them.

Path params:
- `handle_a` (required)
- `handle_b` (required)

Query params:
- `handle` (required; downloader handle)
- `limit` (optional integer, default `50`, effective minimum `1`)
- `before` (optional integer; only `message_id < before`)

Success `200`:

```json
[
  {
    "message_id": 901,
    "conversation_key": ["alice", "bob"],
    "sender_handle": "alice",
    "body": "Hi",
    "delivered_at": 1770000000123,
    "client_msg_id": "a1b2c3",
    "status": "sent"
  }
]
```

Behavior notes:
- downloader must be participant in that conversation
- only messages not sent by downloader are returned
- returned rows are deleted in same transaction
- if returned list is non-empty:
  - downloader `latest_received_at` is updated
  - `message_received` WS event is sent to the other participant

Errors:
- `400 missing_fields`
- `403 forbidden`
- `404 user_not_found`
- `404 not_found`

### `POST /conversations/:handle_a/:handle_b/read`
Sets reader's latest read timestamp.

Path params:
- `handle_a` (required)
- `handle_b` (required)

Request fields:
- `reader_handle` (required)
- `read_at` (required integer unix epoch ms, must be > 0)

Request example:

```json
{ "reader_handle": "bob", "read_at": 1770000000999 }
```

Success `200`:

```json
{
  "conversation_key": ["alice", "bob"],
  "user_a_handle": "alice",
  "user_b_handle": "bob",
  "user_a_latest_delivered_at": 1770000000500,
  "user_a_latest_received_at": 1770000000700,
  "user_a_latest_read_at": 1770000000900,
  "user_b_latest_delivered_at": 1770000000800,
  "user_b_latest_received_at": 1770000000950,
  "user_b_latest_read_at": 1770000000999,
  "created_at": 1770000000001
}
```

Behavior notes:
- only reader participant marker is changed
- sends `message_read` WS event to other participant

Errors:
- `400 invalid_json`
- `400 invalid_timestamp`
- `403 forbidden`
- `404 user_not_found`
- `404 not_found`

## WebSocket (Push Only)

### Endpoint
- `GET /ws?handle=<handle>`

Query:
- `handle` is required
- connection is not authenticated and handle existence is not validated at handshake

If missing `handle`, returns `400` with:

```json
{"error":"missing_handle"}
```

### Client -> Server Frames
- Text `ping` -> server replies envelope `pong`
- Any other text -> error envelope with code `unsupported_request`

`pong` example:

```json
{
  "type": "pong",
  "payload": {}
}
```

Unsupported request example:

```json
{
  "type": "error",
  "error": {
    "code": "unsupported_request"
  }
}
```

### Server Push Envelope

```json
{
  "type": "<event_type>",
  "payload": { "...": "..." }
}
```

### Pushed `type` Values
- `welcome`
- `heartbeat` (every 60s)
- `request_received`
- `request_updated`
- `message_new`
- `message_received`
- `message_read`

### `payload.handle` Semantics
- `request_received`: request initiator handle
- `request_updated`: other participant handle for recipient UI context
- `message_new`: sender handle (conversation partner)
- `message_received`: handle that downloaded messages
- `message_read`: handle that marked read

### Event Examples

`welcome`

```json
{
  "type": "welcome",
  "payload": {
    "mode": "push_only"
  }
}
```

`heartbeat`

```json
{
  "type": "heartbeat",
  "payload": {
    "server_ts": 1770000000000
  }
}
```

`request_received`

```json
{
  "type": "request_received",
  "payload": {
    "handle": "alice",
    "from_handle": "alice",
    "to_handle": "bob",
    "created_at": 1770000000100,
    "updated_at": 1770000000100
  }
}
```

`request_updated` (accept)

```json
{
  "type": "request_updated",
  "payload": {
    "handle": "bob",
    "from_handle": "alice",
    "to_handle": "bob",
    "created_at": 1770000000100,
    "updated_at": 1770000000900,
    "conversation_key": ["alice", "bob"]
  }
}
```

`request_updated` (reject/cancel/block cleanup)

```json
{
  "type": "request_updated",
  "payload": {
    "handle": "bob",
    "from_handle": "alice",
    "to_handle": "bob",
    "deleted": true,
    "created_at": 1770000000100,
    "updated_at": 1770000000900
  }
}
```

`message_new`

```json
{
  "type": "message_new",
  "payload": {
    "message_id": 901,
    "conversation_key": ["alice", "bob"],
    "handle": "alice",
    "from_handle": "alice",
    "to_handle": "bob"
  }
}
```

`message_received`

```json
{
  "type": "message_received",
  "payload": {
    "conversation_key": ["alice", "bob"],
    "handle": "bob"
  }
}
```

`message_read`

```json
{
  "type": "message_read",
  "payload": {
    "conversation_key": ["alice", "bob"],
    "handle": "bob"
  }
}
```

Realtime events are notification hints; clients should fetch canonical state via HTTP endpoints.
