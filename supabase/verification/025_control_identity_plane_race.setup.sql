-- Two-session setup for proposal-006 identity-plane exclusion races.
-- Run 025, then 026 and 027 concurrently, then 028.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

do $preflight$
begin
  if to_regclass('app_private.control_identity_race_evidence') is not null
    or to_regprocedure('app_private.control_wait_for_identity_lock(uuid)') is not null
    or exists (
      select 1 from auth.users
      where id in (
        '65000000-0000-4000-8000-000000000001',
        '65000000-0000-4000-8000-000000000002'
      )
    )
    or exists (
      select 1 from public.organizations
      where id = '65000000-0000-4000-8000-000000000010'
        or external_key = 'test-control-identity-race-650'
    ) then
    raise exception 'Control identity-race fixture already exists; clean the exact test identifiers first';
  end if;
end;
$preflight$;

create table app_private.control_identity_race_evidence (
  race_key text primary key,
  denied boolean not null,
  observed_sqlstate text,
  elapsed_ms numeric not null,
  recorded_at timestamptz not null default clock_timestamp(),

  constraint control_identity_race_evidence_key_ck
    check (race_key in ('principal_then_membership', 'membership_then_principal')),
  constraint control_identity_race_evidence_state_ck
    check (observed_sqlstate is null or observed_sqlstate ~ '^[0-9A-Z]{5}$'),
  constraint control_identity_race_evidence_elapsed_ck check (elapsed_ms >= 0)
);

create or replace function app_private.control_wait_for_identity_lock(target_user_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  lock_key bigint := pg_catalog.hashtextextended(target_user_id::text, 2026082401);
  wait_started_at timestamptz := clock_timestamp();
begin
  loop
    exit when exists (
      select 1
      from pg_catalog.pg_locks as lock_row
      where lock_row.locktype = 'advisory'
        and lock_row.database = (
          select database_row.oid
          from pg_catalog.pg_database as database_row
          where database_row.datname = current_database()
        )
        and lock_row.classid = (((lock_key >> 32) & 4294967295)::bigint)::oid
        and lock_row.objid = ((lock_key & 4294967295)::bigint)::oid
        and lock_row.objsubid = 1
        and not lock_row.granted
    );

    if clock_timestamp() - wait_started_at > interval '10 seconds' then
      raise exception 'Timed out waiting for the opposing identity-plane advisory lock';
    end if;

    perform pg_catalog.pg_sleep(0.02);
  end loop;
end;
$$;

alter function app_private.control_wait_for_identity_lock(uuid) owner to postgres;
revoke all on function app_private.control_wait_for_identity_lock(uuid)
  from public, anon, authenticated, service_role;

insert into auth.users (id, email)
values
  ('65000000-0000-4000-8000-000000000001', 'race-principal-first-650@example.invalid'),
  ('65000000-0000-4000-8000-000000000002', 'race-membership-first-650@example.invalid');

insert into public.organizations (
  id, external_key, display_name, lifecycle_status, tenant_kind
)
values (
  '65000000-0000-4000-8000-000000000010',
  'test-control-identity-race-650',
  'Control identity race fixture',
  'onboarding',
  'synthetic_test'
);

insert into public.organization_roles (
  id, organization_id, external_key, display_name, is_privileged, lifecycle_status
)
values (
  '65000000-0000-4000-8000-000000000011',
  '65000000-0000-4000-8000-000000000010',
  'test-observer',
  'Test observer',
  false,
  'active'
);

commit;

select 'PASS 025_control_identity_plane_race.setup' as result;
