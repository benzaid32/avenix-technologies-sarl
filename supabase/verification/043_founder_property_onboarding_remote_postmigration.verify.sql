-- Read-only hosted verification after migration 005 and before operation 007.

begin read only;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

do $verify$
declare
  expected_versions constant text[] := array[
    '20260820000001',
    '20260820000002',
    '20260826000003',
    '20260826000004',
    '20260827000005'
  ];
  create_function_definition text;
  prepare_function_definition text;
  migration_name text;
  migration_statements text[];
  migration_digest text;
begin
  if current_user <> 'postgres' then
    raise exception 'Property-onboarding postmigration check must run as postgres';
  end if;

  if (select array_agg(migration.version order by migration.version)
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_versions
    or (select count(*)
        from supabase_migrations.schema_migrations as migration
        where migration.version = '20260827000005'
          and migration.name = 'generic_property_onboarding') <> 1 then
    raise exception 'Migration 005 ledger entry is missing or incorrect';
  end if;

  select migration.name, migration.statements
    into strict migration_name, migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260827000005';

  if migration_name is distinct from 'generic_property_onboarding'
    or cardinality(migration_statements) is distinct from 1 then
    raise exception 'Migration 005 ledger metadata is incorrect';
  end if;

  migration_digest := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(migration_statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  );

  if migration_digest is distinct from
    'e670f7c79860d064c895776dcdad89c174f0cda9a0a15203d45a122ca129fcef' then
    raise exception 'Migration 005 ledger digest is incorrect';
  end if;

  if to_regclass('app_private.control_property_create_receipts') is null
    or to_regclass('app_private.control_property_onboarding_release') is null
    or to_regprocedure(
      'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)'
    ) is null
    or to_regprocedure(
      'public.control_prepare_initial_owner_access(uuid,text,uuid)'
    ) is null then
    raise exception 'Migration 005 objects are incomplete';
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
    or create_function_definition not like '%operator-intake:%'
    or prepare_function_definition not like '%has_recent_totp_step_up(600)%' then
    raise exception 'Property or invitation authorization contract is incorrect';
  end if;

  if (select count(*)
      from app_private.control_property_onboarding_release as release_state
      where release_state.singleton
        and not release_state.property_creation_enabled
        and release_state.allowed_city = 'Ouarzazate'
        and release_state.daily_creation_limit = 25
        and release_state.authority_reference is null
        and release_state.enabled_at is null) <> 1
    or exists (select 1 from app_private.control_property_create_receipts)
    or exists (
      select 1
      from app_private.control_platform_audit_events as audit_event
      where audit_event.action in (
        'control.property_shell.create',
        'control.property_onboarding.enable'
      )
    ) then
    raise exception 'Migration 005 did not preserve its disabled empty release baseline';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.control_property_create_receipts'::regclass
    )
    or not has_function_privilege(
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
    ) then
    raise exception 'Migration 005 RLS or function grants are incorrect';
  end if;
end;
$verify$;

rollback;

select 'PASS 043_founder_property_onboarding_remote_postmigration.verify' as result;
