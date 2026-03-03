# Blocking And Request Cleanup Sequence

```mermaid
sequenceDiagram
    autonumber
    participant A as Blocker Client (A)
    participant API as HTTP API
    participant DB as Mnesia
    participant WSA as WS Client (A)
    participant WSB as WS Client (B)

    A->>API: POST /api/v1/blocks {blocker_handle:A,blocked_handle:B}
    API->>DB: create/ensure block relation (A->B)
    API->>DB: delete any pending contact requests for pair (A,B)
    DB-->>API: deleted request snapshots
    API-->>A: 200 {status:"blocked"}

    loop per deleted pending request
        API-->>WSA: push request_updated (if A initiated request)
        API-->>WSB: push request_updated (if B is recipient of cancel)
    end

    Note over API,DB: While blocked, profile access, requests, and messages are denied across pair.
    Note over API,DB: Search visibility is asymmetric: blocker hidden from blocked.
```
