-- Read-only hosted preflight before migration 005.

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
    '20260826000004'
  ];
begin
  if current_user <> 'postgres' then
    raise exception 'Property-onboarding preflight must run as postgres';
  end if;

  if (select array_agg(migration.version order by migration.version)
      from supabase_migrations.schema_migrations as migration)
      is distinct from expected_versions then
    raise exception 'Hosted migration history is not exactly 001 through 004';
  end if;

  if to_regclass('app_private.control_property_create_receipts') is not null
    or to_regclass('app_private.control_property_onboarding_release') is not null
    or to_regprocedure(
      'public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)'
    ) is not null
    or to_regprocedure(
      'app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)'
    ) is not null then
    raise exception 'Migration 005 objects already exist without matching history';
  end if;

  if (select count(*)
      from app_private.control_platform_owners as owner_principal
      where owner_principal.principal_status = 'active'
        and owner_principal.active_from <= statement_timestamp()
        and owner_principal.expires_at > statement_timestamp()) <> 1 then
    raise exception 'Expected exactly one active platform owner';
  end if;

  if exists (
    select 1
    from app_private.control_platform_owners as owner_principal
    join public.organization_memberships as membership
      on membership.user_id = owner_principal.user_id
    where owner_principal.principal_status = 'active'
  ) then
    raise exception 'A platform owner unexpectedly has hotel membership';
  end if;

  if (select count(*)
      from public.organizations as organization
      join public.properties as property
        on property.organization_id = organization.id
      where organization.external_key = 'riad-tifawt'
        and property.external_key = 'riad-tifawt-ouarzazate') <> 1 then
    raise exception 'The verified Riad Tifawt shell is missing or duplicated';
  end if;

  if exists (
    select 1
    from app_private.control_platform_audit_events as audit_event
    where audit_event.request_id = '67000000-0000-4000-8000-000000000007'
  ) then
    raise exception 'Property-onboarding release operation already has audit evidence';
  end if;
end;
$verify$;

rollback;

select 'PASS 042_founder_property_onboarding_remote_preflight.verify' as result;
