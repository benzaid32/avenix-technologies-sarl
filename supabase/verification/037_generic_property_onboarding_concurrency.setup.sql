-- DISPOSABLE-DATABASE ONLY.
-- Commits one reserved synthetic platform-owner fixture for the two-session
-- public-RPC races in 038/039. Always run 040 afterward.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '5s';
set local search_path = '';

do $preflight$
begin
  if current_user <> 'postgres'
    or to_regprocedure('public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)') is null
    or to_regprocedure('public.control_prepare_initial_owner_access(uuid,text,uuid)') is null
    or (select count(*) from supabase_migrations.schema_migrations
        where version = '20260827000005') <> 1 then
    raise exception 'Migration 005 must be present on a disposable postgres-owned database';
  end if;

  if to_regclass('public.avenix_generic_property_race_evidence') is not null
    or to_regprocedure('app_private.wait_for_generic_property_race_lock(integer,text)') is not null
    or to_regprocedure('app_private.wait_for_generic_property_race_phase(text)') is not null
    or exists (select 1 from auth.users)
    or exists (select 1 from app_private.control_platform_owners)
    or exists (select 1 from app_private.control_property_create_receipts)
    or exists (select 1 from app_private.control_owner_access_receipts)
    or exists (select 1 from app_private.control_platform_audit_events)
    or (select count(*)
        from app_private.control_property_onboarding_release
        where singleton
          and not property_creation_enabled
          and authority_reference is null
          and enabled_at is null) <> 1 then
    raise exception 'Reserved generic-property race fixture is not clean';
  end if;
end;
$preflight$;

insert into auth.users (id, email)
values (
  '68000000-0000-4000-8000-000000000001',
  'platform-owner-680@example.invalid'
);

insert into app_private.control_platform_owners (
  user_id,
  principal_status,
  authority_reference,
  expires_at
) values (
  '68000000-0000-4000-8000-000000000001',
  'active',
  'test:generic-property-race-680',
  statement_timestamp() + interval '1 day'
);

update app_private.control_property_onboarding_release
set property_creation_enabled = true,
    authority_reference = 'test:generic-property-race-680',
    enabled_at = statement_timestamp()
where singleton
  and not property_creation_enabled;

create table public.avenix_generic_property_race_evidence (
  phase_key text primary key,
  phase_order smallint not null unique,
  session_a_ready boolean not null default false,
  session_a_pid integer,
  a_request_id uuid,
  a_status text,
  a_organization_id uuid,
  a_property_id uuid,
  b_done boolean not null default false,
  b_wait_observed boolean not null default false,
  b_elapsed_ms numeric(12,3),
  b_status text,
  b_sqlstate text,
  b_organization_id uuid,
  b_property_id uuid,

  constraint avenix_generic_property_race_phase_ck check (
    phase_key in (
      'normalized_duplicate',
      'same_request_replay',
      'same_request_conflict',
      'owner_different_email',
      'owner_same_email',
      'quota_boundary'
    )
  )
);

revoke all on table public.avenix_generic_property_race_evidence
  from public, anon, authenticated, service_role;

insert into public.avenix_generic_property_race_evidence (
  phase_key,
  phase_order
) values
  ('normalized_duplicate', 1),
  ('same_request_replay', 2),
  ('same_request_conflict', 3),
  ('owner_different_email', 4),
  ('owner_same_email', 5),
  ('quota_boundary', 6);

create function app_private.wait_for_generic_property_race_lock(
  blocker_pid integer,
  blocked_application_name text
)
returns void
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  deadline_at timestamptz := clock_timestamp() + interval '20 seconds';
begin
  if current_user <> 'postgres' then
    raise exception 'Only postgres may observe the disposable race fixture';
  end if;

  loop
    perform pg_catalog.pg_stat_clear_snapshot();

    if exists (
      select 1
      from pg_catalog.pg_stat_activity as activity
      where activity.datname = current_database()
        and activity.application_name = blocked_application_name
        and activity.state = 'active'
        and activity.wait_event_type = 'Lock'
        and blocker_pid = any(pg_catalog.pg_blocking_pids(activity.pid))
    ) then
      return;
    end if;

    if clock_timestamp() >= deadline_at then
      raise exception 'Competing RPC did not enter the expected database lock wait';
    end if;

    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;

alter function app_private.wait_for_generic_property_race_lock(integer,text)
  owner to postgres;
revoke all on function app_private.wait_for_generic_property_race_lock(integer,text)
  from public, anon, authenticated, service_role;

create function app_private.wait_for_generic_property_race_phase(
  target_phase_key text
)
returns void
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  deadline_at timestamptz := clock_timestamp() + interval '20 seconds';
begin
  if current_user <> 'postgres' then
    raise exception 'Only postgres may observe the disposable race fixture';
  end if;

  loop
    if exists (
      select 1
      from public.avenix_generic_property_race_evidence as evidence
      where evidence.phase_key = target_phase_key
        and evidence.b_done
    ) then
      return;
    end if;

    if clock_timestamp() >= deadline_at then
      raise exception 'Competing RPC did not record its phase outcome';
    end if;

    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;

alter function app_private.wait_for_generic_property_race_phase(text)
  owner to postgres;
revoke all on function app_private.wait_for_generic_property_race_phase(text)
  from public, anon, authenticated, service_role;

commit;

select 'PASS 037_generic_property_onboarding_concurrency.setup' as result;
