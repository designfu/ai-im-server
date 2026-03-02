## Erlang Backend Spec (v1) for Single-Server Messaging App

### 1. Scope
Backend for a WhatsApp-like IM app with:
- Handle registration
- User discovery/add by handle
- Message request flow before chat is allowed
- Regular messaging after request acceptance
- Read-status checkmarks
- No authentication, no encryption
- Single Erlang node/server instance

### 2. Non-Goals
- Account security (passwords/tokens)
- End-to-end encryption
- Multi-device conflict resolution
- Horizontal scaling / clustering
- Group chats, media, voice/video

### 3. High-Level Architecture
- Transport:
  - HTTP JSON API for CRUD-style operations
  - WebSocket for realtime events (new request, new message, read updates)
- Erlang/OTP:
  - `cowboy` (HTTP/WebSocket)
  - `gen_server` processes per bounded context (`users`, `requests`, `messages`, `presence`)
- Storage:
  - Persistent: Mnesia (disc_copies) or ETS + append-only log (MVP)
  - In-memory indexes for fast lookup by handle and conversation
- Single node only

### 4. Core Entities

#### User
- `user_id` (integer, monotonic)
- `handle` (string, unique, case-insensitive uniqueness; store canonical lowercase)
- `created_at` (unix ms)

#### ContactRequest
- `request_id` (integer)
- `from_user_id`
- `to_user_id`
- `status`: `pending | accepted | rejected | canceled`
- `created_at`
- `updated_at`

Uniqueness rule:
- At most one active/pending request per unordered user pair.

#### Conversation
- `conversation_id` (integer)
- `user_a_id`
- `user_b_id`
- `created_at`
- Created when request becomes `accepted`.

#### Message
- `message_id` (integer)
- `conversation_id`
- `sender_user_id`
- `body` (utf-8 string, max 4096 chars)
- `sent_at`
- `delivered_at` (nullable)
- `read_at` (nullable)
- `client_msg_id` (optional idempotency key from client)

### 5. Handle Rules
- Allowed chars: `a-z`, `0-9`, `_`, `.`
- Length: 3-32
- Case-insensitive uniqueness (`Alice` conflicts with `alice`)
- First registered user is valid like any other user; no special privileges.
- Registration is first-write-wins on handle uniqueness.

### 6. State Machines

#### Contact Request
`pending -> accepted -> (chat enabled)`
`pending -> rejected`
`pending -> canceled`

Rules:
- Sender cannot accept own request.
- If reversed pending exists (`B->A` while `A->B` is pending), auto-accept both and open conversation (optional simplification: return 409 and require explicit action; choose one and keep consistent).

#### Message Status (for receiver-side semantics)
- `sent`: stored by server
- `delivered`: receiver has active WS session or has fetched messages
- `read`: receiver explicitly marks as read

Client checkmark mapping (recommended):
- `✓` = sent
- `✓✓` = delivered
- `✓✓` colored = read

### 7. HTTP API (JSON)

Base: `/api/v1`

#### Register user
`POST /users/register`
```json
{ "handle": "alice" }
```
Response `201`:
```json
{ "user_id": 1, "handle": "alice", "created_at": 1770000000000 }
```
Errors: `400 invalid_handle`, `409 handle_taken`

#### Get user by handle
`GET /users/by-handle/:handle`
Response `200`:
```json
{ "user_id": 2, "handle": "bob" }
```
Error: `404 not_found`

#### Send contact request
`POST /requests`
```json
{ "from_handle": "alice", "to_handle": "bob" }
```
Response `201`:
```json
{ "request_id": 10, "status": "pending" }
```
Errors: `404 user_not_found`, `409 request_exists`, `409 already_contacts`

#### List incoming/outgoing requests
`GET /requests?handle=alice&direction=incoming|outgoing&status=pending|accepted|rejected|canceled`

#### Respond to request
`POST /requests/:request_id/respond`
```json
{ "actor_handle": "bob", "action": "accept" }
```
Response `200`:
```json
{ "request_id": 10, "status": "accepted", "conversation_id": 55 }
```
Errors: `403 not_recipient`, `409 invalid_state`

#### Send message
`POST /messages`
```json
{
  "from_handle": "alice",
  "to_handle": "bob",
  "body": "Hi",
  "client_msg_id": "a1b2c3"
}
```
Response `201`:
```json
{
  "message_id": 901,
  "conversation_id": 55,
  "status": "sent",
  "sent_at": 1770000000123
}
```
Errors: `403 not_allowed_no_accepted_request`, `400 body_too_long`

#### Get conversation messages
`GET /conversations/:conversation_id/messages?handle=alice&limit=50&before=<message_id>`

#### Mark messages as read
`POST /conversations/:conversation_id/read`
```json
{ "reader_handle": "bob", "up_to_message_id": 901 }
```
Response `200`:
```json
{ "conversation_id": 55, "read_up_to": 901, "read_at": 1770000000999 }
```

#### List chats
`GET /conversations?handle=alice`

### 8. WebSocket Realtime API

Endpoint:
- `GET /ws?handle=<handle>`

Server events:
- `request_received`
- `request_updated`
- `message_new`
- `message_status_updated` (delivered/read)

Example:
```json
{
  "type": "message_status_updated",
  "conversation_id": 55,
  "message_id": 901,
  "status": "read",
  "at": 1770000000999
}
```

Client events (optional if HTTP-only write path):
- `ack_delivered`
- `ack_read`

### 9. Authorization Model (Deliberately Minimal)
- No auth; every request names acting handle.
- Server validates handle existence and relationship permissions only.
- Trust model: insecure by design for MVP/testing.

### 10. Consistency and Idempotency
- `client_msg_id` + `from_user_id` unique for idempotent resend.
- Request response operations are idempotent:
  - Accepting already accepted returns `200` current state.
- Use monotonic IDs and server timestamps for ordering.

### 11. Error Format
All non-2xx responses:
```json
{
  "error": {
    "code": "handle_taken",
    "message": "Handle already exists"
  }
}
```

### 12. OTP Process Boundaries (Suggested)
- `im_users_srv` (handle registry)
- `im_requests_srv` (request lifecycle)
- `im_conversations_srv` (pair->conversation mapping)
- `im_messages_srv` (message append/read receipts)
- `im_ws_hub` (subscriptions + fanout)
- Supervised under `im_app_sup`

### 13. Minimal Acceptance Criteria
- Users can register unique handles.
- A user can send request to another by handle.
- Recipient can accept request.
- Only accepted pairs can exchange messages.
- Receiver read action updates sender-visible checkmarks.
- Realtime events delivered over WebSocket for new requests/messages/read status.
