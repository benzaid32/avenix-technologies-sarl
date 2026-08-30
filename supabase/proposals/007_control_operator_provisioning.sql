-- LOCAL PROPOSAL ONLY. DO NOT APPLY TO A HOSTED OR PRODUCTION PROJECT.
-- Forward-only control-operator provisioning and disable/revoke contract.
-- Requires ordered migrations 001/002 and proposal 006.

begin;

do $preflight$
begin
  if current_setting('server_version_num')::integer < 170000 then
    raise exception 'PostgreSQL 17 or newer is required for proposal validation';
  end if;

  if to_regclass('app_private.control_operator_principals') is null
    or to_regclass('app_private.control_plane_configuration') is null
    or to_regprocedure('app_private.control_input_digest(jsonb)') is null
    or to_regprocedure('app_private.control_prevent_append_only_mutation()') is null then
    raise exception 'Proposal 006 must be applied before operator provisioning';
  end if;

  if to_regclass('auth.mfa_factors') is null
    or to_regclass('auth.mfa_challenges') is null then
    raise exception 'Supabase Auth MFA relations are required';
  end if;

  if not exists (
      select 1 from pg_catalog.pg_attribute
      where attrelid = 'auth.mfa_factors'::regclass and attname = 'user_id' and not attisdropped
    )
    or not exists (
      select 1 from pg_catalog.pg_attribute
      where attrelid = 'auth.mfa_factors'::regclass and attname = 'factor_type' and not attisdropped
    )
    or not exists (
      select 1 from pg_catalog.pg_attribute
      where attrelid = 'auth.mfa_factors'::regclass and attname = 'status' and not attisdropped
    )
    or not exists (
      select 1 from pg_catalog.pg_attribute
      where attrelid = 'auth.mfa_challenges'::regclass and attname = 'factor_id' and not attisdropped
    )
    or not exists (
      select 1 from pg_catalog.pg_attribute
      where attrelid = 'auth.mfa_challenges'::regclass and attname = 'verified_at' and not attisdropped
    ) then
    raise exception 'Supabase Auth MFA relation contract is incomplete';
  end if;

  if to_regclass('app_private.control_operator_admin_receipts') is not null
    or to_regclass('app_private.control_operator_admin_events') is not null
    or to_regprocedure(
      'app_private.register_control_operator(uuid,uuid,text,text,text,text,timestamp with time zone,uuid,uuid)'
    ) is not null
    or to_regprocedure(
      'app_private.disable_control_operator(uuid,uuid,text,text,text,text,text)'
    ) is not null then
    raise exception 'Operator provisioning proposal objects already exist';
  end if;

  if exists (
    select principal.operator_role
    from app_private.control_operator_principals as principal
    where principal.principal_status in ('active', 'suspended')
    group by principal.operator_role
    having count(*) > 1
  ) then
    raise exception 'Multiple live principals already occupy one control role';
  end if;
end;
$preflight$;

set local search_path = '';

create unique index control_operator_principals_live_role_uq
  on app_private.control_operator_principals (operator_role)
  where principal_status in ('active', 'suspended');

create table app_private.control_operator_admin_receipts (
  request_id uuid primary key,
  command_name text not null,
  target_user_id uuid not null,
  input_digest bytea not null,
  outcome text not null,
  response jsonb not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_operator_admin_receipts_target_fk
    foreign key (target_user_id) references auth.users (id)
    on update restrict on delete restrict,
  constraint control_operator_admin_receipts_command_ck
    check (command_name in ('control.operator.register', 'control.operator.disable')),
  constraint control_operator_admin_receipts_digest_ck
    check (octet_length(input_digest) = 32),
  constraint control_operator_admin_receipts_outcome_ck
    check (outcome = 'succeeded'),
  constraint control_operator_admin_receipts_response_ck
    check (jsonb_typeof(response) = 'object')
);

create table app_private.control_operator_admin_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique,
  target_user_id uuid not null,
  target_operator_role text not null,
  event_type text not null,
  prior_status text,
  resulting_status text not null,
  reason_code text not null,
  authority_reference text not null,
  independent_review_reference text not null,
  principal_expires_at timestamptz not null,
  mfa_evidence_digest bytea,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_operator_admin_events_receipt_fk
    foreign key (request_id)
    references app_private.control_operator_admin_receipts (request_id)
    on update restrict on delete restrict,
  constraint control_operator_admin_events_target_fk
    foreign key (target_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_operator_admin_events_role_ck
    check (target_operator_role in ('requester', 'reviewer', 'executor')),
  constraint control_operator_admin_events_type_ck
    check (event_type in (
      'provisioned',
      'renewed',
      'suspended',
      'revoked',
      'suspension_confirmed',
      'revocation_confirmed'
    )),
  constraint control_operator_admin_events_prior_status_ck
    check (prior_status is null or prior_status in ('active', 'suspended', 'revoked')),
  constraint control_operator_admin_events_result_status_ck
    check (resulting_status in ('active', 'suspended', 'revoked')),
  constraint control_operator_admin_events_reason_ck
    check (reason_code in (
      'approved_operator_provisioning',
      'approved_operator_renewal',
      'security_hold',
      'factor_compromise',
      'planned_rotation',
      'employment_ended',
      'authority_revoked',
      'authority_expired'
    )),
  constraint control_operator_admin_events_authority_ck check (
    authority_reference ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    and independent_review_reference ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    and authority_reference <> independent_review_reference
  ),
  constraint control_operator_admin_events_mfa_ck check (
    (
      event_type in ('provisioned', 'renewed')
      and mfa_evidence_digest is not null
      and octet_length(mfa_evidence_digest) = 32
    )
    or (
      event_type not in ('provisioned', 'renewed')
      and mfa_evidence_digest is null
    )
  )
);

comment on table app_private.control_operator_admin_receipts is
  'PII-minimized exact-request receipts for postgres-only operator lifecycle commands.';
comment on table app_private.control_operator_admin_events is
  'Append-only operator lifecycle evidence. References are controlled tokens, never emails, passwords, TOTP secrets, factors, or challenges.';

create trigger control_operator_admin_receipts_append_only
before update or delete on app_private.control_operator_admin_receipts
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_operator_admin_receipts_no_truncate
before truncate on app_private.control_operator_admin_receipts
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_operator_admin_events_append_only
before update or delete on app_private.control_operator_admin_events
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_operator_admin_events_no_truncate
before truncate on app_private.control_operator_admin_events
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_operator_principals_no_delete
before delete on app_private.control_operator_principals
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_operator_principals_no_truncate
before truncate on app_private.control_operator_principals
for each statement execute function app_private.control_prevent_append_only_mutation();

create or replace function app_private.control_guard_operator_principal_lifecycle()
returns trigger
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  command_request_id text := current_setting(
    'avenix.control_operator_admin_request_id',
    true
  );
begin
  if session_user <> 'postgres'
    or current_user <> 'postgres'
    or command_request_id is null
    or command_request_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception using
      errcode = '42501',
      message = 'Operator principal changes require the postgres administration command path';
  end if;

  if tg_op = 'INSERT' then
    if new.principal_status <> 'active' then
      raise exception using errcode = '23514', message = 'A new operator principal must start active';
    end if;
    return new;
  end if;

  if old.principal_status = 'revoked'
    and (
      new.principal_status is distinct from old.principal_status
      or new.expires_at is distinct from old.expires_at
    ) then
    raise exception using errcode = '55000', message = 'A revoked operator is terminal';
  end if;

  if old.principal_status = 'suspended'
    and new.principal_status not in ('suspended', 'revoked') then
    raise exception using errcode = '55000', message = 'A suspended operator cannot reactivate in this slice';
  end if;

  if new.expires_at is distinct from old.expires_at
    and not (
      old.principal_status = 'active'
      and new.principal_status = 'active'
      and new.expires_at > old.expires_at
    ) then
    raise exception using errcode = '23514', message = 'Operator expiry may only be extended while active';
  end if;

  return new;
end;
$$;

alter function app_private.control_guard_operator_principal_lifecycle() owner to postgres;
revoke all on function app_private.control_guard_operator_principal_lifecycle()
  from public, anon, authenticated, service_role, supabase_auth_admin;

create trigger control_operator_principals_guard_insert
before insert on app_private.control_operator_principals
for each row execute function app_private.control_guard_operator_principal_lifecycle();

create trigger control_operator_principals_guard_lifecycle_update
before update of principal_status, expires_at on app_private.control_operator_principals
for each row
when (
  old.principal_status is distinct from new.principal_status
  or old.expires_at is distinct from new.expires_at
)
execute function app_private.control_guard_operator_principal_lifecycle();

alter table app_private.control_operator_admin_receipts enable row level security;
alter table app_private.control_operator_admin_receipts force row level security;
alter table app_private.control_operator_admin_events enable row level security;
alter table app_private.control_operator_admin_events force row level security;

revoke all privileges on table
  app_private.control_operator_admin_receipts,
  app_private.control_operator_admin_events
from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.control_operator_admin_begin(
  request_identifier uuid,
  command_identifier text,
  target_auth_user_id uuid,
  canonical_input jsonb
)
returns table (
  is_replay boolean,
  input_digest bytea,
  prior_response jsonb
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  digest_value bytea;
  prior_receipt app_private.control_operator_admin_receipts%rowtype;
begin
  if session_user <> 'postgres' or current_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Postgres operator administration is required';
  end if;

  if request_identifier is null
    or target_auth_user_id is null
    or command_identifier not in (
      'control.operator.register',
      'control.operator.disable'
    )
    or canonical_input is null
    or jsonb_typeof(canonical_input) <> 'object' then
    raise exception using errcode = '22023', message = 'Complete operator command identity is required';
  end if;

  digest_value := app_private.control_input_digest(canonical_input);

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082407)
  );

  select receipt.* into prior_receipt
  from app_private.control_operator_admin_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> command_identifier
      or prior_receipt.target_user_id <> target_auth_user_id
      or prior_receipt.input_digest <> digest_value then
      raise exception using
        errcode = '22000',
        message = 'Request identifier conflicts with a different operator command';
    end if;

    return query select true, digest_value, prior_receipt.response;
    return;
  end if;

  return query select false, digest_value, null::jsonb;
end;
$$;

alter function app_private.control_operator_admin_begin(uuid, text, uuid, jsonb)
  owner to postgres;
revoke all on function app_private.control_operator_admin_begin(uuid, text, uuid, jsonb)
  from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.control_operator_admin_complete(
  request_identifier uuid,
  command_identifier text,
  target_auth_user_id uuid,
  digest_value bytea,
  response_payload jsonb
)
returns void
language sql
volatile
security invoker
set search_path = ''
as $$
  insert into app_private.control_operator_admin_receipts (
    request_id,
    command_name,
    target_user_id,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    command_identifier,
    target_auth_user_id,
    digest_value,
    'succeeded',
    response_payload
  );
$$;

alter function app_private.control_operator_admin_complete(uuid, text, uuid, bytea, jsonb)
  owner to postgres;
revoke all on function app_private.control_operator_admin_complete(uuid, text, uuid, bytea, jsonb)
  from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.register_control_operator(
  request_identifier uuid,
  target_auth_user_id uuid,
  assigned_operator_role text,
  expected_environment_kind text,
  authority_reference text,
  independent_review_reference text,
  requested_expires_at timestamptz,
  verified_totp_factor_id uuid,
  verified_totp_challenge_id uuid
)
returns table (
  operator_user_id uuid,
  operator_role text,
  principal_status text,
  principal_expires_at timestamptz,
  operation_result text
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
#variable_conflict error
declare
  canonical_input jsonb;
  command_context record;
  existing_principal app_private.control_operator_principals%rowtype;
  resulting_principal app_private.control_operator_principals%rowtype;
  resulting_event_type text;
  resulting_reason_code text;
  response_payload jsonb;
  mfa_digest bytea;
begin
  if request_identifier is null
    or target_auth_user_id is null
    or assigned_operator_role not in ('requester', 'reviewer', 'executor')
    or expected_environment_kind not in ('production', 'non_production', 'disposable_test')
    or authority_reference !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    or independent_review_reference !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    or authority_reference = independent_review_reference
    or requested_expires_at is null
    or requested_expires_at < statement_timestamp() + interval '1 hour'
    or requested_expires_at > statement_timestamp() + interval '30 days'
    or verified_totp_factor_id is null
    or verified_totp_challenge_id is null then
    raise exception using errcode = '22023', message = 'Complete bounded operator authorization is required';
  end if;

  if not exists (
    select 1
    from app_private.control_plane_configuration as configuration
    where configuration.singleton
      and configuration.environment_kind = expected_environment_kind
  ) then
    raise exception using errcode = '42501', message = 'Expected control-plane environment does not match';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.operator.register',
    'target_user_id', target_auth_user_id,
    'operator_role', assigned_operator_role,
    'expected_environment_kind', expected_environment_kind,
    'authority_reference', authority_reference,
    'independent_review_reference', independent_review_reference,
    'expires_at', requested_expires_at,
    'totp_factor_id', verified_totp_factor_id,
    'totp_challenge_id', verified_totp_challenge_id
  );

  select * into strict command_context
  from app_private.control_operator_admin_begin(
    request_identifier,
    'control.operator.register',
    target_auth_user_id,
    canonical_input
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'operator_user_id')::uuid,
      command_context.prior_response ->> 'operator_role',
      command_context.prior_response ->> 'principal_status',
      (command_context.prior_response ->> 'principal_expires_at')::timestamptz,
      command_context.prior_response ->> 'operation_result';
    return;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(target_auth_user_id::text, 2026082408)
  );

  if not exists (
    select 1
    from auth.users as auth_user
    where auth_user.id = target_auth_user_id
      and auth_user.deleted_at is null
      and not coalesce(auth_user.is_anonymous, false)
      and (
        auth_user.banned_until is null
        or auth_user.banned_until <= statement_timestamp()
      )
      and auth_user.aud = 'authenticated'
      and auth_user.role = 'authenticated'
      and (
        auth_user.email_confirmed_at is not null
        or auth_user.phone_confirmed_at is not null
      )
  ) then
    raise exception using errcode = '42501', message = 'Eligible existing Auth user is required';
  end if;

  if exists (
    select 1
    from public.organization_memberships as membership
    where membership.user_id = target_auth_user_id
  ) then
    raise exception using errcode = '42501', message = 'Tenant membership history cannot become a platform operator';
  end if;

  if not exists (
    select 1
    from auth.mfa_factors as factor
    join auth.mfa_challenges as challenge
      on challenge.factor_id = factor.id
    where factor.id = verified_totp_factor_id
      and factor.user_id = target_auth_user_id
      and factor.factor_type::text = 'totp'
      and factor.status::text = 'verified'
      and challenge.id = verified_totp_challenge_id
      and challenge.verified_at is not null
      and challenge.verified_at >= statement_timestamp() - interval '15 minutes'
      and challenge.verified_at <= statement_timestamp() + interval '30 seconds'
      and challenge.created_at <= challenge.verified_at
  ) then
    raise exception using errcode = '42501', message = 'Recent verified TOTP challenge evidence is required';
  end if;

  mfa_digest := app_private.control_input_digest(jsonb_build_object(
    'schema_version', 1,
    'factor_id', verified_totp_factor_id,
    'challenge_id', verified_totp_challenge_id
  ));

  select principal.* into existing_principal
  from app_private.control_operator_principals as principal
  where principal.user_id = target_auth_user_id
  for update;

  if found then
    if existing_principal.operator_role <> assigned_operator_role then
      raise exception using errcode = '42501', message = 'An operator identity cannot change roles';
    end if;

    if existing_principal.principal_status <> 'active' then
      raise exception using errcode = '55000', message = 'A disabled operator cannot be renewed';
    end if;

    if requested_expires_at <= existing_principal.expires_at then
      raise exception using errcode = '22023', message = 'A renewal must strictly extend the current expiry';
    end if;

    perform set_config(
      'avenix.control_operator_admin_request_id',
      request_identifier::text,
      true
    );

    update app_private.control_operator_principals
    set expires_at = requested_expires_at
    where user_id = target_auth_user_id
      and principal_status = 'active'
      and expires_at = existing_principal.expires_at
    returning * into strict resulting_principal;

    resulting_event_type := 'renewed';
    resulting_reason_code := 'approved_operator_renewal';
  else
    perform set_config(
      'avenix.control_operator_admin_request_id',
      request_identifier::text,
      true
    );

    insert into app_private.control_operator_principals (
      user_id,
      operator_role,
      principal_status,
      authority_reference,
      active_from,
      expires_at
    ) values (
      target_auth_user_id,
      assigned_operator_role,
      'active',
      authority_reference,
      statement_timestamp(),
      requested_expires_at
    )
    returning * into strict resulting_principal;

    resulting_event_type := 'provisioned';
    resulting_reason_code := 'approved_operator_provisioning';
  end if;

  response_payload := jsonb_build_object(
    'operator_user_id', resulting_principal.user_id,
    'operator_role', resulting_principal.operator_role,
    'principal_status', resulting_principal.principal_status,
    'principal_expires_at', resulting_principal.expires_at,
    'operation_result', resulting_event_type
  );

  perform app_private.control_operator_admin_complete(
    request_identifier,
    'control.operator.register',
    target_auth_user_id,
    command_context.input_digest,
    response_payload
  );

  insert into app_private.control_operator_admin_events (
    request_id,
    target_user_id,
    target_operator_role,
    event_type,
    prior_status,
    resulting_status,
    reason_code,
    authority_reference,
    independent_review_reference,
    principal_expires_at,
    mfa_evidence_digest
  ) values (
    request_identifier,
    resulting_principal.user_id,
    resulting_principal.operator_role,
    resulting_event_type,
    existing_principal.principal_status,
    resulting_principal.principal_status,
    resulting_reason_code,
    authority_reference,
    independent_review_reference,
    resulting_principal.expires_at,
    mfa_digest
  );

  return query select
    resulting_principal.user_id,
    resulting_principal.operator_role,
    resulting_principal.principal_status,
    resulting_principal.expires_at,
    resulting_event_type;
end;
$$;

alter function app_private.register_control_operator(
  uuid, uuid, text, text, text, text, timestamptz, uuid, uuid
) owner to postgres;
revoke all on function app_private.register_control_operator(
  uuid, uuid, text, text, text, text, timestamptz, uuid, uuid
) from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function app_private.disable_control_operator(
  request_identifier uuid,
  target_auth_user_id uuid,
  disable_action text,
  disable_reason_code text,
  expected_environment_kind text,
  authority_reference text,
  independent_review_reference text
)
returns table (
  operator_user_id uuid,
  operator_role text,
  principal_status text,
  principal_expires_at timestamptz,
  operation_result text
)
language plpgsql
volatile
security invoker
set search_path = ''
as $$
#variable_conflict error
declare
  canonical_input jsonb;
  command_context record;
  prior_principal app_private.control_operator_principals%rowtype;
  resulting_principal app_private.control_operator_principals%rowtype;
  resulting_event_type text;
  response_payload jsonb;
begin
  if request_identifier is null
    or target_auth_user_id is null
    or disable_action not in ('suspend', 'revoke')
    or expected_environment_kind not in ('production', 'non_production', 'disposable_test')
    or authority_reference !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    or independent_review_reference !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    or authority_reference = independent_review_reference
    or (
      disable_action = 'suspend'
      and disable_reason_code not in (
        'security_hold',
        'factor_compromise',
        'planned_rotation'
      )
    )
    or (
      disable_action = 'revoke'
      and disable_reason_code not in (
        'employment_ended',
        'authority_revoked',
        'authority_expired',
        'factor_compromise'
      )
    ) then
    raise exception using errcode = '22023', message = 'Complete fixed-code disable authorization is required';
  end if;

  if not exists (
    select 1
    from app_private.control_plane_configuration as configuration
    where configuration.singleton
      and configuration.environment_kind = expected_environment_kind
  ) then
    raise exception using errcode = '42501', message = 'Expected control-plane environment does not match';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.operator.disable',
    'target_user_id', target_auth_user_id,
    'action', disable_action,
    'reason_code', disable_reason_code,
    'expected_environment_kind', expected_environment_kind,
    'authority_reference', authority_reference,
    'independent_review_reference', independent_review_reference
  );

  select * into strict command_context
  from app_private.control_operator_admin_begin(
    request_identifier,
    'control.operator.disable',
    target_auth_user_id,
    canonical_input
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'operator_user_id')::uuid,
      command_context.prior_response ->> 'operator_role',
      command_context.prior_response ->> 'principal_status',
      (command_context.prior_response ->> 'principal_expires_at')::timestamptz,
      command_context.prior_response ->> 'operation_result';
    return;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(target_auth_user_id::text, 2026082408)
  );

  select principal.* into strict prior_principal
  from app_private.control_operator_principals as principal
  where principal.user_id = target_auth_user_id
  for update;

  if disable_action = 'suspend' then
    if prior_principal.principal_status = 'active' then
      perform set_config(
        'avenix.control_operator_admin_request_id',
        request_identifier::text,
        true
      );
      update app_private.control_operator_principals
      set principal_status = 'suspended'
      where user_id = prior_principal.user_id
        and principal_status = 'active'
      returning * into strict resulting_principal;
      resulting_event_type := 'suspended';
    elsif prior_principal.principal_status = 'suspended' then
      resulting_principal := prior_principal;
      resulting_event_type := 'suspension_confirmed';
    else
      resulting_principal := prior_principal;
      resulting_event_type := 'revocation_confirmed';
    end if;
  else
    if prior_principal.principal_status in ('active', 'suspended') then
      perform set_config(
        'avenix.control_operator_admin_request_id',
        request_identifier::text,
        true
      );
      update app_private.control_operator_principals
      set principal_status = 'revoked'
      where user_id = prior_principal.user_id
        and principal_status = prior_principal.principal_status
      returning * into strict resulting_principal;
      resulting_event_type := 'revoked';
    else
      resulting_principal := prior_principal;
      resulting_event_type := 'revocation_confirmed';
    end if;
  end if;

  response_payload := jsonb_build_object(
    'operator_user_id', resulting_principal.user_id,
    'operator_role', resulting_principal.operator_role,
    'principal_status', resulting_principal.principal_status,
    'principal_expires_at', resulting_principal.expires_at,
    'operation_result', resulting_event_type
  );

  perform app_private.control_operator_admin_complete(
    request_identifier,
    'control.operator.disable',
    target_auth_user_id,
    command_context.input_digest,
    response_payload
  );

  insert into app_private.control_operator_admin_events (
    request_id,
    target_user_id,
    target_operator_role,
    event_type,
    prior_status,
    resulting_status,
    reason_code,
    authority_reference,
    independent_review_reference,
    principal_expires_at,
    mfa_evidence_digest
  ) values (
    request_identifier,
    resulting_principal.user_id,
    resulting_principal.operator_role,
    resulting_event_type,
    prior_principal.principal_status,
    resulting_principal.principal_status,
    disable_reason_code,
    authority_reference,
    independent_review_reference,
    resulting_principal.expires_at,
    null
  );

  return query select
    resulting_principal.user_id,
    resulting_principal.operator_role,
    resulting_principal.principal_status,
    resulting_principal.expires_at,
    resulting_event_type;
end;
$$;

alter function app_private.disable_control_operator(
  uuid, uuid, text, text, text, text, text
) owner to postgres;
revoke all on function app_private.disable_control_operator(
  uuid, uuid, text, text, text, text, text
) from public, anon, authenticated, service_role, supabase_auth_admin;

commit;
