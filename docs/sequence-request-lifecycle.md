# Request Lifecycle Sequence

```mermaid
sequenceDiagram
    autonumber
    participant A as Initiator Client (A)
    participant B as Recipient Client (B)
    participant API as HTTP API
    participant DB as Mnesia
    participant WSA as WS Client (A)
    participant WSB as WS Client (B)

    A->>API: POST /api/v1/requests {from_handle:A,to_handle:B}
    API->>DB: validate users, block state, existing conversation/request

    alt no reverse pending request
        DB-->>API: create pending request row
        API-->>A: 201 {from_handle:A,to_handle:B,status:"pending",...}
        API-->>WSB: request_received {handle:A,from_handle:A,to_handle:B,...}
    else reverse pending exists (B->A)
        DB-->>API: auto-accept reverse row + ensure conversation
        API-->>A: 201 {from_handle:B,to_handle:A,status:"accepted",conversation_key,...}
        API-->>WSA: request_updated {handle:B,from_handle:B,to_handle:A,conversation_key,...}
    end

    Note over API,DB: Respond actions apply only to pending rows.

    B->>API: POST /api/v1/requests/respond {action:"accept",actor_handle:B,from_handle:A,to_handle:B}
    API->>DB: update pending -> accepted, ensure conversation
    DB-->>API: accepted request payload
    API-->>B: 200 accepted payload
    API-->>WSA: request_updated {handle:B,...,conversation_key}

    B->>API: POST /api/v1/requests/respond {action:"reject",actor_handle:B,from_handle:A,to_handle:B}
    API->>DB: delete request row
    DB-->>API: deleted payload {deleted:true,...}
    API-->>B: 200 deleted payload
    API-->>WSA: request_updated {handle:B,deleted:true,...}

    A->>API: POST /api/v1/requests/respond {action:"cancel",actor_handle:A,from_handle:A,to_handle:B}
    API->>DB: delete request row
    DB-->>API: deleted payload {deleted:true,...}
    API-->>A: 200 deleted payload
    API-->>WSB: request_updated {handle:A,deleted:true,...}
```
