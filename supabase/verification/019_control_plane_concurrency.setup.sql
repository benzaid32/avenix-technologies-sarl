-- DISPOSABLE-DATABASE ONLY two-session control-plane race fixture.
-- This setup commits so sessions 020 and 021 observe the same synthetic rows.
-- Never run it against production. Always run 022 after both sessions finish.
\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '3s';
set local search_path = '';

do $setup_identities$
begin
  if exists (
    select 1
    from auth.users
    where id in (
      '62000000-0000-4000-8000-000000000001'::uuid,
      '62000000-0000-4000-8000-000000000002'::uuid,
      '62000000-0000-4000-8000-000000000003'::uuid
    )
  ) or exists (
    select 1
    from app_private.control_onboarding_cases
    where organization_external_key in (
      'control-race-exact-org',
      'control-race-stale-org'
    )
  ) or to_regclass('public.avenix_control_concurrency_evidence') is not null then
    raise exception 'Reserved control-plane concurrency fixture already exists';
  end if;

  insert into auth.users (
    id, aud, role, email, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) values
    (
      '62000000-0000-4000-8000-000000000001',
      'authenticated', 'authenticated', 'control-race-requester@example.invalid',
      statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb, statement_timestamp(), statement_timestamp()
    ),
    (
      '62000000-0000-4000-8000-000000000002',
      'authenticated', 'authenticated', 'control-race-reviewer@example.invalid',
      statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb, statement_timestamp(), statement_timestamp()
    ),
    (
      '62000000-0000-4000-8000-000000000003',
      'authenticated', 'authenticated', 'control-race-executor@example.invalid',
      statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb, statement_timestamp(), statement_timestamp()
    );

  insert into app_private.control_operator_principals (
    user_id, operator_role, authority_reference, expires_at
  ) values
    (
      '62000000-0000-4000-8000-000000000001',
      'requester', 'synthetic-concurrency-requester',
      statement_timestamp() + interval '1 day'
    ),
    (
      '62000000-0000-4000-8000-000000000002',
      'reviewer', 'synthetic-concurrency-reviewer',
      statement_timestamp() + interval '1 day'
    ),
    (
      '62000000-0000-4000-8000-000000000003',
      'executor', 'synthetic-concurrency-executor',
      statement_timestamp() + interval '1 day'
    );
end;
$setup_identities$;

create table public.avenix_control_concurrency_evidence (
  fixture_id boolean primary key default true check (fixture_id),
  exact_case_id uuid not null,
  stale_case_id uuid not null,
  session_a_pid integer,
  exact_advisory_wait_observed boolean not null default false,
  exact_wait_ms numeric(12,3),
  exact_replay_stable boolean not null default false,
  stale_row_wait_observed boolean not null default false,
  stale_wait_ms numeric(12,3),
  stale_rejected boolean not null default false,
  stale_sqlstate text,
  exact_organization_id uuid,
  exact_property_id uuid,
  stale_organization_id uuid,
  stale_property_id uuid
);

revoke all on table public.avenix_control_concurrency_evidence
  from public, anon, authenticated, service_role;

create or replace function app_private.control_wait_for_concurrency_wait(
  target_application_name text,
  target_advisory_key bigint default null
)
returns void
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  -- Interactive two-session runners can take tens of seconds to schedule the
  -- second psql process; the measured race itself remains bounded separately.
  deadline_at timestamptz := clock_timestamp() + interval '60 seconds';
  expected_classid oid;
  expected_objid oid;
begin
  if target_application_name not in (
      'avenix-control-race-a',
      'avenix-control-race-b'
    ) then
    raise exception using errcode = '22023', message = 'Reserved concurrency application name required';
  end if;

  if target_advisory_key is not null then
    expected_classid := ((target_advisory_key >> 32) & 4294967295)::oid;
    expected_objid := (target_advisory_key & 4294967295)::oid;
  end if;

  loop
    perform pg_catalog.pg_stat_clear_snapshot();

    if exists (
      select 1
      from pg_catalog.pg_stat_activity as activity
      where activity.datname = current_database()
        and activity.application_name = target_application_name
        and activity.state = 'active'
        and activity.wait_event_type = 'Lock'
        and pg_catalog.pg_backend_pid() = any(pg_catalog.pg_blocking_pids(activity.pid))
        and (
          target_advisory_key is null
          or exists (
            select 1
            from pg_catalog.pg_locks as waiting_lock
            where waiting_lock.pid = activity.pid
              and waiting_lock.locktype = 'advisory'
              and not waiting_lock.granted
              and waiting_lock.classid = expected_classid
              and waiting_lock.objid = expected_objid
              and waiting_lock.objsubid = 1
          )
        )
    ) then
      return;
    end if;

    if clock_timestamp() >= deadline_at then
      raise exception 'Session % never entered the expected database lock wait', target_application_name;
    end if;

    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;

alter function app_private.control_wait_for_concurrency_wait(text, bigint) owner to postgres;
revoke all on function app_private.control_wait_for_concurrency_wait(text, bigint)
  from public, anon, authenticated, service_role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '62000000-0000-4000-8000-000000000001',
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

select case_id as exact_case_id
from public.control_create_onboarding_draft(
  '62100000-0000-4000-8000-000000000001',
  'customer',
  'control-race-exact-org', 'Synthetic Exact Replay Organization',
  'control-race-exact-property', 'Synthetic Exact Replay Property',
  'Synthetic City', 'MA', 'Africa/Casablanca', 1,
  '[{"external_key":"room","display_name":"Room","declared_unit_count":1}]'::jsonb,
  'synthetic-concurrency-exact', current_date,
  '62000000-0000-4000-8000-000000000002',
  '62000000-0000-4000-8000-000000000003'
) \gset

select case_id as stale_case_id
from public.control_create_onboarding_draft(
  '62100000-0000-4000-8000-000000000002',
  'customer',
  'control-race-stale-org', 'Synthetic Stale Version Organization',
  'control-race-stale-property', 'Synthetic Stale Version Property',
  'Synthetic City', 'MA', 'Africa/Casablanca', 1,
  '[{"external_key":"room","display_name":"Room","declared_unit_count":1}]'::jsonb,
  'synthetic-concurrency-stale', current_date,
  '62000000-0000-4000-8000-000000000002',
  '62000000-0000-4000-8000-000000000003'
) \gset

select * from public.control_submit_onboarding_case(
  :'exact_case_id'::uuid, 1, 'ready_for_independent_review',
  '62100000-0000-4000-8000-000000000003'
);
select * from public.control_submit_onboarding_case(
  :'stale_case_id'::uuid, 1, 'ready_for_independent_review',
  '62100000-0000-4000-8000-000000000004'
);

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '62000000-0000-4000-8000-000000000002',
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

select * from public.control_review_onboarding_case(
  :'exact_case_id'::uuid, 2, 'approve', 'verified_facts_approved',
  '62100000-0000-4000-8000-000000000005'
);
select * from public.control_review_onboarding_case(
  :'stale_case_id'::uuid, 2, 'approve', 'verified_facts_approved',
  '62100000-0000-4000-8000-000000000006'
);

reset role;
insert into public.avenix_control_concurrency_evidence (
  exact_case_id,
  stale_case_id
) values (
  :'exact_case_id'::uuid,
  :'stale_case_id'::uuid
);

commit;
