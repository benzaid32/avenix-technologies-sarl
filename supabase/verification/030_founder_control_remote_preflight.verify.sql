-- Read-only hosted preflight for the founder-operated Release 1 Control change.
-- The approved founder identity is checked by normalized-email SHA-256 digest.
-- This file emits counts and states only; it never returns email, UUID, token,
-- factor, invitation recipient, guest, reservation, or payment data.

set statement_timeout = '15s';
set lock_timeout = '3s';
set search_path = '';

do $verify$
declare
  target_user_id uuid;
  target_organization_id uuid;
  target_property_id uuid;
begin
  if (select count(*) from supabase_migrations.schema_migrations) <> 3
    or not exists (
      select 1
      from supabase_migrations.schema_migrations
      where version = '20260826000003'
    ) then
    raise exception 'Expected exactly applied migrations 001 through 003';
  end if;

  if to_regclass('app_private.control_platform_owners') is not null
    or to_regprocedure('public.control_operator_context()') is not null
    or to_regprocedure('public.control_recovery_target_is_owner(text)') is not null then
    raise exception 'Founder Control migration is already present; stop and reconcile history';
  end if;

  if (select count(*) from auth.users) <> 1 then
    raise exception 'Expected exactly one Auth identity';
  end if;

  select auth_user.id
    into strict target_user_id
  from auth.users as auth_user
  where auth_user.email is not null
    and auth_user.email = pg_catalog.lower(pg_catalog.btrim(auth_user.email))
    and extensions.digest(
      pg_catalog.convert_to(pg_catalog.lower(pg_catalog.btrim(auth_user.email)), 'UTF8'),
      'sha256'
    ) = pg_catalog.decode(
      '10989fdced6525d20b477468458a77902cfcc48970c44c37993e94c22de442b7',
      'hex'
    )
    and auth_user.email_confirmed_at is not null
    and auth_user.deleted_at is null
    and not coalesce(auth_user.is_anonymous, false)
    and (auth_user.banned_until is null or auth_user.banned_until <= statement_timestamp())
    and auth_user.aud = 'authenticated'
    and auth_user.role = 'authenticated';

  if not exists (
    select 1
    from auth.mfa_factors as factor
    where factor.user_id = target_user_id
      and factor.factor_type = 'totp'
      and factor.status = 'verified'
  ) then
    raise exception 'Expected at least one verified TOTP factor';
  end if;

  if exists (select 1 from public.organization_memberships)
    or exists (select 1 from public.property_assignments) then
    raise exception 'The sole Auth identity must not hold hotel access';
  end if;

  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt'
    and organization.display_name = 'Riad Tifawt';

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate'
    and property.display_name = 'Riad Tifawt'
    and property.city = 'Ouarzazate'
    and property.country_code = 'MA'
    and property.declared_unit_count = 12;

  if (
    select coalesce(sum(category.declared_unit_count), 0)
    from public.unit_categories as category
    where category.organization_id = target_organization_id
      and category.property_id = target_property_id
      and category.lifecycle_status = 'active'
  ) <> 12 then
    raise exception 'Riad Tifawt category declarations must total 12';
  end if;
end;
$verify$;

select
  (select count(*)::integer from supabase_migrations.schema_migrations) as applied_migration_count,
  (select max(version) from supabase_migrations.schema_migrations) as latest_migration,
  (select count(*)::integer from auth.users) as auth_identity_count,
  (select count(*)::integer
     from auth.mfa_factors
    where factor_type = 'totp' and status = 'verified') as verified_totp_count,
  (select count(*)::integer from public.organization_memberships) as hotel_membership_count,
  (select count(*)::integer from public.property_assignments) as property_assignment_count,
  (select count(*)::integer
     from public.properties
    where external_key = 'riad-tifawt-ouarzazate'
      and declared_unit_count = 12) as riad_property_count,
  'ready'::text as founder_control_preflight;
