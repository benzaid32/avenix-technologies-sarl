-- Assert all four public-RPC races, then restore the exact disposable baseline.
-- Cleanup commits before a failed verdict is raised so fixtures are not stranded.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '180s';
set local lock_timeout = '10s';
set local search_path = '';

create temporary table avenix_property_change_race_result (
  passed boolean not null,
  details jsonb not null
) on commit preserve rows;

insert into avenix_property_change_race_result (passed, details)
select
  (
    (select count(*) from public.avenix_property_change_race_evidence) = 4
    and not exists (
      select 1
      from public.avenix_property_change_race_evidence as evidence
      where not evidence.session_a_ready
        or evidence.session_a_pid is null
        or not evidence.b_done
        or not evidence.b_wait_observed
        or evidence.b_elapsed_ms not between 1500 and 15000
    )
    and (select count(*)
         from public.avenix_property_change_race_evidence
         where phase_key = 'same_request_replay'
           and a_status = 'success'
           and b_status = 'success'
           and b_sqlstate is null) = 1
    and (select count(*)
         from public.avenix_property_change_race_evidence
         where phase_key = 'duplicate_label'
           and a_status = 'success'
           and b_status is null
           and b_sqlstate = '23505') = 1
    and (select count(*)
         from public.avenix_property_change_race_evidence
         where phase_key = 'capacity_ceiling'
           and a_status = 'success'
           and b_status is null
           and b_sqlstate = '22023') = 1
    and (select count(*)
         from public.avenix_property_change_race_evidence
         where phase_key = 'control_stale_correction'
           and a_status = 'updated'
           and b_status is null
           and b_sqlstate = '40001') = 1
    and (select declared_unit_count from public.properties
         where id = '67000000-0000-4000-8000-000000000003') = 3
    and (select count(*) from public.units
         where property_id = '67000000-0000-4000-8000-000000000003') = 3
    and (select declared_unit_count from public.unit_categories
         where id = '67000000-0000-4000-8000-000000000004') = 3
    and (select count(*) from app_private.unit_operational_statuses
         where property_id = '67000000-0000-4000-8000-000000000003'
           and operational_status = 'inspection_required') = 2
    and (select count(*) from app_private.property_capacity_change_receipts
         where property_id = '67000000-0000-4000-8000-000000000003') = 2
    and (select count(*) from app_private.property_capacity_change_receipts
         where request_id = '67000000-0000-4000-8000-000000000301') = 1
    and not exists (
      select 1 from app_private.property_capacity_change_receipts
      where request_id = '67000000-0000-4000-8000-000000000303'
    )
    and (select count(*) from app_private.audit_events
         where property_id = '67000000-0000-4000-8000-000000000003'
           and action = 'inventory.capacity.expand') = 2
    and (select declared_unit_count from public.properties
         where id = '67000000-0000-4000-8000-000000000005') = 10000
    and (select count(*) from public.units
         where property_id = '67000000-0000-4000-8000-000000000005') = 10000
    and (select declared_unit_count from public.unit_categories
         where id = '67000000-0000-4000-8000-000000000006') = 10000
    and (select count(*) from app_private.unit_operational_statuses
         where property_id = '67000000-0000-4000-8000-000000000005') = 10000
    and (select count(*) from app_private.property_capacity_change_receipts
         where property_id = '67000000-0000-4000-8000-000000000005'
           and request_id = '67000000-0000-4000-8000-000000000304') = 1
    and not exists (
      select 1 from app_private.property_capacity_change_receipts
      where request_id = '67000000-0000-4000-8000-000000000305'
    )
    and not exists (
      select 1
      from public.units as unit
      left join app_private.unit_operational_statuses as unit_status
        on unit_status.organization_id = unit.organization_id
       and unit_status.property_id = unit.property_id
       and unit_status.unit_id = unit.id
      where unit.organization_id = '67000000-0000-4000-8000-000000000001'
        and unit.property_id = '67000000-0000-4000-8000-000000000003'
        and unit_status.unit_id is null
    )
    and (select display_name from public.organizations
         where id = '67000000-0000-4000-8000-000000000101')
          = 'Property race Control winner'
    and (select display_name from public.properties
         where id = '67000000-0000-4000-8000-000000000103')
          = 'Property race Control winner'
    and (select declared_unit_count from public.properties
         where id = '67000000-0000-4000-8000-000000000103') = 3
    and (select declared_unit_count from public.unit_categories
         where id = '67000000-0000-4000-8000-000000000104') = 3
    and (select count(*) from app_private.control_property_profile_change_receipts
         where property_id = '67000000-0000-4000-8000-000000000103'
           and request_id = '67000000-0000-4000-8000-000000000401') = 1
    and not exists (
      select 1 from app_private.control_property_profile_change_receipts
      where request_id = '67000000-0000-4000-8000-000000000402'
    )
    and (select count(*) from app_private.control_platform_audit_events
         where property_id = '67000000-0000-4000-8000-000000000103'
           and action = 'control.property_profile.correct'
           and request_id = '67000000-0000-4000-8000-000000000401') = 1
  ),
  jsonb_build_object(
    'phases', (
      select jsonb_agg(to_jsonb(evidence) order by evidence.phase_order)
      from public.avenix_property_change_race_evidence as evidence
    ),
    'standard_total', (
      select declared_unit_count from public.properties
      where id = '67000000-0000-4000-8000-000000000003'
    ),
    'ceiling_total', (
      select declared_unit_count from public.properties
      where id = '67000000-0000-4000-8000-000000000005'
    ),
    'control_total', (
      select declared_unit_count from public.properties
      where id = '67000000-0000-4000-8000-000000000103'
    )
  );

alter table app_private.control_property_profile_change_receipts
  disable trigger control_property_profile_change_receipts_append_only;
alter table app_private.property_capacity_change_receipts
  disable trigger property_capacity_change_receipts_append_only;
alter table app_private.control_platform_audit_events
  disable trigger control_platform_audit_events_append_only;
alter table app_private.audit_events
  disable trigger audit_events_prevent_update_delete;

delete from app_private.control_property_profile_change_receipts
where property_id = '67000000-0000-4000-8000-000000000103';
delete from app_private.property_capacity_change_receipts
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from app_private.control_platform_audit_events
where property_id = '67000000-0000-4000-8000-000000000103';
delete from app_private.audit_events
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000101'
);

alter table app_private.control_property_profile_change_receipts
  enable trigger control_property_profile_change_receipts_append_only;
alter table app_private.property_capacity_change_receipts
  enable trigger property_capacity_change_receipts_append_only;
alter table app_private.control_platform_audit_events
  enable trigger control_platform_audit_events_append_only;
alter table app_private.audit_events
  enable trigger audit_events_prevent_update_delete;

delete from app_private.unit_operational_statuses
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from public.property_assignments
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from public.units
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from public.unit_categories
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000101'
);
delete from public.properties
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000101'
);
delete from public.organization_onboardings
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000101'
);
delete from public.organization_role_permissions
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from public.organization_memberships
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from public.organization_roles
where organization_id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010'
);
delete from public.organizations
where id in (
  '67000000-0000-4000-8000-000000000001',
  '67000000-0000-4000-8000-000000000010',
  '67000000-0000-4000-8000-000000000101'
);
delete from auth.users
where id in (
  '67000000-0000-4000-8000-000000000201',
  '67000000-0000-4000-8000-000000000202'
);

drop function app_private.wait_for_property_change_race_lock(integer,text);
drop function app_private.wait_for_property_change_race_phase(text);
drop table public.avenix_property_change_race_evidence;
drop table app_private.unit_operational_statuses;

do $cleanup_postcondition$
begin
  if exists (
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
    )
    or to_regclass('public.avenix_property_change_race_evidence') is not null
    or to_regclass('app_private.unit_operational_statuses') is not null
    or to_regprocedure('app_private.wait_for_property_change_race_lock(integer,text)') is not null
    or to_regprocedure('app_private.wait_for_property_change_race_phase(text)') is not null
    or exists (
      select 1
      from pg_catalog.pg_trigger as trigger_record
      where trigger_record.tgname in (
        'control_property_profile_change_receipts_append_only',
        'property_capacity_change_receipts_append_only',
        'control_platform_audit_events_append_only',
        'audit_events_prevent_update_delete'
      )
        and trigger_record.tgenabled = 'D'
    ) then
    raise exception 'Property-change concurrency cleanup was incomplete';
  end if;
end;
$cleanup_postcondition$;

commit;

do $raise_after_cleanup$
declare
  verification_passed boolean;
  verification_details jsonb;
begin
  select result.passed, result.details
    into strict verification_passed, verification_details
  from pg_temp.avenix_property_change_race_result as result;

  if not verification_passed then
    raise exception 'Property-change concurrency evidence failed after cleanup: %',
      verification_details;
  end if;
end;
$raise_after_cleanup$;

select 'PASS 050_property_changes_concurrency.assert-cleanup' as result;
