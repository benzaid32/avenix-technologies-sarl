-- Read-only hosted verification after exact operation 007.

begin read only;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

do $verify$
declare
  migration_statements text[];
  migration_digest text;
begin
  if current_user <> 'postgres' then
    raise exception 'Property-onboarding postflight must run as postgres';
  end if;

  if (select count(*) from supabase_migrations.schema_migrations) <> 5
    or (select count(*)
        from supabase_migrations.schema_migrations
        where version = '20260827000005'
          and name = 'generic_property_onboarding') <> 1 then
    raise exception 'Final migration history is incorrect';
  end if;

  select migration.statements
    into strict migration_statements
  from supabase_migrations.schema_migrations as migration
  where migration.version = '20260827000005';

  if cardinality(migration_statements) is distinct from 1 then
    raise exception 'Final migration 005 ledger cardinality is incorrect';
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
    raise exception 'Final migration 005 ledger digest is incorrect';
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
    raise exception 'Property-onboarding release was not enabled exactly';
  end if;

  if (select count(*)
      from app_private.control_platform_audit_events as audit_event
      where audit_event.request_id = '67000000-0000-4000-8000-000000000007'
        and audit_event.action = 'control.property_onboarding.enable'
        and audit_event.outcome = 'succeeded'
        and audit_event.reason_code = 'founder.production_release_approved') <> 1 then
    raise exception 'Property-onboarding release audit evidence is missing or duplicated';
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
    )
    or exists (select 1 from app_private.control_property_create_receipts) then
    raise exception 'Founder isolation or empty property-create baseline changed';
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
    ) then
    raise exception 'Final property command grants are incorrect';
  end if;
end;
$verify$;

rollback;

select 'PASS 044_founder_property_onboarding_remote_postflight.verify' as result;
