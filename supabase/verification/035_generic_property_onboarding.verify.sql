-- Read-only catalog and invariant verification for migration 005.

\set ON_ERROR_STOP on

begin read only;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

do $verify$
declare
  create_function_definition text;
  prepare_function_definition text;
begin
  if to_regclass('app_private.control_property_create_receipts') is null
    or to_regclass('app_private.control_property_onboarding_release') is null
    or to_regprocedure('public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)') is null
    or to_regprocedure('app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)') is null then
    raise exception 'Generic property onboarding objects are incomplete';
  end if;

  if to_regclass('supabase_migrations.schema_migrations') is not null
    and (select count(*)
         from supabase_migrations.schema_migrations
         where version = '20260827000005') <> 1 then
    raise exception 'Migration 005 ledger entry is missing or duplicated';
  end if;

  select pg_catalog.pg_get_functiondef(
    'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)'::regprocedure
  ) into strict create_function_definition;
  select pg_catalog.pg_get_functiondef(
    'public.control_prepare_initial_owner_access(uuid,text,uuid)'::regprocedure
  ) into strict prepare_function_definition;

  if create_function_definition not like '%app_private.is_aal2()%'
    or create_function_definition not like '%app_private.is_active_control_platform_owner%'
    or create_function_definition like '%app_private.has_recent_totp_step_up(600)%'
    or create_function_definition not like '%pg_advisory_xact_lock%'
    or create_function_definition not like '%control.property_shell.create%'
    or create_function_definition not like '%operator-intake:%'
    or prepare_function_definition not like '%authorize_initial_owner_for_property%'
    or prepare_function_definition not like '%has_recent_totp_step_up(600)%'
    or prepare_function_definition like '%riad-tifawt%'
    or prepare_function_definition like '%riad-tifawt-ouarzazate%' then
    raise exception 'Generic command authorization or property binding is incorrect';
  end if;

  if (select count(*)
      from (values
        (
          'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)'::regprocedure,
          true
        ),
        ('public.control_prepare_initial_owner_access(uuid,text,uuid)'::regprocedure, true),
        (
          'app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)'::regprocedure,
          false
        )
      ) as expected(procedure_oid, security_definer)
      join pg_catalog.pg_proc as procedure
        on procedure.oid = expected.procedure_oid
      join pg_catalog.pg_namespace as namespace
        on namespace.oid = procedure.pronamespace
      join pg_catalog.pg_roles as owner_role
        on owner_role.oid = procedure.proowner
      where procedure.prosecdef = expected.security_definer
        and procedure.provolatile = 'v'
        and owner_role.rolname = 'postgres'
        and (select count(*)
             from unnest(procedure.proconfig) as setting(configuration)
             where split_part(setting.configuration, '=', 1) = 'search_path'
               and split_part(setting.configuration, '=', 2) in ('', '""')) = 1) <> 3 then
    raise exception 'Generic property function catalog hardening is incomplete';
  end if;

  if not has_function_privilege(
      'authenticated',
      'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'authenticated',
      'public.control_prepare_initial_owner_access(uuid,text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_prepare_initial_owner_access(uuid,text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.control_prepare_initial_owner_access(uuid,text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'authenticated',
      'app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Generic property function grants violate least privilege';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.control_property_create_receipts'::regclass
    )
    or exists (
      select 1
      from pg_catalog.pg_policy as policy
      where policy.polrelid = 'app_private.control_property_create_receipts'::regclass
    )
    or has_table_privilege('anon', 'app_private.control_property_create_receipts', 'SELECT')
    or has_table_privilege('authenticated', 'app_private.control_property_create_receipts', 'SELECT')
    or has_table_privilege('service_role', 'app_private.control_property_create_receipts', 'SELECT') then
    raise exception 'Property creation receipts are not private under forced RLS';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.control_property_onboarding_release'::regclass
    )
    or (select count(*)
        from app_private.control_property_onboarding_release
        where singleton
          and allowed_city = 'Ouarzazate'
          and daily_creation_limit = 25) <> 1
    or has_table_privilege('anon', 'app_private.control_property_onboarding_release', 'SELECT')
    or has_table_privilege(
      'authenticated',
      'app_private.control_property_onboarding_release',
      'SELECT'
    )
    or has_table_privilege(
      'service_role',
      'app_private.control_property_onboarding_release',
      'SELECT'
    ) then
    raise exception 'Property onboarding release gate is not private or fixed to Ouarzazate';
  end if;

  if (select count(*)
      from pg_catalog.pg_trigger as trigger
      where trigger.tgrelid = 'app_private.control_property_create_receipts'::regclass
        and trigger.tgname in (
          'control_property_create_receipts_append_only',
          'control_property_create_receipts_no_truncate'
        )
        and trigger.tgenabled = 'O'
        and not trigger.tgisinternal) <> 2 then
    raise exception 'Property creation receipt immutability triggers are incomplete';
  end if;

  if not exists (
      select 1
      from pg_catalog.pg_constraint as constraint_record
      where constraint_record.conrelid = 'public.organization_onboardings'::regclass
        and constraint_record.conname = 'organization_onboardings_source_kind_ck'
        and pg_catalog.pg_get_constraintdef(constraint_record.oid)
          like '%platform_recorded_customer_statement%'
    ) then
    raise exception 'Platform-recorded customer statement provenance is unavailable';
  end if;

  if exists (
      select 1
      from information_schema.columns as column_record
      where column_record.table_schema = 'app_private'
        and column_record.table_name = 'control_property_create_receipts'
        and column_record.column_name like '%email%'
    ) then
    raise exception 'Property creation receipts must not retain an email address';
  end if;

  if exists (
      select 1
      from app_private.control_property_create_receipts as receipt
      join public.properties as property
        on property.organization_id = receipt.organization_id
       and property.id = receipt.property_id
      join public.organization_onboardings as onboarding
        on onboarding.organization_id = property.organization_id
       and onboarding.id = property.onboarding_id
      where property.country_code is distinct from 'MA'
        or property.city is distinct from 'Ouarzazate'
        or property.timezone_name is distinct from 'Africa/Casablanca'
        or onboarding.source_kind is distinct from 'platform_recorded_customer_statement'
        or onboarding.source_reference is distinct from
          'operator-intake:' || receipt.request_id::text
        or onboarding.confirmation_status is distinct from 'pending_customer_confirmation'
        or property.declared_unit_count <> (
          select coalesce(sum(category.declared_unit_count), 0)
          from public.unit_categories as category
          where category.organization_id = receipt.organization_id
            and category.property_id = receipt.property_id
            and category.lifecycle_status = 'active'
        )
        or (select count(*)
            from public.organization_roles as role
            where role.organization_id = receipt.organization_id) <> 2
        or (select count(*)
            from public.organization_roles as role
            where role.organization_id = receipt.organization_id
              and role.lifecycle_status = 'active'
              and (
                (role.external_key = 'owner' and role.is_privileged)
                or (role.external_key = 'receptionist' and not role.is_privileged)
              )) <> 2
        or (select count(*)
            from public.organization_role_permissions as permission
            where permission.organization_id = receipt.organization_id) <> 10
        or (select count(*)
            from public.organization_role_permissions as permission
            join public.organization_roles as role
              on role.organization_id = permission.organization_id
             and role.id = permission.role_id
            where permission.organization_id = receipt.organization_id
              and role.external_key = 'owner'
              and permission.permission_key in (
                'organization.read',
                'organization.onboarding.read',
                'property.read',
                'inventory.read',
                'membership.read',
                'membership.reception.manage'
              )) <> 6
        or exists (
          select 1
          from public.organization_role_permissions as permission
          join public.organization_roles as role
            on role.organization_id = permission.organization_id
           and role.id = permission.role_id
          where permission.organization_id = receipt.organization_id
            and role.external_key = 'owner'
            and permission.permission_key not in (
              'organization.read',
              'organization.onboarding.read',
              'property.read',
              'inventory.read',
              'membership.read',
              'membership.reception.manage'
            )
        )
        or (select count(*)
            from public.organization_role_permissions as permission
            join public.organization_roles as role
              on role.organization_id = permission.organization_id
             and role.id = permission.role_id
            where permission.organization_id = receipt.organization_id
              and role.external_key = 'receptionist'
              and permission.permission_key in (
                'organization.read',
                'organization.onboarding.read',
                'property.read',
                'inventory.read'
              )) <> 4
        or exists (
          select 1
          from public.organization_role_permissions as permission
          join public.organization_roles as role
            on role.organization_id = permission.organization_id
           and role.id = permission.role_id
          where permission.organization_id = receipt.organization_id
            and role.external_key = 'receptionist'
            and permission.permission_key not in (
              'organization.read',
              'organization.onboarding.read',
              'property.read',
              'inventory.read'
            )
        )
        or not exists (
          select 1
          from app_private.initial_owner_capabilities as capability
          where capability.organization_id = receipt.organization_id
            and capability.property_id = receipt.property_id
        )
    ) then
    raise exception 'A created property shell violates tenant, capacity, role, or capability invariants';
  end if;
end;
$verify$;

rollback;

select 'PASS 035_generic_property_onboarding.verify' as result;
