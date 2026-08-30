-- Read-only catalog and dormant-state verification for proposal 006.
-- Run after ordered migrations 001/002 and proposals/006_control_plane.sql.

begin;
set local transaction read only;
set local statement_timeout = '20s';
set local lock_timeout = '2s';
set local search_path = '';

do $verify$
declare
  relation_name text;
  function_signature text;
  denied_role text;
  observed_definition text;
  observed_integer integer;
  target_organization_id uuid;
  target_property_id uuid;
begin
  foreach relation_name in array array[
    'app_private.control_plane_configuration',
    'app_private.control_operator_principals',
    'app_private.control_onboarding_cases',
    'app_private.control_onboarding_category_declarations',
    'app_private.control_case_approvals',
    'app_private.control_owner_authorization_requests',
    'app_private.control_initial_owner_issuance_counters',
    'app_private.control_command_receipts',
    'app_private.control_audit_events',
    'app_private.control_maintenance_receipts',
    'app_private.control_system_events'
  ] loop
    if to_regclass(relation_name) is null then
      raise exception 'Required control-plane relation % is missing', relation_name;
    end if;

    if not (
      select relation.relrowsecurity and relation.relforcerowsecurity
      from pg_catalog.pg_class as relation
      where relation.oid = to_regclass(relation_name)
    ) then
      raise exception 'Control-plane relation % must enable and force RLS', relation_name;
    end if;

    foreach denied_role in array array['anon', 'authenticated', 'service_role'] loop
      if has_table_privilege(
        denied_role,
        relation_name,
        'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
      ) then
        raise exception '% has a direct privilege on %', denied_role, relation_name;
      end if;
    end loop;
  end loop;

  if not (
      select procedure.prosecdef
        and pg_catalog.pg_get_userbyid(procedure.proowner) = 'postgres'
        and coalesce(pg_catalog.array_to_string(procedure.proconfig, ','), '')
          in ('search_path=', 'search_path=""')
      from pg_catalog.pg_proc as procedure
      where procedure.oid = 'app_private.assert_property_inventory()'::regprocedure
    )
    or has_function_privilege('anon', 'app_private.assert_property_inventory()', 'EXECUTE')
    or has_function_privilege('authenticated', 'app_private.assert_property_inventory()', 'EXECUTE')
    or has_function_privilege('service_role', 'app_private.assert_property_inventory()', 'EXECUTE') then
    raise exception 'Deferred inventory invariant is not a bounded postgres-owned definer';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_attribute as attribute
      where attribute.attrelid = 'public.organizations'::regclass
        and attribute.attname = 'tenant_kind'
        and attribute.attnotnull
        and not attribute.attisdropped
    )
    or not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_row
      where constraint_row.conrelid = 'public.organizations'::regclass
        and constraint_row.conname = 'organizations_tenant_kind_ck'
        and pg_catalog.pg_get_constraintdef(constraint_row.oid)
          like '%customer%synthetic_demo%synthetic_test%'
    )
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'public.organizations'::regclass
        and trigger_row.tgname = 'organizations_prevent_tenant_kind_change'
        and not trigger_row.tgisinternal
    ) then
    raise exception 'Immutable tenant classification is incomplete';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_row
      where constraint_row.conrelid = 'app_private.control_onboarding_cases'::regclass
        and constraint_row.conname = 'control_onboarding_cases_evidence_date_ck'
        and pg_catalog.pg_get_constraintdef(constraint_row.oid) like '%asserted_on <= (created_at)::date%'
    )
    or pg_catalog.pg_get_functiondef(
      'public.control_create_onboarding_draft(uuid,text,text,text,text,text,text,text,text,integer,jsonb,text,date,uuid,uuid)'::regprocedure
    ) not like '%evidence_asserted_on > current_date%' then
    raise exception 'Future-dated onboarding evidence is not rejected at both function and table boundaries';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_row
      where constraint_row.conrelid = 'app_private.control_onboarding_cases'::regclass
        and constraint_row.conname = 'control_onboarding_cases_source_reference_ck'
        and pg_catalog.pg_get_constraintdef(constraint_row.oid) like '%A-Za-z0-9:._/-%'
    )
    or not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_row
      where constraint_row.conrelid = 'app_private.control_operator_principals'::regclass
        and constraint_row.conname = 'control_operator_principals_authority_ck'
        and pg_catalog.pg_get_constraintdef(constraint_row.oid) like '%A-Za-z0-9:._/-%'
    ) then
    raise exception 'Authority and evidence references permit free-form or whitespace-bearing values';
  end if;

  if (
      select configuration.environment_kind
      from app_private.control_plane_configuration as configuration
      where configuration.singleton
    ) <> 'production' then
    raise exception 'Control plane must install in fail-closed production environment mode';
  end if;

  foreach function_signature in array array[
    'public.control_operator_context()',
    'public.control_list_onboarding_cases(uuid,text,integer)',
    'public.control_list_assignable_operators(uuid)',
    'public.control_get_onboarding_case(uuid,uuid)',
    'public.control_create_onboarding_draft(uuid,text,text,text,text,text,text,text,text,integer,jsonb,text,date,uuid,uuid)',
    'public.control_submit_onboarding_case(uuid,integer,text,uuid)',
    'public.control_review_onboarding_case(uuid,integer,text,text,uuid)',
    'public.control_execute_tenant_shell(uuid,integer,text,uuid)',
    'public.control_request_initial_owner_authorization(uuid,integer,text,text,uuid)',
    'public.control_review_initial_owner_authorization(uuid,integer,text,text,text,uuid)',
    'public.control_execute_initial_owner_authorization(uuid,integer,text,uuid)',
    'public.control_evaluate_onboarding_readiness(uuid,uuid)',
    'public.control_rotate_demo_generation(uuid,uuid,text,uuid)'
  ] loop
    if to_regprocedure(function_signature) is null then
      raise exception 'Required control RPC % is missing', function_signature;
    end if;

    if not has_function_privilege('authenticated', function_signature, 'EXECUTE') then
      raise exception 'Authenticated EXECUTE is missing on %', function_signature;
    end if;

    foreach denied_role in array array['anon', 'service_role'] loop
      if has_function_privilege(denied_role, function_signature, 'EXECUTE') then
        raise exception 'Unexpected % EXECUTE on %', denied_role, function_signature;
      end if;
    end loop;

    if not (
      select procedure.prosecdef
        and pg_catalog.pg_get_userbyid(procedure.proowner) = 'postgres'
        and (
          'search_path=' = any(coalesce(procedure.proconfig, array[]::text[]))
          or 'search_path=""' = any(coalesce(procedure.proconfig, array[]::text[]))
        )
      from pg_catalog.pg_proc as procedure
      where procedure.oid = to_regprocedure(function_signature)
    ) then
      raise exception 'Control RPC % has an unsafe owner, mode, or search path', function_signature;
    end if;
  end loop;

  foreach function_signature in array array[
    'public.control_request_initial_owner_authorization(uuid,integer,text,text,uuid)',
    'public.control_review_initial_owner_authorization(uuid,integer,text,text,text,uuid)',
    'public.control_execute_initial_owner_authorization(uuid,integer,text,uuid)',
    'app_private.control_begin_command(uuid,text,uuid,jsonb,text)'
  ] loop
    if not (
      select
        'log_min_error_statement=panic' = any(coalesce(procedure.proconfig, array[]::text[]))
        and 'log_error_verbosity=terse' = any(coalesce(procedure.proconfig, array[]::text[]))
      from pg_catalog.pg_proc as procedure
      where procedure.oid = to_regprocedure(function_signature)
    ) then
      raise exception 'Sensitive RPC/helper % can expose caller SQL or PL/pgSQL context',
        function_signature;
    end if;
  end loop;

  if to_regprocedure('public.control_sweep_expired_owner_authorizations(uuid)') is null
    or not has_function_privilege(
      'service_role',
      'public.control_sweep_expired_owner_authorizations(uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_sweep_expired_owner_authorizations(uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'authenticated',
      'public.control_sweep_expired_owner_authorizations(uuid)',
      'EXECUTE'
    )
    or not (
      select procedure.prosecdef
        and pg_catalog.pg_get_userbyid(procedure.proowner) = 'postgres'
        and coalesce(pg_catalog.array_to_string(procedure.proconfig, ','), '')
          in ('search_path=', 'search_path=""')
      from pg_catalog.pg_proc as procedure
      where procedure.oid = 'public.control_sweep_expired_owner_authorizations(uuid)'::regprocedure
    ) then
    raise exception 'Owner-authorization expiry sweeper has unsafe ownership or grants';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = procedure.pronamespace
    where namespace.nspname = 'public'
      and (
        procedure.proname like 'control%activate%'
        or procedure.proname like 'control%support%'
        or procedure.proname like 'control%impersonat%'
        or procedure.proname like 'control%delete%customer%'
      )
  ) then
    raise exception 'An unapproved activation, support, impersonation, or customer-delete RPC exists';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.control_operator_principals'::regclass
        and trigger_row.tgname = 'control_operator_principals_separate_from_memberships'
    )
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'public.organization_memberships'::regclass
        and trigger_row.tgname = 'organization_memberships_separate_from_control_principals'
    )
    or pg_catalog.pg_get_functiondef(
      'app_private.control_assert_identity_plane_separation()'::regprocedure
    ) not like '%pg_advisory_xact_lock%hashtextextended(candidate_user_id::text, 2026082401)%'
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.access_invitations'::regclass
        and trigger_row.tgname = 'zz_control_recover_terminal_owner_invitation'
        and not trigger_row.tgisinternal
    ) then
    raise exception 'Cross-plane operator/member mutual exclusion triggers are missing';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.control_maintenance_receipts'::regclass
        and trigger_row.tgname = 'control_maintenance_receipts_append_only'
        and not trigger_row.tgisinternal
    )
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.control_maintenance_receipts'::regclass
        and trigger_row.tgname = 'control_maintenance_receipts_no_truncate'
        and not trigger_row.tgisinternal
    )
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.control_system_events'::regclass
        and trigger_row.tgname = 'control_system_events_append_only'
        and not trigger_row.tgisinternal
    )
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.control_system_events'::regclass
        and trigger_row.tgname = 'control_system_events_no_truncate'
        and not trigger_row.tgisinternal
    ) then
    raise exception 'Maintenance receipts or system events are not append-only';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.access_invitations'::regclass
        and trigger_row.tgname = 'aa_control_enforce_initial_owner_issuance_quota'
        and not trigger_row.tgisinternal
        and trigger_row.tgenabled = 'O'
    )
    or not exists (
      select 1
      from pg_catalog.pg_trigger as trigger_row
      where trigger_row.tgrelid = 'app_private.initial_owner_capabilities'::regclass
        and trigger_row.tgname = 'control_initialize_initial_owner_issuance_counter'
        and not trigger_row.tgisinternal
        and trigger_row.tgenabled = 'O'
    )
    or pg_catalog.pg_get_functiondef(
      'app_private.control_enforce_initial_owner_issuance_quota()'::regprocedure
    ) not like '%for update%'
    or pg_catalog.pg_get_functiondef(
      'app_private.control_enforce_initial_owner_issuance_quota()'::regprocedure
    ) not like '%daily_issued_count >= 3%lifetime_issued_count >= 5%'
    or exists (
      select 1
      from app_private.initial_owner_capabilities as capability
      left join app_private.control_initial_owner_issuance_counters as counter
        on counter.organization_id = capability.organization_id
       and counter.property_id = capability.property_id
      where counter.organization_id is null
    ) then
    raise exception 'Initial-owner issuance quota is missing, non-serialized, or not initialized';
  end if;

  observed_definition := pg_catalog.pg_get_functiondef(
    'app_private.control_require_operator(text,boolean)'::regprocedure
  );
  if observed_definition not like '%control_log_denial(''control.auth.aal2_required'')%'
    or observed_definition not like '%control_log_denial(''control.auth.operator_inactive'')%'
    or observed_definition not like '%control_log_denial(''control.auth.totp_step_up_required'')%'
  then
    raise exception 'Privileged authentication denials lack fixed PII-safe server telemetry';
  end if;

  if to_regprocedure('app_private.control_log_denial(text)') is null
    or has_function_privilege('anon', 'app_private.control_log_denial(text)', 'EXECUTE')
    or has_function_privilege('authenticated', 'app_private.control_log_denial(text)', 'EXECUTE')
    or has_function_privilege('service_role', 'app_private.control_log_denial(text)', 'EXECUTE')
    or not (
      select pg_catalog.pg_get_userbyid(procedure.proowner) = 'postgres'
        and procedure.prosecdef
        and coalesce(pg_catalog.array_to_string(procedure.proconfig, ','), '')
          like '%log_min_error_statement=panic%'
        and coalesce(pg_catalog.array_to_string(procedure.proconfig, ','), '')
          like '%log_error_verbosity=terse%'
      from pg_catalog.pg_proc as procedure
      where procedure.oid = 'app_private.control_log_denial(text)'::regprocedure
    )
    or pg_catalog.pg_get_functiondef(
      'app_private.control_log_denial(text)'::regprocedure
    ) not like '%AVENIX_CONTROL_DENIAL reason_code=%%safe_reason_code%'
    or pg_catalog.pg_get_functiondef(
      'app_private.control_log_denial(text)'::regprocedure
    ) not like '%else ''control.denied''%'
    or pg_catalog.pg_get_functiondef(
      'app_private.control_log_denial(text)'::regprocedure
    ) not like '%errcode = ''42501''%message = safe_public_message%'
    or pg_catalog.pg_get_functiondef(
      'public.control_review_initial_owner_authorization(uuid,integer,text,text,text,uuid)'::regprocedure
    ) not like '%control_log_denial(''control.initial_owner.recipient_mismatch'')%'
  then
    raise exception 'Denial logger is executable, unbounded, or can attach sensitive SQL statements';
  end if;

  observed_definition := lower(pg_catalog.pg_get_functiondef(
    'public.control_sweep_expired_owner_authorizations(uuid)'::regprocedure
  ));
  if observed_definition not like '%recipient_email = null%recipient_email_fingerprint = null%recipient_verifier = null%'
    or observed_definition not like '%control_maintenance_receipts%'
    or observed_definition not like '%control_system_events%'
    or observed_definition not like '%authorization_status = ''review_pending''%review_deadline_at <= statement_timestamp()%'
    or observed_definition not like '%authorization_status = ''approved''%approval_expires_at <= statement_timestamp()%'
  then
    raise exception 'Owner-authorization expiry sweeper does not scrub and recover both expiry states';
  end if;

  foreach function_signature in array array[
    'public.control_create_onboarding_draft(uuid,text,text,text,text,text,text,text,text,integer,jsonb,text,date,uuid,uuid)',
    'public.control_submit_onboarding_case(uuid,integer,text,uuid)',
    'public.control_review_onboarding_case(uuid,integer,text,text,uuid)',
    'public.control_execute_tenant_shell(uuid,integer,text,uuid)',
    'public.control_request_initial_owner_authorization(uuid,integer,text,text,uuid)',
    'public.control_review_initial_owner_authorization(uuid,integer,text,text,text,uuid)',
    'public.control_execute_initial_owner_authorization(uuid,integer,text,uuid)',
    'public.control_rotate_demo_generation(uuid,uuid,text,uuid)'
  ] loop
    observed_definition := pg_catalog.pg_get_functiondef(to_regprocedure(function_signature));
    if observed_definition not like '%app_private.control_require_operator(%true)%' then
      raise exception 'Mutation % does not require recent operator TOTP', function_signature;
    end if;
  end loop;

  observed_definition := pg_catalog.pg_get_functiondef(
    'public.control_execute_tenant_shell(uuid,integer,text,uuid)'::regprocedure
  );
  if observed_definition not like '%''owner''%''receptionist''%'
    or observed_definition not like '%app_private.initial_owner_capabilities%''dormant''%'
    or observed_definition like '%riad-tifawt%'
    or observed_definition not like '%control_case_approvals%'
  then
    raise exception 'Generic tenant-shell execution does not enforce the reviewed role/capability contract';
  end if;

  observed_definition := pg_catalog.pg_get_functiondef(
    'public.control_review_onboarding_case(uuid,integer,text,text,uuid)'::regprocedure
  );
  if observed_definition like '%correction_required%'
    or observed_definition like '%case_state = ''draft''%'
    or observed_definition not like '%correction return is not implemented%'
  then
    raise exception 'Reduced review RPC exposes an unrecoverable correction-return transition';
  end if;

  observed_definition := pg_catalog.pg_get_functiondef(
    'public.control_execute_initial_owner_authorization(uuid,integer,text,uuid)'::regprocedure
  );
  if observed_definition like '%riad-tifawt%'
    or observed_definition not like '%control_case_approvals%'
    or observed_definition not like '%recipient_email_fingerprint%'
    or observed_definition not like '%''request_status'', ''received''%'
    or observed_definition not like '%reviewer_principal.principal_status <> ''active''%'
    or observed_definition not like '%reviewer_principal.expires_at <= reviewer_authority_checked_at%'
    or observed_definition not like '%for share%'
  then
    raise exception 'Generic owner authorization is hardcoded, unreviewed, or accepts stale reviewer authority';
  end if;

  if pg_catalog.pg_get_function_result(
      'public.control_operator_context()'::regprocedure
    ) <> 'TABLE(operator_user_id uuid, operator_role text, principal_status text, assurance_level text, recent_totp boolean, principal_expires_at timestamp with time zone)'
    or pg_catalog.pg_get_function_result(
      'public.control_list_onboarding_cases(uuid,text,integer)'::regprocedure
    ) <> 'TABLE(case_id uuid, organization_name text, property_name text, city text, tenant_kind text, case_state text, required_action text, owner_access_status text, case_version integer, updated_at timestamp with time zone)'
    or pg_catalog.pg_get_function_result(
      'public.control_list_assignable_operators(uuid)'::regprocedure
    ) <> 'TABLE(operator_user_id uuid, operator_role text, principal_expires_at timestamp with time zone)'
    or pg_catalog.pg_get_function_result(
      'public.control_get_onboarding_case(uuid,uuid)'::regprocedure
    ) <> 'TABLE(case_id uuid, case_state text, case_version integer, tenant_kind text, organization_external_key text, organization_name text, property_external_key text, property_name text, city text, country_code text, timezone_name text, declared_unit_count integer, category_declarations jsonb, source_reference text, asserted_on date, requester_user_id uuid, reviewer_user_id uuid, executor_user_id uuid, organization_id uuid, property_id uuid, owner_access_status text, owner_authorization_request_id uuid, activation_status text, updated_at timestamp with time zone)'
    or pg_catalog.pg_get_function_result(
      'public.control_sweep_expired_owner_authorizations(uuid)'::regprocedure
    ) <> 'TABLE(request_id uuid, request_status text)'
  then
    raise exception 'Control read-model response contract drifted';
  end if;

  foreach function_signature in array array[
    'public.control_list_onboarding_cases(uuid,text,integer)',
    'public.control_list_assignable_operators(uuid)',
    'public.control_get_onboarding_case(uuid,uuid)'
  ] loop
    observed_definition := lower(pg_catalog.pg_get_functiondef(to_regprocedure(function_signature)));
    if observed_definition ~ '(room_allocations|reservation_occupants|financial_|identity_document)'
      or observed_definition ~ '(^|[^a-z])(folio|invoice|payment|passport)([^a-z]|$)'
      or observed_definition like '%auth.users%'
      or observed_definition like '%recipient_email%' then
      raise exception 'Control read model % references prohibited hotel/contact data', function_signature;
    end if;
  end loop;

  observed_definition := lower(pg_catalog.pg_get_functiondef(
    'public.control_list_assignable_operators(uuid)'::regprocedure
  ));
  if observed_definition not like '%control_require_operator(''requester'', false)%'
    or observed_definition not like '%operator_role in (''reviewer'', ''executor'')%'
    or observed_definition not like '%principal_status = ''active''%'
    or observed_definition not like '%expires_at > statement_timestamp()%'
    or observed_definition like '%auth.users%'
    or observed_definition like '%email%'
    or observed_definition like '%display_name%'
  then
    raise exception 'Assignable-operator read model is not narrowly requester-scoped and PII-free';
  end if;

  observed_definition := lower(pg_catalog.pg_get_functiondef(
    'public.control_rotate_demo_generation(uuid,uuid,text,uuid)'::regprocedure
  ));
  if observed_definition not like '%demo_reset_not_implemented%'
    or observed_definition ~ '(delete[[:space:]]+from|truncate|drop[[:space:]]+table)'
    or observed_definition like '%public.organizations%'
    or observed_definition like '%public.properties%'
  then
    raise exception 'Demo rotation is not an explicit non-destructive fail-closed command';
  end if;

  if has_table_privilege('service_role', 'public.organizations', 'SELECT,INSERT,UPDATE,DELETE')
    or has_table_privilege('service_role', 'public.properties', 'SELECT,INSERT,UPDATE,DELETE')
    or has_table_privilege('service_role', 'public.organization_memberships', 'INSERT,UPDATE,DELETE')
    or has_table_privilege('service_role', 'public.property_assignments', 'INSERT,UPDATE,DELETE') then
    raise exception 'Service role regained direct tenant/configuration DML';
  end if;

  if exists (
    select 1
    from information_schema.columns as column_row
    where column_row.table_schema = 'app_private'
      and column_row.table_name = 'control_command_receipts'
      and column_row.column_name in (
        'recipient_email', 'email', 'organization_name', 'property_name',
        'source_reference', 'raw_input', 'request_body'
      )
  ) then
    raise exception 'Control command receipts retain raw input or recipient data';
  end if;

  if (select count(*) from app_private.control_operator_principals) <> 0
    or (select count(*) from app_private.control_onboarding_cases) <> 0
    or (select count(*) from app_private.control_command_receipts) <> 0
    or (select count(*) from app_private.control_audit_events) <> 0
    or (select count(*) from app_private.control_maintenance_receipts) <> 0
    or (select count(*) from app_private.control_system_events) <> 0 then
    raise exception 'Proposal installation fabricated an operator, case, receipt, or audit event';
  end if;

  select organization.id into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt'
    and organization.display_name = 'Riad Tifawt'
    and organization.tenant_kind = 'customer';

  select property.id into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate'
    and property.declared_unit_count = 12
    and property.lifecycle_status = 'onboarding';

  select count(*) into observed_integer
  from public.unit_categories as category
  where category.organization_id = target_organization_id
    and category.property_id = target_property_id
    and (
      (category.external_key = 'room' and category.declared_unit_count = 7)
      or (category.external_key = 'suite' and category.declared_unit_count = 5)
    );

  if observed_integer <> 2
    or (select count(*) from public.units where property_id = target_property_id) <> 0
    or (select count(*) from public.organization_memberships where organization_id = target_organization_id) <> 0 then
    raise exception 'Riad Tifawt facts or dormant access changed during classification backfill';
  end if;
end;
$verify$;

rollback;
