-- Committed authenticated-role regression for proposal 006.
-- Proves that the SECURITY DEFINER tenant-shell command remains authorized when
-- migration-001 deferred inventory triggers fire at COMMIT. This test commits
-- real fixture state, verifies it, and then removes only its fixed UUID/key set.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

insert into auth.users (id, email)
values
  ('64000000-0000-4000-8000-000000000001', 'commit-requester-640@example.invalid'),
  ('64000000-0000-4000-8000-000000000002', 'commit-reviewer-640@example.invalid'),
  ('64000000-0000-4000-8000-000000000003', 'commit-executor-640@example.invalid');

insert into app_private.control_operator_principals (
  user_id, operator_role, principal_status, authority_reference, expires_at
)
values
  ('64000000-0000-4000-8000-000000000001', 'requester', 'active', 'test:authenticated-commit:requester', statement_timestamp() + interval '1 day'),
  ('64000000-0000-4000-8000-000000000002', 'reviewer', 'active', 'test:authenticated-commit:reviewer', statement_timestamp() + interval '1 day'),
  ('64000000-0000-4000-8000-000000000003', 'executor', 'active', 'test:authenticated-commit:executor', statement_timestamp() + interval '1 day');
commit;

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '64000000-0000-4000-8000-000000000001',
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

select case_id::text as committed_case_id
from public.control_create_onboarding_draft(
  '64000000-0000-4000-8000-000000000010',
  'customer',
  'test-authenticated-commit-org-640',
  'Authenticated commit organization',
  'test-authenticated-commit-property-640',
  'Authenticated commit property',
  'Ouarzazate',
  'MA',
  'Africa/Casablanca',
  3,
  '[
    {"external_key":"room","display_name":"Room","declared_unit_count":2},
    {"external_key":"suite","display_name":"Suite","declared_unit_count":1}
  ]'::jsonb,
  'test:evidence:authenticated-commit-640',
  current_date,
  '64000000-0000-4000-8000-000000000002',
  '64000000-0000-4000-8000-000000000003'
)
\gset

select * from public.control_submit_onboarding_case(
  :'committed_case_id'::uuid,
  1,
  'ready_for_independent_review',
  '64000000-0000-4000-8000-000000000011'
);
commit;

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '64000000-0000-4000-8000-000000000002',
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
  :'committed_case_id'::uuid,
  2,
  'approve',
  'verified_facts_approved',
  '64000000-0000-4000-8000-000000000012'
);
commit;

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '64000000-0000-4000-8000-000000000003',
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

select organization_id::text as committed_organization_id,
       property_id::text as committed_property_id
from public.control_execute_tenant_shell(
  :'committed_case_id'::uuid,
  3,
  'approved_shell_execution',
  '64000000-0000-4000-8000-000000000013'
)
\gset

-- Deliberately do not RESET ROLE: the deferred inventory triggers fire here
-- under the authenticated outer role.
commit;

begin;
set local transaction read only;
set local statement_timeout = '20s';
set local search_path = '';
select set_config('avenix_test.committed_case_id', :'committed_case_id', true);
select set_config('avenix_test.committed_organization_id', :'committed_organization_id', true);
select set_config('avenix_test.committed_property_id', :'committed_property_id', true);

do $assert_committed$
begin
  if (select count(*)
      from app_private.control_onboarding_cases as onboarding_case
      where onboarding_case.id = current_setting('avenix_test.committed_case_id')::uuid
        and onboarding_case.case_state = 'shell_created'
        and onboarding_case.version = 4
        and onboarding_case.organization_id = current_setting('avenix_test.committed_organization_id')::uuid
        and onboarding_case.property_id = current_setting('avenix_test.committed_property_id')::uuid) <> 1
    or (select count(*)
        from public.properties as property
        where property.id = current_setting('avenix_test.committed_property_id')::uuid
          and property.organization_id = current_setting('avenix_test.committed_organization_id')::uuid
          and property.declared_unit_count = 3) <> 1
    or (select coalesce(sum(category.declared_unit_count), 0)
        from public.unit_categories as category
        where category.organization_id = current_setting('avenix_test.committed_organization_id')::uuid
          and category.property_id = current_setting('avenix_test.committed_property_id')::uuid) <> 3 then
    raise exception 'Authenticated tenant-shell execution did not survive COMMIT';
  end if;
end;
$assert_committed$;
commit;

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

alter table app_private.control_onboarding_category_declarations
  disable trigger control_category_declarations_append_only;
alter table app_private.control_case_approvals
  disable trigger control_case_approvals_append_only;
alter table app_private.control_command_receipts
  disable trigger control_command_receipts_append_only;
alter table app_private.control_audit_events
  disable trigger control_audit_events_append_only;

delete from app_private.control_audit_events
where actor_user_id in (
  '64000000-0000-4000-8000-000000000001',
  '64000000-0000-4000-8000-000000000002',
  '64000000-0000-4000-8000-000000000003'
);
delete from app_private.control_command_receipts
where request_id in (
  '64000000-0000-4000-8000-000000000010',
  '64000000-0000-4000-8000-000000000011',
  '64000000-0000-4000-8000-000000000012',
  '64000000-0000-4000-8000-000000000013'
);
delete from app_private.control_case_approvals
where case_id = :'committed_case_id'::uuid;
delete from app_private.control_onboarding_category_declarations
where case_id = :'committed_case_id'::uuid;
delete from app_private.control_onboarding_cases
where id = :'committed_case_id'::uuid;

alter table app_private.control_audit_events
  enable trigger control_audit_events_append_only;
alter table app_private.control_command_receipts
  enable trigger control_command_receipts_append_only;
alter table app_private.control_case_approvals
  enable trigger control_case_approvals_append_only;
alter table app_private.control_onboarding_category_declarations
  enable trigger control_category_declarations_append_only;

delete from app_private.control_initial_owner_issuance_counters
where organization_id = :'committed_organization_id'::uuid;
delete from app_private.initial_owner_capabilities
where organization_id = :'committed_organization_id'::uuid;
delete from public.organization_role_permissions
where organization_id = :'committed_organization_id'::uuid;
delete from public.organization_roles
where organization_id = :'committed_organization_id'::uuid;
delete from public.unit_categories
where organization_id = :'committed_organization_id'::uuid;
delete from public.properties
where organization_id = :'committed_organization_id'::uuid;
delete from public.organization_onboardings
where organization_id = :'committed_organization_id'::uuid;
delete from public.organizations
where id = :'committed_organization_id'::uuid;

delete from app_private.control_operator_principals
where user_id in (
  '64000000-0000-4000-8000-000000000001',
  '64000000-0000-4000-8000-000000000002',
  '64000000-0000-4000-8000-000000000003'
);
delete from auth.users
where id in (
  '64000000-0000-4000-8000-000000000001',
  '64000000-0000-4000-8000-000000000002',
  '64000000-0000-4000-8000-000000000003'
);
commit;

select 'PASS 024_control_plane_authenticated_commit.write-test' as result;
