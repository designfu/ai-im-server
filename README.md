# IM Server (Erlang/Cowboy/Mnesia)

A single-node instant messaging backend inspired by WhatsApp-style request-first messaging.

This service uses:
- Erlang/OTP
- Cowboy (HTTP + WebSocket)
- Mnesia (local persistence)

Default listen port: `8080`

## Features

- Handle-based user registration (`3..32`, alnum/underscore/dot)
- User profile updates (`full_name`)
- Partial handle search
- Directional user blocking with pairwise enforcement
- Contact request lifecycle
  - send
  - accept
  - reject (deletes row)
  - cancel (deletes row)
- 1:1 conversations keyed by sorted handle pair
- Message send with optional idempotency key (`client_msg_id`)
- Download-consume queue semantics (downloaded messages are deleted)
- Per-conversation, per-handle timestamps
  - latest delivered
  - latest received
  - latest read
- WebSocket push notifications (push only; HTTP remains source of truth)
- WebSocket heartbeat every 60 seconds

## High-Level Model

- Users are keyed by lowercase `handle`.
- Requests are keyed by `{from_handle, to_handle}` with `pair_key` index.
- Conversations are keyed by `{min_handle, max_handle}`.
- Messages are transient queue rows (`ordered_set`) and removed once downloaded by recipient.

## API Summary

Base path: `/api/v1`

- Users
  - `POST /users/register`
  - `PATCH /users/:handle/profile`
  - `GET /users/by-handle/:handle`
  - `GET /users/search`
- Blocks
  - `POST /blocks`
  - `GET /blocks`
  - `DELETE /blocks`
- Requests
  - `POST /requests`
  - `GET /requests`
  - `POST /requests/respond`
- Messaging/Conversations
  - `POST /messages`
  - `GET /conversations`
  - `GET /conversations/:handle_a/:handle_b/download`
  - `POST /conversations/:handle_a/:handle_b/read`
- Health
  - `GET /health`
- WebSocket
  - `GET /ws?handle=<handle>`

See full endpoint details and examples in [docs/api.md](./docs/api.md).

## WebSocket Push Events

Supported event `type` values:
- `welcome`
- `heartbeat`
- `request_received`
- `request_updated`
- `message_new`
- `message_received`
- `message_read`

Clients should treat WS payloads as hints and fetch canonical state via HTTP.

## Local Development

### Compile

```bash
rebar3 compile
```

### Build Release

```bash
rebar3 release
```

### Run Release Console

```bash
_build/default/rel/im/bin/im console
```

### Health Check

```bash
curl -s http://localhost:8080/health
```

## Erlang Shell Helpers

`im_console` provides helper commands for interactive testing (register handles, requests, messaging, read/received markers).

Reference: [docs/erlang-console-reference.md](./docs/erlang-console-reference.md)

## Documentation Index

- Product/architecture: [docs/overview.md](./docs/overview.md)
- Domain model: [docs/domain-model.md](./docs/domain-model.md)
- Schema: [docs/mnesia-schema.md](./docs/mnesia-schema.md)
- API reference: [docs/api.md](./docs/api.md)
- Sequence diagrams: [docs/sequence-diagrams.md](./docs/sequence-diagrams.md)
