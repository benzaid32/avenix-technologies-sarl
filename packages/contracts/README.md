# `@avenix/contracts`

Platform-neutral contracts shared by web, mobile, API, and workers.

## Current scope

Only low-risk presentation/read-model vocabulary is defined while the real domain and authorization model remain under discovery. Command payloads, identity fields, invoice schemas, STDN templates, and tenant authorization must not be invented here.

## Rules

- Runtime input validation will accompany every external contract before backend integration.
- Tenant/property identity is derived and authorized server-side, never trusted from a client value alone.
- Commands receive idempotency metadata and explicit versions where concurrency matters.
- Breaking changes require a version/migration decision and compatibility tests.
- No personal data fixtures belong in this package.
