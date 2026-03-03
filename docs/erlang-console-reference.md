# Erlang Console Reference

This guide documents practical shell helpers in `im_console`.

## Start Console

From project root:

```bash
_build/default/rel/im/bin/im console
```

Inside Erlang shell:

```erlang
1> im_console:ensure_started().
```

## Register / Profile

Register:

```erlang
2> im_console:register("alice", "Alice Chen").
3> im_console:register("bob").
```

Update full name:

```erlang
4> im_console:update_profile("bob", "Bob Lee").
```

## Requests

Send request:

```erlang
5> im_console:send_request("alice", "bob").
```

List only pending rows involving a handle:

```erlang
6> im_console:pending_requests_for("bob").
```

Approve (recipient approves sender):

```erlang
7> im_console:approve_request("bob", "alice").
```

Reject (recipient rejects sender; row is deleted):

```erlang
8> im_console:reject_request("bob", "alice").
```

## Messages

Send:

```erlang
9> im_console:send_message("alice", "bob", "Hi Bob").
10> im_console:send_message("alice", "bob", "Hi again", "msg-001").
```

Download queued inbound messages for reader in conversation pair:

```erlang
11> im_console:download_messages("bob", "alice", "bob", 50).
```

Notes:
- download consumes/deletes returned message rows
- only messages not sent by reader are returned

## Conversation Markers

Force latest received marker:

```erlang
12> im_console:force_latest_received("bob", "alice").
13> im_console:force_latest_received("bob", "alice", "bob").
```

Mark latest read marker:

```erlang
14> im_console:mark_latest_read("bob", "alice").
15> im_console:mark_latest_read("bob", "alice", "bob").
```

Read marker behavior:
- helper resolves conversation key from handle pair
- helper uses most recent queued message `delivered_at` as `read_at` value
- helper updates only reader handle marker

## Direct Module Calls

Equivalent low-level calls:

```erlang
im_users:register("alice", "Alice Chen").
im_requests:send("alice", "bob").
im_messages:send("alice", "bob", "hello", undefined).
Key = im_conversations:key_for("alice", "bob").
im_messages:mark_read(Key, "bob", 1770000000999).
```
