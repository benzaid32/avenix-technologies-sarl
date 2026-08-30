-- DISPOSABLE-DATABASE ONLY.
-- Commits reserved synthetic fixtures for the two-session public-RPC races in
-- 048/049. Always run 050 afterward, including when a race assertion fails.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '180s';
set local lock_timeout = '5s';
set local search_path = '';

do $preflight$
begin
  if current_user <> 'postgres'
    or to_regprocedure('public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)') is null
    or to_regprocedure('public.property_expand_inventory(uuid,jsonb,uuid)') is null
    or (select count(*) from app_private.control_platform_owners
        where principal_status = 'active') <> 1 then
    raise exception 'Migration 006 and one active synthetic platform owner are required';
  end if;

  if to_regclass('app_private.unit_operational_statuses') is not null
    or to_regclass('public.avenix_property_change_race_evidence') is not null
    or to_regprocedure('app_private.wait_for_property_change_race_lock(integer,text)') is not null
    or to_regprocedure('app_private.wait_for_property_change_race_phase(text)') is not null
    or exists (
      select 1 from public.organizations
      where id in (
        '67000000-0000-4000-8000-000000000001',
        '67000000-0000-4000-8000-000000000010',
        '67000000-0000-4000-8000-000000000101'
      )
    )
    or exists (
      select 1 from auth.users
      where id in (
        '67000000-0000-4000-8000-000000000201',
        '67000000-0000-4000-8000-000000000202'
      )
    ) then
    raise exception 'Reserved property-change concurrency fixture is not clean';
  end if;
end;
$preflight$;

create table app_private.unit_operational_statuses (
  organization_id uuid not null,
  property_id uuid not null,
  unit_id uuid not null,
  operational_status text not null,
  changed_by_user_id uuid not null,
  primary key (organization_id, property_id, unit_id)
);
comment on table app_private.unit_operational_statuses is
  'AVENIX DISPOSABLE PROPERTY-CHANGE CONCURRENCY STATUS SHIM';
revoke all on table app_private.unit_operational_statuses
  from public, anon, authenticated, service_role;

create table public.avenix_property_change_race_evidence (
  phase_key text primary key,
  phase_order smallint not null unique,
  session_a_ready boolean not null default false,
  session_a_pid integer,
  a_status text,
  b_done boolean not null default false,
  b_wait_observed boolean not null default false,
  b_elapsed_ms numeric(12,3),
  b_status text,
  b_sqlstate text,
  constraint avenix_property_change_race_phase_ck check (
    phase_key in (
      'same_request_replay',
      'duplicate_label',
      'capacity_ceiling',
      'control_stale_correction'
    )
  )
);
revoke all on table public.avenix_property_change_race_evidence
  from public, anon, authenticated, service_role;

insert into public.avenix_property_change_race_evidence (phase_key, phase_order)
values
  ('same_request_replay', 1),
  ('duplicate_label', 2),
  ('capacity_ceiling', 3),
  ('control_stale_correction', 4);

create function app_private.wait_for_property_change_race_lock(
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
      raise exception 'Competing property-change RPC did not enter the expected lock wait';
    end if;
    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;
alter function app_private.wait_for_property_change_race_lock(integer,text) owner to postgres;
revoke all on function app_private.wait_for_property_change_race_lock(integer,text)
  from public, anon, authenticated, service_role;

create function app_private.wait_for_property_change_race_phase(target_phase_key text)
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
      from public.avenix_property_change_race_evidence as evidence
      where evidence.phase_key = target_phase_key
        and evidence.b_done
    ) then
      return;
    end if;

    if clock_timestamp() >= deadline_at then
      raise exception 'Competing property-change RPC did not record its outcome';
    end if;
    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;
alter function app_private.wait_for_property_change_race_phase(text) owner to postgres;
revoke all on function app_private.wait_for_property_change_race_phase(text)
  from public, anon, authenticated, service_role;

insert into auth.users (
  id, aud, role, email, email_confirmed_at
) values
(
  '67000000-0000-4000-8000-000000000201',
  'authenticated', 'authenticated', 'property-race-owner-670@example.invalid',
  statement_timestamp()
),
(
  '67000000-0000-4000-8000-000000000202',
  'authenticated', 'authenticated', 'property-race-ceiling-owner-670@example.invalid',
  statement_timestamp()
);

insert into public.organizations (id, external_key, display_name, lifecycle_status)
values
  (
    '67000000-0000-4000-8000-000000000001',
    'property-race-capacity-670',
    'Property race capacity tenant',
    'onboarding'
  ),
  (
    '67000000-0000-4000-8000-000000000010',
    'property-race-ceiling-670',
    'Property race ceiling tenant',
    'onboarding'
  ),
  (
    '67000000-0000-4000-8000-000000000101',
    'property-race-control-670',
    'Property race Control tenant',
    'onboarding'
  );

insert into public.organization_onboardings (
  id, organization_id, external_key, source_kind, source_reference,
  asserted_on, confirmation_status
) values
  (
    '67000000-0000-4000-8000-000000000002',
    '67000000-0000-4000-8000-000000000001',
    'property-race-capacity-670', 'customer_confirmation',
    'disposable-property-race-capacity-670', current_date,
    'pending_customer_confirmation'
  ),
  (
    '67000000-0000-4000-8000-000000000011',
    '67000000-0000-4000-8000-000000000010',
    'property-race-ceiling-670', 'customer_confirmation',
    'disposable-property-race-ceiling-670', current_date,
    'pending_customer_confirmation'
  ),
  (
    '67000000-0000-4000-8000-000000000102',
    '67000000-0000-4000-8000-000000000101',
    'property-race-control-670', 'customer_confirmation',
    'disposable-property-race-control-670', current_date,
    'pending_customer_confirmation'
  );

insert into public.properties (
  id, organization_id, onboarding_id, external_key, display_name, city,
  country_code, timezone_name, declared_unit_count, lifecycle_status, updated_at
) values
  (
    '67000000-0000-4000-8000-000000000003',
    '67000000-0000-4000-8000-000000000001',
    '67000000-0000-4000-8000-000000000002',
    'property-race-standard-670', 'Property race standard capacity',
    'Ouarzazate', 'MA', 'Africa/Casablanca', 1, 'onboarding',
    '2026-08-29 00:00:00+00'
  ),
  (
    '67000000-0000-4000-8000-000000000005',
    '67000000-0000-4000-8000-000000000010',
    '67000000-0000-4000-8000-000000000011',
    'property-race-ceiling-670', 'Property race capacity ceiling',
    'Ouarzazate', 'MA', 'Africa/Casablanca', 9999, 'onboarding',
    '2026-08-29 00:00:00+00'
  ),
  (
    '67000000-0000-4000-8000-000000000103',
    '67000000-0000-4000-8000-000000000101',
    '67000000-0000-4000-8000-000000000102',
    'property-race-control-670', 'Property race Control original',
    'Ouarzazate', 'MA', 'Africa/Casablanca', 2, 'onboarding',
    '2026-08-29 00:00:00+00'
  );

insert into public.unit_categories (
  id, organization_id, property_id, onboarding_id, external_key, display_name,
  declared_unit_count, sort_order, lifecycle_status
) values
  (
    '67000000-0000-4000-8000-000000000004',
    '67000000-0000-4000-8000-000000000001',
    '67000000-0000-4000-8000-000000000003',
    '67000000-0000-4000-8000-000000000002',
    'rooms', 'Rooms', 1, 10, 'active'
  ),
  (
    '67000000-0000-4000-8000-000000000006',
    '67000000-0000-4000-8000-000000000010',
    '67000000-0000-4000-8000-000000000005',
    '67000000-0000-4000-8000-000000000011',
    'rooms', 'Rooms', 9999, 10, 'active'
  ),
  (
    '67000000-0000-4000-8000-000000000104',
    '67000000-0000-4000-8000-000000000101',
    '67000000-0000-4000-8000-000000000103',
    '67000000-0000-4000-8000-000000000102',
    'rooms', 'Rooms', 2, 10, 'active'
  );

insert into public.units (
  organization_id, property_id, onboarding_id, unit_category_id,
  external_key, display_label, lifecycle_status
)
values (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000003',
  '67000000-0000-4000-8000-000000000002',
  '67000000-0000-4000-8000-000000000004',
  'room-0001', 'Room 1', 'active'
);

insert into public.units (
  organization_id, property_id, onboarding_id, unit_category_id,
  external_key, display_label, lifecycle_status
)
select
  '67000000-0000-4000-8000-000000000010'::uuid,
  '67000000-0000-4000-8000-000000000005'::uuid,
  '67000000-0000-4000-8000-000000000011'::uuid,
  '67000000-0000-4000-8000-000000000006'::uuid,
  'near-unit-' || lpad(unit_number::text, 4, '0'),
  'Near Unit ' || lpad(unit_number::text, 4, '0'),
  'active'
from generate_series(1, 9999) as unit_number;

insert into public.organization_roles (
  id, organization_id, external_key, display_name, is_privileged, lifecycle_status
) values
(
  '67000000-0000-4000-8000-000000000007',
  '67000000-0000-4000-8000-000000000001',
  'owner', 'Owner', true, 'active'
),
(
  '67000000-0000-4000-8000-000000000012',
  '67000000-0000-4000-8000-000000000010',
  'owner', 'Owner', true, 'active'
);
insert into public.organization_role_permissions (organization_id, role_id, permission_key)
values
(
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000007',
  'inventory.read'
),
(
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000012',
  'inventory.read'
);
insert into public.organization_memberships (
  organization_id, user_id, role_id, membership_status
) values
(
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000201',
  '67000000-0000-4000-8000-000000000007',
  'active'
),
(
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000202',
  '67000000-0000-4000-8000-000000000012',
  'active'
);
insert into public.property_assignments (organization_id, property_id, user_id)
values
  (
    '67000000-0000-4000-8000-000000000001',
    '67000000-0000-4000-8000-000000000003',
    '67000000-0000-4000-8000-000000000201'
  ),
  (
    '67000000-0000-4000-8000-000000000010',
    '67000000-0000-4000-8000-000000000005',
    '67000000-0000-4000-8000-000000000202'
  );

insert into app_private.unit_operational_statuses (
  organization_id, property_id, unit_id, operational_status, changed_by_user_id
)
select
  unit.organization_id,
  unit.property_id,
  unit.id,
  'ready',
  case
    when unit.organization_id = '67000000-0000-4000-8000-000000000010'::uuid
      then '67000000-0000-4000-8000-000000000202'::uuid
    else '67000000-0000-4000-8000-000000000201'::uuid
  end
from public.units as unit
where unit.organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);

update public.organization_onboardings
set confirmation_status = 'confirmed_by_customer',
    confirmed_at = statement_timestamp(),
    confirmed_by_user_id = case
      when organization_id = '67000000-0000-4000-8000-000000000010'::uuid
        then '67000000-0000-4000-8000-000000000202'::uuid
      else '67000000-0000-4000-8000-000000000201'::uuid
    end,
    confirmation_reference = 'disposable-property-race-confirmed-670'
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);

update public.organizations
set lifecycle_status = 'active'
where id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
update public.properties
set lifecycle_status = 'active'
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);

set constraints all immediate;
commit;

select 'PASS 047_property_changes_concurrency.setup' as result;
