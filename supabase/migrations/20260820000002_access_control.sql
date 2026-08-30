-- Ordered migration 002: AAL2 tenant authorization and durable, auth-user-bound access.
--
-- This migration deliberately creates no Auth user and contains no email address,
-- password, invitation bearer, guest record, or other customer PII. Initial-owner
-- authorization is a one-time, postgres-only capability scoped to Riad Tifawt.

begin;

do $preflight$
declare
  migration_role_bypasses_rls boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Access-control migration must run as the Supabase postgres migration owner';
  end if;

  select rolbypassrls
    into strict migration_role_bypasses_rls
  from pg_catalog.pg_roles
  where rolname = current_user;

  if not migration_role_bypasses_rls then
    raise exception 'Access-control migration owner must have BYPASSRLS';
  end if;

  if to_regnamespace('app_private') is null
    or to_regclass('public.organizations') is null
    or to_regclass('public.properties') is null
    or to_regclass('public.organization_roles') is null
    or to_regclass('public.organization_memberships') is null
    or to_regclass('public.property_assignments') is null
    or to_regclass('app_private.audit_events') is null then
    raise exception 'Ordered migration 001 must be applied before access control';
  end if;

  if to_regprocedure('extensions.digest(bytea,text)') is null then
    raise exception 'pgcrypto digest(bytea,text) must exist in the extensions schema';
  end if;

  if to_regprocedure('extensions.crypt(text,text)') is null
    or to_regprocedure('extensions.gen_salt(text,integer)') is null then
    raise exception 'pgcrypto crypt(text,text) and gen_salt(text,integer) must exist in the extensions schema';
  end if;

  if to_regclass('app_private.access_invitations') is not null then
    raise exception 'app_private.access_invitations already exists; stop and reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

-- Release 1 deliberately supports one organization and one property scope per
-- Auth identity. These database constraints make that product boundary
-- transactional instead of relying on application-side row counts.
alter table public.organization_memberships
  add constraint organization_memberships_single_organization_user_uq
  unique (user_id);

alter table public.property_assignments
  add constraint property_assignments_single_property_per_member_uq
  unique (organization_id, user_id);

create table app_private.access_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  role_id uuid not null,
  invitation_kind text not null,
  invitation_status text not null default 'pending',
  delivery_status text not null default 'awaiting_delivery',
  recipient_email text,
  recipient_email_fingerprint bytea,
  auth_user_id uuid,
  created_by_kind text not null,
  created_by_user_id uuid,
  created_request_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null,
  accepted_at timestamptz,
  accepted_by_user_id uuid,
  revoked_at timestamptz,
  revocation_reason_code text,
  expired_at timestamptz,

  constraint access_invitations_tenant_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint access_invitations_tenant_role_fk
    foreign key (organization_id, role_id)
    references public.organization_roles (organization_id, id)
    on update restrict
    on delete restrict,
  constraint access_invitations_creator_membership_fk
    foreign key (organization_id, created_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint access_invitations_auth_user_fk
    foreign key (auth_user_id)
    references auth.users (id)
    on update restrict
    on delete restrict,
  constraint access_invitations_accepted_user_fk
    foreign key (accepted_by_user_id)
    references auth.users (id)
    on update restrict
    on delete restrict,
  constraint access_invitations_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint access_invitations_request_uq
    unique (created_request_id),
  constraint access_invitations_kind_ck
    check (invitation_kind in ('initial_owner', 'receptionist')),
  constraint access_invitations_status_ck
    check (invitation_status in ('pending', 'accepted', 'revoked', 'expired')),
  constraint access_invitations_delivery_status_ck
    check (delivery_status in ('awaiting_delivery', 'bound', 'terminal')),
  constraint access_invitations_fingerprint_ck
    check (
      (
        invitation_status = 'pending'
        and recipient_email_fingerprint is not null
        and octet_length(recipient_email_fingerprint) = 32
      )
      or (
        invitation_status in ('accepted', 'revoked', 'expired')
        and recipient_email_fingerprint is null
      )
    ),
  constraint access_invitations_email_ck
    check (
      recipient_email is null
      or (
        recipient_email = lower(btrim(recipient_email))
        and char_length(recipient_email) between 3 and 254
        and recipient_email !~ '[[:space:][:cntrl:]]'
        and recipient_email ~ '^[^@]+@[^@]+\.[^@]+$'
      )
    ),
  constraint access_invitations_expiry_ck
    check (
      expires_at > created_at
      and expires_at <= created_at + interval '24 hours 5 minutes'
    ),
  constraint access_invitations_creator_ck
    check (
      (
        invitation_kind = 'initial_owner'
        and created_by_kind = 'bootstrap'
        and created_by_user_id is null
      )
      or (
        invitation_kind = 'receptionist'
        and created_by_kind = 'owner'
        and created_by_user_id is not null
      )
    ),
  constraint access_invitations_state_ck
    check (
      (
        invitation_status = 'pending'
        and accepted_at is null
        and accepted_by_user_id is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is null
        and (
          (
            delivery_status = 'awaiting_delivery'
            and recipient_email is not null
            and auth_user_id is null
          )
          or (
            delivery_status = 'bound'
            and recipient_email is null
            and auth_user_id is not null
          )
        )
      )
      or (
        invitation_status = 'accepted'
        and delivery_status = 'bound'
        and recipient_email is null
        and auth_user_id is not null
        and accepted_at is not null
        and accepted_by_user_id = auth_user_id
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is null
      )
      or (
        invitation_status = 'revoked'
        and delivery_status = 'terminal'
        and recipient_email is null
        and accepted_at is null
        and accepted_by_user_id is null
        and revoked_at is not null
        and revocation_reason_code is not null
        and expired_at is null
      )
      or (
        invitation_status = 'expired'
        and delivery_status = 'terminal'
        and recipient_email is null
        and accepted_at is null
        and accepted_by_user_id is null
        and revoked_at is null
        and revocation_reason_code is null
        and expired_at is not null
      )
    ),
  constraint access_invitations_reason_ck
    check (
      revocation_reason_code is null
      or revocation_reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    )
);

comment on table app_private.access_invitations is
  'Private access approvals and transactional delivery outbox. No application bearer is generated or stored; activation is bound to a verified Auth user UUID.';

create unique index access_invitations_pending_recipient_uq
  on app_private.access_invitations (recipient_email_fingerprint)
  where invitation_status = 'pending';

create unique index access_invitations_pending_auth_user_uq
  on app_private.access_invitations (auth_user_id)
  where invitation_status = 'pending' and auth_user_id is not null;

create unique index access_invitations_accepted_initial_owner_uq
  on app_private.access_invitations (organization_id)
  where invitation_kind = 'initial_owner' and invitation_status = 'accepted';

create index access_invitations_creator_idx
  on app_private.access_invitations (
    organization_id,
    property_id,
    created_by_user_id,
    created_at desc
  )
  where created_by_user_id is not null;

create table app_private.initial_owner_capabilities (
  organization_id uuid primary key,
  property_id uuid not null,
  capability_status text not null default 'dormant',
  authorized_at timestamptz,
  authorization_expires_at timestamptz,
  authorized_email_fingerprint bytea,
  invitation_id uuid,
  authorization_request_id uuid,
  activated_user_id uuid,
  activated_at timestamptz,

  constraint initial_owner_capabilities_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint initial_owner_capabilities_invitation_fk
    foreign key (organization_id, property_id, invitation_id)
    references app_private.access_invitations (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint initial_owner_capabilities_activated_user_fk
    foreign key (activated_user_id)
    references auth.users (id)
    on update restrict
    on delete restrict,
  constraint initial_owner_capabilities_property_uq unique (organization_id, property_id),
  constraint initial_owner_capabilities_request_uq unique (authorization_request_id),
  constraint initial_owner_capabilities_status_ck
    check (capability_status in ('dormant', 'invitation_issued', 'activated')),
  constraint initial_owner_capabilities_expiry_ck
    check (
      (authorized_at is null and authorization_expires_at is null)
      or authorization_expires_at > authorized_at
    ),
  constraint initial_owner_capabilities_fingerprint_ck
    check (
      authorized_email_fingerprint is null
      or octet_length(authorized_email_fingerprint) = 32
    ),
  constraint initial_owner_capabilities_state_ck
    check (
      (
        capability_status = 'dormant'
        and authorized_at is null
        and authorization_expires_at is null
        and authorized_email_fingerprint is null
        and invitation_id is null
        and authorization_request_id is null
        and activated_user_id is null
        and activated_at is null
      )
      or (
        capability_status = 'invitation_issued'
        and authorized_at is not null
        and authorization_expires_at is not null
        and authorized_email_fingerprint is not null
        and invitation_id is not null
        and authorization_request_id is not null
        and activated_user_id is null
        and activated_at is null
      )
      or (
        capability_status = 'activated'
        and authorized_at is not null
        and authorization_expires_at is not null
        and authorized_email_fingerprint is null
        and invitation_id is not null
        and authorization_request_id is not null
        and activated_user_id is not null
        and activated_at is not null
      )
    )
);

comment on table app_private.initial_owner_capabilities is
  'One-time tenant-bound initial-owner authorization. It is dormant after migration, is explicitly opened by postgres for thirty minutes, and may be safely reset only before activation.';

create table app_private.access_rate_limit_windows (
  organization_id uuid not null,
  property_id uuid not null,
  scope_key uuid not null,
  quota_key text not null,
  window_started_at timestamptz not null,
  window_seconds integer not null,
  accepted_count integer not null default 0,
  denied_count integer not null default 0,
  updated_at timestamptz not null default statement_timestamp(),

  constraint access_rate_limit_windows_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint access_rate_limit_windows_pk
    primary key (organization_id, property_id, scope_key, quota_key),
  constraint access_rate_limit_windows_quota_key_ck
    check (quota_key ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint access_rate_limit_windows_window_ck
    check (window_seconds between 60 and 86400),
  constraint access_rate_limit_windows_count_ck
    check (
      accepted_count between 0 and 100000
      and denied_count between 0 and 100000
    )
);

comment on table app_private.access_rate_limit_windows is
  'PII-free database-enforced fixed-window quotas. Rows contain only tenant, actor/scope UUID, fixed quota code, and bounded counters.';

create table app_private.access_delivery_attempts (
  id uuid primary key default gen_random_uuid(),
  invitation_id uuid not null,
  attempt_number integer not null,
  worker_id uuid not null,
  request_id uuid not null,
  claimed_at timestamptz not null default statement_timestamp(),
  lease_expires_at timestamptz not null,

  constraint access_delivery_attempts_invitation_fk
    foreign key (invitation_id)
    references app_private.access_invitations (id)
    on update restrict
    on delete restrict,
  constraint access_delivery_attempts_invitation_identity_uq unique (invitation_id, id),
  constraint access_delivery_attempts_number_uq unique (invitation_id, attempt_number),
  constraint access_delivery_attempts_request_uq unique (request_id),
  constraint access_delivery_attempts_number_ck check (attempt_number between 1 and 10),
  constraint access_delivery_attempts_lease_ck
    check (
      lease_expires_at > claimed_at
      and lease_expires_at <= claimed_at + interval '10 minutes'
    )
);

create table app_private.access_delivery_outcomes (
  id uuid primary key default gen_random_uuid(),
  invitation_id uuid not null,
  attempt_id uuid not null,
  outcome text not null,
  auth_user_id uuid,
  reason_code text,
  request_id uuid not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint access_delivery_outcomes_attempt_fk
    foreign key (invitation_id, attempt_id)
    references app_private.access_delivery_attempts (invitation_id, id)
    on update restrict
    on delete restrict,
  constraint access_delivery_outcomes_auth_user_fk
    foreign key (auth_user_id)
    references auth.users (id)
    on update restrict
    on delete restrict,
  constraint access_delivery_outcomes_attempt_uq unique (attempt_id),
  constraint access_delivery_outcomes_request_uq unique (request_id),
  constraint access_delivery_outcomes_outcome_ck
    check (outcome in (
      'sent',
      'reconciled_existing',
      'reconciled_invited',
      'failed_retryable',
      'failed_terminal',
      'lease_expired'
    )),
  constraint access_delivery_outcomes_reason_ck
    check (
      reason_code is null
      or reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    ),
  constraint access_delivery_outcomes_state_ck
    check (
      (
        outcome in ('sent', 'reconciled_existing', 'reconciled_invited')
        and auth_user_id is not null
        and reason_code is null
      )
      or (
        outcome in ('failed_retryable', 'failed_terminal', 'lease_expired')
        and auth_user_id is null
        and reason_code is not null
      )
    )
);

create table app_private.access_command_receipts (
  request_id uuid primary key,
  command_name text not null,
  actor_kind text not null,
  actor_user_id uuid,
  input_digest bytea not null,
  recipient_verifier text,
  outcome text not null,
  response jsonb not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint access_command_receipts_command_ck
    check (command_name ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint access_command_receipts_actor_kind_ck
    check (actor_kind in ('user', 'service', 'system')),
  constraint access_command_receipts_actor_ck
    check (
      (actor_kind = 'user' and actor_user_id is not null)
      or (actor_kind <> 'user' and actor_user_id is null)
    ),
  constraint access_command_receipts_digest_ck check (octet_length(input_digest) = 32),
  constraint access_command_receipts_recipient_verifier_ck
    check (
      (
        command_name = 'membership.reception.invitation.create'
        and recipient_verifier is not null
        and char_length(recipient_verifier) between 55 and 80
        and recipient_verifier ~ '^\$2[aby]\$'
      )
      or (
        command_name <> 'membership.reception.invitation.create'
        and recipient_verifier is null
      )
    ),
  constraint access_command_receipts_outcome_ck
    check (outcome in ('succeeded', 'denied', 'failed')),
  constraint access_command_receipts_response_ck
    check (jsonb_typeof(response) = 'object')
);

alter table app_private.access_invitations enable row level security;
alter table app_private.access_invitations force row level security;
alter table app_private.initial_owner_capabilities enable row level security;
alter table app_private.initial_owner_capabilities force row level security;
alter table app_private.access_rate_limit_windows enable row level security;
alter table app_private.access_rate_limit_windows force row level security;
alter table app_private.access_delivery_attempts enable row level security;
alter table app_private.access_delivery_attempts force row level security;
alter table app_private.access_delivery_outcomes enable row level security;
alter table app_private.access_delivery_outcomes force row level security;
alter table app_private.access_command_receipts enable row level security;
alter table app_private.access_command_receipts force row level security;

revoke all privileges on table
  app_private.access_invitations,
  app_private.initial_owner_capabilities,
  app_private.access_rate_limit_windows,
  app_private.access_delivery_attempts,
  app_private.access_delivery_outcomes,
  app_private.access_command_receipts
from public, anon, authenticated, service_role;

create trigger access_delivery_attempts_append_only
before update or delete on app_private.access_delivery_attempts
for each row execute function app_private.prevent_audit_mutation();

create trigger access_delivery_attempts_no_truncate
before truncate on app_private.access_delivery_attempts
for each statement execute function app_private.prevent_audit_mutation();

create trigger access_delivery_outcomes_append_only
before update or delete on app_private.access_delivery_outcomes
for each row execute function app_private.prevent_audit_mutation();

create trigger access_delivery_outcomes_no_truncate
before truncate on app_private.access_delivery_outcomes
for each statement execute function app_private.prevent_audit_mutation();

create trigger access_command_receipts_append_only
before update or delete on app_private.access_command_receipts
for each row execute function app_private.prevent_audit_mutation();

create trigger access_command_receipts_no_truncate
before truncate on app_private.access_command_receipts
for each statement execute function app_private.prevent_audit_mutation();

create or replace function app_private.normalize_access_email(candidate_email text)
returns text
language plpgsql
immutable
strict
security invoker
set search_path = ''
as $$
declare
  normalized text := lower(btrim(candidate_email));
begin
  if char_length(normalized) not between 3 and 254
    or normalized ~ '[[:space:][:cntrl:]]'
    or normalized !~ '^[^@]+@[^@]+\.[^@]+$' then
    raise exception using
      errcode = '22023',
      message = 'A valid normalized email address is required';
  end if;

  return normalized;
end;
$$;

alter function app_private.normalize_access_email(text) owner to postgres;
revoke all on function app_private.normalize_access_email(text)
  from public, anon, authenticated, service_role;

create or replace function app_private.access_email_fingerprint(candidate_email text)
returns bytea
language sql
immutable
strict
security invoker
set search_path = ''
as $$
  select extensions.digest(
    pg_catalog.convert_to(app_private.normalize_access_email(candidate_email), 'UTF8'),
    'sha256'
  );
$$;

alter function app_private.access_email_fingerprint(text) owner to postgres;
revoke all on function app_private.access_email_fingerprint(text)
  from public, anon, authenticated, service_role;

create or replace function app_private.access_email_verifier_input(candidate_email text)
returns text
language sql
immutable
strict
security invoker
set search_path = ''
as $$
  select pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(app_private.normalize_access_email(candidate_email), 'UTF8'),
      'sha256'
    ),
    'hex'
  );
$$;

alter function app_private.access_email_verifier_input(text) owner to postgres;
revoke all on function app_private.access_email_verifier_input(text)
  from public, anon, authenticated, service_role;

create or replace function app_private.access_input_digest(canonical_input text)
returns bytea
language sql
immutable
strict
security invoker
set search_path = ''
as $$
  select extensions.digest(pg_catalog.convert_to(canonical_input, 'UTF8'), 'sha256');
$$;

alter function app_private.access_input_digest(text) owner to postgres;
revoke all on function app_private.access_input_digest(text)
  from public, anon, authenticated, service_role;

create or replace function app_private.is_aal2()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce((select auth.jwt() ->> 'aal') = 'aal2', false);
$$;

alter function app_private.is_aal2() owner to postgres;
revoke all on function app_private.is_aal2()
  from public, anon, authenticated, service_role;
grant execute on function app_private.is_aal2() to authenticated;

create or replace function app_private.has_recent_totp_step_up(
  maximum_age_seconds integer default 600
)
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select maximum_age_seconds between 60 and 900
    and app_private.is_aal2()
    and exists (
      select 1
      from jsonb_array_elements(coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)) as method
      where method ->> 'method' = 'totp'
        and coalesce(method ->> 'timestamp', '') ~ '^[0-9]{10}(\.[0-9]+)?$'
        and pg_catalog.to_timestamp((method ->> 'timestamp')::double precision)
          >= statement_timestamp() - pg_catalog.make_interval(secs => maximum_age_seconds)
        and pg_catalog.to_timestamp((method ->> 'timestamp')::double precision)
          <= statement_timestamp() + interval '60 seconds'
    );
$$;

alter function app_private.has_recent_totp_step_up(integer) owner to postgres;
revoke all on function app_private.has_recent_totp_step_up(integer)
  from public, anon, authenticated, service_role;
grant execute on function app_private.has_recent_totp_step_up(integer) to authenticated;

create or replace function app_private.log_access_denial(
  denial_code text,
  actor_identifier uuid,
  target_organization_id uuid,
  target_property_id uuid,
  correlation_identifier uuid
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if denial_code not in (
    'access.authentication.required',
    'access.authorization.denied',
    'access.step_up.required',
    'access.invitation.unavailable',
    'access.delivery.unavailable'
  ) then
    denial_code := 'access.authorization.denied';
  end if;

  raise log 'avenix_access_denial code=% actor=% organization=% property=% correlation=%',
    denial_code,
    coalesce(actor_identifier::text, 'none'),
    coalesce(target_organization_id::text, 'none'),
    coalesce(target_property_id::text, 'none'),
    coalesce(correlation_identifier::text, 'none');
end;
$$;

alter function app_private.log_access_denial(text, uuid, uuid, uuid, uuid) owner to postgres;
revoke all on function app_private.log_access_denial(text, uuid, uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.consume_access_quota(
  target_organization_id uuid,
  target_property_id uuid,
  target_scope_key uuid,
  target_quota_key text,
  maximum_accepted integer,
  target_window_seconds integer
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  quota app_private.access_rate_limit_windows%rowtype;
begin
  if target_organization_id is null
    or target_property_id is null
    or target_scope_key is null
    or target_quota_key is null
    or maximum_accepted not between 1 and 1000
    or target_window_seconds not between 60 and 86400 then
    raise exception using errcode = '22023', message = 'A valid bounded access quota is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      pg_catalog.concat_ws(
        '|',
        target_organization_id::text,
        target_property_id::text,
        target_scope_key::text,
        target_quota_key
      ),
      2026082006
    )
  );

  select quota_row.*
    into quota
  from app_private.access_rate_limit_windows as quota_row
  where quota_row.organization_id = target_organization_id
    and quota_row.property_id = target_property_id
    and quota_row.scope_key = target_scope_key
    and quota_row.quota_key = target_quota_key
  for update;

  if not found then
    insert into app_private.access_rate_limit_windows (
      organization_id,
      property_id,
      scope_key,
      quota_key,
      window_started_at,
      window_seconds,
      accepted_count
    ) values (
      target_organization_id,
      target_property_id,
      target_scope_key,
      target_quota_key,
      statement_timestamp(),
      target_window_seconds,
      1
    );
    return true;
  end if;

  if quota.window_seconds <> target_window_seconds then
    raise exception using errcode = '22000', message = 'Access quota configuration conflict';
  end if;

  if quota.window_started_at
    + pg_catalog.make_interval(secs => quota.window_seconds)
    <= statement_timestamp() then
    update app_private.access_rate_limit_windows
    set window_started_at = statement_timestamp(),
        accepted_count = 1,
        denied_count = 0,
        updated_at = statement_timestamp()
    where organization_id = target_organization_id
      and property_id = target_property_id
      and scope_key = target_scope_key
      and quota_key = target_quota_key;
    return true;
  end if;

  if quota.accepted_count >= maximum_accepted then
    update app_private.access_rate_limit_windows
    set denied_count = least(denied_count + 1, 100000),
        updated_at = statement_timestamp()
    where organization_id = target_organization_id
      and property_id = target_property_id
      and scope_key = target_scope_key
      and quota_key = target_quota_key;
    return false;
  end if;

  update app_private.access_rate_limit_windows
  set accepted_count = accepted_count + 1,
      updated_at = statement_timestamp()
  where organization_id = target_organization_id
    and property_id = target_property_id
    and scope_key = target_scope_key
    and quota_key = target_quota_key;

  return true;
end;
$$;

alter function app_private.consume_access_quota(uuid, uuid, uuid, text, integer, integer)
  owner to postgres;
revoke all on function app_private.consume_access_quota(uuid, uuid, uuid, text, integer, integer)
  from public, anon, authenticated, service_role;

create or replace function app_private.reset_initial_owner_on_terminal_invitation()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if new.invitation_kind = 'initial_owner'
    and new.invitation_status in ('revoked', 'expired')
    and old.invitation_status = 'pending' then
    update app_private.initial_owner_capabilities as capability
    set capability_status = 'dormant',
        authorized_at = null,
        authorization_expires_at = null,
        authorized_email_fingerprint = null,
        invitation_id = null,
        authorization_request_id = null,
        activated_user_id = null,
        activated_at = null
    where capability.organization_id = new.organization_id
      and capability.property_id = new.property_id
      and capability.invitation_id = new.id
      and capability.capability_status = 'invitation_issued';
  end if;

  return new;
end;
$$;

alter function app_private.reset_initial_owner_on_terminal_invitation() owner to postgres;
revoke all on function app_private.reset_initial_owner_on_terminal_invitation()
  from public, anon, authenticated, service_role;

create trigger access_invitations_reset_initial_owner_terminal
after update of invitation_status on app_private.access_invitations
for each row
when (
  old.invitation_status = 'pending'
  and new.invitation_status in ('revoked', 'expired')
)
execute function app_private.reset_initial_owner_on_terminal_invitation();

-- Harden every existing tenant read policy by replacing its shared helpers.
create or replace function app_private.is_active_organization_member(target_organization_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.is_aal2()
    and (select auth.uid()) is not null
    and exists (
      select 1
      from public.organization_memberships as membership
      join public.organizations as organization
        on organization.id = membership.organization_id
      where membership.organization_id = target_organization_id
        and membership.user_id = (select auth.uid())
        and membership.membership_status = 'active'
        and organization.lifecycle_status in ('onboarding', 'active')
    );
$$;

create or replace function app_private.has_organization_permission(
  target_organization_id uuid,
  required_permission text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.is_aal2()
    and (select auth.uid()) is not null
    and exists (
      select 1
      from public.organization_memberships as membership
      join public.organizations as organization
        on organization.id = membership.organization_id
      join public.organization_roles as role
        on role.organization_id = membership.organization_id
       and role.id = membership.role_id
      join public.organization_role_permissions as permission
        on permission.organization_id = role.organization_id
       and permission.role_id = role.id
      where membership.organization_id = target_organization_id
        and membership.user_id = (select auth.uid())
        and membership.membership_status = 'active'
        and organization.lifecycle_status in ('onboarding', 'active')
        and role.lifecycle_status = 'active'
        and permission.permission_key = required_permission
    );
$$;

create or replace function app_private.has_property_permission(
  target_organization_id uuid,
  target_property_id uuid,
  required_permission text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.is_aal2()
    and (select auth.uid()) is not null
    and exists (
      select 1
      from public.organization_memberships as membership
      join public.organizations as organization
        on organization.id = membership.organization_id
      join public.organization_roles as role
        on role.organization_id = membership.organization_id
       and role.id = membership.role_id
      join public.organization_role_permissions as permission
        on permission.organization_id = role.organization_id
       and permission.role_id = role.id
      join public.property_assignments as assignment
        on assignment.organization_id = membership.organization_id
       and assignment.user_id = membership.user_id
      join public.properties as property
        on property.organization_id = assignment.organization_id
       and property.id = assignment.property_id
      where membership.organization_id = target_organization_id
        and assignment.property_id = target_property_id
        and membership.user_id = (select auth.uid())
        and membership.membership_status = 'active'
        and organization.lifecycle_status in ('onboarding', 'active')
        and property.lifecycle_status in ('onboarding', 'active')
        and role.lifecycle_status = 'active'
        and permission.permission_key = required_permission
    );
$$;

alter function app_private.is_active_organization_member(uuid) owner to postgres;
alter function app_private.has_organization_permission(uuid, text) owner to postgres;
alter function app_private.has_property_permission(uuid, uuid, text) owner to postgres;

revoke all on function app_private.is_active_organization_member(uuid)
  from public, anon, authenticated, service_role;
revoke all on function app_private.has_organization_permission(uuid, text)
  from public, anon, authenticated, service_role;
revoke all on function app_private.has_property_permission(uuid, uuid, text)
  from public, anon, authenticated, service_role;

grant execute on function app_private.is_active_organization_member(uuid) to authenticated;
grant execute on function app_private.has_organization_permission(uuid, text) to authenticated;
grant execute on function app_private.has_property_permission(uuid, uuid, text) to authenticated;

create or replace function app_private.is_owner_for_property(
  target_organization_id uuid,
  target_property_id uuid,
  required_permission text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.has_property_permission(
    target_organization_id,
    target_property_id,
    required_permission
  )
  and exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    join public.property_assignments as assignment
      on assignment.organization_id = membership.organization_id
     and assignment.user_id = membership.user_id
    where membership.organization_id = target_organization_id
      and membership.user_id = (select auth.uid())
      and membership.membership_status = 'active'
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active'
      and assignment.property_id = target_property_id
  );
$$;

alter function app_private.is_owner_for_property(uuid, uuid, text) owner to postgres;
revoke all on function app_private.is_owner_for_property(uuid, uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function app_private.is_owner_for_property(uuid, uuid, text)
  to authenticated;

-- The server credential cannot directly manufacture roles or memberships.
revoke insert, update, delete on table
  public.organizations,
  public.organization_onboardings,
  public.properties,
  public.unit_categories,
  public.units,
  public.organization_roles,
  public.organization_role_permissions,
  public.organization_memberships,
  public.property_assignments
from service_role;

revoke select on table
  public.organizations,
  public.organization_onboardings,
  public.properties,
  public.unit_categories,
  public.units
from service_role;

-- Seed only the founder-approved owner/receptionist access boundary.
do $access_seed$
declare
  target_organization_id uuid;
  target_property_id uuid;
  owner_role_id uuid;
  receptionist_role_id uuid;
  owner_permission_count integer;
  receptionist_permission_count integer;
begin
  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt'
    and organization.display_name = 'Riad Tifawt'
    and organization.lifecycle_status = 'onboarding';

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate'
    and property.display_name = 'Riad Tifawt'
    and property.city = 'Ouarzazate'
    and property.country_code = 'MA'
    and property.declared_unit_count = 12
    and property.lifecycle_status = 'onboarding';

  insert into public.organization_roles (
    organization_id,
    external_key,
    display_name,
    is_privileged,
    lifecycle_status
  ) values (
    target_organization_id,
    'owner',
    'Owner',
    true,
    'active'
  )
  on conflict (organization_id, external_key) do nothing;

  select role.id
    into strict owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner'
    and role.display_name = 'Owner'
    and role.is_privileged
    and role.lifecycle_status = 'active';

  insert into public.organization_roles (
    organization_id,
    external_key,
    display_name,
    is_privileged,
    lifecycle_status
  ) values (
    target_organization_id,
    'receptionist',
    'Receptionist',
    false,
    'active'
  )
  on conflict (organization_id, external_key) do nothing;

  select role.id
    into strict receptionist_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'receptionist'
    and role.display_name = 'Receptionist'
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
    (target_organization_id, receptionist_role_id, 'organization.onboarding.read'),
    (target_organization_id, receptionist_role_id, 'property.read'),
    (target_organization_id, receptionist_role_id, 'inventory.read')
  on conflict (organization_id, role_id, permission_key) do nothing;

  select count(*)
    into owner_permission_count
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = owner_role_id
    and permission.permission_key in (
      'organization.read',
      'organization.onboarding.read',
      'property.read',
      'inventory.read',
      'membership.read',
      'membership.reception.manage'
    );

  select count(*)
    into receptionist_permission_count
  from public.organization_role_permissions as permission
  where permission.organization_id = target_organization_id
    and permission.role_id = receptionist_role_id
    and permission.permission_key in (
      'organization.read',
      'organization.onboarding.read',
      'property.read',
      'inventory.read'
    );

  if owner_permission_count <> 6 or receptionist_permission_count <> 4 then
    raise exception 'Riad Tifawt owner/receptionist permission seed is incomplete';
  end if;

  if exists (
    select 1
    from public.organization_role_permissions as permission
    where permission.organization_id = target_organization_id
      and permission.role_id = receptionist_role_id
      and permission.permission_key like 'membership.%'
  ) then
    raise exception 'Receptionist role must not receive membership permissions';
  end if;

  insert into app_private.initial_owner_capabilities (
    organization_id,
    property_id,
    capability_status
  ) values (
    target_organization_id,
    target_property_id,
    'dormant'
  );
end;
$access_seed$;

create or replace function app_private.expire_access_invitations(
  target_organization_id uuid,
  target_property_id uuid
)
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  expired_count integer;
begin
  with expired as (
    update app_private.access_invitations as invitation
    set invitation_status = 'expired',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        expired_at = statement_timestamp()
    where invitation.organization_id = target_organization_id
      and invitation.property_id = target_property_id
      and invitation.invitation_status = 'pending'
      and invitation.expires_at <= statement_timestamp()
    returning invitation.id, invitation.organization_id, invitation.property_id
  ), audited as (
    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      reason_code
    )
    select
      expired.organization_id,
      expired.property_id,
      'system',
      'membership.invitation.expire',
      'succeeded',
      'access_invitation',
      expired.id,
      'invitation.expired'
    from expired
    returning 1
  )
  select count(*) into expired_count from audited;

  return expired_count;
end;
$$;

alter function app_private.expire_access_invitations(uuid, uuid) owner to postgres;
revoke all on function app_private.expire_access_invitations(uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.authorize_initial_owner(
  candidate_email text,
  request_identifier uuid
)
returns table (
  invitation_id uuid,
  invitation_status text,
  invitation_expires_at timestamptz
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  normalized_email text;
  email_fingerprint bytea;
  target_organization_id uuid;
  target_property_id uuid;
  owner_role_id uuid;
  capability app_private.initial_owner_capabilities%rowtype;
  existing_invitation app_private.access_invitations%rowtype;
  new_invitation app_private.access_invitations%rowtype;
  capability_updated_count integer;
begin
  if current_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Only the migration owner may authorize the initial owner';
  end if;

  if request_identifier is null then
    raise exception using errcode = '22023', message = 'A request identifier is required';
  end if;

  normalized_email := app_private.normalize_access_email(candidate_email);
  email_fingerprint := app_private.access_email_fingerprint(normalized_email);

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(pg_catalog.encode(email_fingerprint, 'hex'), 2026082003)
  );

  select invitation.*
    into existing_invitation
  from app_private.access_invitations as invitation
  where invitation.created_request_id = request_identifier;

  if found then
    if existing_invitation.invitation_kind <> 'initial_owner' then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different access authorization';
    end if;

    if existing_invitation.invitation_status = 'pending'
      and existing_invitation.expires_at <= statement_timestamp() then
      perform app_private.expire_access_invitations(
        existing_invitation.organization_id,
        existing_invitation.property_id
      );
      raise exception using errcode = '55000', message = 'The authorization request is closed; use a fresh request identifier';
    end if;

    if existing_invitation.invitation_status <> 'pending'
      or existing_invitation.recipient_email_fingerprint is null then
      raise exception using errcode = '55000', message = 'The authorization request is closed; use a fresh request identifier';
    end if;

    if existing_invitation.recipient_email_fingerprint <> email_fingerprint then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different access authorization';
    end if;

    return query select
      existing_invitation.id,
      existing_invitation.invitation_status,
      existing_invitation.expires_at;
    return;
  end if;

  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt'
    and organization.lifecycle_status in ('onboarding', 'active');

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate'
    and property.lifecycle_status in ('onboarding', 'active');

  select role.id
    into strict owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner'
    and role.is_privileged
    and role.lifecycle_status = 'active';

  perform app_private.expire_access_invitations(
    target_organization_id,
    target_property_id
  );

  select capability_row.*
    into strict capability
  from app_private.initial_owner_capabilities as capability_row
  where capability_row.organization_id = target_organization_id
    and capability_row.property_id = target_property_id
  for update;

  if capability.capability_status = 'activated' then
    raise exception using errcode = '55000', message = 'The initial-owner capability has already been consumed';
  end if;

  if capability.capability_status = 'invitation_issued' then
    select invitation.*
      into strict existing_invitation
    from app_private.access_invitations as invitation
    where invitation.id = capability.invitation_id
    for update;

    if existing_invitation.invitation_status = 'pending'
      and existing_invitation.expires_at > statement_timestamp() then
      if existing_invitation.recipient_email_fingerprint <> email_fingerprint then
        raise exception using errcode = '42501', message = 'A live initial-owner authorization is already bound';
      end if;

      return query select
        existing_invitation.id,
        existing_invitation.invitation_status,
        existing_invitation.expires_at;
      return;
    end if;

    raise exception using errcode = '55000', message = 'Initial-owner recovery is required before renewal';
  elsif capability.capability_status <> 'dormant' then
    raise exception using errcode = '55000', message = 'Initial-owner capability state is invalid';
  end if;

  if exists (
    select 1
    from public.organization_memberships as membership
    join auth.users as existing_user
      on existing_user.id = membership.user_id
    where lower(btrim(existing_user.email)) = normalized_email
  ) then
    raise exception using errcode = '23505', message = 'That identity already has organization history';
  end if;

  select invitation.*
    into existing_invitation
  from app_private.access_invitations as invitation
  where invitation.recipient_email_fingerprint = email_fingerprint
    and invitation.invitation_status = 'pending'
  for update;

  if found and existing_invitation.expires_at <= statement_timestamp() then
    perform app_private.expire_access_invitations(
      existing_invitation.organization_id,
      existing_invitation.property_id
    );

    select invitation.*
      into existing_invitation
    from app_private.access_invitations as invitation
    where invitation.recipient_email_fingerprint = email_fingerprint
      and invitation.invitation_status = 'pending'
    for update;
  end if;

  if found then
    raise exception using errcode = '55000', message = 'A pending access authorization already exists for that identity';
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
    raise exception using errcode = '55000', message = 'An owner membership already exists';
  end if;

  insert into app_private.access_invitations (
    organization_id,
    property_id,
    role_id,
    invitation_kind,
    recipient_email,
    recipient_email_fingerprint,
    created_by_kind,
    created_request_id,
    expires_at
  ) values (
    target_organization_id,
    target_property_id,
    owner_role_id,
    'initial_owner',
    normalized_email,
    email_fingerprint,
    'bootstrap',
    request_identifier,
    statement_timestamp() + interval '30 minutes'
  )
  returning * into strict new_invitation;

  update app_private.initial_owner_capabilities
  set capability_status = 'invitation_issued',
      authorized_at = statement_timestamp(),
      authorization_expires_at = new_invitation.expires_at,
      authorized_email_fingerprint = email_fingerprint,
      invitation_id = new_invitation.id,
      authorization_request_id = request_identifier
  where organization_id = target_organization_id
    and property_id = target_property_id
    and capability_status = 'dormant';

  get diagnostics capability_updated_count = row_count;

  if capability_updated_count <> 1 then
    raise exception using errcode = '40001', message = 'Initial-owner authorization changed concurrently';
  end if;

  insert into app_private.audit_events (
    organization_id,
    property_id,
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
    'system',
    'membership.owner.invitation.authorize',
    'succeeded',
    'access_invitation',
    new_invitation.id,
    request_identifier,
    'bootstrap.short_lived_authorization'
  );

  return query select
    new_invitation.id,
    new_invitation.invitation_status,
    new_invitation.expires_at;
end;
$$;

alter function app_private.authorize_initial_owner(text, uuid) owner to postgres;
revoke all on function app_private.authorize_initial_owner(text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function app_private.authorize_initial_owner(text, uuid) to postgres;

create or replace function app_private.reset_initial_owner_authorization(
  reset_reason_code text,
  request_identifier uuid
)
returns text
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  target_organization_id uuid;
  target_property_id uuid;
  capability app_private.initial_owner_capabilities%rowtype;
begin
  if current_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Only the migration owner may reset initial-owner authorization';
  end if;

  if request_identifier is null
    or reset_reason_code not in ('operator_recovery', 'delivery_recovery') then
    raise exception using errcode = '22023', message = 'A fixed recovery reason and request identifier are required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  if exists (
    select 1
    from app_private.audit_events as event
    where event.request_id = request_identifier
      and event.action = 'membership.owner.authorization.reset'
      and event.actor_kind = 'system'
  ) then
    return 'dormant';
  end if;

  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt'
    and organization.lifecycle_status in ('onboarding', 'active');

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate'
    and property.lifecycle_status in ('onboarding', 'active');

  select capability_row.*
    into strict capability
  from app_private.initial_owner_capabilities as capability_row
  where capability_row.organization_id = target_organization_id
    and capability_row.property_id = target_property_id
  for update;

  if capability.capability_status = 'activated'
    or exists (
      select 1
      from public.organization_memberships as membership
      join public.organization_roles as role
        on role.organization_id = membership.organization_id
       and role.id = membership.role_id
      where membership.organization_id = target_organization_id
        and role.external_key = 'owner'
    ) then
    raise exception using errcode = '55000', message = 'Activated owner access cannot be reset by bootstrap recovery';
  end if;

  if capability.invitation_id is not null then
    update app_private.access_invitations
    set invitation_status = 'revoked',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        revoked_at = statement_timestamp(),
        revocation_reason_code = 'bootstrap.operator_reset'
    where id = capability.invitation_id
      and invitation_status = 'pending';
  end if;

  update app_private.initial_owner_capabilities
  set capability_status = 'dormant',
      authorized_at = null,
      authorization_expires_at = null,
      authorized_email_fingerprint = null,
      invitation_id = null,
      authorization_request_id = null,
      activated_user_id = null,
      activated_at = null
  where organization_id = target_organization_id
    and property_id = target_property_id
    and capability_status <> 'activated';

  insert into app_private.audit_events (
    organization_id,
    property_id,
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
    'system',
    'membership.owner.authorization.reset',
    'succeeded',
    case when capability.invitation_id is null then null else 'access_invitation' end,
    capability.invitation_id,
    request_identifier,
    case reset_reason_code
      when 'operator_recovery' then 'bootstrap.operator_recovery'
      else 'bootstrap.delivery_recovery'
    end
  );

  return 'dormant';
end;
$$;

alter function app_private.reset_initial_owner_authorization(text, uuid) owner to postgres;
revoke all on function app_private.reset_initial_owner_authorization(text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function app_private.reset_initial_owner_authorization(text, uuid) to postgres;

create or replace function public.create_reception_invitation(
  target_organization_id uuid,
  target_property_id uuid,
  invitee_email text,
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
  normalized_email text;
  email_fingerprint bytea;
  recipient_verifier text;
  receptionist_role_id uuid;
  input_digest bytea;
  prior_receipt app_private.access_command_receipts%rowtype;
  existing_invitation app_private.access_invitations%rowtype;
  new_invitation app_private.access_invitations%rowtype;
  quota_allowed boolean;
  denied_reason text;
  response_payload jsonb;
begin
  if actor_user_id is null
    or request_identifier is null
    or target_organization_id is null
    or target_property_id is null then
    raise exception using errcode = '22023', message = 'Organization, property, actor, and request identifiers are required';
  end if;

  if not app_private.is_owner_for_property(
    target_organization_id,
    target_property_id,
    'membership.reception.manage'
  ) then
    perform app_private.log_access_denial(
      'access.authorization.denied',
      actor_user_id,
      target_organization_id,
      target_property_id,
      request_identifier
    );
    raise exception using errcode = '42501', message = 'Owner AAL2 authorization is required';
  end if;

  if not app_private.has_recent_totp_step_up(600) then
    perform app_private.log_access_denial(
      'access.step_up.required',
      actor_user_id,
      target_organization_id,
      target_property_id,
      request_identifier
    );
    raise exception using errcode = '42501', message = 'Recent owner step-up authentication is required';
  end if;

  normalized_email := app_private.normalize_access_email(invitee_email);
  email_fingerprint := app_private.access_email_fingerprint(normalized_email);
  input_digest := app_private.access_input_digest(
    pg_catalog.concat_ws(
      '|',
      'membership-reception-invitation-create-v2',
      target_organization_id::text,
      target_property_id::text
    )
  );
  response_payload := jsonb_build_object('request_status', 'received');

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(pg_catalog.encode(email_fingerprint, 'hex'), 2026082003)
  );

  select receipt.*
    into prior_receipt
  from app_private.access_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'membership.reception.invitation.create'
      or prior_receipt.actor_kind <> 'user'
      or prior_receipt.actor_user_id <> actor_user_id
      or prior_receipt.input_digest <> input_digest
      or prior_receipt.recipient_verifier is null
      or extensions.crypt(
        app_private.access_email_verifier_input(normalized_email),
        prior_receipt.recipient_verifier
      )
        <> prior_receipt.recipient_verifier then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return query select request_identifier, 'received'::text;
    return;
  end if;

  recipient_verifier := extensions.crypt(
    app_private.access_email_verifier_input(normalized_email),
    extensions.gen_salt('bf', 10)
  );

  quota_allowed := app_private.consume_access_quota(
    target_organization_id,
    target_property_id,
    actor_user_id,
    'membership.invitation.create.hourly',
    10,
    3600
  );

  if not quota_allowed then
    denied_reason := 'access.quota.owner_invitation_hourly';
  end if;

  perform app_private.expire_access_invitations(
    target_organization_id,
    target_property_id
  );

  select role.id
    into strict receptionist_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
    and role.lifecycle_status = 'active';

  if denied_reason is null and exists (
    select 1
    from auth.users as actor
    where actor.id = actor_user_id
      and app_private.access_email_fingerprint(actor.email) = email_fingerprint
  ) then
    denied_reason := 'access.invitation.unavailable';
  end if;

  if denied_reason is null and exists (
    select 1
    from public.organization_memberships as membership
    join auth.users as existing_user
      on existing_user.id = membership.user_id
    where lower(btrim(existing_user.email)) = normalized_email
  ) then
    denied_reason := 'access.invitation.unavailable';
  end if;

  if denied_reason is null then
    select invitation.*
      into existing_invitation
    from app_private.access_invitations as invitation
    where invitation.recipient_email_fingerprint = email_fingerprint
      and invitation.invitation_status = 'pending'
    for update;
  end if;

  if denied_reason is null and found then
    if existing_invitation.organization_id <> target_organization_id
      or existing_invitation.property_id <> target_property_id
      or existing_invitation.role_id <> receptionist_role_id
      or existing_invitation.invitation_kind <> 'receptionist' then
      denied_reason := 'access.invitation.unavailable';
    else
      response_payload := response_payload || jsonb_build_object(
        'delivery_invitation_id', existing_invitation.id
      );
    end if;
  end if;

  if denied_reason is null and existing_invitation.id is null then
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(
        pg_catalog.concat_ws(
          '|',
          target_organization_id::text,
          target_property_id::text,
          'pending-reception-invitations'
        ),
        2026082007
      )
    );

    if (
      select count(*)
      from app_private.access_invitations as invitation
      where invitation.organization_id = target_organization_id
        and invitation.property_id = target_property_id
        and invitation.invitation_kind = 'receptionist'
        and invitation.invitation_status = 'pending'
    ) >= 10 then
      denied_reason := 'access.quota.property_pending_invitations';
    end if;
  end if;

  if denied_reason is not null then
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
      'denied',
      null,
      null,
      request_identifier,
      denied_reason
    );

    insert into app_private.access_command_receipts (
      request_id,
      command_name,
      actor_kind,
      actor_user_id,
      input_digest,
      recipient_verifier,
      outcome,
      response
    ) values (
      request_identifier,
      'membership.reception.invitation.create',
      'user',
      actor_user_id,
      input_digest,
      recipient_verifier,
      'denied',
      response_payload
    );

    return query select request_identifier, 'received'::text;
    return;
  end if;

  if existing_invitation.id is null then
    insert into app_private.access_invitations (
      organization_id,
      property_id,
      role_id,
      invitation_kind,
      recipient_email,
      recipient_email_fingerprint,
      created_by_kind,
      created_by_user_id,
      created_request_id,
      expires_at
    ) values (
      target_organization_id,
      target_property_id,
      receptionist_role_id,
      'receptionist',
      normalized_email,
      email_fingerprint,
      'owner',
      actor_user_id,
      request_identifier,
      statement_timestamp() + interval '24 hours'
    )
    returning * into strict new_invitation;

    response_payload := response_payload || jsonb_build_object(
      'delivery_invitation_id', new_invitation.id
    );
  else
    new_invitation := existing_invitation;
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
    'membership.reception.invitation.create',
    'succeeded',
    'access_invitation',
    new_invitation.id,
    request_identifier,
    case
      when new_invitation.created_request_id = request_identifier then 'owner.authorized'
      else 'owner.pending_invitation_recovered'
    end
  );

  insert into app_private.access_command_receipts (
    request_id,
    command_name,
    actor_kind,
    actor_user_id,
    input_digest,
    recipient_verifier,
    outcome,
    response
  ) values (
    request_identifier,
    'membership.reception.invitation.create',
    'user',
    actor_user_id,
    input_digest,
    recipient_verifier,
    'succeeded',
    response_payload
  );

  return query select request_identifier, 'received'::text;
end;
$$;

alter function public.create_reception_invitation(uuid, uuid, text, uuid) owner to postgres;
revoke all on function public.create_reception_invitation(uuid, uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.create_reception_invitation(uuid, uuid, text, uuid)
  to authenticated;

create or replace function public.start_access_invitation_delivery(
  target_invitation_id uuid,
  worker_identifier uuid,
  request_identifier uuid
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
  invitation app_private.access_invitations%rowtype;
  existing_attempt app_private.access_delivery_attempts%rowtype;
  existing_outcome app_private.access_delivery_outcomes%rowtype;
  unresolved_attempt app_private.access_delivery_attempts%rowtype;
  next_attempt_number integer;
  new_attempt app_private.access_delivery_attempts%rowtype;
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted delivery service authorization is required';
  end if;

  if target_invitation_id is null
    or worker_identifier is null
    or request_identifier is null then
    raise exception using errcode = '22023', message = 'Invitation, worker, and request identifiers are required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select attempt.*
    into existing_attempt
  from app_private.access_delivery_attempts as attempt
  where attempt.request_id = request_identifier;

  if found then
    if existing_attempt.invitation_id <> target_invitation_id
      or existing_attempt.worker_id <> worker_identifier then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different delivery attempt';
    end if;

    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(existing_attempt.id::text, 2026082004)
    );

    select attempt.*
      into strict existing_attempt
    from app_private.access_delivery_attempts as attempt
    where attempt.id = existing_attempt.id
    for update;

    select outcome.*
      into existing_outcome
    from app_private.access_delivery_outcomes as outcome
    where outcome.attempt_id = existing_attempt.id;

    if found then
      return query select
        existing_attempt.id,
        existing_attempt.invitation_id,
        null::text,
        existing_attempt.lease_expires_at,
        true,
        existing_outcome.outcome;
      return;
    end if;

    select invitation_row.*
      into strict invitation
    from app_private.access_invitations as invitation_row
    where invitation_row.id = existing_attempt.invitation_id
    for update;

    if invitation.expires_at <= statement_timestamp() then
      perform app_private.expire_access_invitations(
        invitation.organization_id,
        invitation.property_id
      );

      insert into app_private.access_delivery_outcomes (
        invitation_id,
        attempt_id,
        outcome,
        reason_code,
        request_id
      ) values (
        invitation.id,
        existing_attempt.id,
        'lease_expired',
        'delivery.invitation_expired',
        gen_random_uuid()
      );

      return query select
        existing_attempt.id,
        existing_attempt.invitation_id,
        null::text,
        existing_attempt.lease_expires_at,
        true,
        'lease_expired'::text;
      return;
    end if;

    if existing_attempt.lease_expires_at <= statement_timestamp() then
      insert into app_private.access_delivery_outcomes (
        invitation_id,
        attempt_id,
        outcome,
        reason_code,
        request_id
      ) values (
        invitation.id,
        existing_attempt.id,
        'lease_expired',
        'delivery.worker_lease_expired',
        gen_random_uuid()
      );

      return query select
        existing_attempt.id,
        existing_attempt.invitation_id,
        null::text,
        existing_attempt.lease_expires_at,
        true,
        'lease_expired'::text;
      return;
    end if;

    if invitation.invitation_status <> 'pending'
      or invitation.delivery_status <> 'awaiting_delivery'
      or invitation.recipient_email is null then
      return query select
        existing_attempt.id,
        existing_attempt.invitation_id,
        null::text,
        existing_attempt.lease_expires_at,
        true,
        'invitation_closed'::text;
      return;
    end if;

    return query select
      existing_attempt.id,
      existing_attempt.invitation_id,
      invitation.recipient_email,
      existing_attempt.lease_expires_at,
      false,
      null::text;
    return;
  end if;

  select invitation_row.*
    into strict invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.id = target_invitation_id
  for update;

  perform app_private.expire_access_invitations(
    invitation.organization_id,
    invitation.property_id
  );

  select invitation_row.*
    into strict invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.id = target_invitation_id
  for update;

  if invitation.invitation_status <> 'pending' then
    return query select
      null::uuid,
      invitation.id,
      null::text,
      null::timestamptz,
      true,
      case
        when invitation.invitation_status = 'expired' then 'invitation_expired'
        else 'invitation_closed'
      end;
    return;
  end if;

  if invitation.delivery_status = 'bound' then
    select outcome.*
      into existing_outcome
    from app_private.access_delivery_outcomes as outcome
    where outcome.invitation_id = invitation.id
      and outcome.outcome in ('sent', 'reconciled_existing', 'reconciled_invited')
    order by outcome.occurred_at desc
    limit 1;

    return query select
      null::uuid,
      invitation.id,
      null::text,
      null::timestamptz,
      true,
      coalesce(existing_outcome.outcome, 'bound');
    return;
  end if;

  if invitation.delivery_status <> 'awaiting_delivery'
    or invitation.recipient_email is null then
    raise exception using errcode = '55000', message = 'The invitation is not available for delivery';
  end if;

  select attempt.*
    into unresolved_attempt
  from app_private.access_delivery_attempts as attempt
  left join app_private.access_delivery_outcomes as outcome
    on outcome.attempt_id = attempt.id
  where attempt.invitation_id = invitation.id
    and outcome.id is null
  order by attempt.attempt_number desc
  limit 1
  for update of attempt;

  if found and unresolved_attempt.lease_expires_at > statement_timestamp() then
    raise exception using errcode = '55P03', message = 'A delivery attempt is already in progress';
  end if;

  if found then
    insert into app_private.access_delivery_outcomes (
      invitation_id,
      attempt_id,
      outcome,
      reason_code,
      request_id
    ) values (
      invitation.id,
      unresolved_attempt.id,
      'lease_expired',
      'delivery.worker_lease_expired',
      gen_random_uuid()
    );
  end if;

  select coalesce(max(attempt.attempt_number), 0) + 1
    into next_attempt_number
  from app_private.access_delivery_attempts as attempt
  where attempt.invitation_id = invitation.id;

  if next_attempt_number > 10 then
    update app_private.access_invitations
    set invitation_status = 'revoked',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        revoked_at = statement_timestamp(),
        revocation_reason_code = 'delivery.attempt_quota_exhausted'
    where id = invitation.id
      and invitation_status = 'pending';

    insert into app_private.audit_events (
      organization_id,
      property_id,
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
      'service',
      'membership.invitation.delivery.start',
      'denied',
      'access_invitation',
      invitation.id,
      request_identifier,
      'access.quota.delivery_attempts'
    );

    return query select
      null::uuid,
      invitation.id,
      null::text,
      null::timestamptz,
      true,
      'unavailable'::text;
    return;
  end if;

  insert into app_private.access_delivery_attempts (
    invitation_id,
    attempt_number,
    worker_id,
    request_id,
    lease_expires_at
  ) values (
    invitation.id,
    next_attempt_number,
    worker_identifier,
    request_identifier,
    statement_timestamp() + interval '5 minutes'
  )
  returning * into strict new_attempt;

  insert into app_private.audit_events (
    organization_id,
    property_id,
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
    'service',
    'membership.invitation.delivery.start',
    'succeeded',
    'access_invitation',
    invitation.id,
    request_identifier,
    'delivery.attempt_started'
  );

  return query select
    new_attempt.id,
    invitation.id,
    invitation.recipient_email,
    new_attempt.lease_expires_at,
    false,
    null::text;
end;
$$;

alter function public.start_access_invitation_delivery(uuid, uuid, uuid) owner to postgres;
revoke all on function public.start_access_invitation_delivery(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.start_access_invitation_delivery(uuid, uuid, uuid)
  to service_role;

create or replace function public.start_access_invitation_delivery_by_request(
  invitation_create_request_id uuid,
  worker_identifier uuid,
  request_identifier uuid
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
  receipt app_private.access_command_receipts%rowtype;
  resolved_invitation_id uuid;
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted delivery service authorization is required';
  end if;

  if invitation_create_request_id is null
    or worker_identifier is null
    or request_identifier is null then
    raise exception using errcode = '22023', message = 'Create request, worker, and request identifiers are required';
  end if;

  select receipt_row.*
    into receipt
  from app_private.access_command_receipts as receipt_row
  where receipt_row.request_id = invitation_create_request_id
    and receipt_row.command_name = 'membership.reception.invitation.create'
    and receipt_row.actor_kind = 'user';

  if not found or receipt.outcome <> 'succeeded' then
    return query select
      null::uuid,
      null::uuid,
      null::text,
      null::timestamptz,
      true,
      'unavailable'::text;
    return;
  end if;

  begin
    resolved_invitation_id := (receipt.response ->> 'delivery_invitation_id')::uuid;
  exception
    when invalid_text_representation then
      resolved_invitation_id := null;
  end;

  if resolved_invitation_id is null then
    perform app_private.log_access_denial(
      'access.delivery.unavailable',
      null,
      null,
      null,
      request_identifier
    );

    return query select
      null::uuid,
      null::uuid,
      null::text,
      null::timestamptz,
      true,
      'unavailable'::text;
    return;
  end if;

  return query
  select delivery.*
  from public.start_access_invitation_delivery(
    resolved_invitation_id,
    worker_identifier,
    request_identifier
  ) as delivery;
end;
$$;

alter function public.start_access_invitation_delivery_by_request(uuid, uuid, uuid)
  owner to postgres;
revoke all on function public.start_access_invitation_delivery_by_request(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.start_access_invitation_delivery_by_request(uuid, uuid, uuid)
  to service_role;

create or replace function public.reconcile_existing_access_identity(
  target_attempt_id uuid,
  request_identifier uuid
)
returns table (
  resolution text,
  invitation_id uuid,
  delivery_status text,
  invitation_status text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  attempt app_private.access_delivery_attempts%rowtype;
  invitation app_private.access_invitations%rowtype;
  existing_outcome app_private.access_delivery_outcomes%rowtype;
  prior_receipt app_private.access_command_receipts%rowtype;
  candidate_auth_user auth.users%rowtype;
  matching_identity_count bigint;
  input_digest bytea;
  response_payload jsonb;
  terminal_reason text;
  reconciliation_outcome text := 'reconciled_existing';
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted delivery service authorization is required';
  end if;

  if target_attempt_id is null or request_identifier is null then
    raise exception using errcode = '22023', message = 'Attempt and request identifiers are required';
  end if;

  input_digest := app_private.access_input_digest(
    pg_catalog.concat_ws('|', 'reconcile-existing-access-identity-v1', target_attempt_id::text)
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select receipt.*
    into prior_receipt
  from app_private.access_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'membership.invitation.delivery.reconcile_existing'
      or prior_receipt.actor_kind <> 'service'
      or prior_receipt.actor_user_id is not null
      or prior_receipt.input_digest <> input_digest then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return query select
      prior_receipt.response ->> 'resolution',
      (prior_receipt.response ->> 'invitation_id')::uuid,
      prior_receipt.response ->> 'delivery_status',
      prior_receipt.response ->> 'invitation_status';
    return;
  end if;

  select attempt_row.*
    into strict attempt
  from app_private.access_delivery_attempts as attempt_row
  where attempt_row.id = target_attempt_id;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(attempt.id::text, 2026082004)
  );

  select attempt_row.*
    into strict attempt
  from app_private.access_delivery_attempts as attempt_row
  where attempt_row.id = target_attempt_id
  for update;

  select invitation_row.*
    into strict invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.id = attempt.invitation_id
  for update;

  select outcome.*
    into existing_outcome
  from app_private.access_delivery_outcomes as outcome
  where outcome.attempt_id = attempt.id;

  if found then
    raise exception using errcode = '23505', message = 'The delivery attempt already has an immutable outcome';
  end if;

  if attempt.lease_expires_at <= statement_timestamp() then
    raise exception using errcode = '55000', message = 'The delivery attempt lease has expired';
  end if;

  if invitation.expires_at <= statement_timestamp()
    or invitation.invitation_status <> 'pending'
    or invitation.delivery_status <> 'awaiting_delivery'
    or invitation.recipient_email is null
    or invitation.auth_user_id is not null then
    raise exception using errcode = '55000', message = 'The invitation is not available for identity reconciliation';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      pg_catalog.encode(invitation.recipient_email_fingerprint, 'hex'),
      2026082003
    )
  );

  select count(*)
    into strict matching_identity_count
  from auth.users as auth_user
  where auth_user.email is not null
    and lower(btrim(auth_user.email)) = invitation.recipient_email;

  if matching_identity_count = 0 then
    response_payload := jsonb_build_object(
      'resolution', 'absent',
      'invitation_id', invitation.id,
      'delivery_status', invitation.delivery_status,
      'invitation_status', invitation.invitation_status
    );

    insert into app_private.access_command_receipts (
      request_id,
      command_name,
      actor_kind,
      input_digest,
      outcome,
      response
    ) values (
      request_identifier,
      'membership.invitation.delivery.reconcile_existing',
      'service',
      input_digest,
      'succeeded',
      response_payload
    );

    return query select
      'absent'::text,
      invitation.id,
      invitation.delivery_status,
      invitation.invitation_status;
    return;
  end if;

  if matching_identity_count > 1 then
    terminal_reason := 'delivery.existing_identity_ambiguous';
  else
    select auth_user.*
      into strict candidate_auth_user
    from auth.users as auth_user
    where auth_user.email is not null
      and lower(btrim(auth_user.email)) = invitation.recipient_email
    for share;

    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(candidate_auth_user.id::text, 2026082005)
    );

    if candidate_auth_user.deleted_at is not null
      or coalesce(candidate_auth_user.is_anonymous, false)
      or (
        candidate_auth_user.banned_until is not null
        and candidate_auth_user.banned_until > statement_timestamp()
      ) then
      terminal_reason := 'delivery.existing_identity_ineligible';
    elsif candidate_auth_user.email_confirmed_at is null then
      if candidate_auth_user.invited_at is not null
        and exists (
          select 1
          from app_private.access_delivery_attempts as invitation_attempt
          where invitation_attempt.invitation_id = invitation.id
            and candidate_auth_user.invited_at >= invitation_attempt.claimed_at
            and candidate_auth_user.invited_at <= invitation_attempt.lease_expires_at
        ) then
        reconciliation_outcome := 'reconciled_invited';
      else
        response_payload := jsonb_build_object(
          'resolution', 'unconfirmed',
          'invitation_id', invitation.id,
          'delivery_status', invitation.delivery_status,
          'invitation_status', invitation.invitation_status
        );

        insert into app_private.access_command_receipts (
          request_id,
          command_name,
          actor_kind,
          input_digest,
          outcome,
          response
        ) values (
          request_identifier,
          'membership.invitation.delivery.reconcile_existing',
          'service',
          input_digest,
          'succeeded',
          response_payload
        );

        return query select
          'unconfirmed'::text,
          invitation.id,
          invitation.delivery_status,
          invitation.invitation_status;
        return;
      end if;
    elsif exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = candidate_auth_user.id
    ) then
      terminal_reason := 'delivery.existing_identity_has_access_history';
    end if;
  end if;

  if terminal_reason is not null then
    insert into app_private.access_delivery_outcomes (
      invitation_id,
      attempt_id,
      outcome,
      reason_code,
      request_id
    ) values (
      invitation.id,
      attempt.id,
      'failed_terminal',
      terminal_reason,
      request_identifier
    );

    update app_private.access_invitations
    set invitation_status = 'revoked',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        revoked_at = statement_timestamp(),
        revocation_reason_code = terminal_reason
    where id = invitation.id;

    insert into app_private.audit_events (
      organization_id,
      property_id,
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
      'service',
      'membership.invitation.delivery.reconcile',
      'failed',
      'access_invitation',
      invitation.id,
      request_identifier,
      terminal_reason
    );

    response_payload := jsonb_build_object(
      'resolution', 'unavailable',
      'invitation_id', invitation.id,
      'delivery_status', 'terminal',
      'invitation_status', 'revoked'
    );

    insert into app_private.access_command_receipts (
      request_id,
      command_name,
      actor_kind,
      input_digest,
      outcome,
      response
    ) values (
      request_identifier,
      'membership.invitation.delivery.reconcile_existing',
      'service',
      input_digest,
      'denied',
      response_payload
    );

    return query select
      'unavailable'::text,
      invitation.id,
      'terminal'::text,
      'revoked'::text;
    return;
  end if;

  insert into app_private.access_delivery_outcomes (
    invitation_id,
    attempt_id,
    outcome,
    auth_user_id,
    request_id
  ) values (
    invitation.id,
    attempt.id,
    reconciliation_outcome,
    candidate_auth_user.id,
    request_identifier
  );

  update app_private.access_invitations
  set auth_user_id = candidate_auth_user.id,
      delivery_status = 'bound',
      recipient_email = null
  where id = invitation.id;

  insert into app_private.audit_events (
    organization_id,
    property_id,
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
    'service',
    'membership.invitation.delivery.reconcile',
    'succeeded',
    'access_invitation',
    invitation.id,
    request_identifier,
    case
      when reconciliation_outcome = 'reconciled_invited'
        then 'delivery.invited_identity_recovered'
      else 'delivery.confirmed_identity_bound'
    end
  );

  response_payload := jsonb_build_object(
    'resolution', reconciliation_outcome,
    'invitation_id', invitation.id,
    'delivery_status', 'bound',
    'invitation_status', invitation.invitation_status
  );

  insert into app_private.access_command_receipts (
    request_id,
    command_name,
    actor_kind,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    'membership.invitation.delivery.reconcile_existing',
    'service',
    input_digest,
    'succeeded',
    response_payload
  );

  return query select
    reconciliation_outcome,
    invitation.id,
    'bound'::text,
    invitation.invitation_status;
end;
$$;

alter function public.reconcile_existing_access_identity(uuid, uuid) owner to postgres;
revoke all on function public.reconcile_existing_access_identity(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.reconcile_existing_access_identity(uuid, uuid)
  to service_role;

create or replace function public.complete_access_invitation_delivery(
  target_attempt_id uuid,
  reported_outcome text,
  bound_auth_user_id uuid,
  outcome_reason_code text,
  request_identifier uuid
)
returns table (
  invitation_id uuid,
  delivery_status text,
  invitation_status text,
  auth_user_id uuid
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  attempt app_private.access_delivery_attempts%rowtype;
  invitation app_private.access_invitations%rowtype;
  existing_outcome app_private.access_delivery_outcomes%rowtype;
  bound_auth_user auth.users%rowtype;
  normalized_auth_email text;
  auth_email_fingerprint bytea;
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted delivery service authorization is required';
  end if;

  if target_attempt_id is null
    or request_identifier is null
    or reported_outcome is null then
    raise exception using errcode = '22023', message = 'Attempt, outcome, and request identifiers are required';
  end if;

  if reported_outcome not in (
    'sent',
    'failed_retryable',
    'failed_terminal'
  ) then
    raise exception using errcode = '22023', message = 'Unsupported delivery outcome';
  end if;

  if (
    reported_outcome = 'sent'
    and (bound_auth_user_id is null or outcome_reason_code is not null)
  ) or (
    reported_outcome in ('failed_retryable', 'failed_terminal')
    and (bound_auth_user_id is not null or outcome_reason_code is null)
  ) then
    raise exception using errcode = '22023', message = 'Delivery outcome evidence is inconsistent';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select outcome.*
    into existing_outcome
  from app_private.access_delivery_outcomes as outcome
  where outcome.request_id = request_identifier;

  if found then
    if existing_outcome.attempt_id <> target_attempt_id
      or existing_outcome.outcome <> reported_outcome
      or existing_outcome.auth_user_id is distinct from bound_auth_user_id
      or existing_outcome.reason_code is distinct from outcome_reason_code then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different delivery outcome';
    end if;

    return query select
      invitation_row.id,
      invitation_row.delivery_status,
      invitation_row.invitation_status,
      invitation_row.auth_user_id
    from app_private.access_invitations as invitation_row
    where invitation_row.id = existing_outcome.invitation_id;
    return;
  end if;

  select attempt_row.*
    into strict attempt
  from app_private.access_delivery_attempts as attempt_row
  where attempt_row.id = target_attempt_id;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(attempt.id::text, 2026082004)
  );

  select attempt_row.*
    into strict attempt
  from app_private.access_delivery_attempts as attempt_row
  where attempt_row.id = target_attempt_id
  for update;

  select invitation_row.*
    into strict invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.id = attempt.invitation_id
  for update;

  if exists (
    select 1
    from app_private.access_delivery_outcomes as outcome
    where outcome.attempt_id = attempt.id
  ) then
    raise exception using errcode = '23505', message = 'The delivery attempt already has an immutable outcome';
  end if;

  if attempt.lease_expires_at <= statement_timestamp() then
    raise exception using errcode = '55000', message = 'The delivery attempt lease has expired';
  end if;

  if invitation.expires_at <= statement_timestamp() then
    raise exception using errcode = '55000', message = 'The invitation has expired';
  end if;

  if invitation.invitation_status <> 'pending' then
    raise exception using errcode = '55000', message = 'The invitation is no longer pending';
  end if;

  if invitation.delivery_status <> 'awaiting_delivery'
    or invitation.recipient_email is null
    or invitation.auth_user_id is not null then
    raise exception using errcode = '55000', message = 'The invitation is not awaiting delivery';
  end if;

  if reported_outcome = 'sent' then
    select auth_user.*
      into strict bound_auth_user
    from auth.users as auth_user
    where auth_user.id = bound_auth_user_id
    for share;

    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(bound_auth_user.id::text, 2026082005)
    );

    if bound_auth_user.deleted_at is not null
      or coalesce(bound_auth_user.is_anonymous, false)
      or (
        bound_auth_user.banned_until is not null
        and bound_auth_user.banned_until > statement_timestamp()
      ) then
      raise exception using errcode = '42501', message = 'The Auth user is not eligible for access';
    end if;

    if bound_auth_user.invited_at is null
      or bound_auth_user.invited_at < attempt.claimed_at then
      raise exception using errcode = '42501', message = 'A fresh native Auth invitation is required for this delivery attempt';
    end if;

    normalized_auth_email := app_private.normalize_access_email(bound_auth_user.email);

    auth_email_fingerprint := app_private.access_email_fingerprint(normalized_auth_email);

    if auth_email_fingerprint <> invitation.recipient_email_fingerprint then
      raise exception using errcode = '42501', message = 'Auth user identity does not match the approved recipient';
    end if;

    if exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = bound_auth_user_id
    ) then
      raise exception using errcode = '23505', message = 'The Auth user already has organization history';
    end if;
  end if;

  insert into app_private.access_delivery_outcomes (
    invitation_id,
    attempt_id,
    outcome,
    auth_user_id,
    reason_code,
    request_id
  ) values (
    invitation.id,
    attempt.id,
    reported_outcome,
    bound_auth_user_id,
    outcome_reason_code,
    request_identifier
  );

  if reported_outcome = 'sent' then
    update app_private.access_invitations
    set auth_user_id = bound_auth_user_id,
        delivery_status = 'bound',
        recipient_email = null
    where id = invitation.id;
  elsif reported_outcome = 'failed_terminal' then
    update app_private.access_invitations
    set invitation_status = 'revoked',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        revoked_at = statement_timestamp(),
        revocation_reason_code = outcome_reason_code
    where id = invitation.id;
  end if;

  insert into app_private.audit_events (
    organization_id,
    property_id,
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
    'service',
    'membership.invitation.delivery.complete',
    case
      when reported_outcome = 'sent' then 'succeeded'
      else 'failed'
    end,
    'access_invitation',
    invitation.id,
    request_identifier,
    case
      when reported_outcome = 'sent' then 'delivery.auth_user_bound'
      else outcome_reason_code
    end
  );

  return query select
    invitation_row.id,
    invitation_row.delivery_status,
    invitation_row.invitation_status,
    invitation_row.auth_user_id
  from app_private.access_invitations as invitation_row
  where invitation_row.id = invitation.id;
end;
$$;

alter function public.complete_access_invitation_delivery(uuid, text, uuid, text, uuid)
  owner to postgres;
revoke all on function public.complete_access_invitation_delivery(uuid, text, uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.complete_access_invitation_delivery(uuid, text, uuid, text, uuid)
  to service_role;

create or replace function public.sweep_expired_access_invitations(
  request_identifier uuid
)
returns integer
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  prior_receipt app_private.access_command_receipts%rowtype;
  target record;
  total_expired integer := 0;
  expired_for_target integer;
  stale_attempt_count integer := 0;
  pruned_quota_count integer := 0;
  input_digest bytea := app_private.access_input_digest('access-invitation-expiry-sweep-v1');
begin
  if coalesce((select auth.role()), '') <> 'service_role'
    and session_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Trusted maintenance service authorization is required';
  end if;

  if request_identifier is null then
    raise exception using errcode = '22023', message = 'A request identifier is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select receipt.*
    into prior_receipt
  from app_private.access_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'membership.invitation.expiry.sweep'
      or prior_receipt.actor_kind <> 'service'
      or prior_receipt.actor_user_id is not null
      or prior_receipt.input_digest <> input_digest then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return (prior_receipt.response ->> 'expired_count')::integer;
  end if;

  for target in
    select distinct invitation.organization_id, invitation.property_id
    from app_private.access_invitations as invitation
    where invitation.invitation_status = 'pending'
      and invitation.expires_at <= statement_timestamp()
  loop
    expired_for_target := app_private.expire_access_invitations(
      target.organization_id,
      target.property_id
    );
    total_expired := total_expired + expired_for_target;
  end loop;

  with stale_attempt as (
    select
      attempt.id,
      attempt.invitation_id,
      invitation.organization_id,
      invitation.property_id
    from app_private.access_delivery_attempts as attempt
    join app_private.access_invitations as invitation
      on invitation.id = attempt.invitation_id
    left join app_private.access_delivery_outcomes as outcome
      on outcome.attempt_id = attempt.id
    where outcome.id is null
      and attempt.lease_expires_at <= statement_timestamp()
    for update of attempt
  ), recorded as (
    insert into app_private.access_delivery_outcomes (
      invitation_id,
      attempt_id,
      outcome,
      reason_code,
      request_id
    )
    select
      stale_attempt.invitation_id,
      stale_attempt.id,
      'lease_expired',
      'delivery.worker_lease_expired',
      gen_random_uuid()
    from stale_attempt
    on conflict (attempt_id) do nothing
    returning invitation_id, attempt_id
  ), audited as (
    insert into app_private.audit_events (
      organization_id,
      property_id,
      actor_kind,
      action,
      outcome,
      target_type,
      target_id,
      reason_code
    )
    select
      invitation.organization_id,
      invitation.property_id,
      'system',
      'membership.invitation.delivery.lease.expire',
      'succeeded',
      'access_invitation',
      recorded.invitation_id,
      'delivery.worker_lease_expired'
    from recorded
    join app_private.access_invitations as invitation
      on invitation.id = recorded.invitation_id
    returning 1
  )
  select count(*) into stale_attempt_count from audited;

  delete from app_private.access_rate_limit_windows as quota
  where quota.updated_at < statement_timestamp() - interval '48 hours';
  get diagnostics pruned_quota_count = row_count;

  insert into app_private.access_command_receipts (
    request_id,
    command_name,
    actor_kind,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    'membership.invitation.expiry.sweep',
    'service',
    input_digest,
    'succeeded',
    jsonb_build_object(
      'expired_count', total_expired,
      'stale_attempt_count', stale_attempt_count,
      'pruned_quota_count', pruned_quota_count
    )
  );

  return total_expired;
end;
$$;

alter function public.sweep_expired_access_invitations(uuid) owner to postgres;
revoke all on function public.sweep_expired_access_invitations(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.sweep_expired_access_invitations(uuid)
  to service_role;

-- Defense in depth for hosted Auth. Public signup remains disabled. Configure
-- this exact function only after this migration is committed and verified.
create or replace function app_private.before_user_created_access_invitation(event jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  candidate_email text := event -> 'user' ->> 'email';
  candidate_normalized_email text;
  candidate_fingerprint bytea;
begin
  begin
    candidate_normalized_email := app_private.normalize_access_email(candidate_email);
    candidate_fingerprint := app_private.access_email_fingerprint(candidate_normalized_email);
  exception
    when others then
      return jsonb_build_object(
        'error', jsonb_build_object(
          'http_code', 403,
          'message', 'Account creation requires a valid invitation.'
        )
      );
  end;

  if candidate_fingerprint is not null and exists (
    select 1
    from app_private.access_invitations as invitation
    join public.organizations as organization
      on organization.id = invitation.organization_id
    join public.properties as property
      on property.organization_id = invitation.organization_id
     and property.id = invitation.property_id
    join public.organization_roles as role
      on role.organization_id = invitation.organization_id
     and role.id = invitation.role_id
    left join app_private.initial_owner_capabilities as capability
      on capability.organization_id = invitation.organization_id
     and capability.property_id = invitation.property_id
     and capability.invitation_id = invitation.id
    where invitation.recipient_email_fingerprint = candidate_fingerprint
      and invitation.invitation_status = 'pending'
      and invitation.delivery_status = 'awaiting_delivery'
      and invitation.auth_user_id is null
      and invitation.expires_at > statement_timestamp()
      and organization.lifecycle_status in ('onboarding', 'active')
      and property.lifecycle_status in ('onboarding', 'active')
      and role.lifecycle_status = 'active'
      and not exists (
        select 1
        from public.organization_memberships as existing_membership
        join auth.users as existing_user
          on existing_user.id = existing_membership.user_id
        where lower(btrim(existing_user.email)) = candidate_normalized_email
      )
      and (
        (
          invitation.invitation_kind = 'initial_owner'
          and role.external_key = 'owner'
          and role.is_privileged
          and capability.capability_status = 'invitation_issued'
          and capability.authorized_email_fingerprint = candidate_fingerprint
          and not exists (
            select 1
            from public.organization_memberships as existing_membership
            join public.organization_roles as existing_role
              on existing_role.organization_id = existing_membership.organization_id
             and existing_role.id = existing_membership.role_id
            where existing_membership.organization_id = invitation.organization_id
              and existing_role.external_key = 'owner'
          )
        )
        or (
          invitation.invitation_kind = 'receptionist'
          and role.external_key = 'receptionist'
          and not role.is_privileged
          and exists (
            select 1
            from public.organization_memberships as creator_membership
            join public.organization_roles as creator_role
              on creator_role.organization_id = creator_membership.organization_id
             and creator_role.id = creator_membership.role_id
            join public.organization_role_permissions as creator_permission
              on creator_permission.organization_id = creator_role.organization_id
             and creator_permission.role_id = creator_role.id
            join public.property_assignments as creator_assignment
              on creator_assignment.organization_id = creator_membership.organization_id
             and creator_assignment.user_id = creator_membership.user_id
            where creator_membership.organization_id = invitation.organization_id
              and creator_membership.user_id = invitation.created_by_user_id
              and creator_membership.membership_status = 'active'
              and creator_role.external_key = 'owner'
              and creator_role.is_privileged
              and creator_role.lifecycle_status = 'active'
              and creator_permission.permission_key = 'membership.reception.manage'
              and creator_assignment.property_id = invitation.property_id
          )
        )
      )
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
grant usage on schema app_private to supabase_auth_admin;
grant execute on function app_private.before_user_created_access_invitation(jsonb)
  to supabase_auth_admin;

create or replace function public.accept_pending_access_invitation(
  request_identifier uuid
)
returns table (
  accepted boolean,
  organization_id uuid,
  property_id uuid,
  role_key text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
  input_digest bytea;
  prior_receipt app_private.access_command_receipts%rowtype;
  invitation app_private.access_invitations%rowtype;
  accepted_invitation app_private.access_invitations%rowtype;
  actor_auth_user auth.users%rowtype;
  resolved_role_key text;
  role_is_privileged boolean;
  capability_updated_count integer;
  response_payload jsonb;
begin
  if actor_user_id is null or request_identifier is null then
    raise exception using errcode = '22023', message = 'Actor and request identifiers are required';
  end if;

  if not app_private.is_aal2() then
    raise exception using errcode = '42501', message = 'AAL2 authentication is required';
  end if;

  input_digest := app_private.access_input_digest(actor_user_id::text);

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select receipt.*
    into prior_receipt
  from app_private.access_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'membership.invitation.accept'
      or prior_receipt.actor_kind <> 'user'
      or prior_receipt.actor_user_id <> actor_user_id
      or prior_receipt.input_digest <> input_digest then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return query select
      coalesce((prior_receipt.response ->> 'accepted')::boolean, false),
      (prior_receipt.response ->> 'organization_id')::uuid,
      (prior_receipt.response ->> 'property_id')::uuid,
      prior_receipt.response ->> 'role_key';
    return;
  end if;

  select invitation_row.*
    into invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.auth_user_id = actor_user_id
    and invitation_row.invitation_status = 'pending'
    and invitation_row.delivery_status = 'bound'
  for update;

  if not found then
    select invitation_row.*
      into accepted_invitation
    from app_private.access_invitations as invitation_row
    join public.organization_memberships as membership
      on membership.organization_id = invitation_row.organization_id
     and membership.user_id = actor_user_id
     and membership.role_id = invitation_row.role_id
     and membership.membership_status = 'active'
    join public.property_assignments as assignment
      on assignment.organization_id = invitation_row.organization_id
     and assignment.property_id = invitation_row.property_id
     and assignment.user_id = actor_user_id
    where invitation_row.auth_user_id = actor_user_id
      and invitation_row.invitation_status = 'accepted'
    order by invitation_row.accepted_at desc
    limit 1;

    if found then
      select role.external_key
        into strict resolved_role_key
      from public.organization_roles as role
      where role.organization_id = accepted_invitation.organization_id
        and role.id = accepted_invitation.role_id;

      response_payload := jsonb_build_object(
        'accepted', true,
        'organization_id', accepted_invitation.organization_id,
        'property_id', accepted_invitation.property_id,
        'role_key', resolved_role_key
      );
    else
      response_payload := jsonb_build_object(
        'accepted', false,
        'organization_id', null,
        'property_id', null,
        'role_key', null
      );
    end if;

    insert into app_private.access_command_receipts (
      request_id,
      command_name,
      actor_kind,
      actor_user_id,
      input_digest,
      outcome,
      response
    ) values (
      request_identifier,
      'membership.invitation.accept',
      'user',
      actor_user_id,
      input_digest,
      case when (response_payload ->> 'accepted')::boolean then 'succeeded' else 'denied' end,
      response_payload
    );

    return query select
      (response_payload ->> 'accepted')::boolean,
      (response_payload ->> 'organization_id')::uuid,
      (response_payload ->> 'property_id')::uuid,
      response_payload ->> 'role_key';
    return;
  end if;

  if invitation.expires_at <= statement_timestamp() then
    update app_private.access_invitations
    set invitation_status = 'expired',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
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
      'membership.invitation.accept',
      'failed',
      'access_invitation',
      invitation.id,
      request_identifier,
      'invitation.expired'
    );

    response_payload := jsonb_build_object(
      'accepted', false,
      'organization_id', null,
      'property_id', null,
      'role_key', null
    );

    insert into app_private.access_command_receipts values (
      request_identifier,
      'membership.invitation.accept',
      'user',
      actor_user_id,
      input_digest,
      null,
      'denied',
      response_payload,
      statement_timestamp()
    );

    return query select false, null::uuid, null::uuid, null::text;
    return;
  end if;

  select auth_user.*
    into strict actor_auth_user
  from auth.users as auth_user
  where auth_user.id = actor_user_id
  for share;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(actor_auth_user.id::text, 2026082005)
  );

  if actor_auth_user.email_confirmed_at is null
    or actor_auth_user.deleted_at is not null
    or coalesce(actor_auth_user.is_anonymous, false)
    or (
      actor_auth_user.banned_until is not null
      and actor_auth_user.banned_until > statement_timestamp()
    )
    or app_private.access_email_fingerprint(actor_auth_user.email) <> invitation.recipient_email_fingerprint then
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
      'membership.invitation.accept',
      'denied',
      'access_invitation',
      invitation.id,
      request_identifier,
      'invitation.identity_mismatch'
    );

    response_payload := jsonb_build_object(
      'accepted', false,
      'organization_id', null,
      'property_id', null,
      'role_key', null
    );

    insert into app_private.access_command_receipts (
      request_id, command_name, actor_kind, actor_user_id,
      input_digest, outcome, response
    ) values (
      request_identifier, 'membership.invitation.accept', 'user', actor_user_id,
      input_digest, 'denied', response_payload
    );

    return query select false, null::uuid, null::uuid, null::text;
    return;
  end if;

  select role.external_key, role.is_privileged
    into strict resolved_role_key, role_is_privileged
  from public.organization_roles as role
  join public.organizations as organization
    on organization.id = role.organization_id
  join public.properties as property
    on property.organization_id = invitation.organization_id
   and property.id = invitation.property_id
  where role.organization_id = invitation.organization_id
    and role.id = invitation.role_id
    and role.lifecycle_status = 'active'
    and organization.lifecycle_status in ('onboarding', 'active')
    and property.lifecycle_status in ('onboarding', 'active');

  if invitation.invitation_kind = 'initial_owner' then
    if resolved_role_key <> 'owner'
      or not role_is_privileged
      or exists (
        select 1
        from public.organization_memberships as membership
        join public.organization_roles as existing_role
          on existing_role.organization_id = membership.organization_id
         and existing_role.id = membership.role_id
        where membership.organization_id = invitation.organization_id
          and existing_role.external_key = 'owner'
      )
      or not exists (
        select 1
        from app_private.initial_owner_capabilities as capability
        where capability.organization_id = invitation.organization_id
          and capability.property_id = invitation.property_id
          and capability.invitation_id = invitation.id
          and capability.capability_status = 'invitation_issued'
          and capability.authorized_email_fingerprint = invitation.recipient_email_fingerprint
      ) then
      raise exception using errcode = '42501', message = 'Initial-owner capability is invalid';
    end if;
  elsif invitation.invitation_kind = 'receptionist' then
    if resolved_role_key <> 'receptionist'
      or role_is_privileged
      or not exists (
        select 1
        from public.organization_memberships as creator_membership
        join public.organization_roles as creator_role
          on creator_role.organization_id = creator_membership.organization_id
         and creator_role.id = creator_membership.role_id
        join public.organization_role_permissions as creator_permission
          on creator_permission.organization_id = creator_role.organization_id
         and creator_permission.role_id = creator_role.id
        join public.property_assignments as creator_assignment
          on creator_assignment.organization_id = creator_membership.organization_id
         and creator_assignment.user_id = creator_membership.user_id
        where creator_membership.organization_id = invitation.organization_id
          and creator_membership.user_id = invitation.created_by_user_id
          and creator_membership.membership_status = 'active'
          and creator_role.external_key = 'owner'
          and creator_role.is_privileged
          and creator_role.lifecycle_status = 'active'
          and creator_permission.permission_key = 'membership.reception.manage'
          and creator_assignment.property_id = invitation.property_id
      ) then
      raise exception using errcode = '42501', message = 'Reception invitation issuer is no longer authorized';
    end if;
  else
    raise exception using errcode = '22000', message = 'Unsupported invitation kind';
  end if;

  if exists (
    select 1
    from public.organization_memberships as membership
    where membership.user_id = actor_user_id
  ) then
    raise exception using errcode = '23505', message = 'The Auth user already has organization history';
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

  update app_private.access_invitations
  set invitation_status = 'accepted',
      recipient_email_fingerprint = null,
      accepted_at = statement_timestamp(),
      accepted_by_user_id = actor_user_id
  where id = invitation.id
    and invitation_status = 'pending';

  if not found then
    raise exception using errcode = '40001', message = 'Invitation was consumed concurrently';
  end if;

  if invitation.invitation_kind = 'initial_owner' then
    update app_private.initial_owner_capabilities as capability
    set capability_status = 'activated',
        authorized_email_fingerprint = null,
        activated_user_id = actor_user_id,
        activated_at = statement_timestamp()
    where capability.organization_id = invitation.organization_id
      and capability.property_id = invitation.property_id
      and capability.invitation_id = invitation.id
      and capability.capability_status = 'invitation_issued';

    get diagnostics capability_updated_count = row_count;

    if capability_updated_count <> 1 then
      raise exception using errcode = '40001', message = 'Initial-owner capability was consumed concurrently';
    end if;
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
    'membership.invitation.accept',
    'succeeded',
    'access_invitation',
    invitation.id,
    request_identifier,
    case
      when invitation.invitation_kind = 'initial_owner' then 'bootstrap.owner_activated'
      else 'receptionist.activated'
    end
  );

  response_payload := jsonb_build_object(
    'accepted', true,
    'organization_id', invitation.organization_id,
    'property_id', invitation.property_id,
    'role_key', resolved_role_key
  );

  insert into app_private.access_command_receipts (
    request_id,
    command_name,
    actor_kind,
    actor_user_id,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    'membership.invitation.accept',
    'user',
    actor_user_id,
    input_digest,
    'succeeded',
    response_payload
  );

  return query select
    true,
    invitation.organization_id,
    invitation.property_id,
    resolved_role_key;
end;
$$;

alter function public.accept_pending_access_invitation(uuid) owner to postgres;
revoke all on function public.accept_pending_access_invitation(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.accept_pending_access_invitation(uuid)
  to authenticated;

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
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
begin
  if actor_user_id is null
    or request_identifier is null
    or target_organization_id is null
    or target_property_id is null then
    raise exception using errcode = '22023', message = 'Organization, property, actor, and request identifiers are required';
  end if;

  if not app_private.is_owner_for_property(
    target_organization_id,
    target_property_id,
    'membership.read'
  ) then
    raise exception using errcode = '42501', message = 'Owner AAL2 authorization is required';
  end if;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    request_id,
    reason_code
  ) values (
    target_organization_id,
    target_property_id,
    actor_user_id,
    'user',
    'membership.reception.list',
    'succeeded',
    request_identifier,
    'owner.authorized'
  );

  return query
  select
    membership.user_id,
    case
      when auth_user.email is null or pg_catalog.strpos(auth_user.email, '@') <= 1
        then 'Compte individuel'
      else
        pg_catalog.left(auth_user.email, 1)
        || '***@'
        || pg_catalog.split_part(auth_user.email, '@', 2)
    end,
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
  left join auth.users as auth_user
    on auth_user.id = membership.user_id
  where membership.organization_id = target_organization_id
    and assignment.property_id = target_property_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
  order by membership.created_at, membership.user_id;
end;
$$;

alter function public.list_reception_team(uuid, uuid, uuid) owner to postgres;
revoke all on function public.list_reception_team(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.list_reception_team(uuid, uuid, uuid)
  to authenticated;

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
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
begin
  if actor_user_id is null
    or request_identifier is null
    or target_organization_id is null
    or target_property_id is null then
    raise exception using errcode = '22023', message = 'Organization, property, actor, and request identifiers are required';
  end if;

  if not app_private.is_owner_for_property(
    target_organization_id,
    target_property_id,
    'membership.read'
  ) then
    raise exception using errcode = '42501', message = 'Owner AAL2 authorization is required';
  end if;

  perform app_private.expire_access_invitations(
    target_organization_id,
    target_property_id
  );

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    request_id,
    reason_code
  ) values (
    target_organization_id,
    target_property_id,
    actor_user_id,
    'user',
    'membership.reception.invitation.list',
    'succeeded',
    request_identifier,
    'owner.authorized'
  );

  return query
  select
    invitation.id,
    invitation.invitation_status,
    invitation.created_at,
    invitation.expires_at
  from app_private.access_invitations as invitation
  join public.organization_roles as role
    on role.organization_id = invitation.organization_id
   and role.id = invitation.role_id
  where invitation.organization_id = target_organization_id
    and invitation.property_id = target_property_id
    and invitation.invitation_kind = 'receptionist'
    and role.external_key = 'receptionist'
    and not role.is_privileged
  order by invitation.created_at desc, invitation.id desc
  limit 100;
end;
$$;

alter function public.list_reception_invitations(uuid, uuid, uuid) owner to postgres;
revoke all on function public.list_reception_invitations(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.list_reception_invitations(uuid, uuid, uuid)
  to authenticated;

create or replace function public.revoke_reception_invitation(
  target_invitation_id uuid,
  revocation_reason text,
  request_identifier uuid
)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
  invitation app_private.access_invitations%rowtype;
  input_digest bytea;
  prior_receipt app_private.access_command_receipts%rowtype;
  response_payload jsonb;
begin
  if actor_user_id is null
    or target_invitation_id is null
    or request_identifier is null then
    raise exception using errcode = '22023', message = 'Actor, invitation, and request identifiers are required';
  end if;

  if revocation_reason <> 'owner_cancelled' then
    raise exception using errcode = '22023', message = 'Unsupported owner revocation reason';
  end if;

  input_digest := app_private.access_input_digest(
    pg_catalog.concat_ws('|', target_invitation_id::text, revocation_reason)
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select receipt.*
    into prior_receipt
  from app_private.access_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'membership.reception.invitation.revoke'
      or prior_receipt.actor_kind <> 'user'
      or prior_receipt.actor_user_id <> actor_user_id
      or prior_receipt.input_digest <> input_digest then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return prior_receipt.response ->> 'invitation_status';
  end if;

  select invitation_row.*
    into strict invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.id = target_invitation_id
  for update;

  if invitation.invitation_kind <> 'receptionist' then
    raise exception using errcode = '42501', message = 'Initial-owner authorization cannot be managed through receptionist controls';
  end if;

  if not app_private.is_owner_for_property(
    invitation.organization_id,
    invitation.property_id,
    'membership.reception.manage'
  ) then
    perform app_private.log_access_denial(
      'access.authorization.denied',
      actor_user_id,
      invitation.organization_id,
      invitation.property_id,
      request_identifier
    );
    raise exception using errcode = '42501', message = 'Owner AAL2 authorization is required';
  end if;

  if not app_private.has_recent_totp_step_up(600) then
    perform app_private.log_access_denial(
      'access.step_up.required',
      actor_user_id,
      invitation.organization_id,
      invitation.property_id,
      request_identifier
    );
    raise exception using errcode = '42501', message = 'Recent owner step-up authentication is required';
  end if;

  perform app_private.expire_access_invitations(
    invitation.organization_id,
    invitation.property_id
  );

  select invitation_row.*
    into strict invitation
  from app_private.access_invitations as invitation_row
  where invitation_row.id = target_invitation_id
  for update;

  if invitation.invitation_status = 'accepted' then
    raise exception using errcode = '55000', message = 'An accepted invitation cannot be revoked';
  elsif invitation.invitation_status = 'expired' then
    raise exception using errcode = '55000', message = 'An expired invitation cannot be revoked';
  elsif invitation.invitation_status = 'pending' then
    update app_private.access_invitations
    set invitation_status = 'revoked',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        revoked_at = statement_timestamp(),
        revocation_reason_code = revocation_reason
    where id = invitation.id;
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
    'membership.reception.invitation.revoke',
    'succeeded',
    'access_invitation',
    invitation.id,
    request_identifier,
    'owner_cancelled'
  );

  response_payload := jsonb_build_object('invitation_status', 'revoked');

  insert into app_private.access_command_receipts (
    request_id,
    command_name,
    actor_kind,
    actor_user_id,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    'membership.reception.invitation.revoke',
    'user',
    actor_user_id,
    input_digest,
    'succeeded',
    response_payload
  );

  return 'revoked';
end;
$$;

alter function public.revoke_reception_invitation(uuid, text, uuid) owner to postgres;
revoke all on function public.revoke_reception_invitation(uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.revoke_reception_invitation(uuid, text, uuid)
  to authenticated;

create or replace function public.manage_receptionist_access(
  target_organization_id uuid,
  target_property_id uuid,
  target_user_id uuid,
  requested_action text,
  action_reason text,
  request_identifier uuid
)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid := (select auth.uid());
  membership public.organization_memberships%rowtype;
  expected_reason text;
  next_status text;
  input_digest bytea;
  prior_receipt app_private.access_command_receipts%rowtype;
  response_payload jsonb;
begin
  if actor_user_id is null
    or target_organization_id is null
    or target_property_id is null
    or target_user_id is null
    or request_identifier is null then
    raise exception using errcode = '22023', message = 'Organization, property, actor, target, and request identifiers are required';
  end if;

  expected_reason := case requested_action
    when 'suspend' then 'owner_temporary_suspension'
    when 'reactivate' then 'owner_reactivation'
    when 'revoke' then 'owner_access_revocation'
    else null
  end;

  if expected_reason is null or action_reason <> expected_reason then
    raise exception using errcode = '22023', message = 'Unsupported receptionist lifecycle action or reason';
  end if;

  if actor_user_id = target_user_id then
    raise exception using errcode = '42501', message = 'The owner lifecycle endpoint cannot target the current owner';
  end if;

  if not app_private.is_owner_for_property(
    target_organization_id,
    target_property_id,
    'membership.reception.manage'
  ) then
    perform app_private.log_access_denial(
      'access.authorization.denied',
      actor_user_id,
      target_organization_id,
      target_property_id,
      request_identifier
    );
    raise exception using errcode = '42501', message = 'Owner AAL2 authorization is required';
  end if;

  if not app_private.has_recent_totp_step_up(600) then
    perform app_private.log_access_denial(
      'access.step_up.required',
      actor_user_id,
      target_organization_id,
      target_property_id,
      request_identifier
    );
    raise exception using errcode = '42501', message = 'Recent owner step-up authentication is required';
  end if;

  input_digest := app_private.access_input_digest(
    pg_catalog.concat_ws(
      '|',
      target_organization_id::text,
      target_property_id::text,
      target_user_id::text,
      requested_action,
      action_reason
    )
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082002)
  );

  select receipt.*
    into prior_receipt
  from app_private.access_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'membership.reception.access.manage'
      or prior_receipt.actor_kind <> 'user'
      or prior_receipt.actor_user_id <> actor_user_id
      or prior_receipt.input_digest <> input_digest then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return prior_receipt.response ->> 'membership_status';
  end if;

  select membership_row.*
    into strict membership
  from public.organization_memberships as membership_row
  join public.organization_roles as role
    on role.organization_id = membership_row.organization_id
   and role.id = membership_row.role_id
  join public.property_assignments as assignment
    on assignment.organization_id = membership_row.organization_id
   and assignment.user_id = membership_row.user_id
  where membership_row.organization_id = target_organization_id
    and membership_row.user_id = target_user_id
    and assignment.property_id = target_property_id
    and role.external_key = 'receptionist'
    and not role.is_privileged
    and role.lifecycle_status = 'active'
  for update of membership_row;

  next_status := case requested_action
    when 'suspend' then
      case
        when membership.membership_status = 'active' then 'suspended'
        when membership.membership_status = 'suspended' then 'suspended'
        else null
      end
    when 'reactivate' then
      case
        when membership.membership_status = 'suspended' then 'active'
        when membership.membership_status = 'active' then 'active'
        else null
      end
    when 'revoke' then
      case
        when membership.membership_status in ('active', 'suspended', 'revoked') then 'revoked'
        else null
      end
  end;

  if next_status is null then
    raise exception using errcode = '55000', message = 'Requested lifecycle transition is not allowed';
  end if;

  if membership.membership_status <> next_status then
    update public.organization_memberships
    set membership_status = next_status
    where organization_id = target_organization_id
      and user_id = target_user_id;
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
    'membership.reception.access.manage',
    'succeeded',
    'organization_membership',
    target_user_id,
    request_identifier,
    action_reason
  );

  response_payload := jsonb_build_object('membership_status', next_status);

  insert into app_private.access_command_receipts (
    request_id,
    command_name,
    actor_kind,
    actor_user_id,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    'membership.reception.access.manage',
    'user',
    actor_user_id,
    input_digest,
    'succeeded',
    response_payload
  );

  return next_status;
end;
$$;

alter function public.manage_receptionist_access(uuid, uuid, uuid, text, text, uuid)
  owner to postgres;
revoke all on function public.manage_receptionist_access(uuid, uuid, uuid, text, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.manage_receptionist_access(uuid, uuid, uuid, text, text, uuid)
  to authenticated;

commit;
