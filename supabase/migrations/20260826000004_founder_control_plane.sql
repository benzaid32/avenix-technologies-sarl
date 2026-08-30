-- Founder-operated Release 1 control plane.
--
-- This migration creates no Auth user, platform principal, hotel membership,
-- invitation, guest record, or operational fixture. The sole platform owner is
-- bound later by a separately reviewed postgres operation.

begin;

do $preflight$
begin
  if current_user <> 'postgres' then
    raise exception 'Founder control migration must run as postgres';
  end if;

  if to_regclass('public.organizations') is null
    or to_regclass('public.organization_onboardings') is null
    or to_regclass('public.properties') is null
    or to_regclass('public.unit_categories') is null
    or to_regclass('public.organization_memberships') is null
    or to_regclass('app_private.initial_owner_capabilities') is null
    or to_regclass('app_private.access_invitations') is null
    or to_regprocedure('app_private.authorize_initial_owner(text,uuid)') is null
    or to_regprocedure('app_private.has_recent_totp_step_up(integer)') is null
    or to_regprocedure('public.start_access_invitation_delivery(uuid,uuid,uuid)') is null then
    raise exception 'Ordered migrations 001 through 003 must be applied first';
  end if;

  if to_regclass('app_private.control_platform_owners') is not null
    or to_regclass('app_private.control_owner_access_receipts') is not null
    or to_regclass('app_private.control_platform_audit_events') is not null
    or to_regprocedure('public.control_operator_context()') is not null
    or to_regprocedure('app_private.has_recent_control_recovery(integer)') is not null
    or to_regprocedure('public.control_recovery_target_is_owner(text)') is not null
    or to_regprocedure('public.control_recovery_identity_can_reset()') is not null
    or to_regprocedure('public.control_list_properties(uuid,integer)') is not null
    or to_regprocedure('public.control_get_property(uuid,uuid)') is not null
    or to_regprocedure('public.control_prepare_initial_owner_access(uuid,text,uuid)') is not null
    or to_regprocedure('public.control_start_initial_owner_delivery(uuid,uuid,uuid)') is not null
    or to_regprocedure('public.control_start_initial_owner_delivery_for_property(uuid,uuid,uuid)') is not null then
    raise exception 'Founder control objects already exist; reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

create table app_private.control_platform_owners (
  user_id uuid primary key,
  principal_status text not null default 'active',
  authority_reference text not null,
  active_from timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null,
  created_at timestamptz not null default statement_timestamp(),

  constraint control_platform_owners_user_fk
    foreign key (user_id) references auth.users (id)
    on update restrict on delete restrict,
  constraint control_platform_owners_status_ck
    check (principal_status in ('active', 'suspended', 'revoked')),
  constraint control_platform_owners_authority_ck
    check (
      authority_reference = btrim(authority_reference)
      and authority_reference ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    ),
  constraint control_platform_owners_window_ck
    check (expires_at > active_from and expires_at <= active_from + interval '366 days')
);

create unique index control_platform_owners_one_active_uq
  on app_private.control_platform_owners ((true))
  where principal_status = 'active';

comment on table app_private.control_platform_owners is
  'Database-bound Avenix platform-owner principal. It is mutually exclusive with every hotel membership.';

create table app_private.control_owner_access_receipts (
  request_id uuid primary key,
  actor_user_id uuid not null,
  organization_id uuid not null,
  property_id uuid not null,
  input_digest bytea not null,
  recipient_verifier text not null,
  invitation_id uuid not null unique,
  command_status text not null default 'prepared',
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_owner_access_receipts_actor_fk
    foreign key (actor_user_id)
    references app_private.control_platform_owners (user_id)
    on update restrict on delete restrict,
  constraint control_owner_access_receipts_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict on delete restrict,
  constraint control_owner_access_receipts_invitation_fk
    foreign key (organization_id, property_id, invitation_id)
    references app_private.access_invitations (organization_id, property_id, id)
    on update restrict on delete restrict,
  constraint control_owner_access_receipts_digest_ck
    check (octet_length(input_digest) = 32),
  constraint control_owner_access_receipts_verifier_ck
    check (
      char_length(recipient_verifier) between 55 and 80
      and recipient_verifier ~ '^\$2[aby]\$'
    ),
  constraint control_owner_access_receipts_status_ck
    check (command_status = 'prepared')
);

comment on table app_private.control_owner_access_receipts is
  'Idempotent initial-owner authorization receipts. Recipient identity is retained only as a slow bcrypt verifier.';

create table app_private.control_platform_audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null,
  organization_id uuid,
  property_id uuid,
  action text not null,
  outcome text not null,
  request_id uuid not null unique,
  reason_code text not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_platform_audit_events_actor_fk
    foreign key (actor_user_id)
    references app_private.control_platform_owners (user_id)
    on update restrict on delete restrict,
  constraint control_platform_audit_events_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict on delete restrict,
  constraint control_platform_audit_events_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict on delete restrict,
  constraint control_platform_audit_events_target_ck
    check (
      (organization_id is null and property_id is null)
      or (organization_id is not null and property_id is not null)
    ),
  constraint control_platform_audit_events_action_ck
    check (action ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint control_platform_audit_events_outcome_ck
    check (outcome in ('succeeded', 'denied', 'failed')),
  constraint control_platform_audit_events_reason_ck
    check (reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$')
);

comment on table app_private.control_platform_audit_events is
  'Append-only, PII-minimized evidence for platform-owner control commands.';

create trigger control_owner_access_receipts_append_only
before update or delete on app_private.control_owner_access_receipts
for each row execute function app_private.prevent_audit_mutation();

create trigger control_owner_access_receipts_no_truncate
before truncate on app_private.control_owner_access_receipts
for each statement execute function app_private.prevent_audit_mutation();

create trigger control_platform_audit_events_append_only
before update or delete on app_private.control_platform_audit_events
for each row execute function app_private.prevent_audit_mutation();

create trigger control_platform_audit_events_no_truncate
before truncate on app_private.control_platform_audit_events
for each statement execute function app_private.prevent_audit_mutation();

create or replace function app_private.control_assert_identity_plane_separation()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  candidate_user_id uuid := new.user_id;
begin
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(candidate_user_id::text, 2026082604)
  );

  if tg_table_name = 'control_platform_owners' then
    if exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = candidate_user_id
    ) then
      raise exception using
        errcode = '23514',
        message = 'A hotel identity cannot become a platform owner';
    end if;
  elsif exists (
    select 1
    from app_private.control_platform_owners as owner_principal
    where owner_principal.user_id = candidate_user_id
  ) then
    raise exception using
      errcode = '23514',
      message = 'A platform owner cannot receive hotel membership';
  end if;

  return new;
end;
$$;

alter function app_private.control_assert_identity_plane_separation() owner to postgres;
revoke all on function app_private.control_assert_identity_plane_separation()
  from public, anon, authenticated, service_role;

create trigger control_platform_owners_separate_from_memberships
before insert or update of user_id on app_private.control_platform_owners
for each row execute function app_private.control_assert_identity_plane_separation();

create trigger organization_memberships_separate_from_platform_owner
before insert or update of user_id on public.organization_memberships
for each row execute function app_private.control_assert_identity_plane_separation();

create or replace function app_private.register_control_platform_owner(
  target_user_id uuid,
  request_identifier uuid,
  supplied_authority_reference text,
  principal_expires_at timestamptz
)
returns table (
  registered boolean,
  principal_status text,
  expires_at timestamptz
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  existing_owner app_private.control_platform_owners%rowtype;
  target_user auth.users%rowtype;
begin
  if current_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Only postgres may register the platform owner';
  end if;

  if target_user_id is null
    or request_identifier is null
    or supplied_authority_reference is null
    or principal_expires_at is null
    or principal_expires_at <= statement_timestamp()
    or principal_expires_at > statement_timestamp() + interval '366 days' then
    raise exception using errcode = '22023', message = 'Valid registration inputs are required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(target_user_id::text, 2026082604)
  );

  select auth_user.*
    into strict target_user
  from auth.users as auth_user
  where auth_user.id = target_user_id
    and auth_user.email is not null
    and auth_user.email = lower(btrim(auth_user.email))
    and auth_user.email_confirmed_at is not null
    and auth_user.deleted_at is null
    and not coalesce(auth_user.is_anonymous, false)
    and (auth_user.banned_until is null or auth_user.banned_until <= statement_timestamp())
    and auth_user.aud = 'authenticated'
    and auth_user.role = 'authenticated';

  if not exists (
    select 1
    from auth.mfa_factors as factor
    where factor.user_id = target_user.id
      and factor.factor_type = 'totp'
      and factor.status = 'verified'
  ) then
    raise exception using errcode = '42501', message = 'A verified TOTP factor is required';
  end if;

  if exists (
    select 1
    from public.organization_memberships as membership
    where membership.user_id = target_user.id
  ) then
    raise exception using errcode = '23514', message = 'A hotel identity cannot become a platform owner';
  end if;

  select owner_principal.*
    into existing_owner
  from app_private.control_platform_owners as owner_principal
  where owner_principal.user_id = target_user.id
  for update;

  if found then
    if existing_owner.principal_status <> 'active'
      or existing_owner.expires_at <= statement_timestamp() then
      raise exception using errcode = '55000', message = 'Platform-owner recovery requires a separate reviewed operation';
    end if;

    return query select true, existing_owner.principal_status, existing_owner.expires_at;
    return;
  end if;

  if exists (
    select 1
    from app_private.control_platform_owners as other_owner
    where other_owner.principal_status = 'active'
  ) then
    raise exception using errcode = '23505', message = 'An active platform owner already exists';
  end if;

  insert into app_private.control_platform_owners (
    user_id,
    authority_reference,
    expires_at
  ) values (
    target_user.id,
    supplied_authority_reference,
    principal_expires_at
  )
  returning * into strict existing_owner;

  insert into app_private.control_platform_audit_events (
    actor_user_id,
    action,
    outcome,
    request_id,
    reason_code
  ) values (
    target_user.id,
    'control.platform_owner.register',
    'succeeded',
    request_identifier,
    'founder.authority_recorded'
  );

  return query select true, existing_owner.principal_status, existing_owner.expires_at;
end;
$$;

alter function app_private.register_control_platform_owner(uuid, uuid, text, timestamptz)
  owner to postgres;
revoke all on function app_private.register_control_platform_owner(uuid, uuid, text, timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function app_private.register_control_platform_owner(uuid, uuid, text, timestamptz)
  to postgres;

create or replace function app_private.is_active_control_platform_owner(
  candidate_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select candidate_user_id is not null
    and exists (
      select 1
      from app_private.control_platform_owners as owner_principal
      where owner_principal.user_id = candidate_user_id
        and owner_principal.principal_status = 'active'
        and owner_principal.active_from <= statement_timestamp()
        and owner_principal.expires_at > statement_timestamp()
    )
    and not exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = candidate_user_id
    );
$$;

alter function app_private.is_active_control_platform_owner(uuid) owner to postgres;
revoke all on function app_private.is_active_control_platform_owner(uuid)
  from public, anon, authenticated, service_role;

create or replace function public.control_operator_context()
returns table (
  operator_user_id uuid,
  operator_role text,
  principal_status text,
  assurance_level text,
  recent_totp boolean,
  principal_expires_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    owner_principal.user_id,
    'platform_owner'::text,
    owner_principal.principal_status,
    coalesce((select auth.jwt() ->> 'aal'), 'aal1'),
    app_private.has_recent_totp_step_up(600),
    owner_principal.expires_at
  from app_private.control_platform_owners as owner_principal
  where owner_principal.user_id = (select auth.uid())
    and app_private.is_aal2()
    and app_private.is_active_control_platform_owner(owner_principal.user_id);
$$;

alter function public.control_operator_context() owner to postgres;
revoke all on function public.control_operator_context()
  from public, anon, authenticated, service_role;
grant execute on function public.control_operator_context() to authenticated;

create or replace function app_private.has_recent_control_recovery(
  max_age_seconds integer
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    max_age_seconds between 60 and 1800
    and exists (
      select 1
      from pg_catalog.jsonb_array_elements(
        case
          when pg_catalog.jsonb_typeof(coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)) = 'array'
            then coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)
          else '[]'::jsonb
        end
      ) as method_reference(entry)
      where pg_catalog.jsonb_typeof(method_reference.entry) = 'object'
        and method_reference.entry ->> 'method' = 'recovery'
        and method_reference.entry ->> 'timestamp' ~ '^[0-9]{9,11}$'
        and pg_catalog.to_timestamp(
          (method_reference.entry ->> 'timestamp')::double precision
        ) between statement_timestamp() - (max_age_seconds * interval '1 second')
          and statement_timestamp() + interval '30 seconds'
    ),
    false
  );
$$;

alter function app_private.has_recent_control_recovery(integer) owner to postgres;
revoke all on function app_private.has_recent_control_recovery(integer)
  from public, anon, authenticated, service_role;

create or replace function public.control_recovery_identity_is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.is_active_control_platform_owner((select auth.uid()))
    and app_private.has_recent_control_recovery(600);
$$;

alter function public.control_recovery_identity_is_owner() owner to postgres;
revoke all on function public.control_recovery_identity_is_owner()
  from public, anon, authenticated, service_role;
grant execute on function public.control_recovery_identity_is_owner() to authenticated;

create or replace function public.control_recovery_identity_can_reset()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.is_active_control_platform_owner((select auth.uid()))
    and app_private.has_recent_control_recovery(600)
    and app_private.is_aal2()
    and app_private.has_recent_totp_step_up(600);
$$;

alter function public.control_recovery_identity_can_reset() owner to postgres;
revoke all on function public.control_recovery_identity_can_reset()
  from public, anon, authenticated, service_role;
grant execute on function public.control_recovery_identity_can_reset() to authenticated;

create or replace function public.control_recovery_target_is_owner(
  candidate_email text
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  normalized_email text;
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted recovery worker authorization is required';
  end if;

  begin
    normalized_email := app_private.normalize_access_email(candidate_email);
  exception
    when others then
      return false;
  end;

  return exists (
    select 1
    from auth.users as auth_user
    join app_private.control_platform_owners as owner_principal
      on owner_principal.user_id = auth_user.id
    where lower(btrim(auth_user.email)) = normalized_email
      and auth_user.email_confirmed_at is not null
      and auth_user.deleted_at is null
      and not coalesce(auth_user.is_anonymous, false)
      and (auth_user.banned_until is null or auth_user.banned_until <= statement_timestamp())
      and app_private.is_active_control_platform_owner(auth_user.id)
  );
end;
$$;

alter function public.control_recovery_target_is_owner(text) owner to postgres;
revoke all on function public.control_recovery_target_is_owner(text)
  from public, anon, authenticated, service_role;
grant execute on function public.control_recovery_target_is_owner(text) to service_role;

create or replace function app_private.control_owner_access_status(
  target_organization_id uuid,
  target_property_id uuid
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case capability.capability_status
    when 'dormant' then 'not_configured'
    when 'activated' then 'active'
    when 'invitation_issued' then coalesce((
      select case invitation.delivery_status
        when 'awaiting_delivery' then 'delivery_pending'
        when 'bound' then 'awaiting_owner'
        else 'needs_attention'
      end
      from app_private.access_invitations as invitation
      where invitation.id = capability.invitation_id
        and invitation.organization_id = capability.organization_id
        and invitation.property_id = capability.property_id
    ), 'needs_attention')
    else 'needs_attention'
  end
  from app_private.initial_owner_capabilities as capability
  where capability.organization_id = target_organization_id
    and capability.property_id = target_property_id;
$$;

alter function app_private.control_owner_access_status(uuid, uuid) owner to postgres;
revoke all on function app_private.control_owner_access_status(uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.control_list_properties(
  request_identifier uuid,
  maximum_rows integer default 100
)
returns table (
  organization_id uuid,
  property_id uuid,
  organization_name text,
  property_name text,
  city text,
  country_code text,
  declared_unit_count integer,
  lifecycle_status text,
  owner_access_status text,
  updated_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
begin
  if request_identifier is null or maximum_rows not between 1 and 100 then
    raise exception using errcode = '22023', message = 'Valid list inputs are required';
  end if;

  if not app_private.is_aal2()
    or not app_private.is_active_control_platform_owner(actor_user_id) then
    raise exception using errcode = '42501', message = 'Platform-owner AAL2 access is required';
  end if;

  insert into app_private.control_platform_audit_events (
    actor_user_id, action, outcome, request_id, reason_code
  ) values (
    actor_user_id,
    'control.property.list',
    'succeeded',
    request_identifier,
    'platform_owner.read'
  );

  return query
  select
    organization.id,
    property.id,
    organization.display_name,
    property.display_name,
    property.city,
    property.country_code,
    property.declared_unit_count,
    property.lifecycle_status,
    app_private.control_owner_access_status(organization.id, property.id),
    greatest(organization.updated_at, property.updated_at)
  from public.organizations as organization
  join public.properties as property
    on property.organization_id = organization.id
  order by property.updated_at desc, property.id
  limit maximum_rows;
end;
$$;

alter function public.control_list_properties(uuid, integer) owner to postgres;
revoke all on function public.control_list_properties(uuid, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.control_list_properties(uuid, integer) to authenticated;

create or replace function public.control_get_property(
  target_property_id uuid,
  request_identifier uuid
)
returns table (
  organization_id uuid,
  property_id uuid,
  organization_name text,
  property_name text,
  organization_external_key text,
  property_external_key text,
  city text,
  country_code text,
  timezone_name text,
  declared_unit_count integer,
  lifecycle_status text,
  owner_access_status text,
  source_reference text,
  asserted_on date,
  category_declarations jsonb,
  updated_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
  target_organization_id uuid;
begin
  if target_property_id is null or request_identifier is null then
    raise exception using errcode = '22023', message = 'Property and request identifiers are required';
  end if;

  if not app_private.is_aal2()
    or not app_private.is_active_control_platform_owner(actor_user_id) then
    raise exception using errcode = '42501', message = 'Platform-owner AAL2 access is required';
  end if;

  select property.organization_id
    into strict target_organization_id
  from public.properties as property
  where property.id = target_property_id;

  insert into app_private.control_platform_audit_events (
    actor_user_id,
    organization_id,
    property_id,
    action,
    outcome,
    request_id,
    reason_code
  ) values (
    actor_user_id,
    target_organization_id,
    target_property_id,
    'control.property.read',
    'succeeded',
    request_identifier,
    'platform_owner.read'
  );

  return query
  select
    organization.id,
    property.id,
    organization.display_name,
    property.display_name,
    organization.external_key,
    property.external_key,
    property.city,
    property.country_code,
    property.timezone_name,
    property.declared_unit_count,
    property.lifecycle_status,
    app_private.control_owner_access_status(organization.id, property.id),
    onboarding.source_reference,
    onboarding.asserted_on,
    coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'external_key', category.external_key,
          'display_name', category.display_name,
          'declared_unit_count', category.declared_unit_count
        ) order by category.sort_order, category.external_key
      )
      from public.unit_categories as category
      where category.organization_id = organization.id
        and category.property_id = property.id
        and category.lifecycle_status = 'active'
    ), '[]'::jsonb),
    greatest(organization.updated_at, property.updated_at)
  from public.organizations as organization
  join public.properties as property
    on property.organization_id = organization.id
  join public.organization_onboardings as onboarding
    on onboarding.organization_id = property.organization_id
   and onboarding.id = property.onboarding_id
  where property.id = target_property_id;
end;
$$;

alter function public.control_get_property(uuid, uuid) owner to postgres;
revoke all on function public.control_get_property(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_get_property(uuid, uuid) to authenticated;

create or replace function public.control_prepare_initial_owner_access(
  target_property_id uuid,
  intended_owner_email text,
  request_identifier uuid
)
returns table (
  request_id uuid,
  request_status text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
  actor_email text;
  normalized_email text;
  email_fingerprint bytea;
  input_digest_value bytea;
  recipient_verifier_value text;
  target_organization_id uuid;
  prior_receipt app_private.control_owner_access_receipts%rowtype;
  owner_authorization record;
begin
  if target_property_id is null or intended_owner_email is null or request_identifier is null then
    raise exception using errcode = '22023', message = 'Property, recipient, and request identifiers are required';
  end if;

  if not app_private.is_active_control_platform_owner(actor_user_id)
    or not app_private.has_recent_totp_step_up(600) then
    raise exception using errcode = '42501', message = 'Recent platform-owner TOTP verification is required';
  end if;

  normalized_email := app_private.normalize_access_email(intended_owner_email);
  email_fingerprint := app_private.access_email_fingerprint(normalized_email);
  input_digest_value := app_private.access_input_digest(
    pg_catalog.concat_ws('|', 'control-initial-owner-prepare-v1', target_property_id::text)
  );

  select lower(btrim(auth_user.email))
    into strict actor_email
  from auth.users as auth_user
  where auth_user.id = actor_user_id
    and auth_user.email is not null;

  if normalized_email = actor_email then
    raise exception using
      errcode = '22023',
      message = 'The hotel owner must use a separate account from the platform owner';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082604)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(pg_catalog.encode(email_fingerprint, 'hex'), 2026082003)
  );

  select receipt.*
    into prior_receipt
  from app_private.control_owner_access_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.actor_user_id <> actor_user_id
      or prior_receipt.property_id <> target_property_id
      or prior_receipt.input_digest <> input_digest_value
      or extensions.crypt(
        app_private.access_email_verifier_input(normalized_email),
        prior_receipt.recipient_verifier
      ) <> prior_receipt.recipient_verifier then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return query select request_identifier, 'received'::text;
    return;
  end if;

  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  join public.properties as property
    on property.organization_id = organization.id
  join app_private.initial_owner_capabilities as capability
    on capability.organization_id = organization.id
   and capability.property_id = property.id
  where property.id = target_property_id
    and organization.external_key = 'riad-tifawt'
    and property.external_key = 'riad-tifawt-ouarzazate'
    and organization.lifecycle_status in ('onboarding', 'active')
    and property.lifecycle_status in ('onboarding', 'active')
    and capability.capability_status in ('dormant', 'invitation_issued');

  if exists (
    select 1
    from auth.users as auth_user
    join app_private.control_platform_owners as owner_principal
      on owner_principal.user_id = auth_user.id
    where lower(btrim(auth_user.email)) = normalized_email
  ) then
    raise exception using
      errcode = '22023',
      message = 'The hotel owner must use a separate account from the platform owner';
  end if;

  if (
    select count(*)
    from app_private.control_owner_access_receipts as receipt
    where receipt.actor_user_id = actor_user_id
      and receipt.property_id = target_property_id
      and receipt.occurred_at >= statement_timestamp() - interval '24 hours'
  ) >= 5 then
    raise exception using errcode = '42901', message = 'The owner-access request limit has been reached';
  end if;

  select authorization_result.*
    into strict owner_authorization
  from app_private.authorize_initial_owner(
    normalized_email,
    request_identifier
  ) as authorization_result;

  recipient_verifier_value := extensions.crypt(
    app_private.access_email_verifier_input(normalized_email),
    extensions.gen_salt('bf', 10)
  );

  insert into app_private.control_owner_access_receipts (
    request_id,
    actor_user_id,
    organization_id,
    property_id,
    input_digest,
    recipient_verifier,
    invitation_id
  ) values (
    request_identifier,
    actor_user_id,
    target_organization_id,
    target_property_id,
    input_digest_value,
    recipient_verifier_value,
    owner_authorization.invitation_id
  );

  insert into app_private.control_platform_audit_events (
    actor_user_id,
    organization_id,
    property_id,
    action,
    outcome,
    request_id,
    reason_code
  ) values (
    actor_user_id,
    target_organization_id,
    target_property_id,
    'control.initial_owner.prepare',
    'succeeded',
    request_identifier,
    'platform_owner.authorized'
  );

  return query select request_identifier, 'received'::text;
end;
$$;

alter function public.control_prepare_initial_owner_access(uuid, text, uuid) owner to postgres;
revoke all on function public.control_prepare_initial_owner_access(uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_prepare_initial_owner_access(uuid, text, uuid)
  to authenticated;

create or replace function public.control_start_initial_owner_delivery(
  authorization_request_identifier uuid,
  worker_identifier uuid,
  delivery_request_identifier uuid
)
returns table (
  attempt_id uuid,
  invitation_id uuid,
  delivery_email text,
  lease_expires_at timestamptz,
  already_completed boolean,
  completion_outcome text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  resolved_invitation_id uuid;
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted delivery worker authorization is required';
  end if;

  if authorization_request_identifier is null
    or worker_identifier is null
    or delivery_request_identifier is null then
    raise exception using errcode = '22023', message = 'Authorization, worker, and request identifiers are required';
  end if;

  select receipt.invitation_id
    into strict resolved_invitation_id
  from app_private.control_owner_access_receipts as receipt
  where receipt.request_id = authorization_request_identifier
    and receipt.command_status = 'prepared';

  return query
  select delivery.*
  from public.start_access_invitation_delivery(
    resolved_invitation_id,
    worker_identifier,
    delivery_request_identifier
  ) as delivery;
end;
$$;

alter function public.control_start_initial_owner_delivery(uuid, uuid, uuid) owner to postgres;
revoke all on function public.control_start_initial_owner_delivery(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_start_initial_owner_delivery(uuid, uuid, uuid)
  to service_role;

create or replace function public.control_start_initial_owner_delivery_for_property(
  target_property_id uuid,
  worker_identifier uuid,
  delivery_request_identifier uuid
)
returns table (
  attempt_id uuid,
  invitation_id uuid,
  delivery_email text,
  lease_expires_at timestamptz,
  already_completed boolean,
  completion_outcome text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  resolved_invitation_id uuid;
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted delivery worker authorization is required';
  end if;

  if target_property_id is null
    or worker_identifier is null
    or delivery_request_identifier is null then
    raise exception using errcode = '22023', message = 'Property, worker, and request identifiers are required';
  end if;

  select receipt.invitation_id
    into strict resolved_invitation_id
  from app_private.control_owner_access_receipts as receipt
  join app_private.initial_owner_capabilities as capability
    on capability.organization_id = receipt.organization_id
   and capability.property_id = receipt.property_id
   and capability.invitation_id = receipt.invitation_id
  where receipt.property_id = target_property_id
    and receipt.command_status = 'prepared'
    and capability.capability_status = 'invitation_issued'
  order by receipt.occurred_at desc
  limit 1;

  return query
  select delivery.*
  from public.start_access_invitation_delivery(
    resolved_invitation_id,
    worker_identifier,
    delivery_request_identifier
  ) as delivery;
end;
$$;

alter function public.control_start_initial_owner_delivery_for_property(uuid, uuid, uuid)
  owner to postgres;
revoke all on function public.control_start_initial_owner_delivery_for_property(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_start_initial_owner_delivery_for_property(uuid, uuid, uuid)
  to service_role;

alter table app_private.control_platform_owners enable row level security;
alter table app_private.control_platform_owners force row level security;
alter table app_private.control_owner_access_receipts enable row level security;
alter table app_private.control_owner_access_receipts force row level security;
alter table app_private.control_platform_audit_events enable row level security;
alter table app_private.control_platform_audit_events force row level security;

revoke all privileges on table
  app_private.control_platform_owners,
  app_private.control_owner_access_receipts,
  app_private.control_platform_audit_events
from public, anon, authenticated, service_role;

do $postflight$
declare
  target_organization_id uuid;
  target_property_id uuid;
begin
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

  if (select count(*) from app_private.control_platform_owners) <> 0
    or (select count(*) from app_private.control_owner_access_receipts) <> 0
    or (select count(*) from app_private.control_platform_audit_events) <> 0 then
    raise exception 'Founder control migration must not provision identities or commands';
  end if;

  if (
    select coalesce(sum(category.declared_unit_count), 0)
    from public.unit_categories as category
    where category.organization_id = target_organization_id
      and category.property_id = target_property_id
      and category.lifecycle_status = 'active'
  ) <> 12 then
    raise exception 'Riad Tifawt category declaration changed unexpectedly';
  end if;

  if has_function_privilege('anon', 'public.control_operator_context()', 'EXECUTE')
    or has_function_privilege('service_role', 'public.control_operator_context()', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.control_operator_context()', 'EXECUTE')
    or has_function_privilege('anon', 'public.control_recovery_identity_is_owner()', 'EXECUTE')
    or has_function_privilege('service_role', 'public.control_recovery_identity_is_owner()', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.control_recovery_identity_is_owner()', 'EXECUTE')
    or has_function_privilege('anon', 'public.control_recovery_identity_can_reset()', 'EXECUTE')
    or has_function_privilege('service_role', 'public.control_recovery_identity_can_reset()', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.control_recovery_identity_can_reset()', 'EXECUTE')
    or has_function_privilege('anon', 'public.control_recovery_target_is_owner(text)', 'EXECUTE')
    or has_function_privilege('authenticated', 'public.control_recovery_target_is_owner(text)', 'EXECUTE')
    or not has_function_privilege('service_role', 'public.control_recovery_target_is_owner(text)', 'EXECUTE')
    or has_function_privilege('anon', 'public.control_prepare_initial_owner_access(uuid,text,uuid)', 'EXECUTE')
    or has_function_privilege('service_role', 'public.control_prepare_initial_owner_access(uuid,text,uuid)', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.control_prepare_initial_owner_access(uuid,text,uuid)', 'EXECUTE')
    or has_function_privilege('authenticated', 'public.control_start_initial_owner_delivery(uuid,uuid,uuid)', 'EXECUTE')
    or not has_function_privilege('service_role', 'public.control_start_initial_owner_delivery(uuid,uuid,uuid)', 'EXECUTE')
    or has_function_privilege('authenticated', 'public.control_start_initial_owner_delivery_for_property(uuid,uuid,uuid)', 'EXECUTE')
    or not has_function_privilege('service_role', 'public.control_start_initial_owner_delivery_for_property(uuid,uuid,uuid)', 'EXECUTE') then
    raise exception 'Founder control function grants are incorrect';
  end if;
end;
$postflight$;

commit;
