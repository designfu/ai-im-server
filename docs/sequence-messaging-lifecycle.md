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
    API->>DB: validate users/blocks/conversation
    API->>DB: write message row with delivered_at=server_ts
    API->>DB: update A latest_delivered_at
    API-->>A: 201 message payload
    API-->>WSB: message_new {message_id,conversation_key,handle:A,...}

    B->>API: GET /api/v1/conversations/A/B/download?handle=B&limit=50
    API->>DB: select inbound queued rows for B
    API->>DB: delete returned rows
    alt returned list non-empty
        API->>DB: update B latest_received_at
        API-->>WSA: message_received {conversation_key,handle:B}
    end
    API-->>B: 200 [messages...]

    B->>API: POST /api/v1/conversations/A/B/read {reader_handle:B,read_at:client_ts}
    API->>DB: update B latest_read_at=client_ts
    API-->>B: 200 conversation payload
    API-->>WSA: message_read {conversation_key,handle:B}

    Note over WSA,WSB: /ws sends heartbeat every 60s.
```
