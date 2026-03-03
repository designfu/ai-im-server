# Request Lifecycle Sequence

```mermaid
sequenceDiagram
    autonumber
    participant A as Initiator Client (A)
    participant API as HTTP API
    participant DB as Mnesia
    participant WSB as WS Client (B)
    participant WSA as WS Client (A)

    A->>API: POST /api/v1/requests {from_handle:A,to_handle:B}
    API->>DB: validate users, blocks, existing request/conversation
    DB-->>API: create pending request or auto-accept reverse pending
    API-->>A: 201 request payload

    alt created pending
        API-->>WSB: push request_received {handle:A,from_handle:A,to_handle:B,...}
    else auto-accepted reverse pending
        API-->>WSA: push request_updated {handle:B,...}
    end

    Note over API,DB: Respond endpoint is action-specific by actor

    B->>API: POST /api/v1/requests/respond {action:accept|reject,actor_handle:B,...}
    API->>DB: update/delete request
    DB-->>API: updated/deleted payload
    API-->>B: 200 payload
    API-->>WSA: push request_updated (initiator only)

    A->>API: POST /api/v1/requests/respond {action:cancel,actor_handle:A,...}
    API->>DB: delete request row
    DB-->>API: deleted payload
    API-->>A: 200 {deleted:true,...}
    API-->>WSB: push request_updated (recipient on cancel)
```
