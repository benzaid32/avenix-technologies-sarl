-- LOCAL PROPOSAL ONLY. Do not apply directly to any Supabase project.
-- Depends on proposals/001_initial_tenancy.sql.
--
-- Scope:
--   * invitation-only receptionist access managed by an authorized owner;
--   * no membership before atomic invitation acceptance;
--   * AAL2 for every current pilot-data read and every access command;
--   * no plaintext invitation email or raw bearer token at rest;
--   * append-only access history and no membership hard delete.
--
-- This proposal seeds only the CEO-approved 24-hour invitation-lifetime policy
-- for the existing Riad Tifawt tenant. It does not seed an email address, Auth
-- user, role, permission, membership, property assignment, invitation, or password.

begin;

do $preflight$
declare
  required_relation text;
  required_function text;
  target_signature text;
  observed_boolean boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Reception access proposal must be reviewed and run as the Supabase postgres migration owner';
  end if;

  select role.rolbypassrls
    into strict observed_boolean
  from pg_catalog.pg_roles as role
  where role.rolname = current_user;

  if not observed_boolean then
    raise exception 'The postgres migration owner must retain BYPASSRLS for forced-RLS definer functions';
  end if;

  if to_regnamespace('app_private') is null then
    raise exception 'Required app_private schema is missing; apply and verify proposal 001 first';
  end if;

  if (
    select pg_catalog.pg_get_userbyid(namespace.nspowner)
    from pg_catalog.pg_namespace as namespace
    where namespace.oid = to_regnamespace('app_private')
  ) <> 'postgres' then
    raise exception 'Required app_private schema must be owned by postgres';
  end if;

  foreach required_relation in array array[
    'public.organizations',
    'public.organization_onboardings',
    'public.properties',
    'public.unit_categories',
    'public.units',
    'public.organization_roles',
    'public.organization_role_permissions',
    'public.organization_memberships',
    'public.property_assignments',
    'app_private.audit_events'
  ] loop
    if to_regclass(required_relation) is null then
      raise exception 'Required proposal 001 relation % is missing', required_relation;
    end if;

    if (
      select pg_catalog.pg_get_userbyid(relation.relowner)
      from pg_catalog.pg_class as relation
      where relation.oid = to_regclass(required_relation)
    ) <> 'postgres' then
      raise exception 'Required proposal 001 relation % must be owned by postgres', required_relation;
    end if;
  end loop;

  foreach required_function in array array[
    'app_private.set_updated_at()',
    'app_private.has_property_permission(uuid,uuid,text)',
    'app_private.prevent_identity_reparenting()'
  ] loop
    if to_regprocedure(required_function) is null then
      raise exception 'Required proposal 001 function % is missing', required_function;
    end if;

    if (
      select pg_catalog.pg_get_userbyid(procedure.proowner)
      from pg_catalog.pg_proc as procedure
      where procedure.oid = to_regprocedure(required_function)
    ) <> 'postgres' then
      raise exception 'Required proposal 001 function % must be owned by postgres', required_function;
    end if;
  end loop;

  if to_regprocedure('extensions.digest(bytea,text)') is null then
    raise exception 'pgcrypto digest(bytea,text) must exist in the extensions schema before review';
  end if;

  if to_regrole('supabase_auth_admin') is null then
    raise exception 'Supabase Auth database role supabase_auth_admin is missing';
  end if;

  if to_regclass('app_private.reception_invitation_policies') is not null
    or to_regclass('app_private.reception_invitations') is not null then
    raise exception 'Reception invitation objects already exist; stop and reconcile migration history';
  end if;

  -- PostgREST overload resolution must not inherit an unreviewed sibling RPC.
  -- Reject every pre-existing overload by name, not only exact signatures.
  if exists (
    select 1
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = procedure.pronamespace
    where (
      namespace.nspname = 'public'
      and procedure.proname in (
        'create_reception_invitation',
        'revoke_reception_invitation',
        'accept_reception_invitation',
        'manage_receptionist_access',
        'list_reception_team',
        'list_reception_invitations'
      )
    ) or (
      namespace.nspname = 'app_private'
      and procedure.proname in (
        'email_fingerprint',
        'invitation_token_digest',
        'require_reception_owner',
        'assert_reception_invitation',
        'prevent_access_history_delete',
        'create_reception_invitation',
        'revoke_reception_invitation',
        'accept_reception_invitation',
        'manage_receptionist_access',
        'masked_email_hint',
        'list_reception_team',
        'list_reception_invitations',
        'before_user_created_reception_invitation'
      )
    )
  ) then
    raise exception 'A target reception routine name or overload already exists; stop and reconcile migration history';
  end if;

  -- CREATE OR REPLACE must never overwrite an unrelated or partially applied
  -- routine. Every signature introduced below must be absent at preflight.
  foreach target_signature in array array[
    'app_private.email_fingerprint(text)',
    'app_private.invitation_token_digest(text)',
    'app_private.require_reception_owner(uuid,uuid)',
    'app_private.assert_reception_invitation()',
    'app_private.prevent_access_history_delete()',
    'app_private.create_reception_invitation(uuid,uuid,bytea,bytea,uuid)',
    'app_private.revoke_reception_invitation(uuid,text,uuid)',
    'app_private.accept_reception_invitation(text,uuid)',
    'app_private.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)',
    'app_private.masked_email_hint(text)',
    'app_private.list_reception_team(uuid,uuid,uuid)',
    'app_private.list_reception_invitations(uuid,uuid,uuid)',
    'app_private.before_user_created_reception_invitation(jsonb)',
    'public.create_reception_invitation(uuid,uuid,bytea,bytea,uuid)',
    'public.revoke_reception_invitation(uuid,text,uuid)',
    'public.accept_reception_invitation(text,uuid)',
    'public.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)',
    'public.list_reception_team(uuid,uuid,uuid)',
    'public.list_reception_invitations(uuid,uuid,uuid)'
  ] loop
    if to_regprocedure(target_signature) is not null then
      raise exception 'Target function % already exists; stop and reconcile migration history', target_signature;
    end if;
  end loop;

  if exists (
    select 1
    from pg_catalog.pg_trigger as trigger
    join pg_catalog.pg_class as relation on relation.oid = trigger.tgrelid
    join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
    where not trigger.tgisinternal
      and (namespace.nspname, relation.relname, trigger.tgname) in (
        ('public', 'organization_memberships', 'organization_memberships_prevent_delete'),
        ('public', 'organization_memberships', 'organization_memberships_prevent_truncate'),
        ('public', 'organization_memberships', 'organization_memberships_prevent_role_change'),
        ('public', 'property_assignments', 'property_assignments_prevent_delete'),
        ('public', 'property_assignments', 'property_assignments_prevent_truncate')
      )
  ) then
    raise exception 'One or more target access-history triggers already exist; stop and reconcile migration history';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_policy as policy
    join pg_catalog.pg_class as relation on relation.oid = policy.polrelid
    join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
    where namespace.nspname = 'public'
      and (relation.relname, policy.polname) in (
        ('organizations', 'organizations_select_aal2'),
        ('organization_onboardings', 'organization_onboardings_select_aal2'),
        ('properties', 'properties_select_aal2'),
        ('unit_categories', 'unit_categories_select_aal2'),
        ('units', 'units_select_aal2'),
        ('organization_roles', 'organization_roles_select_aal2'),
        ('organization_role_permissions', 'organization_role_permissions_select_aal2'),
        ('organization_memberships', 'organization_memberships_select_aal2'),
        ('property_assignments', 'property_assignments_select_aal2')
      )
  ) then
    raise exception 'One or more target AAL2 policies already exist; stop and reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

create table app_private.reception_invitation_policies (
  organization_id uuid primary key,
  maximum_lifetime_seconds integer not null,
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint reception_invitation_policies_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict
    on delete restrict,
  constraint reception_invitation_policies_lifetime_ck
    check (
      maximum_lifetime_seconds between 1 and 604800
    )
);

comment on table app_private.reception_invitation_policies is
  'Private per-tenant receptionist invitation lifetime. Riad Tifawt receives the CEO-approved 24-hour pilot value; any tenant without a reviewed value fails closed.';

comment on constraint reception_invitation_policies_lifetime_ck
  on app_private.reception_invitation_policies is
  'Seven days is a technical maximum, not the product expiry promise. Each tenant must configure a reviewed shorter or equal operational value.';

-- CEO-approved pilot setting. This is operational security configuration for
-- the already recorded Riad Tifawt tenant, not a contact, identity, role,
-- membership, invitation, or claim about the customer.
do $configure_riad_invitation_lifetime$
declare
  target_organization_id uuid;
  configured_lifetime interval;
begin
  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt';

  insert into app_private.reception_invitation_policies (
    organization_id,
    maximum_lifetime_seconds
  ) values (
    target_organization_id,
    86400
  )
  on conflict (organization_id) do nothing;

  select pg_catalog.make_interval(secs => policy.maximum_lifetime_seconds)
    into strict configured_lifetime
  from app_private.reception_invitation_policies as policy
  where policy.organization_id = target_organization_id;

  if configured_lifetime <> interval '24 hours' then
    raise exception 'Existing Riad Tifawt invitation lifetime conflicts with the CEO-approved 24-hour pilot policy';
  end if;
end;
$configure_riad_invitation_lifetime$;

create table app_private.reception_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  role_id uuid not null,
  invitee_email_fingerprint bytea not null,
  token_digest bytea not null,
  invitation_status text not null default 'pending',
  created_by_user_id uuid not null,
  creation_request_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null,
  accepted_by_user_id uuid,
  accepted_at timestamptz,
  revoked_by_user_id uuid,
  revoked_at timestamptz,
  revocation_reason_code text,
  expired_at timestamptz,

  constraint reception_invitations_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint reception_invitations_role_fk
    foreign key (organization_id, role_id)
    references public.organization_roles (organization_id, id)
    on update restrict
    on delete restrict,
  constraint reception_invitations_creator_membership_fk
    foreign key (organization_id, created_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint reception_invitations_acceptor_membership_fk
    foreign key (organization_id, accepted_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint reception_invitations_revoker_membership_fk
    foreign key (organization_id, revoked_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint reception_invitations_tenant_identity_uq
    unique (organization_id, id),
  constraint reception_invitations_creation_request_uq
    unique (organization_id, creation_request_id),
  constraint reception_invitations_token_digest_uq
    unique (token_digest),
  constraint reception_invitations_email_fingerprint_ck
    check (octet_length(invitee_email_fingerprint) = 32),
  constraint reception_invitations_token_digest_ck
    check (octet_length(token_digest) = 32),
  constraint reception_invitations_expiry_ck
    check (expires_at > created_at),
  constraint reception_invitations_status_ck
    check (invitation_status in ('pending', 'accepted', 'revoked', 'expired')),
  constraint reception_invitations_revocation_reason_ck
    check (
      revocation_reason_code is null
      or revocation_reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    ),
  constraint reception_invitations_lifecycle_ck
    check (
      (
        invitation_status = 'pending'
        and accepted_by_user_id is null
        and accepted_at is null
        and revoked_by_user_id is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is null
      )
      or (
        invitation_status = 'accepted'
        and accepted_by_user_id is not null
        and accepted_at is not null
        and accepted_at >= created_at
        and accepted_at < expires_at
        and revoked_by_user_id is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is null
      )
      or (
        invitation_status = 'revoked'
        and accepted_by_user_id is null
        and accepted_at is null
        and revoked_by_user_id is not null
        and revoked_at is not null
        and revoked_at >= created_at
        and revoked_at < expires_at
        and revocation_reason_code is not null
        and expired_at is null
      )
      or (
        invitation_status = 'expired'
        and accepted_by_user_id is null
        and accepted_at is null
        and revoked_by_user_id is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is not null
        and expired_at >= expires_at
      )
    )
);

comment on table app_private.reception_invitations is
  'Private single-use receptionist invitations. Email is retained only as a SHA-256 equality fingerprint and the high-entropy bearer token only as a SHA-256 digest. Both remain sensitive pseudonymous data.';

comment on column app_private.reception_invitations.invitee_email_fingerprint is
  'SHA-256 of the trimmed lowercase canonical Auth email. It is pseudonymous PII, not anonymized data, and must never enter logs or analytics.';

comment on column app_private.reception_invitations.token_digest is
  'SHA-256 digest of an independently generated 256-bit base64url bearer token. The raw token must never be persisted or logged.';

create unique index reception_invitations_pending_recipient_uq
  on app_private.reception_invitations (
    organization_id,
    property_id,
    invitee_email_fingerprint
  )
  where invitation_status = 'pending';

create index reception_invitations_property_status_expiry_idx
  on app_private.reception_invitations (
    organization_id,
    property_id,
    invitation_status,
    expires_at
  );

-- The Auth Before User Created hook has no tenant identifier. Keep its
-- fingerprint/expiry lookup indexed so account creation cannot degrade into a
-- global invitation scan as tenant volume grows.
create index reception_invitations_pending_hook_lookup_idx
  on app_private.reception_invitations (
    invitee_email_fingerprint,
    expires_at
  )
  where invitation_status = 'pending';

create index reception_invitations_creator_idx
  on app_private.reception_invitations (
    organization_id,
    created_by_user_id,
    created_at desc
  );

create index reception_invitations_acceptor_membership_idx
  on app_private.reception_invitations (organization_id, accepted_by_user_id)
  where accepted_by_user_id is not null;

create index reception_invitations_revoker_membership_idx
  on app_private.reception_invitations (organization_id, revoked_by_user_id)
  where revoked_by_user_id is not null;

create trigger reception_invitation_policies_set_updated_at
before update on app_private.reception_invitation_policies
for each row execute function app_private.set_updated_at();

create or replace function app_private.email_fingerprint(candidate_email text)
returns bytea
language plpgsql
immutable
security invoker
set search_path = ''
as $$
declare
  normalized_email text;
begin
  normalized_email := lower(btrim(candidate_email));

  if normalized_email is null
    or char_length(normalized_email) not between 3 and 320
    or normalized_email !~ '^[^[:space:]@]+@[^[:space:]@]+$' then
    raise exception using
      errcode = '22023',
      message = 'A valid invitation email is required';
  end if;

  return extensions.digest(
    pg_catalog.convert_to(normalized_email, 'UTF8'),
    'sha256'
  );
end;
$$;

alter function app_private.email_fingerprint(text) owner to postgres;
revoke all on function app_private.email_fingerprint(text)
  from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.invitation_token_digest(invitation_token text)
returns bytea
language plpgsql
immutable
security invoker
set search_path = ''
as $$
begin
  if invitation_token is null
    or invitation_token !~ '^[A-Za-z0-9_-]{43}$' then
    raise exception using
      errcode = '22023',
      message = 'Invitation token format is invalid';
  end if;

  return extensions.digest(
    pg_catalog.convert_to(invitation_token, 'UTF8'),
    'sha256'
  );
end;
$$;

alter function app_private.invitation_token_digest(text) owner to postgres;
revoke all on function app_private.invitation_token_digest(text)
  from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.require_reception_owner(
  target_organization_id uuid,
  target_property_id uuid
)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
begin
  if actor_user_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using
      errcode = '42501',
      message = 'AAL2 owner authentication is required';
  end if;

  if not exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    join public.organization_role_permissions as permission
      on permission.organization_id = role.organization_id
     and permission.role_id = role.id
    join public.property_assignments as assignment
      on assignment.organization_id = membership.organization_id
     and assignment.user_id = membership.user_id
    join public.organizations as organization
      on organization.id = membership.organization_id
    join public.properties as property
      on property.organization_id = assignment.organization_id
     and property.id = assignment.property_id
    where membership.organization_id = target_organization_id
      and membership.user_id = actor_user_id
      and membership.membership_status = 'active'
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active'
      and permission.permission_key = 'membership.reception.manage'
      and assignment.property_id = target_property_id
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.lifecycle_status in ('onboarding', 'active')
  ) then
    raise exception using
      errcode = '42501',
      message = 'Active owner permission for this property is required';
  end if;

  return actor_user_id;
end;
$$;

alter function app_private.require_reception_owner(uuid, uuid) owner to postgres;
revoke all on function app_private.require_reception_owner(uuid, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.assert_reception_invitation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  policy_maximum_lifetime_seconds integer;
begin
  if tg_op = 'INSERT' then
    if not exists (
      select 1
      from public.organization_roles as role
      where role.organization_id = new.organization_id
        and role.id = new.role_id
        and role.external_key = 'receptionist'
        and not role.is_privileged
        and role.lifecycle_status = 'active'
    ) then
      raise exception using
        errcode = '23514',
        message = 'Reception invitations may target only the active non-privileged receptionist role';
    end if;

    select policy.maximum_lifetime_seconds
      into policy_maximum_lifetime_seconds
    from app_private.reception_invitation_policies as policy
    where policy.organization_id = new.organization_id;

    if policy_maximum_lifetime_seconds is null then
      raise exception using
        errcode = '23514',
        message = 'A reviewed reception invitation lifetime policy is required';
    end if;

    if new.expires_at <> new.created_at
      + pg_catalog.make_interval(secs => policy_maximum_lifetime_seconds) then
      raise exception using
        errcode = '23514',
        message = 'Invitation expiry must equal the configured tenant lifetime';
    end if;

    if not exists (
      select 1
      from public.organization_memberships as membership
      join public.organization_roles as role
        on role.organization_id = membership.organization_id
       and role.id = membership.role_id
      join public.organization_role_permissions as permission
        on permission.organization_id = role.organization_id
       and permission.role_id = role.id
      join public.property_assignments as assignment
        on assignment.organization_id = membership.organization_id
       and assignment.user_id = membership.user_id
      where membership.organization_id = new.organization_id
        and membership.user_id = new.created_by_user_id
        and membership.membership_status = 'active'
        and role.external_key = 'owner'
        and role.is_privileged
        and role.lifecycle_status = 'active'
        and permission.permission_key = 'membership.reception.manage'
        and assignment.property_id = new.property_id
    ) then
      raise exception using
        errcode = '23514',
      message = 'Invitation creator is not an active authorized owner for the property';
    end if;
  elsif old.invitation_status <> 'pending'
    or new.invitation_status = 'pending' then
    raise exception using
      errcode = '55000',
      message = 'Invitation terminal history cannot be changed';
  end if;

  return new;
end;
$$;

alter function app_private.assert_reception_invitation() owner to postgres;
revoke all on function app_private.assert_reception_invitation()
  from public, anon, authenticated, service_role, supabase_auth_admin;

create trigger reception_invitations_assert_scope
before insert or update on app_private.reception_invitations
for each row execute function app_private.assert_reception_invitation();

create trigger reception_invitations_prevent_identity_reparenting
before update of
  id,
  organization_id,
  property_id,
  role_id,
  invitee_email_fingerprint,
  token_digest,
  created_by_user_id,
  creation_request_id,
  created_at,
  expires_at
on app_private.reception_invitations
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.role_id is distinct from new.role_id
  or old.invitee_email_fingerprint is distinct from new.invitee_email_fingerprint
  or old.token_digest is distinct from new.token_digest
  or old.created_by_user_id is distinct from new.created_by_user_id
  or old.creation_request_id is distinct from new.creation_request_id
  or old.created_at is distinct from new.created_at
  or old.expires_at is distinct from new.expires_at
)
execute function app_private.prevent_identity_reparenting();

create or replace function app_private.prevent_access_history_delete()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  raise exception using
    errcode = '55000',
    message = 'Access-control history cannot be hard-deleted; use an explicit lifecycle transition';
end;
$$;

alter function app_private.prevent_access_history_delete() owner to postgres;
revoke all on function app_private.prevent_access_history_delete()
  from public, anon, authenticated, service_role, supabase_auth_admin;

create trigger reception_invitations_prevent_delete
before delete on app_private.reception_invitations
for each row execute function app_private.prevent_access_history_delete();

create trigger reception_invitations_prevent_truncate
before truncate on app_private.reception_invitations
for each statement execute function app_private.prevent_access_history_delete();

create trigger organization_memberships_prevent_delete
before delete on public.organization_memberships
for each row execute function app_private.prevent_access_history_delete();

create trigger organization_memberships_prevent_truncate
before truncate on public.organization_memberships
for each statement execute function app_private.prevent_access_history_delete();

create trigger property_assignments_prevent_delete
before delete on public.property_assignments
for each row execute function app_private.prevent_access_history_delete();

create trigger property_assignments_prevent_truncate
before truncate on public.property_assignments
for each statement execute function app_private.prevent_access_history_delete();

create trigger organization_memberships_prevent_role_change
before update of role_id on public.organization_memberships
for each row
when (old.role_id is distinct from new.role_id)
execute function app_private.prevent_identity_reparenting();

create or replace function app_private.create_reception_invitation(
  target_organization_id uuid,
  target_property_id uuid,
  invitee_email_fingerprint bytea,
  invitation_token_digest bytea,
  request_identifier uuid
)
returns table (
  invitation_id uuid,
  invitation_status text,
  invitation_expires_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
  target_role_id uuid;
  existing_invitation app_private.reception_invitations%rowtype;
  new_invitation app_private.reception_invitations%rowtype;
  expired_invitation_id uuid;
  configured_lifetime_seconds integer;
begin
  if request_identifier is null then
    raise exception using errcode = '22023', message = 'A request identifier is required';
  end if;

  actor_user_id := app_private.require_reception_owner(
    target_organization_id,
    target_property_id
  );

  if invitee_email_fingerprint is null
    or invitation_token_digest is null
    or octet_length(invitee_email_fingerprint) <> 32
    or octet_length(invitation_token_digest) <> 32 then
    raise exception using
      errcode = '22023',
      message = 'Invitation fingerprints must be 32-byte SHA-256 values';
  end if;

  -- Serialize retries that share the tenant-scoped idempotency key. This
  -- closes the concurrent check-then-insert race without widening authority.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      target_organization_id::text || ':' || request_identifier::text,
      0
    )
  );

  select invitation.*
    into existing_invitation
  from app_private.reception_invitations as invitation
  where invitation.organization_id = target_organization_id
    and invitation.creation_request_id = request_identifier;

  if found then
    if existing_invitation.property_id <> target_property_id
      or existing_invitation.created_by_user_id <> actor_user_id
      or existing_invitation.invitee_email_fingerprint <> invitee_email_fingerprint
      or existing_invitation.token_digest <> invitation_token_digest then
      raise exception using
        errcode = '22000',
        message = 'The request identifier was already used with different invitation input';
    end if;

    return query select
      existing_invitation.id,
      existing_invitation.invitation_status,
      existing_invitation.expires_at;
    return;
  end if;

  select policy.maximum_lifetime_seconds
    into strict configured_lifetime_seconds
  from app_private.reception_invitation_policies as policy
  where policy.organization_id = target_organization_id;

  select role.id
    into strict target_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
    and role.lifecycle_status = 'active';

  if exists (
    select 1
    from auth.users as invited_user
    join public.organization_memberships as membership
      on membership.user_id = invited_user.id
     and membership.organization_id = target_organization_id
    where case
      when invited_user.email is not null
        and char_length(lower(btrim(invited_user.email))) between 3 and 320
        and lower(btrim(invited_user.email)) ~ '^[^[:space:]@]+@[^[:space:]@]+$'
      then app_private.email_fingerprint(invited_user.email)
      else null
    end = invitee_email_fingerprint
  ) then
    raise exception using
      errcode = '23505',
      message = 'That person already has organization membership history';
  end if;

  for expired_invitation_id in
    update app_private.reception_invitations as invitation
    set invitation_status = 'expired',
        expired_at = statement_timestamp()
    where invitation.organization_id = target_organization_id
      and invitation.property_id = target_property_id
      and invitation.invitee_email_fingerprint = invitee_email_fingerprint
      and invitation.invitation_status = 'pending'
      and invitation.expires_at <= statement_timestamp()
    returning invitation.id
  loop
    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_user_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      request_id,
      reason_code
    ) values (
      target_organization_id,
      target_property_id,
      actor_user_id,
      'user',
      'membership.reception.invitation.expire',
      'succeeded',
      'reception_invitation',
      expired_invitation_id,
      request_identifier,
      'invitation.expired_before_reissue'
    );
  end loop;

  insert into app_private.reception_invitations (
    organization_id,
    property_id,
    role_id,
    invitee_email_fingerprint,
    token_digest,
    created_by_user_id,
    creation_request_id,
    expires_at
  ) values (
    target_organization_id,
    target_property_id,
    target_role_id,
    invitee_email_fingerprint,
    invitation_token_digest,
    actor_user_id,
    request_identifier,
    statement_timestamp()
      + pg_catalog.make_interval(secs => configured_lifetime_seconds)
  )
  returning * into new_invitation;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id,
    reason_code
  ) values (
    target_organization_id,
    target_property_id,
    actor_user_id,
    'user',
    'membership.reception.invitation.create',
    'succeeded',
    'reception_invitation',
    new_invitation.id,
    request_identifier,
    'owner.invitation_created'
  );

  return query select
    new_invitation.id,
    new_invitation.invitation_status,
    new_invitation.expires_at;
end;
$$;

alter function app_private.create_reception_invitation(
  uuid, uuid, bytea, bytea, uuid
) owner to postgres;
revoke all on function app_private.create_reception_invitation(
  uuid, uuid, bytea, bytea, uuid
) from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.create_reception_invitation(
  uuid, uuid, bytea, bytea, uuid
) to authenticated;

create or replace function app_private.revoke_reception_invitation(
  target_invitation_id uuid,
  revocation_reason text,
  request_identifier uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
  invitation app_private.reception_invitations%rowtype;
begin
  if request_identifier is null
    or revocation_reason is null
    or revocation_reason !~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$' then
    raise exception using
      errcode = '22023',
      message = 'A valid request identifier and reason code are required';
  end if;

  select candidate.*
    into strict invitation
  from app_private.reception_invitations as candidate
  where candidate.id = target_invitation_id
  for update;

  actor_user_id := app_private.require_reception_owner(
    invitation.organization_id,
    invitation.property_id
  );

  if invitation.invitation_status <> 'pending' then
    raise exception using
      errcode = '55000',
      message = 'Only a pending invitation can be revoked';
  end if;

  if invitation.expires_at <= statement_timestamp() then
    update app_private.reception_invitations
    set invitation_status = 'expired',
        expired_at = statement_timestamp()
    where id = invitation.id;

    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_user_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      request_id,
      reason_code
    ) values (
      invitation.organization_id,
      invitation.property_id,
      actor_user_id,
      'user',
      'membership.reception.invitation.expire',
      'succeeded',
      'reception_invitation',
      invitation.id,
      request_identifier,
      'invitation.expired_before_revocation'
    );

    return 'expired';
  end if;

  update app_private.reception_invitations
  set invitation_status = 'revoked',
      revoked_by_user_id = actor_user_id,
      revoked_at = statement_timestamp(),
      revocation_reason_code = revocation_reason
  where id = invitation.id;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id,
    reason_code
  ) values (
    invitation.organization_id,
    invitation.property_id,
    actor_user_id,
    'user',
    'membership.reception.invitation.revoke',
    'succeeded',
    'reception_invitation',
    invitation.id,
    request_identifier,
    revocation_reason
  );

  return 'revoked';
end;
$$;

alter function app_private.revoke_reception_invitation(uuid, text, uuid)
  owner to postgres;
revoke all on function app_private.revoke_reception_invitation(uuid, text, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.revoke_reception_invitation(uuid, text, uuid)
  to authenticated;

create or replace function app_private.accept_reception_invitation(
  invitation_token text,
  request_identifier uuid
)
returns table (
  accepted boolean,
  accepted_organization_id uuid,
  accepted_property_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
  actor_email text;
  actor_email_confirmed_at timestamptz;
  supplied_token_digest bytea;
  invitation app_private.reception_invitations%rowtype;
begin
  if actor_user_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using
      errcode = '42501',
      message = 'AAL2 authentication is required before invitation acceptance';
  end if;

  if request_identifier is null then
    raise exception using errcode = '22023', message = 'A request identifier is required';
  end if;

  begin
    supplied_token_digest := app_private.invitation_token_digest(invitation_token);
  exception
    when invalid_parameter_value then
      return query select false, null::uuid, null::uuid;
      return;
  end;

  if supplied_token_digest is null then
    return query select false, null::uuid, null::uuid;
    return;
  end if;

  select candidate.*
    into invitation
  from app_private.reception_invitations as candidate
  where candidate.token_digest = supplied_token_digest
  for update;

  if not found or invitation.invitation_status <> 'pending' then
    return query select false, null::uuid, null::uuid;
    return;
  end if;

  select user_record.email, user_record.email_confirmed_at
    into actor_email, actor_email_confirmed_at
  from auth.users as user_record
  where user_record.id = actor_user_id;

  if actor_email is null
    or actor_email_confirmed_at is null
    or app_private.email_fingerprint(actor_email)
      <> invitation.invitee_email_fingerprint then
    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_user_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      request_id,
      reason_code
    ) values (
      invitation.organization_id,
      invitation.property_id,
      actor_user_id,
      'user',
      'membership.reception.invitation.accept',
      'denied',
      'reception_invitation',
      invitation.id,
      request_identifier,
      'invitation.identity_mismatch'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  if invitation.expires_at <= statement_timestamp() then
    update app_private.reception_invitations
    set invitation_status = 'expired',
        expired_at = statement_timestamp()
    where id = invitation.id;

    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_user_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      request_id,
      reason_code
    ) values (
      invitation.organization_id,
      invitation.property_id,
      actor_user_id,
      'user',
      'membership.reception.invitation.accept',
      'failed',
      'reception_invitation',
      invitation.id,
      request_identifier,
      'invitation.expired'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  if not exists (
    select 1
    from public.organization_roles as invited_role
    join public.organizations as organization
      on organization.id = invited_role.organization_id
    join public.properties as property
      on property.organization_id = organization.id
    join public.organization_memberships as creator_membership
      on creator_membership.organization_id = organization.id
     and creator_membership.user_id = invitation.created_by_user_id
    join public.organization_roles as creator_role
      on creator_role.organization_id = creator_membership.organization_id
     and creator_role.id = creator_membership.role_id
    join public.organization_role_permissions as creator_permission
      on creator_permission.organization_id = creator_role.organization_id
     and creator_permission.role_id = creator_role.id
    join public.property_assignments as creator_assignment
      on creator_assignment.organization_id = creator_membership.organization_id
     and creator_assignment.user_id = creator_membership.user_id
    where invited_role.organization_id = invitation.organization_id
      and invited_role.id = invitation.role_id
      and invited_role.external_key = 'receptionist'
      and not invited_role.is_privileged
      and invited_role.lifecycle_status = 'active'
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.id = invitation.property_id
      and property.lifecycle_status in ('onboarding', 'active')
      and creator_membership.membership_status = 'active'
      and creator_role.external_key = 'owner'
      and creator_role.is_privileged
      and creator_role.lifecycle_status = 'active'
      and creator_permission.permission_key = 'membership.reception.manage'
      and creator_assignment.property_id = invitation.property_id
  ) or exists (
    select 1
    from public.organization_memberships as membership
    where membership.organization_id = invitation.organization_id
      and membership.user_id = actor_user_id
  ) then
    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_user_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      request_id,
      reason_code
    ) values (
      invitation.organization_id,
      invitation.property_id,
      actor_user_id,
      'user',
      'membership.reception.invitation.accept',
      'denied',
      'reception_invitation',
      invitation.id,
      request_identifier,
      'invitation.scope_or_membership_invalid'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  insert into public.organization_memberships (
    organization_id,
    user_id,
    role_id,
    membership_status
  ) values (
    invitation.organization_id,
    actor_user_id,
    invitation.role_id,
    'active'
  );

  insert into public.property_assignments (
    organization_id,
    property_id,
    user_id
  ) values (
    invitation.organization_id,
    invitation.property_id,
    actor_user_id
  );

  update app_private.reception_invitations
  set invitation_status = 'accepted',
      accepted_by_user_id = actor_user_id,
      accepted_at = statement_timestamp()
  where id = invitation.id
    and invitation_status = 'pending';

  if not found then
    raise exception using
      errcode = '40001',
      message = 'Invitation was consumed concurrently';
  end if;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id,
    reason_code
  ) values (
    invitation.organization_id,
    invitation.property_id,
    actor_user_id,
    'user',
    'membership.reception.invitation.accept',
    'succeeded',
    'reception_invitation',
    invitation.id,
    request_identifier,
    'invitation.accepted'
  );

  return query select true, invitation.organization_id, invitation.property_id;
end;
$$;

alter function app_private.accept_reception_invitation(text, uuid) owner to postgres;
revoke all on function app_private.accept_reception_invitation(text, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.accept_reception_invitation(text, uuid)
  to authenticated;

create or replace function app_private.manage_receptionist_access(
  target_organization_id uuid,
  target_property_id uuid,
  target_user_id uuid,
  requested_action text,
  action_reason text,
  request_identifier uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
  current_status text;
  next_status text;
  target_role_status text;
  assignment_count integer;
begin
  if target_user_id is null
    or request_identifier is null
    or requested_action not in ('suspend', 'reactivate', 'revoke')
    or action_reason is null
    or action_reason !~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$' then
    raise exception using
      errcode = '22023',
      message = 'A target, supported action, request identifier, and reason code are required';
  end if;

  actor_user_id := app_private.require_reception_owner(
    target_organization_id,
    target_property_id
  );

  select membership.membership_status, role.lifecycle_status
    into strict current_status, target_role_status
  from public.organization_memberships as membership
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
  where membership.organization_id = target_organization_id
    and membership.user_id = target_user_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
  for update of membership;

  select count(*)
    into assignment_count
  from public.property_assignments as assignment
  where assignment.organization_id = target_organization_id
    and assignment.user_id = target_user_id;

  if assignment_count <> 1
    or not exists (
      select 1
      from public.property_assignments as assignment
      where assignment.organization_id = target_organization_id
        and assignment.property_id = target_property_id
        and assignment.user_id = target_user_id
    ) then
    raise exception using
      errcode = '23514',
      message = 'Pilot receptionist access must have exactly one matching property assignment';
  end if;

  case requested_action
    when 'suspend' then
      if current_status <> 'active' then
        raise exception using errcode = '55000', message = 'Only active access can be suspended';
      end if;
      next_status := 'suspended';
    when 'reactivate' then
      if current_status <> 'suspended' or target_role_status <> 'active' then
        raise exception using errcode = '55000', message = 'Only suspended access with an active receptionist role can be reactivated';
      end if;
      next_status := 'active';
    when 'revoke' then
      if current_status not in ('active', 'suspended') then
        raise exception using errcode = '55000', message = 'Only active or suspended access can be revoked';
      end if;
      next_status := 'revoked';
  end case;

  update public.organization_memberships
  set membership_status = next_status
  where organization_id = target_organization_id
    and user_id = target_user_id;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id,
    reason_code
  ) values (
    target_organization_id,
    target_property_id,
    actor_user_id,
    'user',
    format('membership.reception.%s', requested_action),
    'succeeded',
    'organization_membership',
    target_user_id,
    request_identifier,
    action_reason
  );

  return next_status;
end;
$$;

alter function app_private.manage_receptionist_access(
  uuid, uuid, uuid, text, text, uuid
) owner to postgres;
revoke all on function app_private.manage_receptionist_access(
  uuid, uuid, uuid, text, text, uuid
) from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.manage_receptionist_access(
  uuid, uuid, uuid, text, text, uuid
) to authenticated;

create or replace function app_private.masked_email_hint(candidate_email text)
returns text
language sql
immutable
security invoker
set search_path = ''
as $$
  select case
    when candidate_email is null
      or position('@' in btrim(candidate_email)) <= 1 then null
    else left(lower(split_part(btrim(candidate_email), '@', 1)), 1)
      || '***@'
      || lower(split_part(btrim(candidate_email), '@', 2))
  end;
$$;

alter function app_private.masked_email_hint(text) owner to postgres;
revoke all on function app_private.masked_email_hint(text)
  from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.list_reception_team(
  target_organization_id uuid,
  target_property_id uuid,
  request_identifier uuid
)
returns table (
  member_user_id uuid,
  member_email_hint text,
  membership_status text,
  membership_created_at timestamptz,
  membership_updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
begin
  if actor_user_id is null
    or request_identifier is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using
      errcode = '42501',
      message = 'AAL2 owner authentication and request identifier are required';
  end if;

  if not exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    join public.organization_role_permissions as permission
      on permission.organization_id = role.organization_id
     and permission.role_id = role.id
    join public.property_assignments as assignment
      on assignment.organization_id = membership.organization_id
     and assignment.user_id = membership.user_id
    join public.organizations as organization
      on organization.id = membership.organization_id
    join public.properties as property
      on property.organization_id = assignment.organization_id
     and property.id = assignment.property_id
    where membership.organization_id = target_organization_id
      and membership.user_id = actor_user_id
      and membership.membership_status = 'active'
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active'
      and permission.permission_key = 'membership.read'
      and assignment.property_id = target_property_id
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.lifecycle_status in ('onboarding', 'active')
  ) then
    raise exception using
      errcode = '42501',
      message = 'Active owner team-read permission for this property is required';
  end if;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id,
    reason_code
  ) values (
    target_organization_id,
    target_property_id,
    actor_user_id,
    'user',
    'membership.reception.list',
    'succeeded',
    'property',
    target_property_id,
    request_identifier,
    'owner.team_listed'
  );

  return query
  select
    membership.user_id,
    app_private.masked_email_hint(user_record.email),
    membership.membership_status,
    membership.created_at,
    membership.updated_at
  from public.organization_memberships as membership
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
  join public.property_assignments as assignment
    on assignment.organization_id = membership.organization_id
   and assignment.user_id = membership.user_id
  join auth.users as user_record
    on user_record.id = membership.user_id
  where membership.organization_id = target_organization_id
    and assignment.property_id = target_property_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
  order by membership.created_at, membership.user_id;
end;
$$;

alter function app_private.list_reception_team(uuid, uuid, uuid)
  owner to postgres;
revoke all on function app_private.list_reception_team(uuid, uuid, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.list_reception_team(uuid, uuid, uuid)
  to authenticated;

create or replace function app_private.list_reception_invitations(
  target_organization_id uuid,
  target_property_id uuid,
  request_identifier uuid
)
returns table (
  invitation_id uuid,
  invitation_status text,
  invitation_created_at timestamptz,
  invitation_expires_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
begin
  if actor_user_id is null
    or request_identifier is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using
      errcode = '42501',
      message = 'AAL2 owner authentication and request identifier are required';
  end if;

  if not exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    join public.organization_role_permissions as permission
      on permission.organization_id = role.organization_id
     and permission.role_id = role.id
    join public.property_assignments as assignment
      on assignment.organization_id = membership.organization_id
     and assignment.user_id = membership.user_id
    join public.organizations as organization
      on organization.id = membership.organization_id
    join public.properties as property
      on property.organization_id = assignment.organization_id
     and property.id = assignment.property_id
    where membership.organization_id = target_organization_id
      and membership.user_id = actor_user_id
      and membership.membership_status = 'active'
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active'
      and permission.permission_key = 'membership.read'
      and assignment.property_id = target_property_id
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.lifecycle_status in ('onboarding', 'active')
  ) then
    raise exception using
      errcode = '42501',
      message = 'Active owner invitation-read permission for this property is required';
  end if;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id,
    reason_code
  ) values (
    target_organization_id,
    target_property_id,
    actor_user_id,
    'user',
    'membership.reception.invitation.list',
    'succeeded',
    'property',
    target_property_id,
    request_identifier,
    'owner.invitations_listed'
  );

  return query
  select
    invitation.id,
    case
      when invitation.invitation_status = 'pending'
        and invitation.expires_at <= statement_timestamp() then 'expired'
      else invitation.invitation_status
    end,
    invitation.created_at,
    invitation.expires_at
  from app_private.reception_invitations as invitation
  where invitation.organization_id = target_organization_id
    and invitation.property_id = target_property_id
  order by invitation.created_at desc, invitation.id;
end;
$$;

alter function app_private.list_reception_invitations(uuid, uuid, uuid)
  owner to postgres;
revoke all on function app_private.list_reception_invitations(uuid, uuid, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.list_reception_invitations(uuid, uuid, uuid)
  to authenticated;

-- Public functions are thin SECURITY INVOKER RPC entry points. Elevated logic
-- remains in app_private; app_private must stay absent from Data API schemas.
create or replace function public.list_reception_team(
  target_organization_id uuid,
  target_property_id uuid,
  request_identifier uuid
)
returns table (
  member_user_id uuid,
  member_email_hint text,
  membership_status text,
  membership_created_at timestamptz,
  membership_updated_at timestamptz
)
language sql
security invoker
set search_path = ''
as $$
  select *
  from app_private.list_reception_team(
    target_organization_id,
    target_property_id,
    request_identifier
  );
$$;

create or replace function public.list_reception_invitations(
  target_organization_id uuid,
  target_property_id uuid,
  request_identifier uuid
)
returns table (
  invitation_id uuid,
  invitation_status text,
  invitation_created_at timestamptz,
  invitation_expires_at timestamptz
)
language sql
security invoker
set search_path = ''
as $$
  select *
  from app_private.list_reception_invitations(
    target_organization_id,
    target_property_id,
    request_identifier
  );
$$;

create or replace function public.create_reception_invitation(
  target_organization_id uuid,
  target_property_id uuid,
  invitee_email_fingerprint bytea,
  invitation_token_digest bytea,
  request_identifier uuid
)
returns table (
  invitation_id uuid,
  invitation_status text,
  invitation_expires_at timestamptz
)
language sql
security invoker
set search_path = ''
as $$
  select *
  from app_private.create_reception_invitation(
    target_organization_id,
    target_property_id,
    invitee_email_fingerprint,
    invitation_token_digest,
    request_identifier
  );
$$;

create or replace function public.revoke_reception_invitation(
  target_invitation_id uuid,
  revocation_reason text,
  request_identifier uuid
)
returns text
language sql
security invoker
set search_path = ''
as $$
  select app_private.revoke_reception_invitation(
    target_invitation_id,
    revocation_reason,
    request_identifier
  );
$$;

create or replace function public.accept_reception_invitation(
  invitation_token text,
  request_identifier uuid
)
returns table (
  accepted boolean,
  accepted_organization_id uuid,
  accepted_property_id uuid
)
language sql
security invoker
set search_path = ''
as $$
  select *
  from app_private.accept_reception_invitation(
    invitation_token,
    request_identifier
  );
$$;

create or replace function public.manage_receptionist_access(
  target_organization_id uuid,
  target_property_id uuid,
  target_user_id uuid,
  requested_action text,
  action_reason text,
  request_identifier uuid
)
returns text
language sql
security invoker
set search_path = ''
as $$
  select app_private.manage_receptionist_access(
    target_organization_id,
    target_property_id,
    target_user_id,
    requested_action,
    action_reason,
    request_identifier
  );
$$;

alter function public.create_reception_invitation(
  uuid, uuid, bytea, bytea, uuid
) owner to postgres;
alter function public.list_reception_team(uuid, uuid, uuid)
  owner to postgres;
alter function public.list_reception_invitations(uuid, uuid, uuid)
  owner to postgres;
alter function public.revoke_reception_invitation(uuid, text, uuid)
  owner to postgres;
alter function public.accept_reception_invitation(text, uuid)
  owner to postgres;
alter function public.manage_receptionist_access(
  uuid, uuid, uuid, text, text, uuid
) owner to postgres;

revoke all on function public.create_reception_invitation(
  uuid, uuid, bytea, bytea, uuid
) from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.list_reception_team(uuid, uuid, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.list_reception_invitations(uuid, uuid, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.revoke_reception_invitation(uuid, text, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.accept_reception_invitation(text, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.manage_receptionist_access(
  uuid, uuid, uuid, text, text, uuid
) from public, anon, authenticated, service_role, supabase_auth_admin;

grant execute on function public.create_reception_invitation(
  uuid, uuid, bytea, bytea, uuid
) to authenticated;
grant execute on function public.list_reception_team(uuid, uuid, uuid)
  to authenticated;
grant execute on function public.list_reception_invitations(uuid, uuid, uuid)
  to authenticated;
grant execute on function public.revoke_reception_invitation(uuid, text, uuid)
  to authenticated;
grant execute on function public.accept_reception_invitation(text, uuid)
  to authenticated;
grant execute on function public.manage_receptionist_access(
  uuid, uuid, uuid, text, text, uuid
) to authenticated;

create or replace function app_private.before_user_created_reception_invitation(event jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  candidate_email text := event -> 'user' ->> 'email';
  candidate_fingerprint bytea;
begin
  begin
    candidate_fingerprint := app_private.email_fingerprint(candidate_email);
  exception
    when invalid_parameter_value then
      return jsonb_build_object(
        'error',
        jsonb_build_object(
          'http_code', 403,
          'message', 'Account creation requires a valid invitation.'
        )
      );
  end;

  if exists (
    select 1
    from app_private.reception_invitations as invitation
    join public.organizations as organization
      on organization.id = invitation.organization_id
    join public.properties as property
      on property.organization_id = invitation.organization_id
     and property.id = invitation.property_id
    join public.organization_roles as role
      on role.organization_id = invitation.organization_id
     and role.id = invitation.role_id
    join public.organization_memberships as creator_membership
      on creator_membership.organization_id = invitation.organization_id
     and creator_membership.user_id = invitation.created_by_user_id
    join public.organization_roles as creator_role
      on creator_role.organization_id = creator_membership.organization_id
     and creator_role.id = creator_membership.role_id
    join public.organization_role_permissions as creator_permission
      on creator_permission.organization_id = creator_role.organization_id
     and creator_permission.role_id = creator_role.id
    join public.property_assignments as creator_assignment
      on creator_assignment.organization_id = creator_membership.organization_id
     and creator_assignment.user_id = creator_membership.user_id
    where invitation.invitee_email_fingerprint = candidate_fingerprint
      and invitation.invitation_status = 'pending'
      and invitation.expires_at > statement_timestamp()
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.lifecycle_status in ('onboarding', 'active')
      and role.external_key = 'receptionist'
      and not role.is_privileged
      and role.lifecycle_status = 'active'
      and creator_membership.membership_status = 'active'
      and creator_role.external_key = 'owner'
      and creator_role.is_privileged
      and creator_role.lifecycle_status = 'active'
      and creator_permission.permission_key = 'membership.reception.manage'
      and creator_assignment.property_id = invitation.property_id
  ) then
    return '{}'::jsonb;
  end if;

  return jsonb_build_object(
    'error',
    jsonb_build_object(
      'http_code', 403,
      'message', 'Account creation requires a valid invitation.'
    )
  );
end;
$$;

alter function app_private.before_user_created_reception_invitation(jsonb)
  owner to postgres;
revoke all on function app_private.before_user_created_reception_invitation(jsonb)
  from public, anon, authenticated, service_role, supabase_auth_admin;
grant usage on schema app_private to supabase_auth_admin;
grant execute on function app_private.before_user_created_reception_invitation(jsonb)
  to supabase_auth_admin;

-- AAL2 is mandatory for all current pilot-table reads. These restrictive
-- policies compose with proposal 001's permissive tenant/permission policies.
create policy organizations_select_aal2
on public.organizations
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy organization_onboardings_select_aal2
on public.organization_onboardings
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy properties_select_aal2
on public.properties
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy unit_categories_select_aal2
on public.unit_categories
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy units_select_aal2
on public.units
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy organization_roles_select_aal2
on public.organization_roles
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy organization_role_permissions_select_aal2
on public.organization_role_permissions
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy organization_memberships_select_aal2
on public.organization_memberships
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

create policy property_assignments_select_aal2
on public.property_assignments
as restrictive
for select
to authenticated
using (coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2');

alter table app_private.reception_invitation_policies enable row level security;
alter table app_private.reception_invitation_policies force row level security;
alter table app_private.reception_invitations enable row level security;
alter table app_private.reception_invitations force row level security;

revoke all privileges on table
  app_private.reception_invitation_policies,
  app_private.reception_invitations
from public, anon, authenticated, service_role, supabase_auth_admin;

-- Reception membership and assignment writes now occur only inside the
-- reviewed postgres-owned command functions. A separate reviewed bootstrap
-- migration must establish the first owner; this proposal does not do so.
revoke insert, update, delete, truncate
  on table
    public.organization_roles,
    public.organization_role_permissions,
    public.organization_memberships
  from service_role;
revoke insert, update, delete, truncate
  on table public.property_assignments
  from service_role;

commit;
