-- Run only after sessions 020 and 021 finish. This asserts measurable lock
-- waits and the surviving serialized state, then removes the exact reserved
-- synthetic fixture. Never run this against production.
\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '5s';
set local search_path = '';

do $assert_races$
declare
  evidence public.avenix_control_concurrency_evidence%rowtype;
begin
  select candidate.* into strict evidence
  from public.avenix_control_concurrency_evidence as candidate
  where candidate.fixture_id;

  if evidence.session_a_pid is null
    or not evidence.exact_advisory_wait_observed
    or not evidence.exact_replay_stable
    or evidence.exact_wait_ms not between 2500 and 20000
    or not evidence.stale_row_wait_observed
    or not evidence.stale_rejected
    or evidence.stale_sqlstate <> '40001'
    or evidence.stale_wait_ms not between 2500 and 20000 then
    raise exception 'Concurrency evidence lacks a bounded measured lock wait, replay, or stale-version rejection: %',
      row_to_json(evidence);
  end if;

  if (select count(*)
      from app_private.control_onboarding_cases as onboarding_case
      where onboarding_case.id in (evidence.exact_case_id, evidence.stale_case_id)
        and onboarding_case.case_state = 'shell_created'
        and onboarding_case.version = 4
        and onboarding_case.organization_id is not null
        and onboarding_case.property_id is not null) <> 2
    or (select count(*)
        from public.organizations as organization
        where organization.id in (
            evidence.exact_organization_id,
            evidence.stale_organization_id
          )
          and organization.tenant_kind = 'customer'
          and organization.lifecycle_status = 'onboarding') <> 2
    or (select count(*)
        from public.properties as property
        where property.id in (
            evidence.exact_property_id,
            evidence.stale_property_id
          )
          and property.declared_unit_count = 1) <> 2
    or (select count(*)
        from app_private.initial_owner_capabilities as capability
        where capability.organization_id in (
            evidence.exact_organization_id,
            evidence.stale_organization_id
          )
          and capability.capability_status = 'dormant') <> 2 then
    raise exception 'The two races did not leave exactly one valid shell per approved case';
  end if;

  if (select count(*)
      from app_private.control_command_receipts as receipt
      where receipt.request_id = '62200000-0000-4000-8000-000000000001'
        and receipt.command_name = 'control.tenant_shell.execute'
        and receipt.outcome = 'succeeded') <> 1
    or (select count(*)
        from app_private.control_command_receipts as receipt
        where receipt.request_id = '62200000-0000-4000-8000-000000000002'
          and receipt.command_name = 'control.tenant_shell.execute'
          and receipt.outcome = 'succeeded') <> 1
    or exists (
      select 1
      from app_private.control_command_receipts as receipt
      where receipt.request_id = '62200000-0000-4000-8000-000000000003'
    )
    or (select count(*)
        from app_private.control_audit_events as audit
        where audit.request_id in (
          '62200000-0000-4000-8000-000000000001'::uuid,
          '62200000-0000-4000-8000-000000000002'::uuid
        )
          and audit.action = 'control.tenant_shell.execute'
          and audit.outcome = 'succeeded') <> 2
    or exists (
      select 1
      from app_private.control_audit_events as audit
      where audit.request_id = '62200000-0000-4000-8000-000000000003'
    ) then
    raise exception 'The race emitted a duplicate or false receipt/audit event';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_locks as advisory_lock
    where advisory_lock.locktype = 'advisory'
      and advisory_lock.classid = 0
      and advisory_lock.objid in (620001, 620002)
      and advisory_lock.objsubid = 1
  ) then
    raise exception 'A reserved concurrency gate lock remains held or waiting';
  end if;
end;
$assert_races$;

do $disable_append_only_guards$
declare
  relation_name text;
begin
  foreach relation_name in array array[
    'app_private.control_onboarding_category_declarations',
    'app_private.control_case_approvals',
    'app_private.control_command_receipts',
    'app_private.control_audit_events'
  ] loop
    execute format('alter table %s disable trigger user', relation_name::regclass);
  end loop;
end;
$disable_append_only_guards$;

delete from app_private.control_audit_events
where actor_user_id in (
  '62000000-0000-4000-8000-000000000001',
  '62000000-0000-4000-8000-000000000002',
  '62000000-0000-4000-8000-000000000003'
);
delete from app_private.control_command_receipts
where actor_user_id in (
  '62000000-0000-4000-8000-000000000001',
  '62000000-0000-4000-8000-000000000002',
  '62000000-0000-4000-8000-000000000003'
);
delete from app_private.control_case_approvals
where case_id in (
  select evidence.exact_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from app_private.control_onboarding_category_declarations
where case_id in (
  select evidence.exact_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);

do $enable_append_only_guards$
declare
  relation_name text;
begin
  foreach relation_name in array array[
    'app_private.control_onboarding_category_declarations',
    'app_private.control_case_approvals',
    'app_private.control_command_receipts',
    'app_private.control_audit_events'
  ] loop
    execute format('alter table %s enable trigger user', relation_name::regclass);
  end loop;
end;
$enable_append_only_guards$;

delete from app_private.control_owner_authorization_requests
where case_id in (
  select evidence.exact_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from app_private.control_onboarding_cases
where id in (
  select evidence.exact_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_case_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);

delete from app_private.control_initial_owner_issuance_counters
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from app_private.initial_owner_capabilities
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from public.organization_role_permissions
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from public.organization_roles
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from public.unit_categories
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from public.properties
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from public.organization_onboardings
where organization_id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);
delete from public.organizations
where id in (
  select evidence.exact_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
  union all
  select evidence.stale_organization_id
  from public.avenix_control_concurrency_evidence as evidence
  where evidence.fixture_id
);

delete from app_private.control_operator_principals
where user_id in (
  '62000000-0000-4000-8000-000000000001',
  '62000000-0000-4000-8000-000000000002',
  '62000000-0000-4000-8000-000000000003'
);
delete from auth.users
where id in (
  '62000000-0000-4000-8000-000000000001',
  '62000000-0000-4000-8000-000000000002',
  '62000000-0000-4000-8000-000000000003'
);

drop function app_private.control_wait_for_concurrency_wait(text, bigint);
drop table public.avenix_control_concurrency_evidence;

do $post_cleanup$
begin
  if to_regprocedure('app_private.control_wait_for_concurrency_wait(text,bigint)') is not null
    or to_regclass('public.avenix_control_concurrency_evidence') is not null
    or exists (
      select 1
      from auth.users
      where id in (
        '62000000-0000-4000-8000-000000000001'::uuid,
        '62000000-0000-4000-8000-000000000002'::uuid,
        '62000000-0000-4000-8000-000000000003'::uuid
      )
    )
    or exists (
      select 1
      from public.organizations
      where external_key in (
        'control-race-exact-org',
        'control-race-stale-org'
      )
    )
    or exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      join pg_catalog.pg_class as relation on relation.oid = trigger_row.tgrelid
      join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
      where namespace.nspname = 'app_private'
        and relation.relname like 'control_%'
        and not trigger_row.tgisinternal
        and trigger_row.tgenabled = 'D'
    ) then
    raise exception 'Control-plane concurrency cleanup was incomplete or left a guard disabled';
  end if;
end;
$post_cleanup$;

commit;

select 'PASS 022_control_plane_concurrency.assert-cleanup' as result;
