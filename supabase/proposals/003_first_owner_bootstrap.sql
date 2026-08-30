-- LOCAL PROPOSAL ONLY. Do not apply directly to any Supabase project.
-- Depends on proposals/001_initial_tenancy.sql and
-- proposals/002_reception_access_lifecycle.sql.
--
-- This proposal creates a founder-assisted, invitation-only path for the first
-- property owner. It stores no contact address, raw bearer token, password, or
-- pre-activated owner membership. The first owner becomes an active member only
-- when the matching, email-confirmed Auth identity accepts at AAL2.

begin;

do $preflight$
declare
  required_relation text;
  required_function text;
  observed_boolean boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'First-owner bootstrap proposal must be reviewed and run as the Supabase postgres migration owner';
  end if;

  select role.rolbypassrls
    into strict observed_boolean
  from pg_catalog.pg_roles as role
  where role.rolname = current_user;

  if not observed_boolean then
    raise exception 'The postgres migration owner must retain BYPASSRLS for forced-RLS definer functions';
  end if;

  foreach required_relation in array array[
    'public.organizations',
    'public.properties',
    'public.organization_roles',
    'public.organization_role_permissions',
    'public.organization_memberships',
    'public.property_assignments',
    'app_private.audit_events',
    'app_private.reception_invitations'
  ] loop
    if to_regclass(required_relation) is null then
      raise exception 'Required relation % is missing; apply and verify proposals 001 and 002 first', required_relation;
    end if;
  end loop;

  foreach required_function in array array[
    'app_private.email_fingerprint(text)',
    'app_private.invitation_token_digest(text)',
    'app_private.prevent_identity_reparenting()',
    'app_private.prevent_access_history_delete()',
    'app_private.before_user_created_reception_invitation(jsonb)'
  ] loop
    if to_regprocedure(required_function) is null then
      raise exception 'Required function % is missing; apply and verify proposal 002 first', required_function;
    end if;

    if (
      select pg_catalog.pg_get_userbyid(procedure.proowner)
      from pg_catalog.pg_proc as procedure
      where procedure.oid = to_regprocedure(required_function)
    ) <> 'postgres' then
      raise exception 'Required function % must be owned by postgres', required_function;
    end if;
  end loop;

  if to_regclass('app_private.first_owner_invitations') is not null then
    raise exception 'First-owner invitation table already exists; stop and reconcile migration history';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = procedure.pronamespace
    where (
      namespace.nspname = 'public'
      and procedure.proname in (
        'issue_first_owner_invitation',
        'record_first_owner_dispatch',
        'revoke_first_owner_invitation',
        'accept_first_owner_invitation'
      )
    ) or (
      namespace.nspname = 'app_private'
      and procedure.proname in (
        'issue_first_owner_invitation',
        'record_first_owner_dispatch',
        'revoke_first_owner_invitation',
        'accept_first_owner_invitation',
        'before_user_created_access_invitation'
      )
    )
  ) then
    raise exception 'A target first-owner routine name already exists; stop and reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

-- Fixed pilot roles are tenant-scoped configuration, not customer identities.
-- Existing rows are accepted only if their complete security shape matches.
do $configure_pilot_roles$
declare
  target_organization_id uuid;
  target_property_id uuid;
  owner_role_id uuid;
  receptionist_role_id uuid;
  unexpected_permission text;
  observed_count integer;
begin
  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt';

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate';

  insert into public.organization_roles (
    organization_id,
    external_key,
    display_name,
    is_privileged,
    lifecycle_status
  ) values
    (target_organization_id, 'owner', 'Owner', true, 'active'),
    (target_organization_id, 'receptionist', 'Reception', false, 'active')
  on conflict (organization_id, external_key) do nothing;

  select role.id
    into strict owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner'
    and role.display_name = 'Owner'
    and role.is_privileged
    and role.lifecycle_status = 'active';

  select role.id
    into strict receptionist_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'receptionist'
    and role.display_name = 'Reception'
    and not role.is_privileged
    and role.lifecycle_status = 'active';

  insert into public.organization_role_permissions (
    organization_id,
    role_id,
    permission_key
  ) values
    (target_organization_id, owner_role_id, 'organization.read'),
    (target_organization_id, owner_role_id, 'organization.onboarding.read'),
    (target_organization_id, owner_role_id, 'property.read'),
    (target_organization_id, owner_role_id, 'inventory.read'),
    (target_organization_id, owner_role_id, 'membership.read'),
    (target_organization_id, owner_role_id, 'membership.reception.manage'),
    (target_organization_id, receptionist_role_id, 'organization.read'),
    (target_organization_id, receptionist_role_id, 'property.read'),
    (target_organization_id, receptionist_role_id, 'inventory.read')
  on conflict (organization_id, role_id, permission_key) do nothing;

  select permission.permission_key
    into unexpected_permission
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = owner_role_id
    and permission.permission_key not in (
      'organization.read',
      'organization.onboarding.read',
      'property.read',
      'inventory.read',
      'membership.read',
      'membership.reception.manage'
    )
  limit 1;

  if unexpected_permission is not null then
    raise exception 'Existing owner role has an unreviewed permission: %', unexpected_permission;
  end if;

  select count(*)
    into observed_count
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = owner_role_id;

  if observed_count <> 6 then
    raise exception 'Owner role must have exactly the six reviewed pilot permissions';
  end if;

  select permission.permission_key
    into unexpected_permission
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = receptionist_role_id
    and permission.permission_key not in (
      'organization.read',
      'property.read',
      'inventory.read'
    )
  limit 1;

  if unexpected_permission is not null then
    raise exception 'Existing receptionist role has an unreviewed permission: %', unexpected_permission;
  end if;

  select count(*)
    into observed_count
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = receptionist_role_id;

  if observed_count <> 3 then
    raise exception 'Receptionist role must have exactly the three reviewed pilot permissions';
  end if;

  if target_property_id is null then
    raise exception 'Target property resolution failed';
  end if;
end;
$configure_pilot_roles$;

create table app_private.first_owner_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  role_id uuid not null,
  invitee_email_fingerprint bytea not null,
  token_digest bytea not null,
  invitation_status text not null default 'pending',
  dispatch_status text not null default 'awaiting_dispatch',
  issued_by_key text not null,
  approval_reference text not null,
  creation_request_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null,
  dispatch_request_id uuid,
  dispatch_reported_by_key text,
  dispatch_evidence_digest bytea,
  dispatch_reported_at timestamptz,
  accepted_by_user_id uuid,
  accepted_at timestamptz,
  revoked_by_key text,
  revoked_at timestamptz,
  revocation_reason_code text,
  expired_at timestamptz,

  constraint first_owner_invitations_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint first_owner_invitations_role_fk
    foreign key (organization_id, role_id)
    references public.organization_roles (organization_id, id)
    on update restrict
    on delete restrict,
  constraint first_owner_invitations_acceptor_membership_fk
    foreign key (organization_id, accepted_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint first_owner_invitations_tenant_identity_uq
    unique (organization_id, id),
  constraint first_owner_invitations_creation_request_uq
    unique (organization_id, creation_request_id),
  constraint first_owner_invitations_token_digest_uq
    unique (token_digest),
  constraint first_owner_invitations_dispatch_request_uq
    unique (dispatch_request_id),
  constraint first_owner_invitations_email_fingerprint_ck
    check (octet_length(invitee_email_fingerprint) = 32),
  constraint first_owner_invitations_token_digest_ck
    check (octet_length(token_digest) = 32),
  constraint first_owner_invitations_exact_lifetime_ck
    check (expires_at = created_at + interval '24 hours'),
  constraint first_owner_invitations_status_ck
    check (invitation_status in ('pending', 'accepted', 'revoked', 'expired')),
  constraint first_owner_invitations_dispatch_status_ck
    check (dispatch_status in ('awaiting_dispatch', 'reported_sent', 'reported_failed', 'ambiguous')),
  constraint first_owner_invitations_operator_key_ck
    check (issued_by_key ~ '^[a-z0-9][a-z0-9:._-]{2,63}$'),
  constraint first_owner_invitations_approval_reference_ck
    check (
      char_length(btrim(approval_reference)) between 3 and 160
      and approval_reference !~ '[[:cntrl:]]'
    ),
  constraint first_owner_invitations_dispatch_evidence_ck
    check (
      (
        dispatch_status = 'awaiting_dispatch'
        and dispatch_request_id is null
        and dispatch_reported_by_key is null
        and dispatch_evidence_digest is null
        and dispatch_reported_at is null
      )
      or (
        dispatch_status in ('reported_sent', 'reported_failed', 'ambiguous')
        and dispatch_request_id is not null
        and dispatch_reported_by_key ~ '^[a-z0-9][a-z0-9:._-]{2,63}$'
        and octet_length(dispatch_evidence_digest) = 32
        and dispatch_reported_at is not null
      )
    ),
  constraint first_owner_invitations_revocation_reason_ck
    check (
      revocation_reason_code is null
      or revocation_reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    ),
  constraint first_owner_invitations_lifecycle_ck
    check (
      (
        invitation_status = 'pending'
        and accepted_by_user_id is null
        and accepted_at is null
        and revoked_by_key is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is null
        and dispatch_status <> 'reported_failed'
      )
      or (
        invitation_status = 'accepted'
        and dispatch_status = 'reported_sent'
        and accepted_by_user_id is not null
        and accepted_at is not null
        and accepted_at >= created_at
        and accepted_at < expires_at
        and revoked_by_key is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is null
      )
      or (
        invitation_status = 'revoked'
        and accepted_by_user_id is null
        and accepted_at is null
        and revoked_by_key ~ '^[a-z0-9][a-z0-9:._-]{2,63}$'
        and revoked_at is not null
        and revoked_at >= created_at
        and revocation_reason_code is not null
        and expired_at is null
      )
      or (
        invitation_status = 'expired'
        and accepted_by_user_id is null
        and accepted_at is null
        and revoked_by_key is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is not null
        and expired_at >= expires_at
      )
    )
);

comment on table app_private.first_owner_invitations is
  'Private, platform-issued, single-use first-owner invitations. No owner membership exists before matching AAL2 acceptance.';

comment on column app_private.first_owner_invitations.invitee_email_fingerprint is
  'Unkeyed SHA-256 equality fingerprint of canonical email. This is pseudonymous PII and remains blocked by D-014.';

comment on column app_private.first_owner_invitations.dispatch_status is
  'Fail-closed reconciliation state for the non-atomic database/Auth-email boundary. Acceptance requires reported_sent.';

create unique index first_owner_invitations_one_pending_per_property_uq
  on app_private.first_owner_invitations (organization_id, property_id)
  where invitation_status = 'pending';

create index first_owner_invitations_pending_hook_lookup_idx
  on app_private.first_owner_invitations (invitee_email_fingerprint, expires_at)
  where invitation_status = 'pending';

create trigger first_owner_invitations_prevent_identity_reparenting
before update on app_private.first_owner_invitations
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.role_id is distinct from new.role_id
  or old.invitee_email_fingerprint is distinct from new.invitee_email_fingerprint
  or old.token_digest is distinct from new.token_digest
  or old.issued_by_key is distinct from new.issued_by_key
  or old.approval_reference is distinct from new.approval_reference
  or old.creation_request_id is distinct from new.creation_request_id
  or old.created_at is distinct from new.created_at
  or old.expires_at is distinct from new.expires_at
)
execute function app_private.prevent_identity_reparenting();

create trigger first_owner_invitations_prevent_delete
before delete on app_private.first_owner_invitations
for each row execute function app_private.prevent_access_history_delete();

create trigger first_owner_invitations_prevent_truncate
before truncate on app_private.first_owner_invitations
for each statement execute function app_private.prevent_access_history_delete();

create or replace function app_private.issue_first_owner_invitation(
  target_organization_id uuid,
  target_property_id uuid,
  invitee_email_fingerprint bytea,
  invitation_token_digest bytea,
  request_identifier uuid,
  operator_key text,
  approval_reference text
)
returns table (
  invitation_id uuid,
  invitation_status text,
  dispatch_status text,
  invitation_expires_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner_role_id uuid;
  existing_invitation app_private.first_owner_invitations%rowtype;
  created_invitation app_private.first_owner_invitations%rowtype;
  expired_invitation_id uuid;
begin
  if coalesce((select auth.jwt() ->> 'role'), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Trusted platform service authentication is required';
  end if;

  if target_organization_id is null
    or target_property_id is null
    or request_identifier is null
    or octet_length(invitee_email_fingerprint) <> 32
    or octet_length(invitation_token_digest) <> 32
    or operator_key !~ '^[a-z0-9][a-z0-9:._-]{2,63}$'
    or char_length(btrim(approval_reference)) not between 3 and 160
    or approval_reference ~ '[[:cntrl:]]' then
    raise exception using errcode = '22023', message = 'A complete, bounded first-owner issuance request is required';
  end if;

  -- Serialize all first-owner decisions for this tenant.
  perform 1
  from public.organizations as organization
  where organization.id = target_organization_id
    and organization.lifecycle_status in ('onboarding', 'active')
  for update;

  if not found or not exists (
    select 1
    from public.properties as property
    where property.organization_id = target_organization_id
      and property.id = target_property_id
      and property.lifecycle_status in ('onboarding', 'active')
  ) then
    raise exception using errcode = '22023', message = 'Active onboarding tenant and property scope is required';
  end if;

  select role.id
    into strict owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner'
    and role.is_privileged
    and role.lifecycle_status = 'active';

  select invitation.*
    into existing_invitation
  from app_private.first_owner_invitations as invitation
  where invitation.organization_id = target_organization_id
    and invitation.creation_request_id = request_identifier
  for update;

  if found then
    if existing_invitation.property_id <> target_property_id
      or existing_invitation.role_id <> owner_role_id
      or existing_invitation.invitee_email_fingerprint <> invitee_email_fingerprint
      or existing_invitation.token_digest <> invitation_token_digest
      or existing_invitation.issued_by_key <> operator_key
      or existing_invitation.approval_reference <> btrim(approval_reference) then
      raise exception using errcode = '22000', message = 'Idempotency key conflicts with an existing first-owner request';
    end if;

    return query select
      existing_invitation.id,
      existing_invitation.invitation_status,
      existing_invitation.dispatch_status,
      existing_invitation.expires_at;
    return;
  end if;

  if exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    where membership.organization_id = target_organization_id
      and role.external_key = 'owner'
  ) then
    raise exception using errcode = '55000', message = 'An owner membership already exists; bootstrap cannot be used for recovery or promotion';
  end if;

  update app_private.first_owner_invitations as invitation
  set invitation_status = 'expired',
      expired_at = statement_timestamp()
  where invitation.organization_id = target_organization_id
    and invitation.property_id = target_property_id
    and invitation.invitation_status = 'pending'
    and invitation.expires_at <= statement_timestamp()
  returning invitation.id into expired_invitation_id;

  if expired_invitation_id is not null then
    insert into app_private.audit_events (
      organization_id, property_id, actor_kind, action, outcome,
      target_type, target_id, request_id, reason_code
    ) values (
      target_organization_id, target_property_id, 'system',
      'membership.owner.invitation.expire', 'succeeded',
      'first_owner_invitation', expired_invitation_id, request_identifier,
      'bootstrap.expired_before_reissue'
    );
  end if;

  if exists (
    select 1
    from app_private.first_owner_invitations as invitation
    where invitation.organization_id = target_organization_id
      and invitation.property_id = target_property_id
      and invitation.invitation_status = 'pending'
  ) then
    raise exception using errcode = '55000', message = 'A pending first-owner invitation already exists';
  end if;

  insert into app_private.first_owner_invitations (
    organization_id,
    property_id,
    role_id,
    invitee_email_fingerprint,
    token_digest,
    issued_by_key,
    approval_reference,
    creation_request_id,
    expires_at
  ) values (
    target_organization_id,
    target_property_id,
    owner_role_id,
    invitee_email_fingerprint,
    invitation_token_digest,
    operator_key,
    btrim(approval_reference),
    request_identifier,
    statement_timestamp() + interval '24 hours'
  ) returning * into strict created_invitation;

  insert into app_private.audit_events (
    organization_id, property_id, actor_kind, action, outcome,
    target_type, target_id, request_id, reason_code
  ) values (
    target_organization_id, target_property_id, 'service',
    'membership.owner.invitation.issue', 'succeeded',
    'first_owner_invitation', created_invitation.id, request_identifier,
    'bootstrap.approved'
  );

  return query select
    created_invitation.id,
    created_invitation.invitation_status,
    created_invitation.dispatch_status,
    created_invitation.expires_at;
end;
$$;

create or replace function app_private.record_first_owner_dispatch(
  target_invitation_id uuid,
  reported_outcome text,
  request_identifier uuid,
  operator_key text,
  evidence_digest bytea
)
returns table (
  invitation_status text,
  dispatch_status text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  invitation app_private.first_owner_invitations%rowtype;
  next_dispatch_status text;
begin
  if coalesce((select auth.jwt() ->> 'role'), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Trusted platform service authentication is required';
  end if;

  if target_invitation_id is null
    or request_identifier is null
    or reported_outcome not in ('sent', 'failed', 'ambiguous')
    or operator_key !~ '^[a-z0-9][a-z0-9:._-]{2,63}$'
    or octet_length(evidence_digest) <> 32 then
    raise exception using errcode = '22023', message = 'A complete dispatch reconciliation record is required';
  end if;

  select candidate.*
    into strict invitation
  from app_private.first_owner_invitations as candidate
  where candidate.id = target_invitation_id
  for update;

  next_dispatch_status := case reported_outcome
    when 'sent' then 'reported_sent'
    when 'failed' then 'reported_failed'
    else 'ambiguous'
  end;

  if invitation.dispatch_request_id = request_identifier then
    if invitation.dispatch_status <> next_dispatch_status
      or invitation.dispatch_reported_by_key <> operator_key
      or invitation.dispatch_evidence_digest <> evidence_digest then
      raise exception using errcode = '22000', message = 'Dispatch idempotency key conflicts with the recorded outcome';
    end if;

    return query select invitation.invitation_status, invitation.dispatch_status;
    return;
  end if;

  if invitation.invitation_status <> 'pending'
    or invitation.expires_at <= statement_timestamp() then
    raise exception using errcode = '55000', message = 'Only an unexpired pending first-owner invitation can record dispatch';
  end if;

  if invitation.dispatch_status = 'reported_sent'
    or invitation.dispatch_status = 'reported_failed' then
    raise exception using errcode = '55000', message = 'A terminal dispatch outcome is already recorded';
  end if;

  if invitation.dispatch_status = 'ambiguous' and reported_outcome <> 'sent' then
    raise exception using errcode = '55000', message = 'Ambiguous delivery requires external reconciliation before a sent outcome';
  end if;

  update app_private.first_owner_invitations
  set dispatch_status = next_dispatch_status,
      dispatch_request_id = request_identifier,
      dispatch_reported_by_key = operator_key,
      dispatch_evidence_digest = evidence_digest,
      dispatch_reported_at = statement_timestamp(),
      invitation_status = case when reported_outcome = 'failed' then 'revoked' else invitation_status end,
      revoked_by_key = case when reported_outcome = 'failed' then operator_key else revoked_by_key end,
      revoked_at = case when reported_outcome = 'failed' then statement_timestamp() else revoked_at end,
      revocation_reason_code = case when reported_outcome = 'failed' then 'delivery.failed' else revocation_reason_code end
  where id = invitation.id;

  insert into app_private.audit_events (
    organization_id, property_id, actor_kind, action, outcome,
    target_type, target_id, request_id, reason_code
  ) values (
    invitation.organization_id, invitation.property_id, 'service',
    'membership.owner.invitation.dispatch',
    case when reported_outcome = 'ambiguous' then 'failed' else 'succeeded' end,
    'first_owner_invitation', invitation.id, request_identifier,
    format('delivery.%s', reported_outcome)
  );

  return query
  select updated.invitation_status, updated.dispatch_status
  from app_private.first_owner_invitations as updated
  where updated.id = invitation.id;
end;
$$;

create or replace function app_private.revoke_first_owner_invitation(
  target_invitation_id uuid,
  revocation_reason text,
  request_identifier uuid,
  operator_key text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  invitation app_private.first_owner_invitations%rowtype;
begin
  if coalesce((select auth.jwt() ->> 'role'), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Trusted platform service authentication is required';
  end if;

  if request_identifier is null
    or revocation_reason !~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    or operator_key !~ '^[a-z0-9][a-z0-9:._-]{2,63}$' then
    raise exception using errcode = '22023', message = 'A reason, operator, and request identifier are required';
  end if;

  select candidate.*
    into strict invitation
  from app_private.first_owner_invitations as candidate
  where candidate.id = target_invitation_id
  for update;

  if invitation.invitation_status = 'revoked'
    and invitation.revocation_reason_code = revocation_reason
    and invitation.revoked_by_key = operator_key then
    return 'revoked';
  end if;

  if invitation.invitation_status <> 'pending' then
    raise exception using errcode = '55000', message = 'Only a pending first-owner invitation can be revoked';
  end if;

  update app_private.first_owner_invitations
  set invitation_status = 'revoked',
      revoked_by_key = operator_key,
      revoked_at = statement_timestamp(),
      revocation_reason_code = revocation_reason
  where id = invitation.id;

  insert into app_private.audit_events (
    organization_id, property_id, actor_kind, action, outcome,
    target_type, target_id, request_id, reason_code
  ) values (
    invitation.organization_id, invitation.property_id, 'service',
    'membership.owner.invitation.revoke', 'succeeded',
    'first_owner_invitation', invitation.id, request_identifier,
    revocation_reason
  );

  return 'revoked';
end;
$$;

create or replace function app_private.accept_first_owner_invitation(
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
  invitation app_private.first_owner_invitations%rowtype;
begin
  if actor_user_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using errcode = '42501', message = 'AAL2 authentication is required before first-owner acceptance';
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

  select candidate.*
    into invitation
  from app_private.first_owner_invitations as candidate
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
    or app_private.email_fingerprint(actor_email) <> invitation.invitee_email_fingerprint then
    insert into app_private.audit_events (
      organization_id, property_id, actor_user_id, actor_kind, action,
      outcome, target_type, target_id, request_id, reason_code
    ) values (
      invitation.organization_id, invitation.property_id, actor_user_id, 'user',
      'membership.owner.invitation.accept', 'denied',
      'first_owner_invitation', invitation.id, request_identifier,
      'bootstrap.identity_mismatch'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  if invitation.expires_at <= statement_timestamp() then
    update app_private.first_owner_invitations
    set invitation_status = 'expired', expired_at = statement_timestamp()
    where id = invitation.id;

    insert into app_private.audit_events (
      organization_id, property_id, actor_user_id, actor_kind, action,
      outcome, target_type, target_id, request_id, reason_code
    ) values (
      invitation.organization_id, invitation.property_id, actor_user_id, 'user',
      'membership.owner.invitation.accept', 'failed',
      'first_owner_invitation', invitation.id, request_identifier,
      'bootstrap.expired'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  if invitation.dispatch_status <> 'reported_sent' then
    insert into app_private.audit_events (
      organization_id, property_id, actor_user_id, actor_kind, action,
      outcome, target_type, target_id, request_id, reason_code
    ) values (
      invitation.organization_id, invitation.property_id, actor_user_id, 'user',
      'membership.owner.invitation.accept', 'failed',
      'first_owner_invitation', invitation.id, request_identifier,
      'bootstrap.dispatch_unconfirmed'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  perform 1
  from public.organizations as organization
  where organization.id = invitation.organization_id
  for update;

  if not exists (
    select 1
    from public.organizations as organization
    join public.properties as property
      on property.organization_id = organization.id
    join public.organization_roles as role
      on role.organization_id = organization.id
    where organization.id = invitation.organization_id
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.id = invitation.property_id
      and property.lifecycle_status in ('onboarding', 'active')
      and role.id = invitation.role_id
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active'
  ) or exists (
    select 1
    from public.organization_memberships as membership
    where membership.organization_id = invitation.organization_id
      and membership.user_id = actor_user_id
  ) or exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    where membership.organization_id = invitation.organization_id
      and role.external_key = 'owner'
  ) then
    insert into app_private.audit_events (
      organization_id, property_id, actor_user_id, actor_kind, action,
      outcome, target_type, target_id, request_id, reason_code
    ) values (
      invitation.organization_id, invitation.property_id, actor_user_id, 'user',
      'membership.owner.invitation.accept', 'denied',
      'first_owner_invitation', invitation.id, request_identifier,
      'bootstrap.scope_or_membership_invalid'
    );

    return query select false, null::uuid, null::uuid;
    return;
  end if;

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values (
    invitation.organization_id, actor_user_id, invitation.role_id, 'active'
  );

  insert into public.property_assignments (
    organization_id, property_id, user_id
  ) values (
    invitation.organization_id, invitation.property_id, actor_user_id
  );

  update app_private.first_owner_invitations
  set invitation_status = 'accepted',
      accepted_by_user_id = actor_user_id,
      accepted_at = statement_timestamp()
  where id = invitation.id
    and invitation_status = 'pending';

  if not found then
    raise exception using errcode = '40001', message = 'First-owner invitation was consumed concurrently';
  end if;

  insert into app_private.audit_events (
    organization_id, property_id, actor_user_id, actor_kind, action,
    outcome, target_type, target_id, request_id, reason_code
  ) values (
    invitation.organization_id, invitation.property_id, actor_user_id, 'user',
    'membership.owner.invitation.accept', 'succeeded',
    'first_owner_invitation', invitation.id, request_identifier,
    'bootstrap.accepted'
  );

  return query select true, invitation.organization_id, invitation.property_id;
end;
$$;

alter function app_private.issue_first_owner_invitation(uuid, uuid, bytea, bytea, uuid, text, text) owner to postgres;
alter function app_private.record_first_owner_dispatch(uuid, text, uuid, text, bytea) owner to postgres;
alter function app_private.revoke_first_owner_invitation(uuid, text, uuid, text) owner to postgres;
alter function app_private.accept_first_owner_invitation(text, uuid) owner to postgres;

revoke all on function app_private.issue_first_owner_invitation(uuid, uuid, bytea, bytea, uuid, text, text)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function app_private.record_first_owner_dispatch(uuid, text, uuid, text, bytea)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function app_private.revoke_first_owner_invitation(uuid, text, uuid, text)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function app_private.accept_first_owner_invitation(text, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;

grant execute on function app_private.issue_first_owner_invitation(uuid, uuid, bytea, bytea, uuid, text, text)
  to service_role;
grant execute on function app_private.record_first_owner_dispatch(uuid, text, uuid, text, bytea)
  to service_role;
grant execute on function app_private.revoke_first_owner_invitation(uuid, text, uuid, text)
  to service_role;
grant execute on function app_private.accept_first_owner_invitation(text, uuid)
  to authenticated;

-- Thin Data API entry points. The privileged issuance and reconciliation RPCs
-- remain executable only with the server-held service credential.
create or replace function public.issue_first_owner_invitation(
  target_organization_id uuid,
  target_property_id uuid,
  invitee_email_fingerprint bytea,
  invitation_token_digest bytea,
  request_identifier uuid,
  operator_key text,
  approval_reference text
)
returns table (
  invitation_id uuid,
  invitation_status text,
  dispatch_status text,
  invitation_expires_at timestamptz
)
language sql
security invoker
set search_path = ''
as $$
  select * from app_private.issue_first_owner_invitation(
    target_organization_id,
    target_property_id,
    invitee_email_fingerprint,
    invitation_token_digest,
    request_identifier,
    operator_key,
    approval_reference
  );
$$;

create or replace function public.record_first_owner_dispatch(
  target_invitation_id uuid,
  reported_outcome text,
  request_identifier uuid,
  operator_key text,
  evidence_digest bytea
)
returns table (invitation_status text, dispatch_status text)
language sql
security invoker
set search_path = ''
as $$
  select * from app_private.record_first_owner_dispatch(
    target_invitation_id,
    reported_outcome,
    request_identifier,
    operator_key,
    evidence_digest
  );
$$;

create or replace function public.revoke_first_owner_invitation(
  target_invitation_id uuid,
  revocation_reason text,
  request_identifier uuid,
  operator_key text
)
returns text
language sql
security invoker
set search_path = ''
as $$
  select app_private.revoke_first_owner_invitation(
    target_invitation_id,
    revocation_reason,
    request_identifier,
    operator_key
  );
$$;

create or replace function public.accept_first_owner_invitation(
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
  select * from app_private.accept_first_owner_invitation(
    invitation_token,
    request_identifier
  );
$$;

alter function public.issue_first_owner_invitation(uuid, uuid, bytea, bytea, uuid, text, text) owner to postgres;
alter function public.record_first_owner_dispatch(uuid, text, uuid, text, bytea) owner to postgres;
alter function public.revoke_first_owner_invitation(uuid, text, uuid, text) owner to postgres;
alter function public.accept_first_owner_invitation(text, uuid) owner to postgres;

revoke all on function public.issue_first_owner_invitation(uuid, uuid, bytea, bytea, uuid, text, text)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.record_first_owner_dispatch(uuid, text, uuid, text, bytea)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.revoke_first_owner_invitation(uuid, text, uuid, text)
  from public, anon, authenticated, service_role, supabase_auth_admin;
revoke all on function public.accept_first_owner_invitation(text, uuid)
  from public, anon, authenticated, service_role, supabase_auth_admin;

grant execute on function public.issue_first_owner_invitation(uuid, uuid, bytea, bytea, uuid, text, text)
  to service_role;
grant execute on function public.record_first_owner_dispatch(uuid, text, uuid, text, bytea)
  to service_role;
grant execute on function public.revoke_first_owner_invitation(uuid, text, uuid, text)
  to service_role;
grant execute on function public.accept_first_owner_invitation(text, uuid)
  to authenticated;

-- Supersede the receptionist-only hook with one generic, deny-by-default hook.
-- Public signup still must remain disabled; this hook is defense in depth.
create or replace function app_private.before_user_created_access_invitation(event jsonb)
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
        'error', jsonb_build_object(
          'http_code', 403,
          'message', 'Account creation requires a valid invitation.'
        )
      );
  end;

  if exists (
    select 1
    from app_private.first_owner_invitations as invitation
    join public.organizations as organization
      on organization.id = invitation.organization_id
    join public.properties as property
      on property.organization_id = invitation.organization_id
     and property.id = invitation.property_id
    join public.organization_roles as role
      on role.organization_id = invitation.organization_id
     and role.id = invitation.role_id
    where invitation.invitee_email_fingerprint = candidate_fingerprint
      and invitation.invitation_status = 'pending'
      and invitation.dispatch_status in ('awaiting_dispatch', 'reported_sent', 'ambiguous')
      and invitation.expires_at > statement_timestamp()
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.lifecycle_status in ('onboarding', 'active')
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active'
      and not exists (
        select 1
        from public.organization_memberships as membership
        join public.organization_roles as existing_role
          on existing_role.organization_id = membership.organization_id
         and existing_role.id = membership.role_id
        where membership.organization_id = invitation.organization_id
          and existing_role.external_key = 'owner'
      )
  ) or exists (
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
    'error', jsonb_build_object(
      'http_code', 403,
      'message', 'Account creation requires a valid invitation.'
    )
  );
end;
$$;

alter function app_private.before_user_created_access_invitation(jsonb) owner to postgres;
revoke all on function app_private.before_user_created_access_invitation(jsonb)
  from public, anon, authenticated, service_role, supabase_auth_admin;
grant execute on function app_private.before_user_created_access_invitation(jsonb)
  to supabase_auth_admin;

-- Prevent accidental configuration of the narrower hook after this proposal.
revoke execute on function app_private.before_user_created_reception_invitation(jsonb)
  from supabase_auth_admin;

alter table app_private.first_owner_invitations enable row level security;
alter table app_private.first_owner_invitations force row level security;
revoke all privileges on table app_private.first_owner_invitations
  from public, anon, authenticated, service_role, supabase_auth_admin;

commit;
