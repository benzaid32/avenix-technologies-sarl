# Finance and Compliance Foundation Contract

Status: local proposal; not independently approved or deployed  
Scope owner: finance/data implementation specialist  
Required independent authorities: Moroccan accountant, counsel/privacy expertise, authorized hotel operator, security/data reviewer

## What proposal 005 establishes

The proposal creates tenant-scoped, RPC-only database foundations for:

- immutable effective-dated tax/charge configuration with no seeded rates;
- exact MAD charge and tax snapshots;
- recording already-observed non-card payment outcomes only;
- monotonic invoice and credit-note number reservation;
- issued-document and full credit-note correction lifecycles;
- frozen export jobs with human review, bounded leases, attempts, and outcomes;
- append-only, amount-minimized command receipts and business events.

It does not establish that any tax rule, invoice, credit note, export template, or generated artifact is legally sufficient. It does not accept card data, execute a payment or refund, initiate a transfer, submit to a government system, or seed an official format.

## Canonical financial lock order

Every folio mutation uses this order and may omit only unused levels:

1. actor/request advisory key;
2. owning folio row;
3. immutable source rows in ascending UUID order;
4. mutable document headers in ascending UUID order;
5. numbering-series row.

Invoice issue and charge void both lock the folio and source charge. A separate immutable `finance_charge_dispositions` row is the final concurrency arbiter: its tenant-scoped primary key permits exactly one `voided` or `invoiced` claim for a charge. This protects the invariant even when an already-running PostgreSQL statement retains an older MVCC snapshot.

## Export commitment trust boundary

PostgreSQL deliberately does not store the HMAC key and therefore cannot recompute an export snapshot or artifact HMAC. The database records a service attestation; it does not independently prove the commitment.

- Snapshot object key/HMAC creation is service-role-only.
- The trusted server must bind the passed actor UUID to the upstream AAL2 session.
- The database rechecks that actor's active tenant membership, property assignment, role, and `compliance.export.prepare` permission.
- A separate authorized human reviews the frozen job.
- Generation completion fails after lease expiry and requires the active worker/attempt/lease tuple.
- Key generation, custody, rotation, object-store authorization, HMAC verification before use, and deletion/retention evidence remain mandatory platform controls.

Object keys are opaque ASCII identifiers of 3–512 bytes. They reject whitespace, traversal segments, repeated separators, and arbitrary text; they must contain no guest, staff, payment, or authority data.

## Local verification sequence

After migrations 001/002 and reviewed core proposal 004 are present in a disposable PostgreSQL 17 database:

1. Apply `supabase/proposals/005_finance_compliance_foundation.sql`.
2. Run `supabase/verification/011_finance_compliance_foundation.verify.sql`.
3. Run `supabase/verification/012_finance_compliance_foundation.write-test.sql` with pgTAP or the local pgTAP-compatible stubs.
4. Run `013_finance_concurrency.setup.sql`.
5. Start `014_finance_concurrency.session-a.sql` and `015_finance_concurrency.session-b.sql` concurrently.
6. Run `016_finance_concurrency.assert-cleanup.sql` even if a session assertion fails.

Passing local tests are implementation evidence only. The author cannot approve tenant isolation, financial correctness, compliance, migration promotion, or release.

## Open release gates

- D-012 product boundary: folios, invoice/credit-note/receipt behavior, deposits, cash/bank recording, and refunds.
- Accountant-signed effective-dated tax, taxable-base, package, exemption, rounding, numbering, invoice-field, correction, and retention matrix.
- Counsel-approved company disclosures, CNDP/data processing, retention, offboarding, authority access, and cross-border data path.
- Authorized current STDN/export artifacts and human operating procedure; no portal automation.
- Signed role/resource/action matrix and separation of preparer, reviewer, accountant, and owner responsibilities.
- Production HMAC/object-store design, secret-manager ownership, rotation, verification, recovery, and monitoring evidence.
- Independent PostgreSQL migration, tenant-isolation, concurrency, money, lease/retry, backup/restore, and adversarial review.

