# Blocking And Request Cleanup Sequence

```mermaid
sequenceDiagram
    autonumber
    participant A as Blocker Client (A)
    participant API as HTTP API
    participant DB as Mnesia
    participant WSI as WS Client (Request Initiator)

    A->>API: POST /api/v1/blocks {blocker_handle:A,blocked_handle:B}
    API->>DB: validate users and non-self target
    API->>DB: create/ensure block relation A->B
    API->>DB: find pending requests for pair {A,B}
    API->>DB: delete each pending request row
    DB-->>API: deleted request snapshots [{from_handle,to_handle,deleted:true,...}]
    API-->>A: 200 {status:"blocked"}

    loop for each deleted pending request
        API-->>WSI: request_updated {handle:<other_participant>,deleted:true,...}
    end

    Note over API,DB: request_updated is sent only to the deleted request initiator.
    Note over API,DB: blocked pairs cannot send requests/messages or fetch each other's profile.
    Note over API,DB: in search results, blocker is hidden from blocked, but blocked remains visible to blocker.
```
