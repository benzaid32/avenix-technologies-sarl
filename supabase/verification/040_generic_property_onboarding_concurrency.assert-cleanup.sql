-- Assert all public-RPC races, then restore the exact disposable baseline.
-- Cleanup commits before any assertion error is raised so failed evidence does
-- not strand synthetic identities or customer shells.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '5s';
set local search_path = '';

create temporary table avenix_generic_property_race_result (
  passed boolean not null,
  details jsonb not null
) on commit preserve rows;

insert into avenix_generic_property_race_result (passed, details)
select
  (
    (select count(*) from public.avenix_generic_property_race_evidence) = 6
    and not exists (
      select 1
      from public.avenix_generic_property_race_evidence as evidence
      where not evidence.session_a_ready
        or evidence.session_a_pid is null
        or not evidence.b_done
        or not evidence.b_wait_observed
        or evidence.b_elapsed_ms not between 1500 and 15000
    )
    and (select count(*)
         from public.avenix_generic_property_race_evidence
         where phase_key = 'normalized_duplicate'
           and a_status = 'created'
           and b_status is null
           and b_sqlstate = '23505') = 1
    and (select count(*)
         from public.avenix_generic_property_race_evidence
         where phase_key = 'same_request_replay'
           and a_status = 'created'
           and b_status = 'existing'
           and b_sqlstate is null
           and b_organization_id = a_organization_id
           and b_property_id = a_property_id) = 1
    and (select count(*)
         from public.avenix_generic_property_race_evidence
         where phase_key = 'same_request_conflict'
           and a_status = 'created'
           and b_status is null
           and b_sqlstate = '22000') = 1
    and (select count(*)
         from public.avenix_generic_property_race_evidence
         where phase_key in ('owner_different_email', 'owner_same_email')
           and a_status = 'received'
           and b_status is null
           and b_sqlstate = '55000') = 2
    and (select count(*)
         from public.avenix_generic_property_race_evidence
         where phase_key = 'quota_boundary'
           and a_status = 'created'
           and b_status is null
           and b_sqlstate = '42901') = 1
    and (select count(*)
         from app_private.control_property_create_receipts
         where actor_user_id = '68000000-0000-4000-8000-000000000001'
           and occurred_at >= statement_timestamp() - interval '24 hours') = 25
    and (select count(distinct organization_id)
         from app_private.control_property_create_receipts
         where actor_user_id = '68000000-0000-4000-8000-000000000001') = 25
    and (select count(distinct property_id)
         from app_private.control_property_create_receipts
         where actor_user_id = '68000000-0000-4000-8000-000000000001') = 25
    and (select count(*)
         from app_private.control_owner_access_receipts
         where actor_user_id = '68000000-0000-4000-8000-000000000001') = 2
    and (select count(*)
         from app_private.access_invitations
         where created_request_id in (
           '68000000-0000-4000-8000-000000000401'::uuid,
           '68000000-0000-4000-8000-000000000501'::uuid
         )
           and invitation_status = 'pending') = 2
    and not exists (
      select 1
      from app_private.control_property_create_receipts
      where request_id in (
        '68000000-0000-4000-8000-000000000102'::uuid,
        '68000000-0000-4001-8000-000000000026'::uuid
      )
    )
    and not exists (
      select 1
      from app_private.control_owner_access_receipts
      where request_id in (
        '68000000-0000-4000-8000-000000000402'::uuid,
        '68000000-0000-4000-8000-000000000502'::uuid
      )
    )
    and (select count(*)
         from app_private.control_platform_audit_events
         where actor_user_id = '68000000-0000-4000-8000-000000000001'
           and action = 'control.property_shell.create'
           and outcome = 'succeeded') = 25
    and (select count(*)
         from app_private.control_platform_audit_events
         where actor_user_id = '68000000-0000-4000-8000-000000000001'
           and action = 'control.initial_owner.prepare'
           and outcome = 'succeeded') = 2
  ),
  (
    select jsonb_build_object(
      'phases', jsonb_agg(to_jsonb(evidence) order by evidence.phase_order),
      'property_receipts', (
        select count(*)
        from app_private.control_property_create_receipts
        where actor_user_id = '68000000-0000-4000-8000-000000000001'
      ),
      'owner_receipts', (
        select count(*)
        from app_private.control_owner_access_receipts
        where actor_user_id = '68000000-0000-4000-8000-000000000001'
      )
    )
    from public.avenix_generic_property_race_evidence as evidence
  );

create temporary table avenix_generic_property_race_organizations (
  organization_id uuid primary key
) on commit drop;

insert into avenix_generic_property_race_organizations (organization_id)
select distinct receipt.organization_id
from app_private.control_property_create_receipts as receipt
where receipt.actor_user_id = '68000000-0000-4000-8000-000000000001';

alter table app_private.control_property_create_receipts
  disable trigger control_property_create_receipts_append_only;
alter table app_private.control_owner_access_receipts
  disable trigger control_owner_access_receipts_append_only;
alter table app_private.control_platform_audit_events
  disable trigger control_platform_audit_events_append_only;
alter table app_private.audit_events
  disable trigger audit_events_prevent_update_delete;

delete from app_private.control_owner_access_receipts
where actor_user_id = '68000000-0000-4000-8000-000000000001';

delete from app_private.control_platform_audit_events
where actor_user_id = '68000000-0000-4000-8000-000000000001';

delete from app_private.audit_events
where actor_user_id = '68000000-0000-4000-8000-000000000001';

delete from app_private.control_property_create_receipts
where actor_user_id = '68000000-0000-4000-8000-000000000001';

delete from app_private.initial_owner_capabilities as capability
using avenix_generic_property_race_organizations as fixture
where capability.organization_id = fixture.organization_id;

delete from app_private.access_invitations
where created_request_id in (
  '68000000-0000-4000-8000-000000000401'::uuid,
  '68000000-0000-4000-8000-000000000402'::uuid,
  '68000000-0000-4000-8000-000000000501'::uuid,
  '68000000-0000-4000-8000-000000000502'::uuid
);

delete from public.organization_role_permissions as permission
using avenix_generic_property_race_organizations as fixture
where permission.organization_id = fixture.organization_id;

delete from public.organization_roles as role
using avenix_generic_property_race_organizations as fixture
where role.organization_id = fixture.organization_id;

delete from public.unit_categories as category
using avenix_generic_property_race_organizations as fixture
where category.organization_id = fixture.organization_id;

delete from public.properties as property
using avenix_generic_property_race_organizations as fixture
where property.organization_id = fixture.organization_id;

delete from public.organization_onboardings as onboarding
using avenix_generic_property_race_organizations as fixture
where onboarding.organization_id = fixture.organization_id;

delete from public.organizations as organization
using avenix_generic_property_race_organizations as fixture
where organization.id = fixture.organization_id;

update app_private.control_property_onboarding_release
set property_creation_enabled = false,
    authority_reference = null,
    enabled_at = null
where singleton;

delete from app_private.control_platform_owners
where user_id = '68000000-0000-4000-8000-000000000001';

delete from auth.users
where id = '68000000-0000-4000-8000-000000000001';

alter table app_private.control_property_create_receipts
  enable trigger control_property_create_receipts_append_only;
alter table app_private.control_owner_access_receipts
  enable trigger control_owner_access_receipts_append_only;
alter table app_private.control_platform_audit_events
  enable trigger control_platform_audit_events_append_only;
alter table app_private.audit_events
  enable trigger audit_events_prevent_update_delete;

drop function app_private.wait_for_generic_property_race_lock(integer,text);
drop function app_private.wait_for_generic_property_race_phase(text);
drop table public.avenix_generic_property_race_evidence;

do $cleanup_postcondition$
begin
  if exists (
      select 1 from auth.users
      where id = '68000000-0000-4000-8000-000000000001'
    )
    or exists (
      select 1 from app_private.control_platform_owners
      where user_id = '68000000-0000-4000-8000-000000000001'
    )
    or exists (
      select 1 from app_private.control_property_create_receipts
      where actor_user_id = '68000000-0000-4000-8000-000000000001'
    )
    or exists (
      select 1 from app_private.control_owner_access_receipts
      where actor_user_id = '68000000-0000-4000-8000-000000000001'
    )
    or exists (
      select 1 from app_private.control_platform_audit_events
      where actor_user_id = '68000000-0000-4000-8000-000000000001'
    )
    or (select count(*)
        from app_private.control_property_onboarding_release
        where singleton
          and not property_creation_enabled
          and authority_reference is null
          and enabled_at is null) <> 1 then
    raise exception 'Disposable generic-property race cleanup was incomplete';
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
  from pg_temp.avenix_generic_property_race_result as result;

  if not verification_passed then
    raise exception 'Generic-property concurrency evidence failed after cleanup: %',
      verification_details;
  end if;
end;
$raise_after_cleanup$;

select 'PASS 040_generic_property_onboarding_concurrency.assert-cleanup' as result;
