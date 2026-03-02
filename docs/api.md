## HTTP API (JSON)

Base path: `/api/v1`

### Register User
`POST /users/register`

Request:
```json
{ "handle": "alice" }
```

Success `201`:
```json
{ "user_id": 1, "handle": "alice", "created_at": 1770000000000 }
```

Errors:
- `400 invalid_handle`
- `409 handle_taken`

### Get User by Handle
`GET /users/by-handle/:handle`

Success `200`:
```json
{ "user_id": 2, "handle": "bob" }
```

Error:
- `404 not_found`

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

### List Contact Requests
`GET /requests?handle=alice&direction=incoming|outgoing&status=pending|accepted|rejected|canceled`

### Respond to Request
`POST /requests/:request_id/respond`

Request:
```json
{ "actor_handle": "bob", "action": "accept" }
```

Success `200`:
```json
{ "request_id": 10, "status": "accepted", "conversation_id": 55 }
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
  "conversation_id": 55,
  "status": "sent",
  "sent_at": 1770000000123
}
```

Errors:
- `403 not_allowed_no_accepted_request`
- `400 body_too_long`

### Get Conversation Messages
`GET /conversations/:conversation_id/messages?handle=alice&limit=50&before=<message_id>`

### Mark Messages Read
`POST /conversations/:conversation_id/read`

Request:
```json
{ "reader_handle": "bob", "up_to_message_id": 901 }
```

Success `200`:
```json
{ "conversation_id": 55, "read_up_to": 901, "read_at": 1770000000999 }
```

### List Conversations
`GET /conversations?handle=alice`

## WebSocket Realtime

Endpoint:
- `GET /ws?handle=<handle>`

Server events:
- `request_received`
- `request_updated`
- `message_new`
- `message_status_updated`
