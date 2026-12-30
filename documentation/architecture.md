# Architecture

```mermaid
flowchart LR
  subgraph Phone
    UI[Screens] --> Services
    Services --> Demand[Demand service] --> Allocation[Allocation service]
    Model[Priority model service] --> Allocation
  end
  Services --> Operations[Operations layer]
  Services -->|reads| Firestore
  Operations -->|transactions| Firestore
  Rules[Security rules] --- Firestore
  Services --> Storage
  Services --> Auth[Firebase Auth]
```

`mobile/lib/services/operations/` holds every multi-document change. Each one is a Firestore transaction run by the app. There is no server code, so `firebase/firestore.rules` is the only enforcement outside the app.

State is held with `StatefulWidget`, `ValueNotifier` and streams. Navigation uses `Navigator`.

## Allocation

1. Demand per camp and item: for each anonymous cohort, the largest matching approved daily requirement × people × days. Allergies and dietary restrictions exclude a cohort from an item.
2. Net demand = gross − camp stock − committed incoming stock.
3. Eight normalised features are scored by the model. The formula is used instead if the model cannot load, returns a non-finite value, is incompatible, or the administrator's weights differ from its training policy.
4. Whole packages are split: everything needed when stock suffices; otherwise one package each, a proportional minimum pool of about half the stock, then the rest weighted by need × (score + 1). With fewer packages than camps, higher score then longer wait wins.
5. Batches are picked first-expiry-first, excluding those expiring before delivery.

The split is a heuristic, not a mathematical optimum.

## Approval boundary

The preview is advisory. `approveAllocation` rereads stock, rules, summaries and commitments in one transaction, recomputes demand, chooses batches itself and rejects a stale summary version. This runs on the manager's phone; the rules check the role, the godown and batch balances, not the demand calculation. It does not recompute or trust the priority score; the score is stored for explanation only.

Every critical call carries a `requestId`, so a retry returns the first result and changes nothing.

## Stock life cycle

| Step | Batch effect |
|---|---|
| Allocation approved | available → reserved |
| Packed short | recorded on the shipment |
| Dispatched | reserved and total reduced; unpacked stock returns to available |
| Receipt confirmed | camp inventory increases by the received quantity |
