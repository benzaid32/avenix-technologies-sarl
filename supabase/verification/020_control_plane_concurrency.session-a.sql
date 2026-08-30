-- Session A: win two approved-shell races while session B proves both the
-- request-key advisory wait and the case-row/version serialization wait.
-- Start this before session 021 on the disposable verification database.
\set ON_ERROR_STOP on

set application_name = 'avenix-control-race-a';
set statement_timeout = '60s';
set lock_timeout = '20s';

update public.avenix_control_concurrency_evidence
set session_a_pid = pg_catalog.pg_backend_pid()
where fixture_id;

select
  evidence.exact_case_id,
  evidence.stale_case_id
from public.avenix_control_concurrency_evidence as evidence
where evidence.fixture_id
\gset

select pg_catalog.pg_advisory_lock(620001);

begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '62000000-0000-4000-8000-000000000003',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

select
  result.case_id as exact_case_id,
  result.organization_id as exact_organization_id,
  result.property_id as exact_property_id
from public.control_execute_tenant_shell(
  :'exact_case_id'::uuid,
  3,
  'approved_shell_execution',
  '62200000-0000-4000-8000-000000000001'
) as result
\gset

reset role;
select pg_catalog.pg_advisory_unlock(620001);

select app_private.control_wait_for_concurrency_wait(
  'avenix-control-race-b',
  pg_catalog.hashtextextended(
    '62200000-0000-4000-8000-000000000001',
    2026082406
  )
);

update public.avenix_control_concurrency_evidence
set exact_advisory_wait_observed = true,
    exact_organization_id = :'exact_organization_id'::uuid,
    exact_property_id = :'exact_property_id'::uuid
where fixture_id;

select pg_catalog.pg_sleep(3);

-- Hold the second session-level start gate before exposing the exact replay's
-- commit. This makes the second race deterministic without hiding its row wait.
select pg_catalog.pg_advisory_lock(620002);
commit;

begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '62000000-0000-4000-8000-000000000003',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

select
  result.case_id as stale_case_id,
  result.organization_id as stale_organization_id,
  result.property_id as stale_property_id
from public.control_execute_tenant_shell(
  :'stale_case_id'::uuid,
  3,
  'approved_shell_execution',
  '62200000-0000-4000-8000-000000000002'
) as result
\gset

reset role;
select pg_catalog.pg_advisory_unlock(620002);

select app_private.control_wait_for_concurrency_wait(
  'avenix-control-race-b',
  null
);

update public.avenix_control_concurrency_evidence
set stale_row_wait_observed = true,
    stale_organization_id = :'stale_organization_id'::uuid,
    stale_property_id = :'stale_property_id'::uuid
where fixture_id;

select pg_catalog.pg_sleep(3);
commit;
