# Football Intelligence blueprint — directly-governing excerpt

**Source:** `SCRIPE_Football_Intelligence_MVP_Execution_Blueprint.md` §22–23, in the
`SCRIPE-Vertical` sibling repo (part of the SCRIPE monorepo). That file is ~2,500 lines
covering the full Football Intelligence product (backend + web + mobile); this excerpt
preserves only the two sections that directly prescribe THIS app's architecture, so this
repo doesn't depend on sibling-repo access for its own governing contract. If you have
access to the full blueprint, it remains the canonical source — this file is a verbatim
copy of the binding parts, not a paraphrase.

---

## 22. Flutter Coach App Architecture

| Layer | Responsibilities |
|---|---|
| Presentation | Today, session, roster, pitch, quick evaluation, detailed evaluation, trial, player mini profile, sync queue |
| Application | Use cases, local validation, orchestration and conflict presentation |
| Domain | Offline entities, operation commands, state rules and value objects |
| Data | SQLite/local store, encrypted secrets, API client, sync engine and mapper |
| Infrastructure | Device registration, connectivity, secure storage, telemetry and crash reporting |

### 22.1 Mandatory Mobile Screens

| Screen | Acceptance focus |
|---|---|
| Login and tenant context | Secure login, tenant selection, device registration and bootstrap status |
| Today | Assigned sessions, sync health, offline indicator and urgent warnings |
| Session detail | Roster, location, schedule, coach assignments and football actions |
| Roster and attendance | Consumes Academy attendance workflow; no duplicate attendance entity |
| Pitch builder | Formation, placement, substitution and segments |
| Quick evaluation | Few taps, recent athletes, configurable shortcuts |
| Detailed evaluation | Versioned form, autosave and validation |
| Position Trial | Requirements, evidence progress and candidate position context |
| Fixed development | Goals, recent progress and due reviews |
| Player mini profile | Authorized football summary and restrictions |
| Offline queue | Pending, syncing, failed and conflicted operations |
| Conflict detail | Human-readable difference and permitted resolution choices |

**Note on this repo's implementation of the Application layer:** this blueprint names "Use
cases, local validation, orchestration and conflict presentation" as the Application layer's
responsibility. This skeleton implements that as **mutation-only use-case commands**
(`MutationCommand<TIn, TOut>`, `lib/core/sync/mutation_command.dart`) — every mutation goes
through one, owning the atomic domain-write + outbox-append transaction; reads go directly
from Bloc to repository with no ceremony use-case class. This is a deliberate, scoped
interpretation, recorded as decision D5 in
`docs/architecture/2026-08-16-coach-app-architecture-design.md` §22 (Deviations record) — not
a deviation discovered by accident.

## 23. Offline Sync Protocol

```json
OfflineSyncEnvelope {
  operationId: UUID,
  tenantId: UUID,
  actorId: UUID,
  deviceId: UUID,
  aggregateType: string,
  aggregateId: UUID,
  operationType: string,
  clientSequence: long,
  baseVersion: string?,
  schemaVersion: int,
  capturedAtUtc: instant,
  payload: typed-json,
  attachmentRefs: UUID[],
  signature: string?
}
```

### 23.1 Sync Processing Rules

- Authenticate actor and device before accepting envelopes.
- Resolve tenant context server-side; never trust only the payload tenant ID.
- Reject unsupported schema versions with an actionable upgrade response.
- Deduplicate by OperationId before executing business logic.
- Validate permission and roster scope at server processing time.
- Apply optimistic concurrency using aggregate version where relevant.
- Return per-operation status; one bad operation must not hide the status of others.
- Preserve dependency order when one local operation references another local entity.
- Create SyncConflict for non-mergeable changes.
- Purge acknowledged sensitive payloads from local storage according to retention policy.

### 23.2 Conflict Policy

| Conflict | Default policy |
|---|---|
| Duplicate submission | Return previous successful result |
| Independent metric values | Append both when policy permits |
| Same metric/evaluator/context correction | Require explicit correction or reviewer merge |
| Segment overlap | Reject and show timeline conflict |
| Trial state changed on server | Do not replay stale transition; refresh and require review |
| Template version archived | Allow already-started draft only per policy; otherwise remap or block |
| Athlete removed from roster | Block new evidence unless authorized exception |
| Session closed | Allow queued evidence only within configured grace period and audit it |
| Permission revoked | Reject unsynced operation and purge inaccessible cached data |

---

**This repo's implementation status against these sections** (as of the skeleton's
completion): the envelope shape is implemented in `OutboxRepository`/`MutationCommand`
(`lib/core/sync/`) with `operationId`, `clientSequence`, and the atomicity guarantee built
and tested. The real HTTP `SyncService` implementation, and per-conflict-class handling
(§23.2's nine classes), are **not yet built** — `NoopSyncService` is registered in
production DI as a placeholder (see `docs/architecture/2026-08-16-coach-app-architecture-design.md`
§21, open items). This must land before any 2D feature's first real outbox write, or writes
will be marked done locally without ever having synced.
