-- Run after both concurrent sessions finish. It validates every winner/loser,
-- then removes only the reserved disposable fixture. Cleanup temporarily
-- disables exact append-only triggers inside one transaction; any failure rolls
-- the trigger state and deletion back together. Never run this on production.
\set ON_ERROR_STOP on
begin;
set local statement_timeout = '30s';
set local lock_timeout = '5s';

do $assert$
declare
  expected_reservation_id uuid;
begin
  if not exists (
    select 1
    from public.organizations
    where id = '42000000-0000-4000-8000-000000000001'
      and external_key = 'concurrency-only-pms-tenant'
  ) then
    raise exception 'Reserved cleanup target identity does not match';
  end if;

  select (ledger.response_body ->> 'id')::uuid
    into strict expected_reservation_id
  from app_private.pms_command_ledger as ledger
  where ledger.organization_id = '42000000-0000-4000-8000-000000000001'
    and ledger.actor_user_id = '42000000-0000-4000-8000-000000000201'
    and ledger.request_id = '42000000-0000-4000-8000-000000000101'
    and ledger.command_name = 'pms.reservation.create';

  if (
    select count(*)
    from app_private.room_allocations as allocation
    where allocation.organization_id = '42000000-0000-4000-8000-000000000001'
      and allocation.id = expected_reservation_id
      and allocation.allocation_kind = 'reservation'
  ) <> 1 or (
    select count(*)
    from app_private.pms_command_ledger as ledger
    where ledger.organization_id = '42000000-0000-4000-8000-000000000001'
      and ledger.actor_user_id = '42000000-0000-4000-8000-000000000201'
      and ledger.request_id = '42000000-0000-4000-8000-000000000101'
  ) <> 1 or (
    select count(*)
    from app_private.pms_business_events as event
    where event.organization_id = '42000000-0000-4000-8000-000000000001'
      and event.request_id = '42000000-0000-4000-8000-000000000101'
      and event.event_type = 'pms.reservation.created'
  ) <> 1 then
    raise exception 'Concurrent exact replay created duplicate allocation, receipt, or event';
  end if;

  if (
    select count(*)
    from app_private.reservation_occupants as occupant
    where occupant.organization_id = '42000000-0000-4000-8000-000000000001'
      and occupant.reservation_id = expected_reservation_id
  ) <> 2 or (
    select count(*)
    from app_private.reservation_occupants as occupant
    where occupant.organization_id = '42000000-0000-4000-8000-000000000001'
      and occupant.reservation_id = expected_reservation_id
      and occupant.is_primary
  ) <> 1 or not exists (
    select 1
    from app_private.reservation_occupants as occupant
    where occupant.organization_id = '42000000-0000-4000-8000-000000000001'
      and occupant.reservation_id = expected_reservation_id
      and occupant.created_by_user_id = '42000000-0000-4000-8000-000000000202'
      and occupant.is_primary
  ) or (
    select count(*)
    from app_private.pms_business_events as event
    where event.organization_id = '42000000-0000-4000-8000-000000000001'
      and event.request_id = '42000000-0000-4000-8000-000000000103'
      and event.event_type = 'pms.occupant.primary_demoted'
      and event.actor_user_id = '42000000-0000-4000-8000-000000000202'
  ) <> 1 then
    raise exception 'Concurrent primary changes did not serialize to one primary plus one demotion event';
  end if;

  if not exists (
    select 1
    from app_private.room_allocations as allocation
    where allocation.organization_id = '42000000-0000-4000-8000-000000000001'
      and allocation.id = expected_reservation_id
      and allocation.unit_id = '42000000-0000-4000-8000-000000000006'
      and allocation.starts_on = date '2040-01-11'
      and allocation.ends_on = date '2040-01-16'
      and allocation.version = 2
  ) or (
    select count(*)
    from app_private.pms_command_ledger as ledger
    where ledger.organization_id = '42000000-0000-4000-8000-000000000001'
      and ledger.request_id = '42000000-0000-4000-8000-000000000104'
  ) <> 1 or exists (
    select 1
    from app_private.pms_command_ledger as ledger
    where ledger.organization_id = '42000000-0000-4000-8000-000000000001'
      and ledger.request_id = '42000000-0000-4000-8000-000000000105'
  ) then
    raise exception 'Concurrent optimistic update did not leave exactly A as version-2 winner';
  end if;

  if (
    select count(*)
    from app_private.room_allocations as allocation
    where allocation.organization_id = '42000000-0000-4000-8000-000000000001'
      and allocation.unit_id = '42000000-0000-4000-8000-000000000005'
      and allocation.allocation_status in ('confirmed', 'checked_in', 'blocked')
      and allocation.occupied_dates
        && daterange(date '2040-02-12', date '2040-02-14', '[)')
  ) <> 1 or exists (
    select 1
    from app_private.pms_command_ledger as ledger
    where ledger.organization_id = '42000000-0000-4000-8000-000000000001'
      and ledger.request_id = '42000000-0000-4000-8000-000000000107'
  ) then
    raise exception 'Concurrent overlap did not keep only A reservation as the active winner';
  end if;

  if (
    select count(*)
    from app_private.pms_concurrency_evidence as evidence
    where (evidence.race_key, evidence.observed_outcome) in (
      ('race_1_exact_replay', 'exact_replay'),
      ('race_2_primary', 'primary_serialized'),
      ('race_3_stale_version', 'serialization_failure'),
      ('race_4_exclusion', 'exclusion_violation')
    )
  ) <> 4 or exists (
    select 1
    from app_private.pms_concurrency_evidence as evidence
    where evidence.waited_milliseconds < 2500
      or evidence.waited_milliseconds > 20000
  ) then
    raise exception 'Concurrency gates lack measurable 2.5s-20s lock-wait evidence for all four races';
  end if;

  if exists (
    select 1
    from app_private.room_allocations as allocation
    left join public.organization_memberships as membership
      on membership.organization_id = allocation.organization_id
     and membership.user_id = allocation.created_by_user_id
    where allocation.organization_id = '42000000-0000-4000-8000-000000000001'
      and membership.user_id is null
  ) or exists (
    select 1
    from app_private.pms_business_events as event
    left join public.organization_memberships as membership
      on membership.organization_id = event.organization_id
     and membership.user_id = event.actor_user_id
    where event.organization_id = '42000000-0000-4000-8000-000000000001'
      and membership.user_id is null
  ) then
    raise exception 'Concurrency evidence contains a non-member actor';
  end if;
end;
$assert$;

drop table app_private.pms_concurrency_evidence;
drop function app_private.pms_wait_for_concurrency_gate(text, bigint);

-- Exact, transactional teardown of the reserved disposable tenant.
alter table app_private.audit_events disable trigger audit_events_prevent_update_delete;
alter table app_private.audit_events disable trigger audit_events_prevent_truncate;
alter table app_private.pms_business_events disable trigger pms_business_events_prevent_update_delete;
alter table app_private.pms_business_events disable trigger pms_business_events_prevent_truncate;
alter table app_private.pms_command_ledger disable trigger pms_command_ledger_prevent_update_delete;
alter table app_private.pms_command_ledger disable trigger pms_command_ledger_prevent_truncate;

delete from app_private.audit_events
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from app_private.pms_business_events
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from app_private.pms_command_ledger
where organization_id = '42000000-0000-4000-8000-000000000001';

alter table app_private.audit_events enable trigger audit_events_prevent_update_delete;
alter table app_private.audit_events enable trigger audit_events_prevent_truncate;
alter table app_private.pms_business_events enable trigger pms_business_events_prevent_update_delete;
alter table app_private.pms_business_events enable trigger pms_business_events_prevent_truncate;
alter table app_private.pms_command_ledger enable trigger pms_command_ledger_prevent_update_delete;
alter table app_private.pms_command_ledger enable trigger pms_command_ledger_prevent_truncate;

delete from app_private.reservation_occupants
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from app_private.room_allocations
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from app_private.unit_operational_statuses
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.property_assignments
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.units
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.unit_categories
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.properties
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.organization_onboardings
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.organization_role_permissions
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.organization_memberships
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.organization_roles
where organization_id = '42000000-0000-4000-8000-000000000001';
delete from public.organizations
where id = '42000000-0000-4000-8000-000000000001'
  and external_key = 'concurrency-only-pms-tenant';
delete from auth.users
where id in (
  '42000000-0000-4000-8000-000000000201',
  '42000000-0000-4000-8000-000000000202',
  '42000000-0000-4000-8000-000000000203'
);

do $local_vault_cleanup$
begin
  if to_regclass('vault.decrypted_secrets') is not null
    and obj_description(to_regclass('vault.decrypted_secrets'), 'pg_class')
      = 'AVENIX DISPOSABLE CORE CONCURRENCY VAULT SHIM' then
    execute 'drop table vault.decrypted_secrets';
    execute 'drop schema vault';
  end if;
end;
$local_vault_cleanup$;

do $post_cleanup$
begin
  if exists (
    select 1
    from public.organizations
    where id = '42000000-0000-4000-8000-000000000001'
  ) or exists (
    select 1
    from auth.users
    where id in (
      '42000000-0000-4000-8000-000000000201',
      '42000000-0000-4000-8000-000000000202',
      '42000000-0000-4000-8000-000000000203'
    )
  ) or exists (
    select 1
    from pg_catalog.pg_trigger as trigger_record
    where trigger_record.tgname in (
      'audit_events_prevent_update_delete',
      'audit_events_prevent_truncate',
      'pms_business_events_prevent_update_delete',
      'pms_business_events_prevent_truncate',
      'pms_command_ledger_prevent_update_delete',
      'pms_command_ledger_prevent_truncate'
    )
      and trigger_record.tgenabled = 'D'
  ) or to_regclass('app_private.pms_concurrency_evidence') is not null
    or to_regprocedure('app_private.pms_wait_for_concurrency_gate(text,bigint)') is not null
    or (
      to_regclass('vault.decrypted_secrets') is not null
      and obj_description(to_regclass('vault.decrypted_secrets'), 'pg_class')
        = 'AVENIX DISPOSABLE CORE CONCURRENCY VAULT SHIM'
  ) then
    raise exception 'Concurrency cleanup was incomplete or left an immutable trigger disabled';
  end if;
end;
$post_cleanup$;

commit;
