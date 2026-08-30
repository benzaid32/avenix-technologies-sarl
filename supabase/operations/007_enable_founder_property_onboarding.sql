-- Enables the migration-005 command only after its separately approved release.
-- Contains no customer identity, contact detail, property fact, or secret.

begin;
set local statement_timeout = '15s';
set local lock_timeout = '3s';
set local search_path = '';

do $enable$
declare
  founder_user_id uuid;
  expected_versions constant text[] := array[
    '20260820000001',
    '20260820000002',
    '20260826000003',
    '20260826000004',
    '20260827000005'
  ];
  migration_statements text[];
  migration_digest text;
begin
  if current_user <> 'postgres' then
    raise exception 'Property onboarding release must run as postgres';
  end if;

  if (select array_agg(migration.version order by migration.version)
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_versions
    or to_regclass('app_private.control_property_onboarding_release') is null
    or to_regprocedure('public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)') is null
    then
    raise exception 'Migration 005 must be applied and ledgered exactly once';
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

  select owner_principal.user_id
    into strict founder_user_id
  from app_private.control_platform_owners as owner_principal
  where owner_principal.principal_status = 'active'
    and owner_principal.active_from <= statement_timestamp()
    and owner_principal.expires_at > statement_timestamp();

  if (select count(*)
      from app_private.control_property_onboarding_release
      where singleton
        and not property_creation_enabled
        and allowed_city = 'Ouarzazate'
        and daily_creation_limit = 25
        and authority_reference is null
        and enabled_at is null) <> 1
    or exists (
      select 1
      from app_private.control_property_create_receipts
    )
    or exists (
      select 1
      from app_private.control_platform_audit_events
      where request_id = '67000000-0000-4000-8000-000000000007'
    ) then
    raise exception 'Property onboarding release precondition failed';
  end if;

  update app_private.control_property_onboarding_release
  set property_creation_enabled = true,
      authority_reference = 'founder-release:20260828-property-onboarding-005',
      enabled_at = statement_timestamp()
  where singleton
    and not property_creation_enabled;

  if not found then
    raise exception 'Property onboarding release changed concurrently';
  end if;

  insert into app_private.control_platform_audit_events (
    actor_user_id,
    action,
    outcome,
    request_id,
    reason_code
  ) values (
    founder_user_id,
    'control.property_onboarding.enable',
    'succeeded',
    '67000000-0000-4000-8000-000000000007',
    'founder.production_release_approved'
  );
end;
$enable$;

do $postflight$
begin
  if (select count(*)
      from app_private.control_property_onboarding_release
      where singleton
        and property_creation_enabled
        and allowed_city = 'Ouarzazate'
        and daily_creation_limit = 25
        and authority_reference = 'founder-release:20260828-property-onboarding-005'
        and enabled_at is not null) <> 1
    or (select count(*)
        from app_private.control_platform_audit_events
        where request_id = '67000000-0000-4000-8000-000000000007'
          and action = 'control.property_onboarding.enable'
          and outcome = 'succeeded') <> 1
    or not has_function_privilege(
      'authenticated',
      'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Property onboarding release postcondition failed';
  end if;
end;
$postflight$;

commit;
