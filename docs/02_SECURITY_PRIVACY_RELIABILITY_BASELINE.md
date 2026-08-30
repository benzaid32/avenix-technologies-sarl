# Security, Privacy, and Reliability Baseline

Status: mandatory planning baseline; implementation design pending threat model  
Assurance target: NIST SSDF 1.1 program, OWASP ASVS 5.0 Level 2 minimum, selected Level 3 controls for high-risk PII and privileged administration

## Honest assurance statement

The product will be designed and tested to a documented risk-based standard. No one may describe it as unbreachable, zero-risk, zero-leak, automatically compliant, or "Google-secure." We may state specific controls and independent results only after evidence exists.

Supabase is the founder-selected initial backend platform and an existing connection has been reported, but this is not a security decision by itself. Its own documentation assigns application architecture, data, access, schema, secrets, and third-party integration responsibilities to the customer. EU-region hosting also does not by itself satisfy Moroccan CNDP transfer requirements.

## Data classes

| Class | Examples | Default rule |
|---|---|---|
| Restricted identity | passport/CIN number, document fields, nationality, date/place of birth, authority identifiers | collect only when legally required; encrypted and masked; no broad search/export; strict access audit |
| Restricted financial | invoices, balances, payment references, tax identifiers | immutable lifecycle and role separation; no card data in Avenix |
| Confidential operations | stays, room assignments, guest contact, staff actions, property performance | tenant-scoped least privilege; no third-party telemetry by default |
| Security-sensitive | sessions, keys, recovery codes, audit/security events, support access | separate access plane; never logged in application telemetry |
| Internal | configuration, non-sensitive support metadata | authenticated, tenant-scoped where applicable |
| Public | approved marketing content | publication approval required |

No production personal data may enter development, test, screenshots, demo decks, agent prompts, analytics, crash reports, traces, issue trackers, or support chat.

## Mandatory privacy work before real data

1. Map every data element, purpose, legal basis, source, recipient, storage location, retention rule, deletion method, and authority disclosure.
2. Confirm hotel/Avenix controller and processor roles with Moroccan counsel/privacy expertise.
3. Complete the required CNDP declaration/authorization for the underlying processing.
4. Obtain any foreign-transfer authorization before cross-border storage or transmission where required.
5. Establish a subprocessor register and signed data-processing terms for hosting, email, monitoring, support, OCR, messaging, payments, and analytics.
6. Approve data-subject request, correction, export, restriction, deletion, authority-request, legal-hold, and breach procedures.
7. Approve a retention matrix by record type; do not use one blanket retention period.
8. Provide hotels and staff with reviewed notices, contracts, and operating instructions.

CNDP states that processing involving the CIN number requires authorization and that foreign transfers have a separate procedure after the underlying processing is approved or declared. These are launch gates, not hosting settings.

## Reference architecture guardrails

Recommended shape for the first pilot:

```text
Reception web/PWA + responsive owner view
              |
      authenticated API/BFF
              |
 authorization + validated idempotent commands
       /              |               \
private PostgreSQL  durable outbox   append-only audit stream
       |              |               |
tenant invariants   export workers   redacted security monitoring
```

- Sensitive tables live in a private/non-exposed schema.
- Browser/mobile clients do not receive a service-role credential or unrestricted sensitive-table CRUD.
- The server authorizes every command against actor, tenant, property, role, resource, action, and record state.
- Database grants, per-operation row policies, composite tenant foreign keys, constraints, and triggers provide defense in depth.
- Booking, role, invoice, export, and deletion commands are transactional and idempotent.
- Jobs use a durable outbox with bounded retries, dead-letter handling, correlation IDs, and operator-visible failure state.
- Audit events are append-only, separately authorized, PII-minimized, time-synchronized, monitored, and covered by retention policy.
- Public and administrative control planes are separate. A hotel role enum never grants platform administration.

## Tenant and authorization invariants

- An authenticated person may belong to zero or more organizations through explicit membership.
- Property access derives from active membership and scoped role, never from a client-supplied tenant ID alone.
- Every relationship that can cross a tenant boundary carries a database-enforced tenant-consistency constraint.
- Deny is the default; read, create, update, transition, export, and delete are separate permissions.
- Staff cannot change their own role, tenant, MFA requirement, or audit history.
- Receptionists cannot change tax policy, permanently delete stays/invoices, bulk-export guests, or administer staff.
- Support has no standing tenant-data access. Access is ticket-linked, tenant-approved where practicable, just-in-time, time-limited, step-up authenticated, recorded, and reviewable.
- Two-identity negative tests cover every table, view, RPC/function, object, cache, queue, export, and real-time channel.

## Business integrity invariants

- Active room allocations cannot overlap. The database, not the calendar UI, enforces the invariant under concurrency.
- All date/time behavior uses a named property timezone and an explicit business date; ambiguous local/UTC conversion is prohibited.
- Money uses fixed-precision decimal arithmetic and an explicit currency/rounding policy.
- Issued invoices are not edited or deleted; corrections use a traceable credit/reissue lifecycle and controlled numbering series.
- Compliance exports are frozen snapshots. Any later source-data correction marks the prior export as superseded/affected rather than rewriting it.
- Role, tax, retention, and export-template changes are effective-dated and audited.
- Destructive cascades may not erase regulated or financially relevant history.

## Identity-document and OCR policy

Release 1 uses structured manual entry and human verification; it does not store raw identity images.

Any future OCR must pass a new privacy/security release gate:

- prove the business need and lawful data path;
- prefer deterministic on-device MRZ/field extraction where it meets accuracy needs;
- approve vendor, region, DPA, training/abuse-monitoring use, log retention, deletion, and CNDP transfer status;
- require authenticated, authorized, tenant-scoped invocation;
- enforce byte, dimension, MIME/signature, page, rate, and decompression limits;
- strip metadata and isolate file processing;
- validate output at runtime against an explicit schema;
- provide per-field confidence and deterministic checks such as MRZ check digits where applicable;
- require a staff member to compare and confirm every field before save/export;
- prohibit automatic government submission from OCR output;
- prove raw-image deletion across client, transit buffers, server, vendor, storage, logs, backups, and error paths.

Identity thumbnails and full numbers never appear in calendar blocks, dashboards, notifications, analytics, search previews, or routine support views.

## Offline and device policy

Release 1 is online-first with a controlled degraded mode. Do not call it offline-first until its conflict model and tests exist.

The degraded mode may cache only the minimum approved operational data, encrypted with device-bound protected keys and a short TTL. It shows connectivity, last confirmed save, pending actions, and conflicts. High-risk actions never silently use last-write-wins.

Full offline booking/check-in capability requires a separate design covering:

- registered devices, secure local database, protected key custody, remote revocation, and lost-device playbook;
- durable command outbox/inbox, stable idempotency keys, versions, ordering, tombstones, clock skew, and replay protection;
- field/aggregate ownership and human reconciliation for concurrent changes;
- explicit behavior for booking, invoice, compliance, and identity conflicts;
- power-loss, multi-tab, long-outage, duplicate, reordered, rollback, and partial-sync testing.

Shared reception PCs require automatic locking, supported OS/browser versions, disk encryption, individual accounts, no password sharing, patching, malware protection, and a written customer device-responsibility baseline.

## Authentication and secrets

- Require MFA for owners, administrators, support, and platform operators; evaluate mandatory MFA or trusted-device controls for receptionists during discovery.
- Use individual identities, secure invitations, short-lived sessions appropriate to shared desks, inactivity locking, device/session visibility, revocation, and tested recovery.
- High-risk actions require recent/step-up authentication.
- Production access uses least privilege, just-in-time elevation, separate accounts, hardware-backed MFA where available, and complete audit.
- Secrets live in an approved secret manager, never source, build logs, agent prompts, screenshots, or client bundles. Rotate them on schedule and after exposure.
- Separate development, staging, and production accounts/projects/keys. Synthetic data only outside production.

## Secure development and supply chain

- Track security/privacy requirements and architecture decisions from planning through verification.
- Protect the main branch; require review and passing gates for merge. Critical security/data migrations require independent review.
- Pin and review dependencies; generate an SBOM; scan source, secrets, dependencies, containers, infrastructure, licenses, and deployed endpoints.
- Use reproducible/controlled builds and signed release artifacts. A future Windows binary needs Authenticode signing and signed update metadata.
- Agents and automation receive least-privilege tool access, bounded scope, no production secrets, and no unilateral production deployment authority.
- Validate migrations with forward/rollback strategy, backups, representative volumes, tenant invariants, and idempotency.
- Threat-model every new external integration and verify webhook signatures, replay handling, allowlists, SSRF resistance, timeouts, quotas, schema validation, reconciliation, and kill switches.
- Maintain vulnerability intake, severity/response SLAs, patch process, and coordinated disclosure policy.

## Observability and incident response

- Define security, privacy, business-integrity, availability, latency, queue, export, and backup signals before pilot.
- Redact and test telemetry; logging must not become a second guest database.
- Alert on repeated authorization denials, cross-tenant probes, role changes, bulk export, support access, unusual guest-record views, failed backups, stale queues, export failures, and integrity violations.
- Every request/job carries a trace/correlation ID without embedding PII.
- Maintain incident severity, on-call, containment, forensics, customer/regulatory notification, credential rotation, recovery, and post-incident learning runbooks.
- Exercise stolen support credentials, tenant-leak suspicion, lost reception PC, corrupt deployment, hosting outage, failed STDN, and backup recovery before general availability.

## Backup and recovery

The business must sign RPO, RTO, retention, and support expectations. Until then, no numerical promise is made.

- Use point-in-time database recovery appropriate to the signed RPO.
- Back up object storage separately; database backup alone is not complete system recovery.
- Maintain encrypted recovery copies outside the primary failure domain/account where feasible.
- Include application configuration, infrastructure definitions, encryption-key recovery, audit data, export artifacts, and vendor dependencies in the recovery plan.
- Test full-system and tenant-level recovery with measured evidence. A backup is not trusted until restored.
- Document recovery order, reconciliation, data-loss window, customer communication, and safe return to service.

## Release evidence gate

Before a real-data pilot:

- approved data-flow diagram, privacy analysis, contracts/filings, retention matrix, and subprocessor register;
- reviewed threat model with no unaccepted critical/high risk;
- signed role/resource/action matrix;
- automated cross-tenant and privilege-escalation suite;
- concurrency proof for room allocation and tests for money/invoice/export invariants;
- ASVS 5.0 Level 2 traceability, plus selected high-risk Level 3 controls;
- secret/SAST/dependency/SBOM/DAST results and remediations;
- backup/restore and incident tabletop evidence;
- accessibility and privacy review;
- independent penetration test before general availability;
- written residual-risk acceptance by the founder, not by the implementing specialist.

## Primary standards and platform evidence

- [NIST Secure Software Development Framework 1.1](https://www.nist.gov/publications/secure-software-development-framework-ssdf-version-11-recommendations-mitigating-risk)
- [OWASP Application Security Verification Standard 5.0](https://owasp.org/www-project-application-security-verification-standard/)
- [OWASP API Security Project](https://owasp.org/www-project-api-security/)
- [Supabase shared-responsibility model](https://supabase.com/docs/guides/deployment/shared-responsibility-model)
- [Supabase production checklist](https://supabase.com/docs/guides/deployment/going-into-prod)
- [Supabase backup documentation](https://supabase.com/docs/guides/platform/backups)
- [CNDP foreign-transfer procedure](https://www.cndp.ma/transfert-de-donnees-a-letranger/)
- [CNDP processing conditions](https://www.cndp.ma/conditions/)
