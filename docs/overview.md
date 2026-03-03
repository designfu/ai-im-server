## Erlang Backend Spec (Current)

### Scope
- Single-node instant messaging backend (no clustering).
- 1:1 conversations only.
- Handle-based identities.
- Request-gated messaging (`pending` request must be accepted first).
- HTTP JSON API for all state changes and reads.
- WebSocket endpoint for push notifications only.

### Product Assumptions
- No authentication and no transport/message encryption at application layer.
- One client device/session per handle for message queue semantics.
- API-first design with minimal payload shapes for realtime events.

### Runtime Architecture
- OTP application: `im`.
- Supervision: `im_sup` starts:
  - `im_ws_hub` (in-memory handle -> websocket pid registry)
  - `im_http_listener` (Cowboy HTTP+WS listener)
- Listener default port: `8080` (`im.app.src` and `application:get_env(im, port, 8080)`).

### Persistence
- Mnesia local tables (`disc_copies` with `ram_copies` fallback in setup helper).
- Boot sequence calls `im_db:setup/0`:
  1. Ensure Mnesia started.
  2. Create any missing tables.
  3. Wait until all tables are available.

### Protocol Split
- HTTP (`/api/v1/...`): source of truth for commands + reads.
- WebSocket (`/ws?handle=<handle>`): push-only hints/events for UI refresh logic.

### Core Flow
1. Register handles (`POST /users/register`).
2. Search handles (`GET /users/search`) and view profiles (`GET /users/by-handle/:handle`).
3. Send request (`POST /requests`).
4. Recipient accepts (`POST /requests/respond` with `accept`).
5. Conversation exists for pair key `{min_handle, max_handle}`.
6. Send message (`POST /messages`).
7. Recipient downloads queued messages (`GET /conversations/:a/:b/download`) and those rows are deleted.
8. Recipient marks read (`POST /conversations/:a/:b/read`) with client timestamp.

### Blocking Rules
If either side blocks the other:
- Profile access is denied between the pair.
- New requests are denied.
- Message send is denied.
- Blocker is hidden from blocked user's search results.
- Blocked user remains visible to blocker in search.
- Pending requests for the pair are deleted; each deleted request triggers `request_updated` WS event only to that request's initiator.

### Conversation Timestamps
Per conversation, tracked per handle:
- `latest_delivered_at`: server timestamp when that handle's message is accepted by server.
- `latest_received_at`: server timestamp when that handle downloads messages.
- `latest_read_at`: client-provided timestamp via read API.

### Message Queue Semantics
- Message rows are transient delivery queue entries.
- Download returns only inbound messages for downloader.
- Returned rows are deleted atomically in same transaction.
- Idempotency key (`client_msg_id`) deduplicates only while original message row exists.

### WebSocket Events
Supported push `type` values:
- `welcome`
- `heartbeat` (every 60 seconds)
- `request_received`
- `request_updated`
- `message_new`
- `message_received`
- `message_read`

Event payloads are intentionally minimal; clients fetch canonical state via HTTP.
