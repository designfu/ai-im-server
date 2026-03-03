## HTTP API (JSON)

Base path: `/api/v1`

### Current Routes And Methods
- `GET /health`
- `POST /api/v1/users/register`
- `PATCH /api/v1/users/:handle/profile`
- `GET /api/v1/users/by-handle/:handle`
- `GET /api/v1/users/search`
- `POST /api/v1/blocks`
- `DELETE /api/v1/blocks`
- `POST /api/v1/requests`
- `GET /api/v1/requests`
- `POST /api/v1/requests/:request_id/respond`
- `POST /api/v1/messages`
- `GET /api/v1/conversations`
- `GET /api/v1/conversations/:handle_a/:handle_b/download`
- `POST /api/v1/conversations/:handle_a/:handle_b/read`

Any unsupported method for a valid route returns `405` with:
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

### Error Codes By Status
- `400`:
  - `invalid_json`
  - `missing_fields`
  - `invalid_handle`
  - `invalid_full_name`
  - `body_too_long`
  - `empty_body`
  - `invalid_body`
  - `invalid_action`
  - `invalid_target`
- `403`:
  - `blocked`
  - `not_recipient`
  - `forbidden`
  - `not_allowed_no_accepted_request`
- `404`:
  - `not_found`
  - `user_not_found`
  - `requester_not_found`
- `409`:
  - `handle_taken`
  - `request_exists`
  - `already_contacts`
  - `invalid_state`
- `500`:
  - `internal_error`

### Enumerated Values
- Request `action`:
  - `accept`
  - `reject`
  - `cancel`
- Request `status` (response values):
  - `pending`
  - `accepted`
  - `rejected`
  - `canceled`
- Message `status` (response values):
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

Request body:
- `handle` (required, string)
- `full_name` (optional, string, defaults to empty)

Handle constraints:
- charset: `a-z A-Z 0-9 _ .`
- length: `3..32`
- unique case-insensitive

Full name constraints:
- max 80 bytes

Request example:
```json
{ "handle": "alice", "full_name": "Alice Chen" }
```

Success `201`:
```json
{ "user_id": 1, "handle": "alice", "full_name": "Alice Chen", "created_at": 1770000000000 }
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

Request body:
- `full_name` (required, string)

Request example:
```json
{ "full_name": "Alice C." }
```

Success `200`:
```json
{ "user_id": 1, "handle": "alice", "full_name": "Alice C.", "created_at": 1770000000000 }
```

Errors:
- `400 invalid_json`
- `400 invalid_full_name`
- `404 not_found`

### Get User/Profile By Handle
`GET /users/by-handle/:handle`

Path params:
- `handle` (required, string)

Query params:
- `requester_handle` (optional, string)
  - if provided, profile access is checked against blocking rules

Success `200`:
```json
{ "user_id": 2, "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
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
- `limit` (optional, integer, default `20`; minimum effective value `1`)

Success `200`:
```json
[
  { "user_id": 2, "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
]
```

Errors:
- `400 missing_fields` (when `requester_handle` missing)
- `404 requester_not_found`

### Block User
`POST /blocks`

Request body:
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

Errors:
- `400 invalid_json`
- `400 invalid_target`
- `404 user_not_found`

### Unblock User
`DELETE /blocks`

Request body:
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

Request body:
- `from_handle` (required, string)
- `to_handle` (required, string)

Request example:
```json
{ "from_handle": "alice", "to_handle": "bob" }
```

Success `201`:
```json
{ "request_id": 10, "status": "pending" }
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
- returns all requests involving the handle
- includes incoming + outgoing, all statuses
- response uses `from_handle` / `to_handle` (no user ids)

Success `200`:
```json
[
  {
    "request_id": 10,
    "from_handle": "alice",
    "to_handle": "bob",
    "status": "pending",
    "created_at": 1770000000100,
    "updated_at": 1770000000100
  },
  {
    "request_id": 11,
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
`POST /requests/:request_id/respond`

Path params:
- `request_id` (required, integer)

Request body:
- `actor_handle` (required, string)
- `action` (required, enum)
  - allowed values: `accept`, `reject`, `cancel`

Request example:
```json
{ "actor_handle": "bob", "action": "accept" }
```

Success `200` (`accept`):
```json
{
  "request_id": 10,
  "status": "accepted",
  "conversation_key": ["alice", "bob"]
}
```

Success `200` (`reject` or `cancel`):
```json
{
  "request_id": 10,
  "from_handle": "alice",
  "to_handle": "bob",
  "status": "rejected",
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
- `409 invalid_state`

### Send Message
`POST /messages`

Request body:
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
  "sender_user_id": 1,
  "body": "Hi",
  "sent_at": 1770000000123,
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
    "user_a_id": 1,
    "user_b_id": 2,
    "user_a_handle": "alice",
    "user_b_handle": "bob",
    "latest_delivered_at": 1770000000500,
    "latest_read_at": 1770000000999,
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
- `limit` (optional, integer, default `50`; minimum effective value `1`)
- `before` (optional, integer message id)

Success `200`:
```json
[
  {
    "message_id": 901,
    "conversation_key": ["alice", "bob"],
    "sender_user_id": 1,
    "body": "Hi",
    "sent_at": 1770000000123,
    "client_msg_id": "a1b2c3",
    "status": "sent"
  }
]
```

Notes:
- returned messages are removed from storage
- only messages not sent by downloader are returned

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

Request body:
- `reader_handle` (required, string)

Request example:
```json
{ "reader_handle": "bob" }
```

Success `200`:
```json
{
  "conversation_key": ["alice", "bob"],
  "user_a_id": 1,
  "user_b_id": 2,
  "user_a_handle": "alice",
  "user_b_handle": "bob",
  "latest_delivered_at": 1770000000500,
  "latest_read_at": 1770000000999,
  "created_at": 1770000000001
}
```

Errors:
- `400 invalid_json`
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
- all operational reads/writes happen via HTTP API

Push envelope:
```json
{
  "type": "message_new",
  "payload": { "...": "..." }
}
```

Supported pushed `type` values:
- `welcome`
- `request_received`
- `request_updated`
- `message_new`
- `conversation_status_updated`

`payload.handle` value:
- `request_received`: request initiator handle
- `request_updated`: other participant handle
- `message_new`: sender handle (conversation partner)
- `conversation_status_updated`: other participant handle

Notification payloads are intentionally minimal; fetch full detail with HTTP.

Examples:

`request_received`
```json
{
  "type": "request_received",
  "payload": {
    "request_id": 10,
    "handle": "alice",
    "from_handle": "alice",
    "to_handle": "bob"
  }
}
```

`request_updated`
```json
{
  "type": "request_updated",
  "payload": {
    "request_id": 10,
    "conversation_key": ["alice", "bob"],
    "handle": "alice",
    "from_handle": "alice",
    "to_handle": "bob"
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

`conversation_status_updated`
```json
{
  "type": "conversation_status_updated",
  "payload": {
    "conversation_key": ["alice", "bob"],
    "handle": "alice"
  }
}
```
