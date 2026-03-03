# Erlang Console Reference

This guide shows practical Erlang console commands for:
- registering handles
- sending/approving/rejecting requests
- sending/downloading messages
- updating the latest read marker for a handle

These commands use the helper module `im_console`.

## Start Console

From project root:

```bash
_build/default/rel/im/bin/im console
```

Inside Erlang shell:

```erlang
1> im_console:ensure_started().
```

## Register Handles

Register with full name:

```erlang
2> im_console:register("alice", "Alice Chen").
3> im_console:register("bob", "Bob Lee").
```

Register with handle only:

```erlang
4> im_console:register("charlie").
```

Update profile full name:

```erlang
5> im_console:update_profile("charlie", "Charlie Park").
```

## Send Contact Requests

Alice sends Bob a request:

```erlang
6> im_console:send_request("alice", "bob").
```

List Bob's pending incoming requests:

```erlang
7> im_console:pending_requests_for("bob").
```

## Approve Or Reject Requests

Approve sender `alice` as recipient `bob`:

```erlang
8> im_console:approve_request("bob", "alice").
```

Reject sender `alice` as recipient `bob`:

```erlang
9> im_console:reject_request("bob", "alice").
```

## Send Messages

Simple send:

```erlang
10> im_console:send_message("alice", "bob", "Hi Bob").
```

Send with idempotency key:

```erlang
11> im_console:send_message("alice", "bob", "Hi again", "msg-001").
```

## Download Messages

Bob downloads messages in conversation `(alice, bob)`:

```erlang
12> im_console:download_messages("bob", "alice", "bob", 50).
```

`download_messages/4` consumes queued messages from storage for that reader.

## Force Update Latest Received Marker

Force-update latest received for Bob in conversation with Alice:

```erlang
13> im_console:force_latest_received("bob", "alice").
```

Equivalent explicit 3-arg form:

```erlang
14> im_console:force_latest_received("bob", "alice", "bob").
```

## Update Most Recently Read Marker

Mark latest read for Bob in conversation with Alice:

```erlang
15> im_console:mark_latest_read("bob", "alice").
```

Equivalent explicit 3-arg form:

```erlang
16> im_console:mark_latest_read("bob", "alice", "bob").
```

Notes:
- The backend tracks conversation state per handle: delivered, received, and read timestamps.
- `mark_latest_read/*` updates only the reader handle's marker in the conversation.
- `mark_latest_read/*` sets read time to the most recent message `delivered_at` in that conversation.

## Direct Module Calls (Without Helper)

If needed:

```erlang
im_users:register("alice", "Alice Chen").
im_requests:send("alice", "bob").
im_messages:send("alice", "bob", "hello", undefined).
Key = im_conversations:key_for("alice", "bob").
im_messages:mark_read(Key, "bob").
```
