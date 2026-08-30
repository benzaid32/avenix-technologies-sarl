-- Session B: race session A twice. The first call uses the exact request and
-- must wait then replay. The second uses a distinct request with stale version
-- 3 and must wait then reject SQLSTATE 40001 without a receipt or shell.
\set ON_ERROR_STOP on

set application_name = 'avenix-control-race-b';
set statement_timeout = '60s';
set lock_timeout = '20s';

select
  evidence.exact_case_id,
  evidence.stale_case_id
from public.avenix_control_concurrency_evidence as evidence
where evidence.fixture_id
\gset

select pg_catalog.pg_advisory_lock(620001);
select pg_catalog.pg_advisory_unlock(620001);

begin;
select clock_timestamp() as exact_started_at \gset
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
  result.organization_id as exact_replay_organization_id,
  result.property_id as exact_replay_property_id,
  result.case_version as exact_replay_case_version
from public.control_execute_tenant_shell(
  :'exact_case_id'::uuid,
  3,
  'approved_shell_execution',
  '62200000-0000-4000-8000-000000000001'
) as result
\gset

reset role;
update public.avenix_control_concurrency_evidence as evidence
set exact_wait_ms = extract(
      epoch from (clock_timestamp() - :'exact_started_at'::timestamptz)
    ) * 1000,
    exact_replay_stable = coalesce((
      evidence.exact_organization_id = :'exact_replay_organization_id'::uuid
      and evidence.exact_property_id = :'exact_replay_property_id'::uuid
      and :'exact_replay_case_version'::integer = 4
    ), false)
where evidence.fixture_id;
commit;

select pg_catalog.pg_advisory_lock(620002);
select pg_catalog.pg_advisory_unlock(620002);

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
select set_config('avenix_test.control_stale_case_id', :'stale_case_id', true);
set local role authenticated;

do $stale_loser$
declare
  started_at timestamptz := clock_timestamp();
  rejected boolean := false;
begin
  begin
    perform public.control_execute_tenant_shell(
      current_setting('avenix_test.control_stale_case_id')::uuid,
      3,
      'approved_shell_execution',
      '62200000-0000-4000-8000-000000000003'
    );
  exception when serialization_failure then
    rejected := true;
    perform set_config('avenix_test.control_stale_sqlstate', sqlstate, true);
  end;

  if not rejected then
    raise exception 'A distinct stale-version execution survived the concurrent winner';
  end if;

  perform set_config(
    'avenix_test.control_stale_wait_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$stale_loser$;

reset role;
update public.avenix_control_concurrency_evidence
set stale_wait_ms = current_setting('avenix_test.control_stale_wait_ms')::numeric,
    stale_rejected = true,
    stale_sqlstate = current_setting('avenix_test.control_stale_sqlstate')
where fixture_id;
commit;
