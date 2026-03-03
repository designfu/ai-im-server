## Erlang Backend Spec (v2)

### Scope
- Single-server instant messaging backend with request-to-chat flow.
- Handle-based registration, partial handle search, and profile management.
- Direct 1:1 messaging only.
- Conversation-level latest delivered/received/read timestamps.
- Download-consume inbox semantics for messages (single client per handle).
- API simplicity over security for MVP.

### Non-Goals
- Authentication/authorization hardening.
- Encryption.
- Clustering or multi-region deployment.
- Group chats, media, voice/video.

### High-Level Architecture
- Transport:
  - HTTP JSON for request/response operations.
  - WebSocket for realtime push events/notifications only.
- Runtime:
  - Erlang/OTP supervision tree.
  - Bounded-context modules for users, blocks, requests, conversations, messages.
- Persistence:
  - Mnesia `disc_copies` on one node.

### Contact and Message Flow
1. User registers unique handle and optional profile name.
2. User searches by partial handle (blocked relationships excluded).
3. User sends contact request by handle.
4. Recipient accepts request.
5. Backend creates/opens 1:1 conversation.
6. Sender writes messages.
7. Recipient downloads messages; downloaded rows are deleted from server message storage.
8. Conversation timestamps track latest delivered/received/read signals.

### Block Rules
- Blocking prevents:
  - future contact requests
  - message sends
  - profile lookup between the pair
  - search visibility of blocker from the blocked user
- Applies if either side has blocked the other.

### Message Status Model
- Per-message `delivered_at` / `received_at` / `read_at` is removed.
- Conversation stores per-handle status:
  - `user_a_latest_delivered_at`, `user_a_latest_received_at`, `user_a_latest_read_at`
  - `user_b_latest_delivered_at`, `user_b_latest_received_at`, `user_b_latest_read_at`
- Read updates are client-driven and use explicit timestamps.
- Delivered/received updates are server-driven.
- Conversation identity is the sorted pair of participating handles:
  - `conversation_key = {min(handle_a, handle_b), max(handle_a, handle_b)}`

### OTP Boundaries
- `im_users`
- `im_blocks`
- `im_requests`
- `im_conversations`
- `im_messages`
- `im_db`
- supervised by `im_sup`

### Acceptance Criteria
- Handle registration and profile update work.
- Partial handle search returns profile info, excluding blocked users.
- Block rules stop profile access, requests, and messages.
- Request/accept flow gates messaging.
- Message download removes downloaded message rows.
- Conversation-level latest delivered/received/read timestamps are updatable.
