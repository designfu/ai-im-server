# Messaging And Read Lifecycle Sequence

```mermaid
sequenceDiagram
    autonumber
    participant A as Sender Client (A)
    participant B as Recipient Client (B)
    participant API as HTTP API
    participant DB as Mnesia
    participant WSA as WS Client (A)
    participant WSB as WS Client (B)

    A->>API: POST /api/v1/messages {from_handle:A,to_handle:B,body,...}
    API->>DB: persist message {delivered_at=server_ts}
    API->>DB: update conversation sender delivered marker
    API-->>A: 201 message payload
    API-->>WSB: push message_new {message_id,conversation_key,handle:A,...}

    B->>API: GET /api/v1/conversations/A/B/download?handle=B
    API->>DB: fetch and delete queued inbound messages for B
    API->>DB: update conversation B received marker
    API-->>B: 200 [messages...]
    API-->>WSA: push message_received {conversation_key,handle:B}

    B->>API: POST /api/v1/conversations/A/B/read {reader_handle:B,read_at:client_ts}
    API->>DB: update conversation B read marker to client_ts
    API-->>B: 200 conversation status
    API-->>WSA: push message_read {conversation_key,handle:B}

    Note over WSA,WSB: Server also sends heartbeat push every 60s on /ws
```
