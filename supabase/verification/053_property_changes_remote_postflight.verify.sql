-- Read-only hosted postflight for migration 006.
-- Verifies the exact ledger digest, catalog protections, grants, and platform
-- isolation. It processes bounded authorization metadata and returns no identity,
-- tenant, or row values.

begin read only;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

do $verify$
declare
  expected_history constant text[] := array[
    '20260820000001:initial_tenancy',
    '20260820000002:access_control',
    '20260826000003:harden_rls_auto_enable_grants',
    '20260826000004:founder_control_plane',
    '20260827000005:generic_property_onboarding',
    '20260828000006:property_profile_and_capacity_changes'
  ];
  migration_statements text[];
  migration_digest text;
  function_record record;
begin
  if current_user <> 'postgres' then
    raise exception 'Property-changes postflight must run as postgres';
  end if;

  if (select array_agg(
        migration.version || ':' || migration.name
        order by migration.version
      )
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_history then
    raise exception 'Final migration history is not exact through migration 006';
  end if;

  select migration.statements
    into strict migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260828000006'
    and migration.name = 'property_profile_and_capacity_changes';

  if cardinality(migration_statements) is distinct from 1 then
    raise exception 'Migration 006 ledger cardinality is incorrect';
  end if;

  migration_digest := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(migration_statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  );
  if migration_digest is distinct from
    '55edc16927e021cd9b63ca394f18c500d2385644f49e5025e41274d53847603c' then
    raise exception 'Migration 006 ledger digest is incorrect';
  end if;

  if to_regclass('app_private.control_property_profile_change_receipts') is null
    or to_regclass('app_private.property_capacity_change_receipts') is null
    or to_regprocedure(
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)'
    ) is null
    or to_regprocedure('public.property_expand_inventory(uuid,jsonb,uuid)') is null then
    raise exception 'Migration 006 catalog objects are incomplete';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid =
        'app_private.control_property_profile_change_receipts'::regclass
    )
    or not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.property_capacity_change_receipts'::regclass
    ) then
    raise exception 'Migration 006 receipt tables must use forced RLS';
  end if;

  if (select count(*)
      from (
        values
          (
            'control_property_profile_change_receipts_append_only'::name,
            'app_private.control_property_profile_change_receipts'::regclass,
            27::smallint
          ),
          (
            'control_property_profile_change_receipts_no_truncate'::name,
            'app_private.control_property_profile_change_receipts'::regclass,
            34::smallint
          ),
          (
            'property_capacity_change_receipts_append_only'::name,
            'app_private.property_capacity_change_receipts'::regclass,
            27::smallint
          ),
          (
            'property_capacity_change_receipts_no_truncate'::name,
            'app_private.property_capacity_change_receipts'::regclass,
            34::smallint
          )
      ) as expected_trigger(trigger_name, relation_id, trigger_type)
      join pg_catalog.pg_trigger as trigger_record
        on trigger_record.tgname = expected_trigger.trigger_name
       and trigger_record.tgrelid = expected_trigger.relation_id
       and trigger_record.tgtype = expected_trigger.trigger_type
       and trigger_record.tgfoid =
         'app_private.prevent_audit_mutation()'::regprocedure
       and not trigger_record.tgisinternal
       and trigger_record.tgenabled = 'O') <> 4
    or (select count(*)
        from pg_catalog.pg_trigger as trigger_record
        where trigger_record.tgname in (
          'control_property_profile_change_receipts_append_only',
          'control_property_profile_change_receipts_no_truncate',
          'property_capacity_change_receipts_append_only',
          'property_capacity_change_receipts_no_truncate'
        )
          and not trigger_record.tgisinternal) <> 4 then
    raise exception 'Migration 006 append-only trigger protection is incomplete';
  end if;

  if exists (
      select 1
      from pg_catalog.pg_policy as policy
      where policy.polrelid in (
        'app_private.control_property_profile_change_receipts'::regclass,
        'app_private.property_capacity_change_receipts'::regclass
      )
    ) then
    raise exception 'Migration 006 receipt tables must expose no RLS policy';
  end if;

  for function_record in
    select
      procedure.oid::regprocedure::text as signature,
      procedure.prosecdef,
      procedure.proconfig,
      owner_role.rolname as owner_name
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_roles as owner_role
      on owner_role.oid = procedure.proowner
    where procedure.oid in (
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)'::regprocedure,
      'public.property_expand_inventory(uuid,jsonb,uuid)'::regprocedure
    )
  loop
    if not function_record.prosecdef
      or function_record.owner_name <> 'postgres'
      or coalesce(pg_catalog.array_to_string(function_record.proconfig, ','), '')
        not in ('search_path=', 'search_path=""') then
      raise exception 'Function % must be SECURITY DEFINER with an empty search_path',
        function_record.signature;
    end if;
  end loop;

  if not has_function_privilege(
      'authenticated',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'authenticated',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Migration 006 function grants are incorrect';
  end if;

  if has_table_privilege(
      'anon',
      'app_private.control_property_profile_change_receipts',
      'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
    )
    or has_table_privilege(
      'anon',
      'app_private.property_capacity_change_receipts',
      'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
    )
    or has_table_privilege(
      'authenticated',
      'app_private.control_property_profile_change_receipts',
      'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
    )
    or has_table_privilege(
      'authenticated',
      'app_private.property_capacity_change_receipts',
      'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
    )
    or has_table_privilege(
      'service_role',
      'app_private.control_property_profile_change_receipts',
      'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
    )
    or has_table_privilege(
      'service_role',
      'app_private.property_capacity_change_receipts',
      'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
    ) then
    raise exception 'Migration 006 private receipt tables expose direct reads';
  end if;

  if exists (
      select 1
      from app_private.control_platform_owners as owner_principal
      join public.organization_memberships as membership
        on membership.user_id = owner_principal.user_id
      where owner_principal.principal_status = 'active'
    ) then
    raise exception 'Platform owner acquired hotel membership';
  end if;
end;
$verify$;

rollback;

select 'PASS 053_property_changes_remote_postflight.verify' as result;
