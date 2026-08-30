-- Read-only hosted preflight for migration 006.
-- Requires the exact migration 001-005 baseline and proves that no migration-006
-- catalog object already exists. It processes bounded release/authorization metadata
-- and returns no identity, tenant, or row values.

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
    '20260827000005:generic_property_onboarding'
  ];
  founder_migration_statements text[];
  migration_statements text[];
  founder_migration_digest text;
  migration_digest text;
begin
  if current_user <> 'postgres' then
    raise exception 'Property-changes preflight must run as postgres';
  end if;

  if (select array_agg(
        migration.version || ':' || migration.name
        order by migration.version
      )
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_history then
    raise exception 'Property-changes preflight requires exact hosted history 001 through 005';
  end if;

  select migration.statements
    into strict founder_migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260826000004'
    and migration.name = 'founder_control_plane';

  if cardinality(founder_migration_statements) is distinct from 1 then
    raise exception 'Migration 004 ledger cardinality is incorrect';
  end if;

  founder_migration_digest := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(founder_migration_statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  );
  if founder_migration_digest is distinct from
    'e5022e774209b687dfd131e70473d14c4394cc414bd9f0224f2ef68b83e327b3' then
    raise exception 'Migration 004 ledger digest is incorrect';
  end if;

  select migration.statements
    into strict migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260827000005'
    and migration.name = 'generic_property_onboarding';

  if cardinality(migration_statements) is distinct from 1 then
    raise exception 'Migration 005 ledger cardinality is incorrect';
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

  if to_regclass('app_private.control_property_profile_change_receipts') is not null
    or to_regclass('app_private.property_capacity_change_receipts') is not null
    or to_regprocedure(
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)'
    ) is not null
    or to_regprocedure('public.property_expand_inventory(uuid,jsonb,uuid)') is not null then
    raise exception 'Migration 006 catalog objects already exist';
  end if;

  if (select count(*)
      from app_private.control_property_onboarding_release as release_state
      where release_state.singleton
        and release_state.property_creation_enabled
        and release_state.allowed_city = 'Ouarzazate'
        and release_state.daily_creation_limit = 25
        and release_state.authority_reference =
          'founder-release:20260828-property-onboarding-005'
        and release_state.enabled_at is not null) <> 1 then
    raise exception 'Property-onboarding release baseline is not enabled exactly';
  end if;

  if (select count(*)
      from app_private.control_platform_owners as owner_principal
      where owner_principal.principal_status = 'active'
        and owner_principal.active_from <= statement_timestamp()
        and owner_principal.expires_at > statement_timestamp()) <> 1
    or exists (
      select 1
      from app_private.control_platform_owners as owner_principal
      join public.organization_memberships as membership
        on membership.user_id = owner_principal.user_id
      where owner_principal.principal_status = 'active'
    ) then
    raise exception 'Platform-owner baseline or hotel isolation is incorrect';
  end if;
end;
$verify$;

rollback;

select 'PASS 052_property_changes_remote_preflight.verify' as result;
