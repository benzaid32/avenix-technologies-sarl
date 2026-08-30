-- Read-only final-state verifier for ordered migrations 001 and 002.
-- Access verification sequence: access_001.
-- Run before any initial-owner authorization or hosted Auth-hook activation.

begin;
set local transaction read only;
set local statement_timeout = '20s';
set local lock_timeout = '2s';
set local search_path = '';

do $verify$
declare
  target_organization_id uuid;
  target_property_id uuid;
  owner_role_id uuid;
  receptionist_role_id uuid;
  observed_integer integer;
  table_record record;
begin
  if to_regclass('public.organizations') is null
    or to_regclass('app_private.access_invitations') is null
    or to_regclass('app_private.initial_owner_capabilities') is null
    or to_regclass('app_private.access_delivery_attempts') is null
    or to_regclass('app_private.access_delivery_outcomes') is null
    or to_regclass('app_private.access_rate_limit_windows') is null
    or to_regclass('app_private.access_command_receipts') is null then
    raise exception 'Required tenancy/access-control tables are missing';
  end if;

  if to_regprocedure('public.create_reception_invitation(uuid,uuid,text,uuid)') is null
    or to_regprocedure('public.start_access_invitation_delivery(uuid,uuid,uuid)') is null
    or to_regprocedure('public.start_access_invitation_delivery_by_request(uuid,uuid,uuid)') is null
    or to_regprocedure('public.reconcile_existing_access_identity(uuid,uuid)') is null
    or to_regprocedure('public.complete_access_invitation_delivery(uuid,text,uuid,text,uuid)') is null
    or to_regprocedure('public.sweep_expired_access_invitations(uuid)') is null
    or to_regprocedure('public.accept_pending_access_invitation(uuid)') is null
    or to_regprocedure('public.list_reception_team(uuid,uuid,uuid)') is null
    or to_regprocedure('public.list_reception_invitations(uuid,uuid,uuid)') is null
    or to_regprocedure('public.revoke_reception_invitation(uuid,text,uuid)') is null
    or to_regprocedure('public.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)') is null
    or to_regprocedure('app_private.before_user_created_access_invitation(jsonb)') is null
    or to_regprocedure('app_private.authorize_initial_owner(text,uuid)') is null
    or to_regprocedure('app_private.reset_initial_owner_authorization(text,uuid)') is null
    or to_regprocedure('app_private.has_recent_totp_step_up(integer)') is null then
    raise exception 'Required access-control function contract is incomplete';
  end if;

  if to_regprocedure('public.accept_reception_invitation(text,uuid)') is not null
    or to_regprocedure('public.issue_first_owner_invitation(uuid,uuid,bytea,bytea,uuid,text,text)') is not null
    or to_regprocedure('app_private.invitation_token_digest(text)') is not null then
    raise exception 'A deprecated raw-bearer or standing bootstrap function exists';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_attribute as attribute
    join pg_catalog.pg_class as relation
      on relation.oid = attribute.attrelid
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = relation.relnamespace
    where namespace.nspname = 'app_private'
      and relation.relname in (
        'access_invitations',
        'access_delivery_attempts',
        'access_delivery_outcomes'
      )
      and attribute.attnum > 0
      and not attribute.attisdropped
      and attribute.attname ~ '(^|_)(token|bearer|claim)($|_)'
  ) then
    raise exception 'Access storage contains a raw-bearer-shaped column';
  end if;

  for table_record in
    select relation.relname, relation.relrowsecurity, relation.relforcerowsecurity
    from pg_catalog.pg_class as relation
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = relation.relnamespace
    where namespace.nspname = 'app_private'
      and relation.relname in (
        'access_invitations',
        'initial_owner_capabilities',
        'access_rate_limit_windows',
        'access_delivery_attempts',
        'access_delivery_outcomes',
        'access_command_receipts'
      )
  loop
    if not table_record.relrowsecurity or not table_record.relforcerowsecurity then
      raise exception 'Private table % must enable and force RLS', table_record.relname;
    end if;
  end loop;

  select count(*)
    into observed_integer
  from pg_catalog.pg_class as relation
  join pg_catalog.pg_namespace as namespace
    on namespace.oid = relation.relnamespace
  where namespace.nspname = 'app_private'
    and relation.relname in (
      'access_invitations',
      'initial_owner_capabilities',
      'access_rate_limit_windows',
      'access_delivery_attempts',
      'access_delivery_outcomes',
      'access_command_receipts'
    )
    and relation.relrowsecurity
    and relation.relforcerowsecurity;

  if observed_integer <> 6 then
    raise exception 'Expected six forced-RLS access-control tables, observed %', observed_integer;
  end if;

  if has_table_privilege('anon', 'app_private.access_invitations', 'SELECT')
    or has_table_privilege('authenticated', 'app_private.access_invitations', 'SELECT')
    or has_table_privilege('service_role', 'app_private.access_invitations', 'SELECT')
    or has_table_privilege('service_role', 'public.organization_memberships', 'INSERT')
    or has_table_privilege('service_role', 'public.organization_memberships', 'UPDATE')
    or has_table_privilege('service_role', 'public.organization_memberships', 'DELETE')
    or has_table_privilege('service_role', 'public.organization_roles', 'INSERT')
    or has_table_privilege('service_role', 'public.organization_role_permissions', 'INSERT')
    or has_table_privilege('service_role', 'public.property_assignments', 'INSERT')
    or has_table_privilege(
      'service_role', 'public.organizations', 'SELECT,INSERT,UPDATE,DELETE'
    )
    or has_table_privilege(
      'service_role', 'public.organization_onboardings', 'SELECT,INSERT,UPDATE,DELETE'
    )
    or has_table_privilege(
      'service_role', 'public.properties', 'SELECT,INSERT,UPDATE,DELETE'
    )
    or has_table_privilege(
      'service_role', 'public.unit_categories', 'SELECT,INSERT,UPDATE,DELETE'
    )
    or has_table_privilege(
      'service_role', 'public.units', 'SELECT,INSERT,UPDATE,DELETE'
    ) then
    raise exception 'A direct table grant bypasses the reviewed access command boundary';
  end if;

  if not has_function_privilege(
      'authenticated',
      'public.create_reception_invitation(uuid,uuid,text,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'authenticated',
      'public.accept_pending_access_invitation(uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'service_role',
      'public.start_access_invitation_delivery(uuid,uuid,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'service_role',
      'public.start_access_invitation_delivery_by_request(uuid,uuid,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'service_role',
      'public.reconcile_existing_access_identity(uuid,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'service_role',
      'public.complete_access_invitation_delivery(uuid,text,uuid,text,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'service_role',
      'public.sweep_expired_access_invitations(uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'app_private.authorize_initial_owner(text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.accept_pending_access_invitation(uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'authenticated',
      'public.reconcile_existing_access_identity(uuid,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Function grants do not match the reviewed actor boundary';
  end if;

  if not has_function_privilege(
    'supabase_auth_admin',
    'app_private.before_user_created_access_invitation(jsonb)',
    'EXECUTE'
  ) then
    raise exception 'Before User Created hook is not executable by supabase_auth_admin';
  end if;

  if pg_catalog.pg_get_functiondef(
      'app_private.has_property_permission(uuid,uuid,text)'::regprocedure
    ) not like '%app_private.is_aal2()%'
    or pg_catalog.pg_get_functiondef(
      'app_private.has_organization_permission(uuid,text)'::regprocedure
    ) not like '%app_private.is_aal2()%'
    or pg_catalog.pg_get_functiondef(
      'app_private.is_active_organization_member(uuid)'::regprocedure
    ) not like '%app_private.is_aal2()%'
  then
    raise exception 'A tenant authorization helper does not fail closed below AAL2';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = procedure.pronamespace
    join pg_catalog.pg_roles as owner_role
      on owner_role.oid = procedure.proowner
    where namespace.nspname in ('public', 'app_private')
      and procedure.proname in (
        'create_reception_invitation',
        'start_access_invitation_delivery',
        'start_access_invitation_delivery_by_request',
        'reconcile_existing_access_identity',
        'complete_access_invitation_delivery',
        'sweep_expired_access_invitations',
        'accept_pending_access_invitation',
        'list_reception_team',
        'list_reception_invitations',
        'revoke_reception_invitation',
        'manage_receptionist_access',
        'before_user_created_access_invitation'
      )
      and (
        owner_role.rolname <> 'postgres'
        or not procedure.prosecdef
        or coalesce(pg_catalog.array_to_string(procedure.proconfig, ','), '')
          not in ('search_path=', 'search_path=""')
      )
  ) then
    raise exception 'A security-definer access function has an unsafe owner/search_path';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_row
      where constraint_row.conrelid = 'public.organization_memberships'::regclass
        and constraint_row.conname = 'organization_memberships_single_organization_user_uq'
        and constraint_row.contype = 'u'
    )
    or not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_row
      where constraint_row.conrelid = 'public.property_assignments'::regclass
        and constraint_row.conname = 'property_assignments_single_property_per_member_uq'
        and constraint_row.contype = 'u'
    ) then
    raise exception 'Release-1 single-organization or single-property constraint is missing';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_indexes as index_row
    where index_row.schemaname = 'app_private'
      and index_row.indexname = 'access_invitations_pending_recipient_uq'
      and index_row.indexdef ~ 'UNIQUE.*\(recipient_email_fingerprint\)'
      and index_row.indexdef ~ 'invitation_status.*pending'
  ) then
    raise exception 'Pending invitation recipient uniqueness is not global';
  end if;

  if exists (
      select 1
      from pg_catalog.pg_attribute as attribute
      where attribute.attrelid = 'app_private.access_invitations'::regclass
        and attribute.attname = 'recipient_email_fingerprint'
        and attribute.attnotnull
    )
    or pg_catalog.pg_get_constraintdef(
      (
        select constraint_row.oid
        from pg_catalog.pg_constraint as constraint_row
        where constraint_row.conrelid = 'app_private.access_invitations'::regclass
          and constraint_row.conname = 'access_invitations_fingerprint_ck'
      )
    ) not like '%invitation_status = ANY%recipient_email_fingerprint IS NULL%'
    or pg_catalog.pg_get_constraintdef(
      (
        select constraint_row.oid
        from pg_catalog.pg_constraint as constraint_row
        where constraint_row.conrelid = 'app_private.initial_owner_capabilities'::regclass
          and constraint_row.conname = 'initial_owner_capabilities_state_ck'
      )
    ) not like '%capability_status = ''activated''%authorized_email_fingerprint IS NULL%'
  then
    raise exception 'Email fingerprints are not bounded to live pending authorization state';
  end if;

  if pg_catalog.pg_get_functiondef(
      'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
    ) not like '%membership-reception-invitation-create-v2%'
    or pg_catalog.pg_get_functiondef(
      'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
    ) not like '%extensions.crypt(%access_email_verifier_input%'
    or pg_catalog.pg_get_function_result(
      'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
    ) <> 'TABLE(request_id uuid, request_status text)'
  then
    raise exception 'Generic recipient-bound invitation idempotency contract is incomplete';
  end if;

  if pg_catalog.pg_get_functiondef(
      'app_private.has_recent_totp_step_up(integer)'::regprocedure
    ) not like '%method ->> ''method'' = ''totp''%'
    or pg_catalog.pg_get_functiondef(
      'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
    ) not like '%app_private.has_recent_totp_step_up(600)%'
    or pg_catalog.pg_get_functiondef(
      'public.revoke_reception_invitation(uuid,text,uuid)'::regprocedure
    ) not like '%app_private.has_recent_totp_step_up(600)%'
    or pg_catalog.pg_get_functiondef(
      'public.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)'::regprocedure
    ) not like '%app_private.has_recent_totp_step_up(600)%'
  then
    raise exception 'Recent TOTP step-up is not enforced on every owner team mutation';
  end if;

  if pg_catalog.pg_get_functiondef(
      'public.complete_access_invitation_delivery(uuid,text,uuid,text,uuid)'::regprocedure
    ) like '%reported_outcome in (%reconciled_existing%'
    or pg_catalog.pg_get_functiondef(
      'public.complete_access_invitation_delivery(uuid,text,uuid,text,uuid)'::regprocedure
    ) like '%reported_outcome = ''reconciled_existing''%'
    or pg_catalog.pg_get_functiondef(
      'public.reconcile_existing_access_identity(uuid,uuid)'::regprocedure
    ) not like '%attempt.lease_expires_at <= statement_timestamp()%'
    or pg_catalog.pg_get_functiondef(
      'public.reconcile_existing_access_identity(uuid,uuid)'::regprocedure
    ) not like '%membership.user_id = candidate_auth_user.id%'
  then
    raise exception 'Delivery reconciliation or lease/no-history enforcement is incomplete';
  end if;

  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt'
    and organization.display_name = 'Riad Tifawt'
    and organization.lifecycle_status = 'onboarding';

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate'
    and property.display_name = 'Riad Tifawt'
    and property.city = 'Ouarzazate'
    and property.country_code = 'MA'
    and property.declared_unit_count = 12
    and property.lifecycle_status = 'onboarding';

  select role.id
    into strict owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner'
    and role.is_privileged
    and role.lifecycle_status = 'active';

  select role.id
    into strict receptionist_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
    and role.lifecycle_status = 'active';

  select count(*) into observed_integer
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = owner_role_id;

  if observed_integer <> 6 then
    raise exception 'Owner role must have exactly six approved permissions';
  end if;

  select count(*) into observed_integer
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = receptionist_role_id;

  if observed_integer <> 4
    or exists (
      select 1
      from public.organization_role_permissions as permission
      where permission.organization_id = target_organization_id
        and permission.role_id = receptionist_role_id
        and permission.permission_key like 'membership.%'
    ) then
    raise exception 'Receptionist role exceeds the approved read-only onboarding boundary';
  end if;

  if (select count(*) from public.unit_categories where property_id = target_property_id) <> 2
    or (select coalesce(sum(declared_unit_count), 0) from public.unit_categories where property_id = target_property_id) <> 12
    or (select count(*) from public.units where property_id = target_property_id) <> 0 then
    raise exception 'Riad Tifawt inventory shell contains missing or invented facts';
  end if;

  if (select count(*) from public.organization_memberships where organization_id = target_organization_id) <> 0
    or (select count(*) from public.property_assignments where organization_id = target_organization_id) <> 0
    or (select count(*) from app_private.access_invitations where organization_id = target_organization_id) <> 0 then
    raise exception 'Migration must not seed an identity, membership, assignment, or invitation';
  end if;

  if not exists (
    select 1
    from app_private.initial_owner_capabilities as capability
    where capability.organization_id = target_organization_id
      and capability.property_id = target_property_id
      and capability.capability_status = 'dormant'
      and capability.authorized_at is null
      and capability.authorization_expires_at is null
      and capability.authorized_email_fingerprint is null
      and capability.invitation_id is null
      and capability.activated_user_id is null
  ) then
    raise exception 'Riad Tifawt initial-owner capability is absent, active at migration time, or pre-bound';
  end if;

  if (select count(*) from app_private.access_delivery_attempts) <> 0
    or (select count(*) from app_private.access_delivery_outcomes) <> 0
    or (select count(*) from app_private.access_command_receipts) <> 0 then
    raise exception 'Migration must not fabricate delivery or command evidence';
  end if;
end;
$verify$;

rollback;
