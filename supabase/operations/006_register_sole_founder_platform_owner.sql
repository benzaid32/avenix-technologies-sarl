-- PRODUCTION OPERATION REQUIRING AN EXACT, HASH-BOUND APPROVAL.
--
-- Binds the sole eligible, confirmed, TOTP-verified Auth identity to the sole
-- founder platform-owner principal. The approved normalized founder email is
-- bound by SHA-256 digest; no email, password, token, factor secret, user UUID,
-- membership, invitation, or hotel record is printed or created.

begin;

set local statement_timeout = '20s';
set local lock_timeout = '5s';
set local search_path = '';

do $operation$
declare
  target_user_id uuid;
  registration record;
begin
  if current_user <> 'postgres' or session_user <> 'postgres' then
    raise exception 'Founder registration must run in the protected postgres session';
  end if;

  if to_regprocedure(
    'app_private.register_control_platform_owner(uuid,uuid,text,timestamp with time zone)'
  ) is null then
    raise exception 'Founder control migration 004 is not installed';
  end if;

  if (select count(*) from auth.users) <> 1 then
    raise exception 'Expected exactly one Auth identity; no change was made';
  end if;

  select auth_user.id
    into strict target_user_id
  from auth.users as auth_user
  where auth_user.email is not null
    and auth_user.email = lower(btrim(auth_user.email))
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
    raise exception 'Expected at least one verified TOTP factor; no change was made';
  end if;

  if exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = target_user_id
    )
    or exists (
      select 1
      from public.property_assignments as assignment
      where assignment.user_id = target_user_id
    ) then
    raise exception 'The founder Auth identity already has hotel access; no change was made';
  end if;

  if (select count(*) from app_private.control_platform_owners) <> 0 then
    raise exception 'A platform-owner principal already exists; use the reviewed recovery path';
  end if;

  select result.*
    into strict registration
  from app_private.register_control_platform_owner(
    target_user_id,
    gen_random_uuid(),
    'founder-decision-adr-control-002',
    statement_timestamp() + interval '365 days'
  ) as result;

  if not registration.registered
    or registration.principal_status <> 'active'
    or registration.expires_at <= statement_timestamp()
    or (select count(*) from app_private.control_platform_owners) <> 1
    or not exists (
      select 1
      from app_private.control_platform_owners as owner_principal
      where owner_principal.user_id = target_user_id
        and owner_principal.principal_status = 'active'
        and owner_principal.expires_at = registration.expires_at
    )
    or (select count(*) from app_private.control_platform_audit_events
        where action = 'control.platform_owner.register'
          and outcome = 'succeeded') <> 1
    or exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = target_user_id
    )
    or exists (
      select 1
      from public.property_assignments as assignment
      where assignment.user_id = target_user_id
    ) then
    raise exception 'Founder registration postcondition failed; no change was made';
  end if;
end;
$operation$;

commit;

select
  count(*)::integer as active_platform_owner_count,
  min(principal_status) as principal_status,
  min(expires_at) as principal_expires_at,
  (select count(*)::integer from public.organization_memberships) as hotel_membership_count,
  (select count(*)::integer from public.property_assignments) as property_assignment_count
from app_private.control_platform_owners
where principal_status = 'active';
