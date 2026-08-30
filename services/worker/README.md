# Avenix Worker Service

Status: planning scaffold; intentionally non-runnable  
Data policy: synthetic data only  
Queue/provider status: unselected

## Purpose

This service performs bounded asynchronous work that should not extend an API
request transaction. It consumes only reviewed durable-outbox events and must
remain safe under duplicate, delayed, reordered, or partially failed delivery.

Probable Release 1 jobs are limited to:

- generating a versioned compliance file from a previously frozen, approved
  snapshot;
- producing approved printable/export artifacts;
- publishing redacted operational notifications about job success/failure;
- controlled housekeeping that follows the signed retention matrix;
- future integration delivery only after a separate vendor, privacy, webhook,
  reconciliation, and kill-switch review.

The worker does not submit to STDN/DGSN, log in to government sites, process raw
identity images, charge cards, synchronize OTA inventory, or decide tax rules.

## Message boundary

```text
API database transaction
  ├── domain mutation
  ├── append-only audit event
  └── durable outbox row
             |
      reviewed publisher
             |
       bounded queue message
      (outbox event ID only)
             |
       Avenix worker
             |
 re-load authoritative event + tenant scope
             |
 claim idempotently -> handle -> record result/audit
```

A queue delivery is untrusted routing input. It must not contain the complete
guest/export payload, credentials, session tokens, raw passport/CIN images, or
an authority password. The worker loads the authoritative outbox event by its
opaque identifier from private persistence and verifies its schema, tenant,
state, and allowed job kind before doing work.

## Job contract

Every delivery includes only a queue-assigned delivery ID, opaque outbox event
ID, non-PII trace context where supported, and a bounded attempt count. The
trusted outbox record supplies event kind/schema, tenant scope, aggregate
reference/version, correlation and causation, and a reference to frozen input.

No handler trusts a tenant or resource identifier merely because it appeared in
the queue. It reloads and verifies that referenced state belongs to the same
tenant and is in the expected lifecycle state.

## Idempotency and transaction rules

- At-least-once delivery is assumed; exactly-once delivery is not assumed.
- Stable idempotency uses outbox event ID plus handler name/version, not queue
  delivery ID.
- Claim, terminal result, retry metadata, artifact reference, audit, and
  resulting outbox records use transactional state transitions.
- A duplicate completed event returns its recorded outcome without regenerating
  a file, notification, invoice reference, or side effect.
- Reuse of an event ID with different trusted content is an integrity failure
  and quarantines the job.
- Handlers do not hold a transaction open across network calls. External side
  effects require a separately reviewed delivery/reconciliation state machine.
- Claiming happens in a short transaction and yields a lease/fencing token.
  Handler execution occurs outside that transaction; completion uses a second
  short compare-and-set transaction that rejects stale or expired tokens.
- Timeouts are failures of knowledge, not proof an external action did not occur.

## Retry and dead-letter policy

- Validation, authorization, tenant-integrity, unsupported-version, and
  invariant failures are terminal/quarantined.
- Temporary dependency errors may retry with bounded exponential backoff and
  jitter.
- Every job has maximum attempts and maximum elapsed age.
- Poison jobs move to an operator-visible dead-letter/quarantine state with a
  PII-free reason code.
- Replay requires authorization, a reason, current schema compatibility, and an
  audit event.
- Shutdown stops intake, completes or safely abandons the lease, and never
  acknowledges unfinished work.

Numeric retry, lease, age, and concurrency limits remain open until service
objectives and provider behavior are approved.

## Compliance-export rule

A compliance export may read only an already frozen and staff-approved snapshot.
Its output records template/version, source hash, output hash, generator version,
trusted time, tenant, requesting actor/reference, and status.

Generation is deterministic for the same approved snapshot and generator
version. A later correction creates a superseding snapshot/export; it does not
mutate the old artifact. Upload remains a human action through the approved
official workflow, and submission evidence is recorded through an authorized
API command.

The official template and required fields are not encoded in this scaffold.
They require current artifacts and authorized pilot validation.

## Audit and observability

Worker audit events are append-only and PII-minimized. They distinguish claim,
start, completion, retry, quarantine, manual replay, cancellation, and operator
intervention. They link correlation, causation, event, handler version, tenant,
artifact reference, and safe reason code.

Logs and metrics may contain opaque IDs, allowlisted job kind/version, duration,
attempt, queue age, outcome, and non-PII trace context. They must not contain
payload bodies, guest names/addresses, document numbers, credentials, invoice
contents, exported files, or signed URLs. Alert on stale outbox rows, queue age,
repeated quarantine, integrity mismatch, retry exhaustion, missing artifacts,
and audit-write failure.

## Repository structure

```text
services/worker/
├── README.md
├── package.json
├── tsconfig.json
└── src/
    └── index.ts
```

The TypeScript file is an architecture contract only. `createWorkerRuntime`
fails closed and cannot consume messages. Once providers are approved, separate
queue, persistence, handlers, domain rules, and redacted observability adapters.

## Technology decisions still open

No queue, database host, object store, runtime framework, cloud, scheduler, or
observability vendor is selected. A database-backed outbox is recommended for
the first transactional core, but technology follows recovery, privacy,
residency, cost, throughput, and exit-path review.

Supabase is the founder-selected initial platform and an existing connection has been reported. Before use, every platform
feature still must satisfy these application contracts, least privilege, tenant
isolation, retention, backup/restore, and independent verification.

## Mandatory evidence before enabling a handler

- allowlisted event kind/version with strict schema;
- documented data class, retention, and tenant checks;
- handler-specific threat/data-flow review;
- duplicate, reordered, stale, concurrent-delivery, and idempotency tests;
- bounded retry, timeout, cancellation, shutdown, and dead-letter tests;
- transaction/audit/outbox consistency and redaction tests;
- artifact determinism and integrity evidence where applicable;
- recovery/replay procedure and operator-visible failure state;
- independent review for PII, exports, money, retention, and integrations.

## Explicit non-goals

- no government authentication or submission;
- no raw identity-image or generative-AI/OCR processing;
- no direct OTA/channel-manager delivery;
- no card data or payment execution;
- no marketing messages;
- no arbitrary code, SQL, URL fetch, template upload, or user-selected handler;
- no production deployment or real customer data.
