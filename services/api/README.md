# Avenix API/BFF Service

Status: planning scaffold; intentionally non-runnable  
Data policy: synthetic data only  
Public contract status: none

## Purpose

This service is the trusted backend-for-frontend (BFF) for the reception web
application and, later, approved first-party clients. Browsers and mobile apps
must not receive database service credentials or unrestricted CRUD access to
sensitive tables.

The service will expose task-oriented queries and commands for one controlled
property pilot in Ouarzazate. It is not a generic public API and it is not an
authorization proxy for arbitrary database operations.

Release 1 candidates, subject to the approved product charter, are:

- property and room configuration;
- staff membership and narrowly scoped roles;
- availability and room-calendar reads;
- reservation, walk-in, check-in, check-out, cancellation, and no-show
  commands;
- minimum required occupant records entered manually and confirmed by staff;
- compliance-export preflight, review, freeze, and human-submission evidence;
- accountant-approved invoice and credit-note workflows;
- shift handover, exception queues, and support-safe diagnostics.

The first implementation uses synthetic fixtures only. Real hotel, guest,
passport, CIN, financial, or government-credential data is prohibited until
the workspace release gates are signed.

## Trust boundary

```text
Web/PWA or approved first-party client
              |
        TLS + secure session
              |
      HTTP adapter (untrusted input)
              |
 authentication -> server-side tenant resolution -> authorization
              |
 schema validation -> idempotent application command/query
              |
 private persistence transaction
      |             |             |
 domain state   audit event   durable outbox event
```

Every external value is untrusted, including tenant/property identifiers,
roles, prices, dates, record state, request IDs, and previously rendered UI
state. Tenant scope derives from the authenticated subject's active membership
on the server; a client-supplied `propertyId` is at most a requested resource,
never proof of access.

## Required request lifecycle

An adapter may call an application handler only after all of these steps are
implemented and independently tested:

1. Accept only the documented method, media type, body size, and schema.
2. Authenticate an individual session; do not trust identity headers from the
   public edge unless a reviewed gateway cryptographically establishes them.
3. Create or validate a non-PII correlation ID and establish trace context.
4. Resolve active organization, property, membership, role, and membership
   version from trusted server-side state.
5. Authorize the exact `action + resource + state`, with deny as the default.
6. Require recent or step-up authentication for privileged actions.
7. Validate business input and optimistic version preconditions.
8. Execute the state mutation, idempotency record, append-only audit event, and
   outbox event in one database transaction.
9. Return a purpose-built response with restricted fields and safe errors.
10. Emit redacted metrics; never log guest payloads, credentials, session
    tokens, full document numbers, or financial records.

RLS/database policies remain defense in depth. They do not replace this
application authorization boundary.

## Command contract

All mutating operations must use a command envelope with:

- an opaque command ID;
- a caller-provided idempotency key bounded by length and allowed characters;
- a command name and version selected by server routing, not accepted as an
  arbitrary execution target;
- a correlation ID without PII;
- an expected aggregate/version token where concurrent changes matter;
- a strictly validated input object containing only fields needed by the job.

Idempotency is scoped at minimum to tenant, authenticated subject or approved
machine principal, command type, and key. Reuse with a different canonical
request fingerprint must fail as a conflict. Stored idempotency responses must
follow the same data-classification and retention rules as their source data.

Commands that change reservations, roles, invoices, exports, or deletion state
are transactional. A success response is forbidden until the authoritative
commit succeeds. Retrying a timed-out request must not duplicate a booking,
invoice number, credit, audit event, or job.

## Authorization contract

Authorization is expressed as explicit resource actions rather than broad
roles such as `admin = everything`.

The initial permission matrix is still a product/security decision. Until it
is signed, all adapters must remain disabled. At minimum:

- receptionists cannot administer membership, tax rules, historical invoices,
  bulk exports, or audit history;
- housekeeping cannot read guest identity or financial records;
- accountants do not receive identity-document access by default;
- support has no standing tenant-data access;
- platform operators are not hotel members and do not inherit hotel access;
- people cannot alter their own role, tenant, MFA requirement, or audit trail.

Support access, if later approved, requires a ticket, purpose, tenant approval
where practicable, step-up authentication, a short expiry, visible audit, and
review. There is no break-glass shortcut in this scaffold.

## Tenant and data-integrity contract

The application and database designs must independently enforce:

- membership-derived tenant scope for every read and write;
- composite tenant keys for relationships that could cross properties;
- database-enforced non-overlap for active room allocations under concurrency;
- named property time zones plus explicit business dates;
- fixed-precision money and explicit currency/rounding rules;
- immutable issued invoices with credit/reissue corrections;
- frozen, versioned compliance snapshots that are superseded, never rewritten;
- effective-dated roles, tax rules, retention rules, and export templates;
- no destructive cascade that erases regulated or financially relevant history.

No database schema or migration belongs in this planning scaffold. Those are
created only after the domain model, threat model, and human-validated workflows
are approved.

## Audit and outbox contract

Each material command creates a PII-minimized audit draft and, when asynchronous
work is required, an outbox draft in the same transaction as domain state.

Audit events are append-only and separately authorized. They record actor,
tenant scope, action, resource reference, outcome, reason where required,
correlation/causation, policy version, and trusted time. They do not copy full
guest records or request bodies.

Outbox events contain the minimum routing metadata and a reference to
authoritative private state. They do not carry raw identity images, credentials,
or unrestricted guest payloads. Publication uses bounded retries, deduplication,
dead-letter handling, operator-visible status, and replay controls.

## Planned HTTP surface

The exact routes and schemas will be generated from reviewed contracts. The
intended shape is task oriented:

- `/session/*` for current session, assurance, device/session revocation;
- `/properties/{property}/calendar` for bounded operational reads;
- `/properties/{property}/reservations/*` for explicit lifecycle commands;
- `/properties/{property}/stays/*` for occupant and check-in/out commands;
- `/properties/{property}/compliance-exports/*` for preflight, freeze, download,
  and submission-evidence commands;
- `/properties/{property}/invoices/*` for accountant-approved lifecycle actions;
- `/properties/{property}/handover/*` for shift handover and exceptions.

This list is a proposal, not a published API. There are no generic endpoints
such as `POST /query`, arbitrary table names, or unrestricted filters. Bulk
export, staff administration, support access, and platform operations use
separate privileged surfaces and stronger controls.

## Repository structure

```text
services/api/
├── README.md
├── package.json
├── tsconfig.json
└── src/
    ├── index.ts
    ├── application/
    │   └── api-runtime.ts
    └── contracts/
        ├── command.ts
        ├── context.ts
        └── ports.ts
```

The current TypeScript files are architecture contracts only. `createApiRuntime`
fails closed and cannot serve requests. Future adapters should be isolated as:

- `src/adapters/http` for routing, limits, secure headers, and schema parsing;
- `src/application` for use cases and authorization orchestration;
- `src/domain` for invariants without framework dependencies;
- `src/adapters/persistence` for private repositories and transactions;
- `src/adapters/identity` for reviewed identity-provider integration;
- `src/observability` for redacted telemetry;
- `test` for unit, integration, concurrency, and adversarial suites.

## Technology decisions still open

This scaffold intentionally does not select a web framework, identity provider,
database host, queue, cloud, observability vendor, or deployment platform.
PostgreSQL is the recommended data model family, but a specific provider remains
subject to security, privacy, residency, recovery, cost, and exit-path review.

Supabase is the founder-selected initial platform and an existing connection has been reported. Before use, its Auth, database, RLS, backup,
and platform features remain shared-responsibility components; clients still do
not receive unrestricted sensitive-table CRUD and RLS does not become the sole
authorization control.

## Mandatory evidence before enabling a route

- requirement and acceptance criteria linked to an observed pilot workflow;
- approved request/response schema and data classification;
- threat/data-flow review and authorization rule;
- positive, malformed-input, unauthorized, cross-tenant, stale-version,
  duplicate/replay, and concurrent-write tests;
- audit/outbox consistency and redaction tests;
- accessibility-visible error behavior where applicable;
- rollback, monitoring, and operator response for failure;
- independent review for PII, tenant isolation, roles, money, exports, and
  migrations.

## Explicit non-goals

- no raw passport/CIN images or cloud AI/OCR;
- no government login, scraping, or automated submission;
- no direct OTA/channel-manager behavior;
- no card data, payment acquiring, or refunds;
- no public third-party API;
- no multi-property/chain control plane;
- no production deployment or real customer data.
