## HTTP API (JSON)

Base path: `/api/v1`

### Current Routes And Methods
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

Any unsupported method for a valid route returns `405`:
```json
{
  "error": {
    "code": "invalid_method",
    "message": "Invalid HTTP method"
  }
}
```

### Common Error Envelope
All non-2xx responses use:
```json
{
  "error": {
    "code": "<error_code>",
    "message": "<message>"
  }
}
```

### Error Codes By HTTP Status
- `400`
  - `invalid_json`
  - `missing_fields`
  - `invalid_handle`
  - `invalid_full_name`
  - `body_too_long`
  - `empty_body`
  - `invalid_body`
  - `invalid_timestamp`
  - `invalid_action`
  - `invalid_target`
- `403`
  - `blocked`
  - `not_recipient`
  - `not_initiator`
  - `forbidden`
  - `not_allowed_no_accepted_request`
- `404`
  - `not_found`
  - `user_not_found`
  - `requester_not_found`
- `409`
  - `handle_taken`
  - `request_exists`
  - `already_contacts`
  - `invalid_state`
- `500`
  - `internal_error`

### Enumerated Values
- Request `action`
  - `accept`
  - `reject`
  - `cancel`
- Request `status` (response values)
  - `pending`
  - `accepted`
- Message `status` (response values)
  - `sent`

## Endpoints

### Health
`GET /health`

Success `200`:
```json
{ "status": "ok" }
```

### Register User
`POST /users/register`

Request body fields:
- `handle` (required, string)
- `full_name` (optional, string, defaults to empty)

Constraints:
- handle charset: `a-z A-Z 0-9 _ .`
- handle length: `3..32`
- handle uniqueness: case-insensitive
- `full_name` max: `80` bytes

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

### Update Profile
`PATCH /users/:handle/profile`

Path params:
- `handle` (required, string)

Request body fields:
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

### Get Profile By Handle
`GET /users/by-handle/:handle`

Path params:
- `handle` (required, string)

Query params:
- `requester_handle` (optional, string)
  - when provided, block rules are enforced

Success `200`:
```json
{ "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
```

Errors:
- `403 blocked`
- `404 requester_not_found`
- `404 not_found`

### Search Handles
`GET /users/search`

Query params:
- `requester_handle` (required, string)
- `q` (optional, string, default empty; partial handle match)
- `limit` (optional, integer, default `20`, minimum effective `1`)

Notes:
- search excludes handles that have blocked the requester
- handles the requester has blocked are still included
- requester is excluded from results

Success `200`:
```json
[
  { "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
]
```

Errors:
- `400 missing_fields` (if `requester_handle` is missing)
- `404 requester_not_found`

### Block User
`POST /blocks`

Request body fields:
- `blocker_handle` (required, string)
- `blocked_handle` (required, string)

Request example:
```json
{ "blocker_handle": "alice", "blocked_handle": "bob" }
```

Success `200`:
```json
{ "status": "blocked" }
```

Notes:
- Any pending contact requests between the two handles are automatically deleted.
- Each deleted pending request emits `request_updated` websocket notification to request initiator only.

Errors:
- `400 invalid_json`
- `400 invalid_target`
- `404 user_not_found`

### List Blocked Handles
`GET /blocks`

Query params:
- `handle` (required, string)

Success `200`:
```json
["bob", "charlie"]
```

Errors:
- `400 missing_fields`
- `404 user_not_found`

### Unblock User
`DELETE /blocks`

Request body fields:
- `blocker_handle` (required, string)
- `blocked_handle` (required, string)

Request example:
```json
{ "blocker_handle": "alice", "blocked_handle": "bob" }
```

Success `200`:
```json
{ "status": "unblocked" }
```

Errors:
- `400 invalid_json`
- `404 user_not_found`

### Send Contact Request
`POST /requests`

Request body fields:
- `from_handle` (required, string)
- `to_handle` (required, string)

Request example:
```json
{ "from_handle": "alice", "to_handle": "bob" }
```

Success `201` (pending):
```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "status": "pending",
  "created_at": 1770000000100,
  "updated_at": 1770000000100
}
```

Success `201` (auto-accept when reverse pending exists):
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

Errors:
- `400 invalid_target`
- `404 user_not_found`
- `403 blocked`
- `409 request_exists`
- `409 already_contacts`

### List Requests (All)
`GET /requests`

Query params:
- `handle` (required, string)

Notes:
- returns all requests involving `handle`
- includes both incoming and outgoing
- includes all statuses: `pending | accepted`
- no `direction` or `status` filter parameters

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

### Respond To Request
`POST /requests/respond`

Request body fields:
- `from_handle` (required, string)
- `to_handle` (required, string)
- `actor_handle` (required, string)
- `action` (required, enum)
  - allowed: `accept`, `reject`, `cancel`
  - actor rules:
    - `accept`/`reject`: actor must be request recipient (`to_handle`)
    - `cancel`: actor must be request initiator (`from_handle`)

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

Errors:
- `400 invalid_json`
- `400 invalid_action`
- `404 user_not_found`
- `404 not_found`
- `403 not_recipient`
- `403 not_initiator`
- `409 invalid_state`

### Send Message
`POST /messages`

Request body fields:
- `from_handle` (required, string)
- `to_handle` (required, string)
- `body` (required, string)
- `client_msg_id` (optional, string)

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

Errors:
- `400 invalid_json`
- `400 invalid_body`
- `400 empty_body`
- `400 body_too_long`
- `404 user_not_found`
- `403 blocked`
- `403 not_allowed_no_accepted_request`

### List Conversations
`GET /conversations`

Query params:
- `handle` (required, string)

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

### Download Conversation Messages
`GET /conversations/:handle_a/:handle_b/download`

Path params:
- `handle_a` (required, string)
- `handle_b` (required, string)

Query params:
- `handle` (required, string; downloader handle)
- `limit` (optional, integer, default `50`, minimum effective `1`)
- `before` (optional, integer message id; exclusive upper bound)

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

Notes:
- only messages not sent by downloader are returned
- returned messages are deleted from message storage
- on non-empty result, downloader's per-handle received timestamp is advanced

Errors:
- `400 missing_fields`
- `404 user_not_found`
- `404 not_found`
- `403 forbidden`

### Mark Conversation Read
`POST /conversations/:handle_a/:handle_b/read`

Path params:
- `handle_a` (required, string)
- `handle_b` (required, string)

Request body fields:
- `reader_handle` (required, string)
- `read_at` (required, integer unix epoch milliseconds)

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

Notes:
- `delivered_at` is server timestamp for the sending handle when message is accepted by server
- `received_at` is server timestamp when messages are downloaded by that handle
- only `reader_handle` read timestamp is updated by this endpoint
- other participant read timestamp remains unchanged

Errors:
- `400 invalid_json`
- `400 invalid_timestamp`
- `404 user_not_found`
- `404 not_found`
- `403 forbidden`

## WebSocket Realtime (Push-Only)

Endpoint:
- `GET /ws?handle=<handle>`

Rules:
- query `handle` is required
- client request messages are not supported (except text `ping` heartbeat)
- server replies to `ping` with `pong`
- server sends `heartbeat` push every 60 seconds
- all operational reads/writes happen through HTTP endpoints

Push envelope shape:
```json
{
  "type": "message_new",
  "payload": { "...": "..." }
}
```

Supported pushed `type` values:
- `welcome`
- `heartbeat`
- `request_received`
- `request_updated`
- `message_new`
- `message_received`
- `message_read`

`payload.handle` semantics:
- `request_received`: request initiator handle
- `request_updated`: other participant handle (`accept`/`reject` delivered to initiator, `cancel` delivered to recipient)
- `message_new`: sender handle (conversation partner)
- `message_received`: handle that downloaded messages
- `message_read`: handle that marked conversation as read

Notification payloads are intentionally minimal; fetch full details via HTTP.

Examples:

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

`request_updated`
```json
{
  "type": "request_updated",
  "payload": {
    "handle": "alice",
    "from_handle": "alice",
    "to_handle": "bob",
    "created_at": 1770000000100,
    "updated_at": 1770000000900,
    "conversation_key": ["alice", "bob"]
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
