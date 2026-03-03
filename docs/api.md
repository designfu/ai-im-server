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

Any other method on these routes returns `405 invalid_method`.

### Register User
`POST /users/register`

Request:
```json
{ "handle": "alice", "full_name": "Alice Chen" }
```

Success `201`:
```json
{ "user_id": 1, "handle": "alice", "full_name": "Alice Chen", "created_at": 1770000000000 }
```

Errors:
- `400 invalid_handle`
- `400 invalid_full_name`
- `409 handle_taken`

### Update Profile
`PATCH /users/:handle/profile`

Request:
```json
{ "full_name": "Alice C." }
```

Success `200`:
```json
{ "user_id": 1, "handle": "alice", "full_name": "Alice C.", "created_at": 1770000000000 }
```

Errors:
- `404 not_found`
- `400 invalid_full_name`

### Get Profile by Handle
`GET /users/by-handle/:handle?requester_handle=alice`

Success `200`:
```json
{ "user_id": 2, "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
```

Errors:
- `404 not_found`
- `403 blocked`

### Search Handles (Partial Match)
`GET /users/search?requester_handle=alice&q=bo&limit=20`

Success `200`:
```json
[
  { "user_id": 2, "handle": "bob", "full_name": "Bob Lee", "created_at": 1770000001000 }
]
```

Notes:
- `q` is case-insensitive partial match over handle.
- Blocked users are excluded both directions.

### Block User
`POST /blocks`

Request:
```json
{ "blocker_handle": "alice", "blocked_handle": "bob" }
```

Success `200`:
```json
{ "status": "blocked" }
```

### Unblock User
`DELETE /blocks`

Request:
```json
{ "blocker_handle": "alice", "blocked_handle": "bob" }
```

Success `200`:
```json
{ "status": "unblocked" }
```

### Send Contact Request
`POST /requests`

Request:
```json
{ "from_handle": "alice", "to_handle": "bob" }
```

Success `201`:
```json
{ "request_id": 10, "status": "pending" }
```

Errors:
- `404 user_not_found`
- `409 request_exists`
- `409 already_contacts`
- `403 blocked`

### List Contact Requests
`GET /requests?handle=alice`

Returns all requests involving the handle (incoming and outgoing, all statuses).
Request objects include `from_handle` and `to_handle` (not user IDs).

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
- `404 user_not_found`

### Respond to Request
`POST /requests/:request_id/respond`

Request:
```json
{ "actor_handle": "bob", "action": "accept" }
```

Success `200`:
```json
{
  "request_id": 10,
  "status": "accepted",
  "conversation_key": ["alice", "bob"]
}
```

Errors:
- `403 not_recipient`
- `409 invalid_state`

### Send Message
`POST /messages`

Request:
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
  "status": "sent",
  "sent_at": 1770000000123
}
```

Errors:
- `403 not_allowed_no_accepted_request`
- `403 blocked`
- `400 body_too_long`

### Download Conversation Messages (Consumes Queue)
`GET /conversations/:handle_a/:handle_b/download?handle=bob&limit=50&before=<message_id>`

Success `200`:
```json
[
  {
    "message_id": 901,
    "conversation_key": ["alice", "bob"],
    "sender_user_id": 1,
    "body": "Hi",
    "sent_at": 1770000000123,
    "status": "sent"
  }
]
```

Notes:
- Returns messages for the downloader and removes returned message rows from server storage.
- One client per handle is assumed.
- On successful non-empty download, conversation `latest_delivered_at` is updated.

### Mark Conversation Read
`POST /conversations/:handle_a/:handle_b/read`

Request:
```json
{ "reader_handle": "bob" }
```

Success `200`:
```json
{
  "conversation_key": ["alice", "bob"],
  "latest_read_at": 1770000000999
}
```

### List Conversations
`GET /conversations?handle=alice`

Conversation entry includes:
- `conversation_key` (sorted pair of handles)
- `latest_delivered_at`
- `latest_read_at`

## WebSocket Realtime

Endpoint:
- `GET /ws?handle=<handle>`

WebSocket is push-only for notifications/events.
- Mutating/read operations stay on HTTP API.
- Client may send only heartbeat `ping` text and will receive `pong`.

Push envelope format:
```json
{
  "type": "message_new",
  "payload": { "...": "..." }
}
```

Supported pushed event `type` values:
- `welcome`
- `request_received`
- `request_updated`
- `message_new`
- `conversation_status_updated`

`payload.handle` semantics:
- `request_received`: request initiator handle
- `request_updated`: the other participant handle
- `message_new`: conversation partner (sender) handle
- `conversation_status_updated`: conversation partner handle

Notification payloads are intentionally minimal. Use HTTP API reads to fetch full
details (message body/timestamps, request status, conversation read/delivered timestamps).

Example payloads:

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
