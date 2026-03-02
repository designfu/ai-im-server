## Erlang Backend Spec (v1)

### Scope
- Single-server instant messaging backend, WhatsApp-like request-to-chat flow.
- Handle-based registration and discovery.
- Direct 1:1 messaging only.
- Read-status checkmarks driven by backend read receipts.
- API simplicity over security for MVP.

### Non-Goals
- Authentication/authorization hardening.
- Encryption.
- Clustering or multi-region deployment.
- Group chats, media, voice/video.

### High-Level Architecture
- Transport:
  - HTTP JSON for request/response operations.
  - WebSocket for realtime push events.
- Runtime:
  - Erlang/OTP supervision tree.
  - Bounded-context modules/services for users, requests, conversations, messages.
- Persistence:
  - Mnesia tables with disc copies on one node.
  - Secondary indexes for handle and conversation lookup.

### Contact and Message Flow
1. User registers a unique handle.
2. User sends contact request by target handle.
3. Recipient accepts request.
4. Backend creates/opens 1:1 conversation.
5. Participants exchange messages.
6. Receiver marks messages read; sender receives status update.

### Message Status Model
- `sent`: persisted by server.
- `delivered`: receiver connected or fetched (implementation-defined).
- `read`: receiver explicitly marked read.

Client mapping:
- `✓` sent
- `✓✓` delivered
- `✓✓` colored read

### OTP Boundaries (Suggested)
- `im_users`
- `im_requests`
- `im_conversations`
- `im_messages`
- `im_db` for Mnesia bootstrap and table lifecycle
- supervised by `im_sup`

### Acceptance Criteria
- Unique-handle registration works.
- Request/accept flow gates messaging.
- Message send/list/read functions work for accepted pairs.
- Read state is queryable/updatable for checkmarks.
