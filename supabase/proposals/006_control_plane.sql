-- LOCAL PROPOSAL ONLY. Do not apply directly to any Supabase project.
-- Depends on ordered migrations 001 and 002. This proposal does not create an
-- operator, customer, Auth identity, invitation, membership, or demo fixture.
--
-- Implemented reduced slice:
--   * private, mutually exclusive platform-operator identities;
--   * assigned requester/reviewer/executor onboarding cases;
--   * draft, submit, independent review, and generic tenant-shell execution;
--   * separately requested/reviewed/executed initial-owner authorization;
--   * scheduled owner-authorization expiry recovery and terminal-invite reuse;
--   * serialized three-per-day/five-lifetime initial-owner issuance quotas;
--   * AAL2 reads and fresh TOTP for every mutation;
--   * recipient-RPC-scoped, fixed-code PostgreSQL failure telemetry;
--   * narrow case list/detail/readiness responses with no hotel business data;
--   * immutable customer/synthetic tenant classification;
--   * an audited demo-rotation command that always fails closed without DML.
--
-- Activation, support access, customer deletion/offboarding, and destructive
-- demo reset remain intentionally absent until their external evidence,
-- retention, restore, and independent-review contracts are approved.

begin;

do $preflight$
declare
  migration_role_bypasses_rls boolean;
  target_name text;
begin
  if current_user <> 'postgres' then
    raise exception 'Control-plane proposal must run as the postgres migration owner';
  end if;

  select role.rolbypassrls
    into strict migration_role_bypasses_rls
  from pg_catalog.pg_roles as role
  where role.rolname = current_user;

  if not migration_role_bypasses_rls then
    raise exception 'Control-plane proposal owner must retain BYPASSRLS';
  end if;

  if to_regclass('public.organizations') is null
    or to_regclass('public.organization_onboardings') is null
    or to_regclass('public.properties') is null
    or to_regclass('public.unit_categories') is null
    or to_regclass('public.organization_roles') is null
    or to_regclass('public.organization_memberships') is null
    or to_regclass('app_private.initial_owner_capabilities') is null
    or to_regclass('app_private.access_invitations') is null
    or to_regclass('app_private.access_command_receipts') is null
    or to_regprocedure('app_private.has_recent_totp_step_up(integer)') is null
    or to_regprocedure('app_private.normalize_access_email(text)') is null
    or to_regprocedure('app_private.access_email_fingerprint(text)') is null
    or to_regprocedure('app_private.access_email_verifier_input(text)') is null then
    raise exception 'Ordered migrations 001 and 002 must be applied first';
  end if;

  foreach target_name in array array[
    'app_private.control_plane_configuration',
    'app_private.control_operator_principals',
    'app_private.control_onboarding_cases',
    'app_private.control_onboarding_category_declarations',
    'app_private.control_case_approvals',
     'app_private.control_owner_authorization_requests',
     'app_private.control_initial_owner_issuance_counters',
     'app_private.control_command_receipts',
    'app_private.control_audit_events',
    'app_private.control_maintenance_receipts',
    'app_private.control_system_events'
  ] loop
    if to_regclass(target_name) is not null then
      raise exception 'Target control-plane relation % already exists', target_name;
    end if;
  end loop;

  if exists (
    select 1
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = procedure.pronamespace
    where namespace.nspname in ('public', 'app_private')
      and procedure.proname like 'control\_%' escape '\'
  ) then
    raise exception 'A control-plane routine already exists; reconcile proposal history';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_attribute as attribute
    where attribute.attrelid = 'public.organizations'::regclass
      and attribute.attname = 'tenant_kind'
      and not attribute.attisdropped
  ) then
    raise exception 'public.organizations.tenant_kind already exists; reconcile proposal history';
  end if;
end;
$preflight$;

set local search_path = '';

-- The deferred inventory constraint triggers created by migration 001 execute
-- at the caller's COMMIT. Tenant-shell creation is intentionally exposed only
-- through a postgres-owned SECURITY DEFINER command, so the deferred invariant
-- must retain the same bounded authority after the statement returns. The
-- trigger routine has an empty search_path and remains non-executable by API
-- roles; this change does not grant table DML.
alter function app_private.assert_property_inventory() security definer;

-- Existing migration-001 tenants are customer shells. This is a forward-only
-- classification backfill; it does not alter any customer fact or lifecycle.
alter table public.organizations add column tenant_kind text;

update public.organizations
set tenant_kind = 'customer'
where tenant_kind is null;

alter table public.organizations
  alter column tenant_kind set not null,
  add constraint organizations_tenant_kind_ck
    check (tenant_kind in ('customer', 'synthetic_demo', 'synthetic_test'));

comment on column public.organizations.tenant_kind is
  'Immutable tenant classification. Synthetic tenants are never customer evidence and cannot be promoted in place.';

create table app_private.control_plane_configuration (
  singleton boolean primary key default true,
  environment_kind text not null default 'production',
  configured_at timestamptz not null default statement_timestamp(),

  constraint control_plane_configuration_singleton_ck check (singleton),
  constraint control_plane_configuration_environment_ck
    check (environment_kind in ('production', 'non_production', 'disposable_test'))
);

insert into app_private.control_plane_configuration (singleton, environment_kind)
values (true, 'production');

comment on table app_private.control_plane_configuration is
  'Fail-closed database environment classification. Only postgres may configure a reviewed non-production target.';

create table app_private.control_operator_principals (
  user_id uuid primary key,
  operator_role text not null,
  principal_status text not null default 'active',
  authority_reference text not null,
  active_from timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null,
  created_at timestamptz not null default statement_timestamp(),

  constraint control_operator_principals_user_fk
    foreign key (user_id) references auth.users (id)
    on update restrict on delete restrict,
  constraint control_operator_principals_role_ck
    check (operator_role in ('requester', 'reviewer', 'executor')),
  constraint control_operator_principals_status_ck
    check (principal_status in ('active', 'suspended', 'revoked')),
  constraint control_operator_principals_authority_ck
    check (
      authority_reference = btrim(authority_reference)
      and authority_reference ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    ),
  constraint control_operator_principals_window_ck
    check (expires_at > active_from and expires_at <= active_from + interval '366 days')
);

comment on table app_private.control_operator_principals is
  'Private workforce identities. A platform principal can never be a tenant member, including historical membership.';

create table app_private.control_onboarding_cases (
  id uuid primary key default gen_random_uuid(),
  case_state text not null default 'draft',
  version integer not null default 1,
  tenant_kind text not null,
  organization_external_key text not null,
  organization_display_name text not null,
  property_external_key text not null,
  property_display_name text not null,
  city text not null,
  country_code text not null,
  timezone_name text,
  declared_unit_count integer not null,
  source_reference text not null,
  asserted_on date not null,
  role_profile_key text not null default 'release1-owner-receptionist',
  role_profile_version integer not null default 1,
  payload_digest bytea not null,
  created_by_user_id uuid not null,
  reviewer_user_id uuid not null,
  executor_user_id uuid not null,
  organization_id uuid,
  onboarding_id uuid,
  property_id uuid,
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint control_onboarding_cases_creator_fk
    foreign key (created_by_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_onboarding_cases_reviewer_fk
    foreign key (reviewer_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_onboarding_cases_executor_fk
    foreign key (executor_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_onboarding_cases_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict on delete restrict,
  constraint control_onboarding_cases_onboarding_fk
    foreign key (organization_id, onboarding_id)
    references public.organization_onboardings (organization_id, id)
    on update restrict on delete restrict,
  constraint control_onboarding_cases_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict on delete restrict,
  constraint control_onboarding_cases_state_ck
    check (case_state in (
      'draft',
      'review_pending',
      'approved',
      'shell_created',
      'owner_authorization_review_pending',
      'owner_authorization_approved',
      'owner_invitation_pending',
      'cancelled'
    )),
  constraint control_onboarding_cases_version_ck check (version between 1 and 1000000),
  constraint control_onboarding_cases_tenant_kind_ck
    check (tenant_kind in ('customer', 'synthetic_demo', 'synthetic_test')),
  constraint control_onboarding_cases_org_key_ck
    check (organization_external_key ~ '^[a-z0-9][a-z0-9:_-]{2,127}$'),
  constraint control_onboarding_cases_property_key_ck
    check (property_external_key ~ '^[a-z0-9][a-z0-9:_-]{2,127}$'),
  constraint control_onboarding_cases_org_name_ck
    check (
      organization_display_name = btrim(organization_display_name)
      and char_length(organization_display_name) between 1 and 160
      and organization_display_name !~ '[[:cntrl:]]'
    ),
  constraint control_onboarding_cases_property_name_ck
    check (
      property_display_name = btrim(property_display_name)
      and char_length(property_display_name) between 1 and 160
      and property_display_name !~ '[[:cntrl:]]'
    ),
  constraint control_onboarding_cases_city_ck
    check (
      city = btrim(city)
      and char_length(city) between 1 and 120
      and city !~ '[[:cntrl:]]'
    ),
  constraint control_onboarding_cases_country_ck check (country_code ~ '^[A-Z]{2}$'),
  constraint control_onboarding_cases_timezone_ck
    check (timezone_name is null or char_length(btrim(timezone_name)) between 1 and 80),
  constraint control_onboarding_cases_unit_count_ck
    check (declared_unit_count between 1 and 10000),
  constraint control_onboarding_cases_evidence_date_ck
    check (asserted_on <= created_at::date),
  constraint control_onboarding_cases_source_reference_ck
    check (
      source_reference = btrim(source_reference)
      and source_reference ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    ),
  constraint control_onboarding_cases_role_profile_ck
    check (
      role_profile_key = 'release1-owner-receptionist'
      and role_profile_version = 1
    ),
  constraint control_onboarding_cases_digest_ck check (octet_length(payload_digest) = 32),
  constraint control_onboarding_cases_separation_ck check (
    created_by_user_id <> reviewer_user_id
    and created_by_user_id <> executor_user_id
    and reviewer_user_id <> executor_user_id
  ),
  constraint control_onboarding_cases_shell_state_ck check (
    (
      case_state in ('draft', 'review_pending', 'approved', 'cancelled')
      and organization_id is null
      and onboarding_id is null
      and property_id is null
    )
    or (
      case_state in (
        'shell_created',
        'owner_authorization_review_pending',
        'owner_authorization_approved',
        'owner_invitation_pending'
      )
      and organization_id is not null
      and onboarding_id is not null
      and property_id is not null
    )
  )
);

create unique index control_onboarding_cases_live_org_key_uq
  on app_private.control_onboarding_cases (organization_external_key)
  where case_state <> 'cancelled';

create unique index control_onboarding_cases_live_property_key_uq
  on app_private.control_onboarding_cases (property_external_key)
  where case_state <> 'cancelled';

create unique index control_onboarding_cases_current_shell_uq
  on app_private.control_onboarding_cases (organization_id, property_id)
  where organization_id is not null and case_state <> 'cancelled';

create index control_onboarding_cases_actor_queue_idx
  on app_private.control_onboarding_cases (
    created_by_user_id,
    reviewer_user_id,
    executor_user_id,
    updated_at desc
  );

create table app_private.control_onboarding_category_declarations (
  case_id uuid not null,
  ordinal integer not null,
  external_key text not null,
  display_name text not null,
  declared_unit_count integer not null,
  created_at timestamptz not null default statement_timestamp(),

  constraint control_onboarding_category_declarations_pk primary key (case_id, ordinal),
  constraint control_onboarding_category_declarations_case_fk
    foreign key (case_id)
    references app_private.control_onboarding_cases (id)
    on update restrict on delete restrict,
  constraint control_onboarding_category_declarations_key_uq
    unique (case_id, external_key),
  constraint control_onboarding_category_declarations_ordinal_ck
    check (ordinal between 1 and 50),
  constraint control_onboarding_category_declarations_key_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:_-]{1,127}$'),
  constraint control_onboarding_category_declarations_name_ck
    check (
      display_name = btrim(display_name)
      and char_length(display_name) between 1 and 120
      and display_name !~ '[[:cntrl:]]'
    ),
  constraint control_onboarding_category_declarations_count_ck
    check (declared_unit_count between 1 and 10000)
);

create table app_private.control_case_approvals (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null,
  approval_kind text not null,
  decision text not null,
  decided_by_user_id uuid not null,
  reviewed_case_version integer not null,
  approved_payload_digest bytea not null,
  reason_code text not null,
  request_id uuid not null unique,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_case_approvals_case_fk
    foreign key (case_id)
    references app_private.control_onboarding_cases (id)
    on update restrict on delete restrict,
  constraint control_case_approvals_actor_fk
    foreign key (decided_by_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_case_approvals_kind_ck
    check (approval_kind in ('tenant_shell_create', 'initial_owner_authorize')),
  constraint control_case_approvals_decision_ck check (decision in ('approved', 'returned')),
  constraint control_case_approvals_version_ck check (reviewed_case_version >= 1),
  constraint control_case_approvals_digest_ck check (octet_length(approved_payload_digest) = 32),
  constraint control_case_approvals_reason_ck check (
    reason_code in (
      'verified_facts_approved',
      'correction_required',
      'verified_recipient_approved',
      'recipient_correction_required'
    )
  )
);

create table app_private.control_owner_authorization_requests (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null,
  authorization_status text not null default 'review_pending',
  requested_by_user_id uuid not null,
  reviewer_user_id uuid not null,
  executor_user_id uuid not null,
  requested_case_version integer not null,
  recipient_email text,
  recipient_email_fingerprint bytea,
  recipient_verifier text,
  reason_code text not null,
  requested_at timestamptz not null default statement_timestamp(),
  review_deadline_at timestamptz not null,
  reviewed_by_user_id uuid,
  reviewed_at timestamptz,
  approval_expires_at timestamptz,
  executed_at timestamptz,
  invitation_id uuid,
  created_request_id uuid not null unique,

  constraint control_owner_authorization_requests_case_fk
    foreign key (case_id)
    references app_private.control_onboarding_cases (id)
    on update restrict on delete restrict,
  constraint control_owner_authorization_requests_requester_fk
    foreign key (requested_by_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_owner_authorization_requests_reviewer_fk
    foreign key (reviewer_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_owner_authorization_requests_executor_fk
    foreign key (executor_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_owner_authorization_requests_reviewed_by_fk
    foreign key (reviewed_by_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_owner_authorization_requests_invitation_fk
    foreign key (invitation_id)
    references app_private.access_invitations (id)
    on update restrict on delete restrict,
  constraint control_owner_authorization_requests_status_ck
    check (authorization_status in ('review_pending', 'approved', 'executed', 'denied', 'expired')),
  constraint control_owner_authorization_requests_version_ck check (requested_case_version >= 1),
  constraint control_owner_authorization_requests_email_ck check (
    recipient_email is null
    or (
      recipient_email = lower(btrim(recipient_email))
      and char_length(recipient_email) between 3 and 254
      and recipient_email !~ '[[:space:][:cntrl:]]'
      and recipient_email ~ '^[^@]+@[^@]+\.[^@]+$'
    )
  ),
  constraint control_owner_authorization_requests_fingerprint_ck check (
    recipient_email_fingerprint is null
    or octet_length(recipient_email_fingerprint) = 32
  ),
  constraint control_owner_authorization_requests_verifier_ck check (
    recipient_verifier is null
    or (
      char_length(recipient_verifier) between 55 and 80
      and recipient_verifier ~ '^\$2[aby]\$'
    )
  ),
  constraint control_owner_authorization_requests_reason_ck
    check (reason_code = 'verified_initial_owner_request'),
  constraint control_owner_authorization_requests_window_ck check (
    review_deadline_at > requested_at
    and review_deadline_at <= requested_at + interval '24 hours 5 minutes'
    and (
      approval_expires_at is null
      or (
        reviewed_at is not null
        and approval_expires_at > reviewed_at
        and approval_expires_at <= reviewed_at + interval '15 minutes 5 seconds'
      )
    )
  ),
  constraint control_owner_authorization_requests_state_ck check (
    (
      authorization_status in ('review_pending', 'approved')
      and recipient_email is not null
      and recipient_email_fingerprint is not null
      and recipient_verifier is not null
      and invitation_id is null
      and executed_at is null
    )
    or (
      authorization_status = 'executed'
      and recipient_email is null
      and recipient_email_fingerprint is null
      and recipient_verifier is null
      and invitation_id is not null
      and executed_at is not null
    )
    or (
      authorization_status in ('denied', 'expired')
      and recipient_email is null
      and recipient_email_fingerprint is null
      and recipient_verifier is null
      and invitation_id is null
    )
  ),
  constraint control_owner_authorization_requests_review_state_ck check (
    (
      authorization_status = 'review_pending'
      and reviewed_by_user_id is null
      and reviewed_at is null
      and approval_expires_at is null
    )
    or (
      authorization_status in ('approved', 'executed')
      and reviewed_by_user_id = reviewer_user_id
      and reviewed_at is not null
      and approval_expires_at is not null
    )
    or authorization_status in ('denied', 'expired')
  )
);

create unique index control_owner_authorization_requests_live_case_uq
  on app_private.control_owner_authorization_requests (case_id)
  where authorization_status in ('review_pending', 'approved');

create table app_private.control_initial_owner_issuance_counters (
  organization_id uuid not null,
  property_id uuid not null,
  lifetime_issued_count integer not null default 0,
  daily_window_started_at timestamptz not null default statement_timestamp(),
  daily_issued_count integer not null default 0,
  denied_count integer not null default 0,
  updated_at timestamptz not null default statement_timestamp(),

  constraint control_initial_owner_issuance_counters_pk
    primary key (organization_id, property_id),
  constraint control_initial_owner_issuance_counters_capability_fk
    foreign key (organization_id, property_id)
    references app_private.initial_owner_capabilities (organization_id, property_id)
    on update restrict on delete restrict,
  constraint control_initial_owner_issuance_counters_counts_ck check (
    lifetime_issued_count between 0 and 100000
    and daily_issued_count between 0 and 100000
    and denied_count between 0 and 100000
  )
);

comment on table app_private.control_initial_owner_issuance_counters is
  'PII-free serialized issuance evidence. Initial-owner invitations are bounded to three per fixed 24-hour window and five over the property lifetime.';

-- Existing capabilities predate this proposal. Derive their counters from the
-- append-retained invitation history so installing the guard cannot reset a
-- property that has already consumed issuance attempts.
insert into app_private.control_initial_owner_issuance_counters (
  organization_id,
  property_id,
  lifetime_issued_count,
  daily_window_started_at,
  daily_issued_count
)
select
  capability.organization_id,
  capability.property_id,
  count(invitation.id)::integer,
  statement_timestamp(),
  count(invitation.id) filter (
    where invitation.created_at >= statement_timestamp() - interval '24 hours'
  )::integer
from app_private.initial_owner_capabilities as capability
left join app_private.access_invitations as invitation
  on invitation.organization_id = capability.organization_id
 and invitation.property_id = capability.property_id
 and invitation.invitation_kind = 'initial_owner'
group by capability.organization_id, capability.property_id;

create or replace function app_private.control_initialize_initial_owner_issuance_counter()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  insert into app_private.control_initial_owner_issuance_counters (
    organization_id,
    property_id
  ) values (
    new.organization_id,
    new.property_id
  ) on conflict (organization_id, property_id) do nothing;

  return new;
end;
$$;

alter function app_private.control_initialize_initial_owner_issuance_counter()
  owner to postgres;
revoke all on function app_private.control_initialize_initial_owner_issuance_counter()
  from public, anon, authenticated, service_role;

create trigger control_initialize_initial_owner_issuance_counter
after insert on app_private.initial_owner_capabilities
for each row execute function app_private.control_initialize_initial_owner_issuance_counter();

create table app_private.control_command_receipts (
  request_id uuid primary key,
  command_name text not null,
  actor_user_id uuid not null,
  input_digest bytea not null,
  recipient_verifier text,
  outcome text not null,
  response jsonb not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_command_receipts_actor_fk
    foreign key (actor_user_id)
    references app_private.control_operator_principals (user_id)
    on update restrict on delete restrict,
  constraint control_command_receipts_command_ck
    check (command_name ~ '^control\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint control_command_receipts_digest_ck check (octet_length(input_digest) = 32),
  constraint control_command_receipts_recipient_ck check (
    (
      command_name in ('control.initial_owner.request', 'control.initial_owner.review')
      and recipient_verifier is not null
      and char_length(recipient_verifier) between 55 and 80
      and recipient_verifier ~ '^\$2[aby]\$'
    )
    or (
      command_name not in ('control.initial_owner.request', 'control.initial_owner.review')
      and recipient_verifier is null
    )
  ),
  constraint control_command_receipts_outcome_ck
    check (outcome in ('succeeded', 'denied')),
  constraint control_command_receipts_response_ck check (jsonb_typeof(response) = 'object')
);

create table app_private.control_audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null,
  case_id uuid,
  action text not null,
  outcome text not null,
  request_id uuid not null,
  reason_code text not null,
  case_version integer,
  payload_digest bytea,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_audit_events_case_fk
    foreign key (case_id)
    references app_private.control_onboarding_cases (id)
    on update restrict on delete restrict,
  constraint control_audit_events_action_ck
    check (action ~ '^control\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint control_audit_events_outcome_ck
    check (outcome in ('succeeded', 'denied')),
  constraint control_audit_events_reason_ck
    check (reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'),
  constraint control_audit_events_version_ck
    check (case_version is null or case_version >= 1),
  constraint control_audit_events_digest_ck
    check (payload_digest is null or octet_length(payload_digest) = 32)
);

create index control_audit_events_actor_time_idx
  on app_private.control_audit_events (actor_user_id, occurred_at desc);

create index control_audit_events_case_time_idx
  on app_private.control_audit_events (case_id, occurred_at desc)
  where case_id is not null;

create table app_private.control_maintenance_receipts (
  request_id uuid primary key,
  command_name text not null,
  input_digest bytea not null,
  outcome text not null,
  response jsonb not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_maintenance_receipts_command_ck
    check (command_name = 'control.initial_owner.expiry.sweep'),
  constraint control_maintenance_receipts_digest_ck
    check (octet_length(input_digest) = 32),
  constraint control_maintenance_receipts_outcome_ck
    check (outcome = 'succeeded'),
  constraint control_maintenance_receipts_response_ck
    check (
      response = jsonb_build_object(
        'request_id', request_id,
        'request_status', 'received'
      )
    )
);

create table app_private.control_system_events (
  id uuid primary key default gen_random_uuid(),
  actor_kind text not null,
  case_id uuid not null,
  action text not null,
  outcome text not null,
  request_id uuid not null,
  reason_code text not null,
  case_version integer not null,
  payload_digest bytea not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_system_events_case_fk
    foreign key (case_id)
    references app_private.control_onboarding_cases (id)
    on update restrict on delete restrict,
  constraint control_system_events_actor_kind_ck
    check (actor_kind in ('trusted_maintenance', 'database_trigger')),
  constraint control_system_events_action_ck
    check (action in (
      'control.initial_owner.authorization.expired',
      'control.initial_owner.invitation.terminal'
    )),
  constraint control_system_events_outcome_ck
    check (outcome = 'succeeded'),
  constraint control_system_events_reason_ck
    check (reason_code in (
      'initial_owner.review_expired',
      'initial_owner.approval_expired',
      'initial_owner.invitation_expired',
      'initial_owner.invitation_revoked'
    )),
  constraint control_system_events_version_ck check (case_version >= 1),
  constraint control_system_events_digest_ck check (octet_length(payload_digest) = 32)
);

create index control_system_events_case_time_idx
  on app_private.control_system_events (case_id, occurred_at desc);

create or replace function app_private.control_prevent_append_only_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  raise exception using
    errcode = '55000',
    message = 'Control-plane evidence is append-only';
end;
$$;

alter function app_private.control_prevent_append_only_mutation() owner to postgres;
revoke all on function app_private.control_prevent_append_only_mutation()
  from public, anon, authenticated, service_role;

create trigger control_category_declarations_append_only
before update or delete on app_private.control_onboarding_category_declarations
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_category_declarations_no_truncate
before truncate on app_private.control_onboarding_category_declarations
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_case_approvals_append_only
before update or delete on app_private.control_case_approvals
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_case_approvals_no_truncate
before truncate on app_private.control_case_approvals
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_command_receipts_append_only
before update or delete on app_private.control_command_receipts
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_command_receipts_no_truncate
before truncate on app_private.control_command_receipts
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_audit_events_append_only
before update or delete on app_private.control_audit_events
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_audit_events_no_truncate
before truncate on app_private.control_audit_events
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_maintenance_receipts_append_only
before update or delete on app_private.control_maintenance_receipts
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_maintenance_receipts_no_truncate
before truncate on app_private.control_maintenance_receipts
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_system_events_append_only
before update or delete on app_private.control_system_events
for each row execute function app_private.control_prevent_append_only_mutation();

create trigger control_system_events_no_truncate
before truncate on app_private.control_system_events
for each statement execute function app_private.control_prevent_append_only_mutation();

create trigger control_onboarding_cases_set_updated_at
before update on app_private.control_onboarding_cases
for each row execute function app_private.set_updated_at();

create trigger organizations_prevent_tenant_kind_change
before update of tenant_kind on public.organizations
for each row
when (old.tenant_kind is distinct from new.tenant_kind)
execute function app_private.prevent_identity_reparenting();

create trigger control_onboarding_cases_prevent_fact_rewrite
before update of
  id,
  tenant_kind,
  organization_external_key,
  organization_display_name,
  property_external_key,
  property_display_name,
  city,
  country_code,
  timezone_name,
  declared_unit_count,
  source_reference,
  asserted_on,
  role_profile_key,
  role_profile_version,
  payload_digest,
  created_by_user_id,
  reviewer_user_id,
  executor_user_id,
  created_at
on app_private.control_onboarding_cases
for each row
when (
  old.id is distinct from new.id
  or old.tenant_kind is distinct from new.tenant_kind
  or old.organization_external_key is distinct from new.organization_external_key
  or old.organization_display_name is distinct from new.organization_display_name
  or old.property_external_key is distinct from new.property_external_key
  or old.property_display_name is distinct from new.property_display_name
  or old.city is distinct from new.city
  or old.country_code is distinct from new.country_code
  or old.timezone_name is distinct from new.timezone_name
  or old.declared_unit_count is distinct from new.declared_unit_count
  or old.source_reference is distinct from new.source_reference
  or old.asserted_on is distinct from new.asserted_on
  or old.role_profile_key is distinct from new.role_profile_key
  or old.role_profile_version is distinct from new.role_profile_version
  or old.payload_digest is distinct from new.payload_digest
  or old.created_by_user_id is distinct from new.created_by_user_id
  or old.reviewer_user_id is distinct from new.reviewer_user_id
  or old.executor_user_id is distinct from new.executor_user_id
  or old.created_at is distinct from new.created_at
)
execute function app_private.prevent_identity_reparenting();

create trigger control_operator_principals_prevent_identity_rewrite
before update of user_id, operator_role, authority_reference, active_from, created_at
on app_private.control_operator_principals
for each row
when (
  old.user_id is distinct from new.user_id
  or old.operator_role is distinct from new.operator_role
  or old.authority_reference is distinct from new.authority_reference
  or old.active_from is distinct from new.active_from
  or old.created_at is distinct from new.created_at
)
execute function app_private.prevent_identity_reparenting();

create or replace function app_private.control_assert_identity_plane_separation()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  candidate_user_id uuid;
begin
  candidate_user_id := new.user_id;

  -- Both identity planes take this exact transaction lock before observing the
  -- other table. This closes the write-skew race in which concurrent inserts
  -- could each observe absence and both commit.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(candidate_user_id::text, 2026082401)
  );

  if tg_table_name = 'control_operator_principals' then
    if exists (
      select 1
      from public.organization_memberships as membership
      where membership.user_id = candidate_user_id
    ) then
      raise exception using
        errcode = '23514',
        message = 'A tenant membership identity cannot become a platform operator';
    end if;
  elsif exists (
    select 1
    from app_private.control_operator_principals as principal
    where principal.user_id = candidate_user_id
  ) then
    raise exception using
      errcode = '23514',
      message = 'A platform operator identity cannot receive tenant membership';
  end if;

  return new;
end;
$$;

alter function app_private.control_assert_identity_plane_separation() owner to postgres;
revoke all on function app_private.control_assert_identity_plane_separation()
  from public, anon, authenticated, service_role;

create trigger control_operator_principals_separate_from_memberships
before insert or update of user_id on app_private.control_operator_principals
for each row execute function app_private.control_assert_identity_plane_separation();

create trigger organization_memberships_separate_from_control_principals
before insert or update of user_id on public.organization_memberships
for each row execute function app_private.control_assert_identity_plane_separation();

create or replace function app_private.control_recover_terminal_owner_invitation()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  target_case app_private.control_onboarding_cases%rowtype;
  target_request app_private.control_owner_authorization_requests%rowtype;
begin
  select owner_request.*
    into target_request
  from app_private.control_owner_authorization_requests as owner_request
  where owner_request.invitation_id = new.id
    and owner_request.authorization_status = 'executed'
  for update;

  -- Initial-owner invitations issued before this proposal have no control case.
  if not found then
    return new;
  end if;

  select onboarding_case.*
    into strict target_case
  from app_private.control_onboarding_cases as onboarding_case
  where onboarding_case.id = target_request.case_id
  for update;

  if target_case.case_state <> 'owner_invitation_pending' then
    raise exception using
      errcode = '23514',
      message = 'A terminal control-plane owner invitation requires a pending case';
  end if;

  update app_private.control_onboarding_cases
  set case_state = 'shell_created',
      version = version + 1
  where id = target_case.id
  returning * into strict target_case;

  insert into app_private.control_system_events (
    actor_kind,
    case_id,
    action,
    outcome,
    request_id,
    reason_code,
    case_version,
    payload_digest
  ) values (
    'database_trigger',
    target_case.id,
    'control.initial_owner.invitation.terminal',
    'succeeded',
    new.id,
    case new.invitation_status
      when 'expired' then 'initial_owner.invitation_expired'
      else 'initial_owner.invitation_revoked'
    end,
    target_case.version,
    target_case.payload_digest
  );

  return new;
end;
$$;

alter function app_private.control_recover_terminal_owner_invitation() owner to postgres;
revoke all on function app_private.control_recover_terminal_owner_invitation()
  from public, anon, authenticated, service_role;

create trigger zz_control_recover_terminal_owner_invitation
after update of invitation_status on app_private.access_invitations
for each row
when (
  old.invitation_status = 'pending'
  and new.invitation_status in ('revoked', 'expired')
  and new.invitation_kind = 'initial_owner'
)
execute function app_private.control_recover_terminal_owner_invitation();

create or replace function app_private.control_validate_case_assignment()
returns trigger
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (
      select 1
      from app_private.control_operator_principals as principal
      where principal.user_id = new.created_by_user_id
        and principal.operator_role = 'requester'
        and principal.principal_status = 'active'
        and principal.active_from <= statement_timestamp()
        and principal.expires_at > statement_timestamp()
    )
    or not exists (
      select 1
      from app_private.control_operator_principals as principal
      where principal.user_id = new.reviewer_user_id
        and principal.operator_role = 'reviewer'
        and principal.principal_status = 'active'
        and principal.active_from <= statement_timestamp()
        and principal.expires_at > statement_timestamp()
    )
    or not exists (
      select 1
      from app_private.control_operator_principals as principal
      where principal.user_id = new.executor_user_id
        and principal.operator_role = 'executor'
        and principal.principal_status = 'active'
        and principal.active_from <= statement_timestamp()
        and principal.expires_at > statement_timestamp()
    ) then
    raise exception using
      errcode = '23514',
      message = 'A case requires active, unexpired requester, reviewer, and executor identities';
  end if;

  return new;
end;
$$;

alter function app_private.control_validate_case_assignment() owner to postgres;
revoke all on function app_private.control_validate_case_assignment()
  from public, anon, authenticated, service_role;

create trigger control_onboarding_cases_validate_assignment
before insert on app_private.control_onboarding_cases
for each row execute function app_private.control_validate_case_assignment();

-- Private control relations are never directly exposed. RLS is defense in
-- depth; all reads and writes enter through reviewed functions below.
alter table app_private.control_plane_configuration enable row level security;
alter table app_private.control_plane_configuration force row level security;
alter table app_private.control_operator_principals enable row level security;
alter table app_private.control_operator_principals force row level security;
alter table app_private.control_onboarding_cases enable row level security;
alter table app_private.control_onboarding_cases force row level security;
alter table app_private.control_onboarding_category_declarations enable row level security;
alter table app_private.control_onboarding_category_declarations force row level security;
alter table app_private.control_case_approvals enable row level security;
alter table app_private.control_case_approvals force row level security;
alter table app_private.control_owner_authorization_requests enable row level security;
alter table app_private.control_owner_authorization_requests force row level security;
alter table app_private.control_initial_owner_issuance_counters enable row level security;
alter table app_private.control_initial_owner_issuance_counters force row level security;
alter table app_private.control_command_receipts enable row level security;
alter table app_private.control_command_receipts force row level security;
alter table app_private.control_audit_events enable row level security;
alter table app_private.control_audit_events force row level security;
alter table app_private.control_maintenance_receipts enable row level security;
alter table app_private.control_maintenance_receipts force row level security;
alter table app_private.control_system_events enable row level security;
alter table app_private.control_system_events force row level security;

revoke all privileges on table
  app_private.control_plane_configuration,
  app_private.control_operator_principals,
  app_private.control_onboarding_cases,
  app_private.control_onboarding_category_declarations,
  app_private.control_case_approvals,
  app_private.control_owner_authorization_requests,
  app_private.control_initial_owner_issuance_counters,
  app_private.control_command_receipts,
  app_private.control_audit_events,
  app_private.control_maintenance_receipts,
  app_private.control_system_events
from public, anon, authenticated, service_role;

create or replace function app_private.control_log_denial(
  fixed_reason_code text
)
returns void
language plpgsql
stable
security definer
set search_path = ''
set log_min_error_statement = 'panic'
set log_error_verbosity = 'terse'
as $$
declare
  safe_reason_code text;
  safe_public_message text;
begin
  safe_reason_code := case
    when fixed_reason_code = any (array[
      'control.auth.aal2_required',
      'control.auth.operator_inactive',
      'control.auth.totp_step_up_required',
      'control.case.assignment_required',
      'control.case.separation_required',
      'control.case.assignee_inactive',
      'control.case.requester_assignment_required',
      'control.case.reviewer_assignment_required',
      'control.case.executor_assignment_required',
      'control.case.independent_approval_required',
      'control.tenant.environment_disallowed',
      'control.tenant.execution_environment_disallowed',
       'control.initial_owner.requester_assignment_required',
       'control.initial_owner.reviewer_assignment_required',
       'control.initial_owner.reviewer_authority_required',
       'control.initial_owner.recipient_mismatch',
      'control.initial_owner.executor_assignment_required',
      'control.initial_owner.independent_approval_required',
      'control.maintenance.service_role_required'
    ]) then fixed_reason_code
    else 'control.denied'
  end;

  safe_public_message := case safe_reason_code
    when 'control.auth.aal2_required'
      then 'Platform AAL2 authentication is required'
    when 'control.auth.operator_inactive'
      then 'Active platform operator authorization is required'
    when 'control.auth.totp_step_up_required'
      then 'Recent platform TOTP step-up is required'
    when 'control.case.assignment_required'
      then 'Assigned onboarding case authorization is required'
    when 'control.case.separation_required'
      then 'Requester, reviewer, and executor must be distinct'
    when 'control.case.assignee_inactive'
      then 'Active assigned reviewer and executor are required'
    when 'control.case.requester_assignment_required'
      then 'Only the assigned requester may submit this case'
    when 'control.case.reviewer_assignment_required'
      then 'The assigned independent reviewer is required'
    when 'control.case.executor_assignment_required'
      then 'The assigned independent executor is required'
    when 'control.case.independent_approval_required'
      then 'Tenant shell approval is not independent'
    when 'control.tenant.environment_disallowed'
      then 'Synthetic tenant creation is not allowed in this environment'
    when 'control.tenant.execution_environment_disallowed'
      then 'Synthetic tenant execution is not allowed in this environment'
    when 'control.initial_owner.requester_assignment_required'
      then 'Only the assigned requester may request initial-owner authorization'
    when 'control.initial_owner.reviewer_assignment_required'
      then 'The assigned independent recipient reviewer is required'
    when 'control.initial_owner.reviewer_authority_required'
      then 'The approving reviewer must remain actively authorized'
    when 'control.initial_owner.recipient_mismatch'
      then 'Verified recipient does not match the requested authorization'
    when 'control.initial_owner.executor_assignment_required'
      then 'The assigned independent executor is required'
    when 'control.initial_owner.independent_approval_required'
      then 'Independent recipient approval is missing or stale'
    when 'control.maintenance.service_role_required'
      then 'Trusted control-plane maintenance authorization is required'
    else 'Control-plane authorization is required'
  end;

  raise log 'AVENIX_CONTROL_DENIAL reason_code=%', safe_reason_code;
  raise exception using
    errcode = '42501',
    message = safe_public_message;
end;
$$;

alter function app_private.control_log_denial(text) owner to postgres;
revoke all on function app_private.control_log_denial(text)
  from public, anon, authenticated, service_role;

create or replace function app_private.control_require_operator(
  required_operator_role text default null,
  require_recent_totp boolean default false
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
    or coalesce((select auth.role()), '') <> 'authenticated'
    or not app_private.is_aal2() then
    perform app_private.control_log_denial('control.auth.aal2_required');
  end if;

  if not exists (
    select 1
    from app_private.control_operator_principals as principal
    where principal.user_id = actor_user_id
      and principal.principal_status = 'active'
      and principal.active_from <= statement_timestamp()
      and principal.expires_at > statement_timestamp()
      and (required_operator_role is null or principal.operator_role = required_operator_role)
  ) or exists (
    select 1
    from public.organization_memberships as membership
    where membership.user_id = actor_user_id
  ) then
    perform app_private.control_log_denial('control.auth.operator_inactive');
  end if;

  if require_recent_totp and not app_private.has_recent_totp_step_up(600) then
    perform app_private.control_log_denial('control.auth.totp_step_up_required');
  end if;

  return actor_user_id;
end;
$$;

alter function app_private.control_require_operator(text, boolean) owner to postgres;
revoke all on function app_private.control_require_operator(text, boolean)
  from public, anon, authenticated, service_role;

create or replace function app_private.control_case_is_assigned(
  actor_user_id uuid,
  target_case_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from app_private.control_onboarding_cases as onboarding_case
    where onboarding_case.id = target_case_id
      and actor_user_id in (
        onboarding_case.created_by_user_id,
        onboarding_case.reviewer_user_id,
        onboarding_case.executor_user_id
      )
  );
$$;

alter function app_private.control_case_is_assigned(uuid, uuid) owner to postgres;
revoke all on function app_private.control_case_is_assigned(uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.control_enforce_initial_owner_issuance_quota()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  issuance_counter app_private.control_initial_owner_issuance_counters%rowtype;
begin
  if new.invitation_kind <> 'initial_owner'
    or new.invitation_status <> 'pending' then
    return new;
  end if;

  select counter.*
    into issuance_counter
  from app_private.control_initial_owner_issuance_counters as counter
  where counter.organization_id = new.organization_id
    and counter.property_id = new.property_id
  for update;

  if not found then
    raise exception using
      errcode = '23514',
      message = 'Initial-owner issuance counter is required';
  end if;

  if issuance_counter.daily_window_started_at + interval '24 hours'
      <= statement_timestamp() then
    update app_private.control_initial_owner_issuance_counters
    set daily_window_started_at = statement_timestamp(),
        daily_issued_count = 0,
        updated_at = statement_timestamp()
    where organization_id = new.organization_id
      and property_id = new.property_id
    returning * into strict issuance_counter;
  end if;

  if issuance_counter.daily_issued_count >= 3
    or issuance_counter.lifetime_issued_count >= 5 then
    raise log 'AVENIX_CONTROL_INITIAL_OWNER_QUOTA_DENIAL reason_code=initial_owner.issuance_quota_exhausted';
    raise exception using
      errcode = 'P7501',
      message = 'Initial-owner issuance quota is exhausted';
  end if;

  update app_private.control_initial_owner_issuance_counters
  set lifetime_issued_count = lifetime_issued_count + 1,
      daily_issued_count = daily_issued_count + 1,
      updated_at = statement_timestamp()
  where organization_id = new.organization_id
    and property_id = new.property_id;

  return new;
end;
$$;

alter function app_private.control_enforce_initial_owner_issuance_quota()
  owner to postgres;
revoke all on function app_private.control_enforce_initial_owner_issuance_quota()
  from public, anon, authenticated, service_role;

create trigger aa_control_enforce_initial_owner_issuance_quota
before insert on app_private.access_invitations
for each row execute function app_private.control_enforce_initial_owner_issuance_quota();

create or replace function app_private.control_input_digest(canonical_input jsonb)
returns bytea
language sql
immutable
strict
security invoker
set search_path = ''
as $$
  select extensions.digest(
    pg_catalog.convert_to(canonical_input::text, 'UTF8'),
    'sha256'
  );
$$;

alter function app_private.control_input_digest(jsonb) owner to postgres;
revoke all on function app_private.control_input_digest(jsonb)
  from public, anon, authenticated, service_role;

create or replace function app_private.control_begin_command(
  request_identifier uuid,
  command_identifier text,
  actor_user_id uuid,
  canonical_input jsonb,
  sensitive_recipient_email text default null
)
returns table (
  is_replay boolean,
  input_digest bytea,
  recipient_verifier text,
  prior_response jsonb,
  prior_outcome text
)
language plpgsql
volatile
security definer
set search_path = ''
set log_min_error_statement = 'panic'
set log_error_verbosity = 'terse'
as $$
declare
  digest_value bytea;
  normalized_recipient text;
  prior_receipt app_private.control_command_receipts%rowtype;
  new_verifier text;
begin
  if request_identifier is null
    or actor_user_id is null
    or command_identifier !~ '^control\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'
    or canonical_input is null
    or jsonb_typeof(canonical_input) <> 'object' then
    raise exception using errcode = '22023', message = 'Valid command identity and input are required';
  end if;

  digest_value := app_private.control_input_digest(canonical_input);
  if sensitive_recipient_email is not null then
    normalized_recipient := app_private.normalize_access_email(sensitive_recipient_email);
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082406)
  );

  select receipt.*
    into prior_receipt
  from app_private.control_command_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> command_identifier
      or prior_receipt.actor_user_id <> actor_user_id
      or prior_receipt.input_digest <> digest_value
      or (
        normalized_recipient is null
        and prior_receipt.recipient_verifier is not null
      )
      or (
        normalized_recipient is not null
        and (
          prior_receipt.recipient_verifier is null
          or extensions.crypt(
            app_private.access_email_verifier_input(normalized_recipient),
            prior_receipt.recipient_verifier
          ) <> prior_receipt.recipient_verifier
        )
      ) then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different control command';
    end if;

    return query select
      true,
      digest_value,
      prior_receipt.recipient_verifier,
      prior_receipt.response,
      prior_receipt.outcome;
    return;
  end if;

  if normalized_recipient is not null then
    new_verifier := extensions.crypt(
      app_private.access_email_verifier_input(normalized_recipient),
      extensions.gen_salt('bf', 10)
    );
  end if;

  return query select false, digest_value, new_verifier, null::jsonb, null::text;
end;
$$;

alter function app_private.control_begin_command(uuid, text, uuid, jsonb, text)
  owner to postgres;
revoke all on function app_private.control_begin_command(uuid, text, uuid, jsonb, text)
  from public, anon, authenticated, service_role;

create or replace function app_private.control_complete_command(
  request_identifier uuid,
  command_identifier text,
  actor_user_id uuid,
  digest_value bytea,
  recipient_verifier_value text,
  command_outcome text,
  response_payload jsonb
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  insert into app_private.control_command_receipts (
    request_id,
    command_name,
    actor_user_id,
    input_digest,
    recipient_verifier,
    outcome,
    response
  ) values (
    request_identifier,
    command_identifier,
    actor_user_id,
    digest_value,
    recipient_verifier_value,
    command_outcome,
    response_payload
  );
end;
$$;

alter function app_private.control_complete_command(uuid, text, uuid, bytea, text, text, jsonb)
  owner to postgres;
revoke all on function app_private.control_complete_command(uuid, text, uuid, bytea, text, text, jsonb)
  from public, anon, authenticated, service_role;

create or replace function app_private.control_write_audit(
  actor_user_id uuid,
  target_case_id uuid,
  action_code text,
  action_outcome text,
  request_identifier uuid,
  fixed_reason_code text,
  target_case_version integer default null,
  target_payload_digest bytea default null
)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  insert into app_private.control_audit_events (
    actor_user_id,
    case_id,
    action,
    outcome,
    request_id,
    reason_code,
    case_version,
    payload_digest
  ) values (
    actor_user_id,
    target_case_id,
    action_code,
    action_outcome,
    request_identifier,
    fixed_reason_code,
    target_case_version,
    target_payload_digest
  );
$$;

alter function app_private.control_write_audit(uuid, uuid, text, text, uuid, text, integer, bytea)
  owner to postgres;
revoke all on function app_private.control_write_audit(uuid, uuid, text, text, uuid, text, integer, bytea)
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
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
begin
  actor_user_id := app_private.control_require_operator(null, false);

  return query
  select
    principal.user_id,
    principal.operator_role,
    principal.principal_status,
    'aal2'::text,
    app_private.has_recent_totp_step_up(600),
    principal.expires_at
  from app_private.control_operator_principals as principal
  where principal.user_id = actor_user_id;
end;
$$;

create or replace function public.control_list_onboarding_cases(
  request_identifier uuid,
  requested_case_state text default null,
  maximum_rows integer default 50
)
returns table (
  case_id uuid,
  organization_name text,
  property_name text,
  city text,
  tenant_kind text,
  case_state text,
  required_action text,
  owner_access_status text,
  case_version integer,
  updated_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
begin
  actor_user_id := app_private.control_require_operator(null, false);

  if request_identifier is null
    or maximum_rows not between 1 and 100
    or (
      requested_case_state is not null
      and requested_case_state not in (
        'draft', 'review_pending', 'approved', 'shell_created',
        'owner_authorization_review_pending',
        'owner_authorization_approved',
        'owner_invitation_pending', 'cancelled'
      )
    ) then
    raise exception using errcode = '22023', message = 'Valid list parameters are required';
  end if;

  perform app_private.control_write_audit(
    actor_user_id,
    null,
    'control.onboarding.list',
    'succeeded',
    request_identifier,
    'assigned_portfolio_listed'
  );

  return query
  select
    onboarding_case.id,
    onboarding_case.organization_display_name,
    onboarding_case.property_display_name,
    onboarding_case.city,
    onboarding_case.tenant_kind,
    onboarding_case.case_state,
    case onboarding_case.case_state
      when 'draft' then 'submit_for_review'
      when 'review_pending' then 'independent_review'
      when 'approved' then 'execute_tenant_shell'
      when 'shell_created' then 'request_initial_owner_authorization'
      when 'owner_authorization_review_pending' then 'review_initial_owner_authorization'
      when 'owner_authorization_approved' then 'execute_initial_owner_authorization'
      when 'owner_invitation_pending' then 'owner_acceptance_pending'
      else 'no_action_available'
    end,
    case onboarding_case.case_state
      when 'shell_created' then 'not_requested'
      when 'owner_authorization_review_pending' then 'review_pending'
      when 'owner_authorization_approved' then 'approved'
      when 'owner_invitation_pending' then coalesce(invitation.invitation_status, 'pending')
      else 'not_available'
    end,
    onboarding_case.version,
    onboarding_case.updated_at
  from app_private.control_onboarding_cases as onboarding_case
  left join lateral (
    select access_invitation.invitation_status
    from app_private.control_owner_authorization_requests as owner_request
    join app_private.access_invitations as access_invitation
      on access_invitation.id = owner_request.invitation_id
    where owner_request.case_id = onboarding_case.id
      and owner_request.authorization_status = 'executed'
    order by owner_request.executed_at desc
    limit 1
  ) as invitation on true
  where actor_user_id in (
      onboarding_case.created_by_user_id,
      onboarding_case.reviewer_user_id,
      onboarding_case.executor_user_id
    )
    and (
      requested_case_state is null
      or onboarding_case.case_state = requested_case_state
    )
  order by onboarding_case.updated_at desc, onboarding_case.id
  limit maximum_rows;
end;
$$;

create or replace function public.control_list_assignable_operators(
  request_identifier uuid
)
returns table (
  operator_user_id uuid,
  operator_role text,
  principal_expires_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
begin
  actor_user_id := app_private.control_require_operator('requester', false);

  if request_identifier is null then
    raise exception using errcode = '22023', message = 'A request identifier is required';
  end if;

  perform app_private.control_write_audit(
    actor_user_id,
    null,
    'control.operator.assignment_options.list',
    'succeeded',
    request_identifier,
    'active_assignment_options_listed'
  );

  return query
  select
    principal.user_id,
    principal.operator_role,
    principal.expires_at
  from app_private.control_operator_principals as principal
  where principal.operator_role in ('reviewer', 'executor')
    and principal.principal_status = 'active'
    and principal.active_from <= statement_timestamp()
    and principal.expires_at > statement_timestamp()
  order by principal.operator_role, principal.user_id;
end;
$$;

create or replace function public.control_get_onboarding_case(
  target_case_id uuid,
  request_identifier uuid
)
returns table (
  case_id uuid,
  case_state text,
  case_version integer,
  tenant_kind text,
  organization_external_key text,
  organization_name text,
  property_external_key text,
  property_name text,
  city text,
  country_code text,
  timezone_name text,
  declared_unit_count integer,
  category_declarations jsonb,
  source_reference text,
  asserted_on date,
  requester_user_id uuid,
  reviewer_user_id uuid,
  executor_user_id uuid,
  organization_id uuid,
  property_id uuid,
  owner_access_status text,
  owner_authorization_request_id uuid,
  activation_status text,
  updated_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  actor_user_id uuid;
  onboarding_case app_private.control_onboarding_cases%rowtype;
begin
  actor_user_id := app_private.control_require_operator(null, false);

  if target_case_id is null or request_identifier is null
    or not app_private.control_case_is_assigned(actor_user_id, target_case_id) then
    perform app_private.control_log_denial('control.case.assignment_required');
  end if;

  select candidate.*
    into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = target_case_id;

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.onboarding.detail',
    'succeeded',
    request_identifier,
    'assigned_case_viewed',
    onboarding_case.version,
    onboarding_case.payload_digest
  );

  return query
  select
    onboarding_case.id,
    onboarding_case.case_state,
    onboarding_case.version,
    onboarding_case.tenant_kind,
    onboarding_case.organization_external_key,
    onboarding_case.organization_display_name,
    onboarding_case.property_external_key,
    onboarding_case.property_display_name,
    onboarding_case.city,
    onboarding_case.country_code,
    onboarding_case.timezone_name,
    onboarding_case.declared_unit_count,
    (
      select jsonb_agg(
        jsonb_build_object(
          'external_key', category.external_key,
          'display_name', category.display_name,
          'declared_unit_count', category.declared_unit_count
        ) order by category.ordinal
      )
      from app_private.control_onboarding_category_declarations as category
      where category.case_id = onboarding_case.id
    ),
    onboarding_case.source_reference,
    onboarding_case.asserted_on,
    onboarding_case.created_by_user_id,
    onboarding_case.reviewer_user_id,
    onboarding_case.executor_user_id,
    onboarding_case.organization_id,
    onboarding_case.property_id,
    case onboarding_case.case_state
      when 'shell_created' then 'not_requested'
      when 'owner_authorization_review_pending' then 'review_pending'
      when 'owner_authorization_approved' then 'approved'
      when 'owner_invitation_pending' then coalesce((
        select invitation.invitation_status
        from app_private.control_owner_authorization_requests as owner_request
        join app_private.access_invitations as invitation
          on invitation.id = owner_request.invitation_id
        where owner_request.case_id = onboarding_case.id
          and owner_request.authorization_status = 'executed'
        order by owner_request.executed_at desc
        limit 1
      ), 'pending')
      else 'not_available'
    end,
    (
      select owner_request.id
      from app_private.control_owner_authorization_requests as owner_request
      where owner_request.case_id = onboarding_case.id
        and (
          (
            onboarding_case.case_state = 'owner_authorization_review_pending'
            and owner_request.authorization_status = 'review_pending'
          )
          or (
            onboarding_case.case_state = 'owner_authorization_approved'
            and owner_request.authorization_status = 'approved'
          )
          or (
            onboarding_case.case_state = 'owner_invitation_pending'
            and owner_request.authorization_status = 'executed'
            and exists (
              select 1
              from app_private.access_invitations as invitation
              where invitation.id = owner_request.invitation_id
                and invitation.invitation_status = 'pending'
            )
          )
        )
      order by owner_request.requested_at desc, owner_request.id
      limit 1
    ),
    'not_implemented'::text,
    onboarding_case.updated_at;
end;
$$;

create or replace function public.control_create_onboarding_draft(
  request_identifier uuid,
  tenant_class text,
  organization_key text,
  organization_name text,
  property_key text,
  property_name text,
  property_city text,
  property_country_code text,
  property_timezone_name text,
  property_declared_unit_count integer,
  category_declarations jsonb,
  evidence_reference text,
  evidence_asserted_on date,
  assigned_reviewer_user_id uuid,
  assigned_executor_user_id uuid
)
returns table (
  case_id uuid,
  case_state text,
  case_version integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  normalized_organization_key text := lower(btrim(organization_key));
  normalized_organization_name text := btrim(organization_name);
  normalized_property_key text := lower(btrim(property_key));
  normalized_property_name text := btrim(property_name);
  normalized_city text := btrim(property_city);
  normalized_country_code text := upper(btrim(property_country_code));
  normalized_timezone_name text := nullif(btrim(property_timezone_name), '');
  normalized_evidence_reference text := btrim(evidence_reference);
  normalized_categories jsonb;
  category_total bigint;
  environment_class text;
  canonical_input jsonb;
  command_context record;
  new_case app_private.control_onboarding_cases%rowtype;
  response_payload jsonb;
begin
  actor_user_id := app_private.control_require_operator('requester', true);

  if request_identifier is null
    or tenant_class not in ('customer', 'synthetic_demo', 'synthetic_test')
    or evidence_asserted_on is null
    or evidence_asserted_on > current_date
    or assigned_reviewer_user_id is null
    or assigned_executor_user_id is null
    or property_declared_unit_count not between 1 and 10000
    or jsonb_typeof(category_declarations) <> 'array'
    or jsonb_array_length(category_declarations) not between 1 and 50 then
    raise exception using errcode = '22023', message = 'A complete bounded onboarding draft is required';
  end if;

  if actor_user_id in (assigned_reviewer_user_id, assigned_executor_user_id)
    or assigned_reviewer_user_id = assigned_executor_user_id then
    perform app_private.control_log_denial('control.case.separation_required');
  end if;

  if not exists (
      select 1
      from app_private.control_operator_principals as principal
      where principal.user_id = assigned_reviewer_user_id
        and principal.operator_role = 'reviewer'
        and principal.principal_status = 'active'
        and principal.active_from <= statement_timestamp()
        and principal.expires_at > statement_timestamp()
    )
    or not exists (
      select 1
      from app_private.control_operator_principals as principal
      where principal.user_id = assigned_executor_user_id
        and principal.operator_role = 'executor'
        and principal.principal_status = 'active'
        and principal.active_from <= statement_timestamp()
        and principal.expires_at > statement_timestamp()
    ) then
    perform app_private.control_log_denial('control.case.assignee_inactive');
  end if;

  if exists (
    select 1
    from jsonb_array_elements(category_declarations) as declaration(value)
    where jsonb_typeof(declaration.value) <> 'object'
      or not declaration.value ?& array['external_key', 'display_name', 'declared_unit_count']
      or exists (
        select 1
        from jsonb_object_keys(declaration.value) as object_key(key_name)
        where object_key.key_name not in ('external_key', 'display_name', 'declared_unit_count')
      )
  ) then
    raise exception using errcode = '22023', message = 'Category declarations contain unsupported fields';
  end if;

  begin
    select
      jsonb_agg(
        jsonb_build_object(
          'external_key', lower(btrim(category.external_key)),
          'display_name', btrim(category.display_name),
          'declared_unit_count', category.declared_unit_count
        ) order by lower(btrim(category.external_key))
      ),
      sum(category.declared_unit_count)
      into strict normalized_categories, category_total
    from jsonb_to_recordset(category_declarations) as category(
      external_key text,
      display_name text,
      declared_unit_count integer
    );
  exception
    when invalid_text_representation or numeric_value_out_of_range then
      raise exception using errcode = '22023', message = 'Category declarations are invalid';
  end;

  if category_total <> property_declared_unit_count
    or exists (
      select 1
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text,
        display_name text,
        declared_unit_count integer
      )
      where category.external_key !~ '^[a-z0-9][a-z0-9:_-]{1,127}$'
        or char_length(category.display_name) not between 1 and 120
        or category.display_name ~ '[[:cntrl:]]'
        or category.declared_unit_count not between 1 and 10000
    )
    or (
      select count(*)
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text,
        display_name text,
        declared_unit_count integer
      )
    ) <> (
      select count(distinct category.external_key)
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text,
        display_name text,
        declared_unit_count integer
      )
    ) then
    raise exception using errcode = '22023', message = 'Category totals or identities are invalid';
  end if;

  if normalized_organization_key !~ '^[a-z0-9][a-z0-9:_-]{2,127}$'
    or normalized_property_key !~ '^[a-z0-9][a-z0-9:_-]{2,127}$'
    or char_length(normalized_organization_name) not between 1 and 160
    or normalized_organization_name ~ '[[:cntrl:]]'
    or char_length(normalized_property_name) not between 1 and 160
    or normalized_property_name ~ '[[:cntrl:]]'
    or char_length(normalized_city) not between 1 and 120
    or normalized_city ~ '[[:cntrl:]]'
    or normalized_country_code !~ '^[A-Z]{2}$'
    or normalized_evidence_reference !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    or (
      normalized_timezone_name is not null
      and not exists (
        select 1
        from pg_catalog.pg_timezone_names as timezone
        where timezone.name = normalized_timezone_name
      )
    ) then
    raise exception using errcode = '22023', message = 'Normalized onboarding facts are invalid';
  end if;

  select configuration.environment_kind
    into strict environment_class
  from app_private.control_plane_configuration as configuration
  where configuration.singleton;

  if (tenant_class = 'synthetic_demo' and environment_class = 'production')
    or (tenant_class = 'synthetic_test' and environment_class <> 'disposable_test') then
    perform app_private.control_log_denial('control.tenant.environment_disallowed');
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.onboarding.draft.create',
    'tenant_kind', tenant_class,
    'organization_external_key', normalized_organization_key,
    'organization_display_name', normalized_organization_name,
    'property_external_key', normalized_property_key,
    'property_display_name', normalized_property_name,
    'city', normalized_city,
    'country_code', normalized_country_code,
    'timezone_name', normalized_timezone_name,
    'declared_unit_count', property_declared_unit_count,
    'categories', normalized_categories,
    'source_reference', normalized_evidence_reference,
    'asserted_on', evidence_asserted_on,
    'reviewer_user_id', assigned_reviewer_user_id,
    'executor_user_id', assigned_executor_user_id
  );

  select *
    into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.onboarding.draft.create',
    actor_user_id,
    canonical_input,
    null
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'case_id')::uuid,
      command_context.prior_response ->> 'case_state',
      (command_context.prior_response ->> 'case_version')::integer;
    return;
  end if;

  insert into app_private.control_onboarding_cases (
    tenant_kind,
    organization_external_key,
    organization_display_name,
    property_external_key,
    property_display_name,
    city,
    country_code,
    timezone_name,
    declared_unit_count,
    source_reference,
    asserted_on,
    payload_digest,
    created_by_user_id,
    reviewer_user_id,
    executor_user_id
  ) values (
    tenant_class,
    normalized_organization_key,
    normalized_organization_name,
    normalized_property_key,
    normalized_property_name,
    normalized_city,
    normalized_country_code,
    normalized_timezone_name,
    property_declared_unit_count,
    normalized_evidence_reference,
    evidence_asserted_on,
    command_context.input_digest,
    actor_user_id,
    assigned_reviewer_user_id,
    assigned_executor_user_id
  )
  returning * into strict new_case;

  insert into app_private.control_onboarding_category_declarations (
    case_id,
    ordinal,
    external_key,
    display_name,
    declared_unit_count
  )
  select
    new_case.id,
    category.ordinality::integer,
    category.external_key,
    category.display_name,
    category.declared_unit_count
  from rows from (
    pg_catalog.jsonb_to_recordset(normalized_categories) as (
      external_key text,
      display_name text,
      declared_unit_count integer
    )
  ) with ordinality as category(
    external_key,
    display_name,
    declared_unit_count,
    ordinality
  );

  response_payload := jsonb_build_object(
    'case_id', new_case.id,
    'case_state', new_case.case_state,
    'case_version', new_case.version
  );

  perform app_private.control_write_audit(
    actor_user_id,
    new_case.id,
    'control.onboarding.draft.create',
    'succeeded',
    request_identifier,
    'verified_facts_recorded',
    new_case.version,
    new_case.payload_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.onboarding.draft.create',
    actor_user_id,
    command_context.input_digest,
    null,
    'succeeded',
    response_payload
  );

  return query select new_case.id, new_case.case_state, new_case.version;
end;
$$;

create or replace function public.control_submit_onboarding_case(
  target_case_id uuid,
  expected_case_version integer,
  submission_reason_code text,
  request_identifier uuid
)
returns table (
  case_id uuid,
  case_state text,
  case_version integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
begin
  actor_user_id := app_private.control_require_operator('requester', true);

  if target_case_id is null
    or expected_case_version is null
    or request_identifier is null
    or submission_reason_code <> 'ready_for_independent_review' then
    raise exception using errcode = '22023', message = 'A fixed submission reason and expected version are required';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.onboarding.submit',
    'case_id', target_case_id,
    'expected_case_version', expected_case_version,
    'reason_code', submission_reason_code
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.onboarding.submit',
    actor_user_id,
    canonical_input,
    null
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'case_id')::uuid,
      command_context.prior_response ->> 'case_state',
      (command_context.prior_response ->> 'case_version')::integer;
    return;
  end if;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = target_case_id
  for update;

  if onboarding_case.created_by_user_id <> actor_user_id then
    perform app_private.control_log_denial('control.case.requester_assignment_required');
  end if;

  if onboarding_case.version <> expected_case_version then
    raise exception using errcode = '40001', message = 'Onboarding case version is stale';
  end if;

  if onboarding_case.case_state <> 'draft' then
    raise exception using errcode = '55000', message = 'Only a draft case may be submitted';
  end if;

  update app_private.control_onboarding_cases
  set case_state = 'review_pending',
      version = version + 1
  where id = onboarding_case.id
  returning * into strict onboarding_case;

  response_payload := jsonb_build_object(
    'case_id', onboarding_case.id,
    'case_state', onboarding_case.case_state,
    'case_version', onboarding_case.version
  );

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.onboarding.submit',
    'succeeded',
    request_identifier,
    submission_reason_code,
    onboarding_case.version,
    onboarding_case.payload_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.onboarding.submit',
    actor_user_id,
    command_context.input_digest,
    null,
    'succeeded',
    response_payload
  );

  return query select onboarding_case.id, onboarding_case.case_state, onboarding_case.version;
end;
$$;

create or replace function public.control_review_onboarding_case(
  target_case_id uuid,
  expected_case_version integer,
  review_decision text,
  review_reason_code text,
  request_identifier uuid
)
returns table (
  case_id uuid,
  case_state text,
  case_version integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
begin
  actor_user_id := app_private.control_require_operator('reviewer', true);

  if target_case_id is null
    or expected_case_version is null
    or request_identifier is null
    or review_decision <> 'approve'
    or review_reason_code <> 'verified_facts_approved' then
    raise exception using
      errcode = '22023',
      message = 'This reduced slice supports independent approval only; correction return is not implemented';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.onboarding.review',
    'case_id', target_case_id,
    'expected_case_version', expected_case_version,
    'decision', review_decision,
    'reason_code', review_reason_code
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.onboarding.review',
    actor_user_id,
    canonical_input,
    null
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'case_id')::uuid,
      command_context.prior_response ->> 'case_state',
      (command_context.prior_response ->> 'case_version')::integer;
    return;
  end if;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = target_case_id
  for update;

  if onboarding_case.reviewer_user_id <> actor_user_id
    or actor_user_id in (onboarding_case.created_by_user_id, onboarding_case.executor_user_id) then
    perform app_private.control_log_denial('control.case.reviewer_assignment_required');
  end if;

  if onboarding_case.version <> expected_case_version then
    raise exception using errcode = '40001', message = 'Onboarding case version is stale';
  end if;

  if onboarding_case.case_state <> 'review_pending' then
    raise exception using errcode = '55000', message = 'Only a pending review may be decided';
  end if;

  insert into app_private.control_case_approvals (
    case_id,
    approval_kind,
    decision,
    decided_by_user_id,
    reviewed_case_version,
    approved_payload_digest,
    reason_code,
    request_id
  ) values (
    onboarding_case.id,
    'tenant_shell_create',
    'approved',
    actor_user_id,
    onboarding_case.version,
    onboarding_case.payload_digest,
    review_reason_code,
    request_identifier
  );

  update app_private.control_onboarding_cases
  set case_state = 'approved',
      version = version + 1
  where id = onboarding_case.id
  returning * into strict onboarding_case;

  response_payload := jsonb_build_object(
    'case_id', onboarding_case.id,
    'case_state', onboarding_case.case_state,
    'case_version', onboarding_case.version
  );

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.onboarding.review',
    'succeeded',
    request_identifier,
    review_reason_code,
    onboarding_case.version,
    onboarding_case.payload_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.onboarding.review',
    actor_user_id,
    command_context.input_digest,
    null,
    'succeeded',
    response_payload
  );

  return query select onboarding_case.id, onboarding_case.case_state, onboarding_case.version;
end;
$$;

create or replace function public.control_execute_tenant_shell(
  target_case_id uuid,
  expected_case_version integer,
  execution_reason_code text,
  request_identifier uuid
)
returns table (
  case_id uuid,
  case_state text,
  case_version integer,
  organization_id uuid,
  property_id uuid
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  approval app_private.control_case_approvals%rowtype;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
  new_organization_id uuid := gen_random_uuid();
  new_onboarding_id uuid := gen_random_uuid();
  new_property_id uuid := gen_random_uuid();
  owner_role_id uuid := gen_random_uuid();
  receptionist_role_id uuid := gen_random_uuid();
begin
  actor_user_id := app_private.control_require_operator('executor', true);

  if target_case_id is null
    or expected_case_version is null
    or request_identifier is null
    or execution_reason_code <> 'approved_shell_execution' then
    raise exception using errcode = '22023', message = 'Approved shell execution inputs are required';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.tenant_shell.execute',
    'case_id', target_case_id,
    'expected_case_version', expected_case_version,
    'reason_code', execution_reason_code
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.tenant_shell.execute',
    actor_user_id,
    canonical_input,
    null
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'case_id')::uuid,
      command_context.prior_response ->> 'case_state',
      (command_context.prior_response ->> 'case_version')::integer,
      (command_context.prior_response ->> 'organization_id')::uuid,
      (command_context.prior_response ->> 'property_id')::uuid;
    return;
  end if;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = target_case_id
  for update;

  if onboarding_case.executor_user_id <> actor_user_id
    or actor_user_id in (onboarding_case.created_by_user_id, onboarding_case.reviewer_user_id) then
    perform app_private.control_log_denial('control.case.executor_assignment_required');
  end if;

  if onboarding_case.version <> expected_case_version then
    raise exception using errcode = '40001', message = 'Onboarding case version is stale';
  end if;

  if onboarding_case.case_state <> 'approved' then
    raise exception using errcode = '55000', message = 'Only an approved case may create a tenant shell';
  end if;

  select approval_row.* into strict approval
  from app_private.control_case_approvals as approval_row
  where approval_row.case_id = onboarding_case.id
    and approval_row.approval_kind = 'tenant_shell_create'
    and approval_row.decision = 'approved'
    and approval_row.decided_by_user_id = onboarding_case.reviewer_user_id
    and approval_row.approved_payload_digest = onboarding_case.payload_digest
  order by approval_row.occurred_at desc
  limit 1;

  if approval.decided_by_user_id in (
    onboarding_case.created_by_user_id,
    onboarding_case.executor_user_id
  ) then
    perform app_private.control_log_denial('control.case.independent_approval_required');
  end if;

  if (onboarding_case.tenant_kind = 'synthetic_demo' and (
      select configuration.environment_kind = 'production'
      from app_private.control_plane_configuration as configuration
      where configuration.singleton
    ))
    or (onboarding_case.tenant_kind = 'synthetic_test' and not (
      select configuration.environment_kind = 'disposable_test'
      from app_private.control_plane_configuration as configuration
      where configuration.singleton
    )) then
    perform app_private.control_log_denial('control.tenant.execution_environment_disallowed');
  end if;

  insert into public.organizations (
    id,
    external_key,
    display_name,
    lifecycle_status,
    tenant_kind
  ) values (
    new_organization_id,
    onboarding_case.organization_external_key,
    onboarding_case.organization_display_name,
    'onboarding',
    onboarding_case.tenant_kind
  );

  insert into public.organization_onboardings (
    id,
    organization_id,
    external_key,
    source_kind,
    source_reference,
    asserted_on,
    confirmation_status
  ) values (
    new_onboarding_id,
    new_organization_id,
    'control:' || replace(onboarding_case.id::text, '-', ''),
    'approved_import',
    onboarding_case.source_reference,
    onboarding_case.asserted_on,
    'pending_customer_confirmation'
  );

  insert into public.properties (
    id,
    organization_id,
    onboarding_id,
    external_key,
    display_name,
    city,
    country_code,
    timezone_name,
    declared_unit_count,
    lifecycle_status
  ) values (
    new_property_id,
    new_organization_id,
    new_onboarding_id,
    onboarding_case.property_external_key,
    onboarding_case.property_display_name,
    onboarding_case.city,
    onboarding_case.country_code,
    onboarding_case.timezone_name,
    onboarding_case.declared_unit_count,
    'onboarding'
  );

  insert into public.unit_categories (
    organization_id,
    property_id,
    onboarding_id,
    external_key,
    display_name,
    declared_unit_count,
    sort_order,
    lifecycle_status
  )
  select
    new_organization_id,
    new_property_id,
    new_onboarding_id,
    category.external_key,
    category.display_name,
    category.declared_unit_count,
    category.ordinal * 10,
    'active'
  from app_private.control_onboarding_category_declarations as category
  where category.case_id = onboarding_case.id
  order by category.ordinal;

  insert into public.organization_roles (
    id,
    organization_id,
    external_key,
    display_name,
    is_privileged,
    lifecycle_status
  ) values
    (owner_role_id, new_organization_id, 'owner', 'Owner', true, 'active'),
    (receptionist_role_id, new_organization_id, 'receptionist', 'Receptionist', false, 'active');

  insert into public.organization_role_permissions (
    organization_id,
    role_id,
    permission_key
  ) values
    (new_organization_id, owner_role_id, 'organization.read'),
    (new_organization_id, owner_role_id, 'organization.onboarding.read'),
    (new_organization_id, owner_role_id, 'property.read'),
    (new_organization_id, owner_role_id, 'inventory.read'),
    (new_organization_id, owner_role_id, 'membership.read'),
    (new_organization_id, owner_role_id, 'membership.reception.manage'),
    (new_organization_id, receptionist_role_id, 'organization.read'),
    (new_organization_id, receptionist_role_id, 'organization.onboarding.read'),
    (new_organization_id, receptionist_role_id, 'property.read'),
    (new_organization_id, receptionist_role_id, 'inventory.read');

  insert into app_private.initial_owner_capabilities (
    organization_id,
    property_id,
    capability_status
  ) values (
    new_organization_id,
    new_property_id,
    'dormant'
  );

  update app_private.control_onboarding_cases
  set case_state = 'shell_created',
      version = version + 1,
      organization_id = new_organization_id,
      onboarding_id = new_onboarding_id,
      property_id = new_property_id
  where id = onboarding_case.id
  returning * into strict onboarding_case;

  response_payload := jsonb_build_object(
    'case_id', onboarding_case.id,
    'case_state', onboarding_case.case_state,
    'case_version', onboarding_case.version,
    'organization_id', onboarding_case.organization_id,
    'property_id', onboarding_case.property_id
  );

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.tenant_shell.execute',
    'succeeded',
    request_identifier,
    execution_reason_code,
    onboarding_case.version,
    onboarding_case.payload_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.tenant_shell.execute',
    actor_user_id,
    command_context.input_digest,
    null,
    'succeeded',
    response_payload
  );

  return query select
    onboarding_case.id,
    onboarding_case.case_state,
    onboarding_case.version,
    onboarding_case.organization_id,
    onboarding_case.property_id;
end;
$$;

create or replace function public.control_request_initial_owner_authorization(
  target_case_id uuid,
  expected_case_version integer,
  intended_owner_email text,
  authorization_reason_code text,
  request_identifier uuid
)
returns table (
  authorization_request_id uuid,
  authorization_status text,
  case_version integer
)
language plpgsql
volatile
security definer
set search_path = ''
set log_min_error_statement = 'panic'
set log_error_verbosity = 'terse'
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  normalized_email text;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
  new_authorization app_private.control_owner_authorization_requests%rowtype;
begin
  actor_user_id := app_private.control_require_operator('requester', true);

  if target_case_id is null
    or expected_case_version is null
    or request_identifier is null
    or authorization_reason_code <> 'verified_initial_owner_request' then
    raise exception using errcode = '22023', message = 'A verified initial-owner request is required';
  end if;

  normalized_email := app_private.normalize_access_email(intended_owner_email);

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.initial_owner.request',
    'case_id', target_case_id,
    'expected_case_version', expected_case_version,
    'reason_code', authorization_reason_code,
    'has_recipient', true
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.initial_owner.request',
    actor_user_id,
    canonical_input,
    normalized_email
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'authorization_request_id')::uuid,
      command_context.prior_response ->> 'authorization_status',
      (command_context.prior_response ->> 'case_version')::integer;
    return;
  end if;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = target_case_id
  for update;

  if onboarding_case.created_by_user_id <> actor_user_id then
    perform app_private.control_log_denial('control.initial_owner.requester_assignment_required');
  end if;

  if onboarding_case.version <> expected_case_version then
    raise exception using errcode = '40001', message = 'Onboarding case version is stale';
  end if;

  if onboarding_case.case_state <> 'shell_created'
    or onboarding_case.tenant_kind <> 'customer' then
    raise exception using errcode = '55000', message = 'Initial-owner authorization requires a customer shell';
  end if;

  if exists (
    select 1
    from app_private.control_owner_authorization_requests as owner_request
    where owner_request.case_id = onboarding_case.id
      and owner_request.authorization_status in ('review_pending', 'approved')
  ) then
    raise exception using errcode = '55000', message = 'A live initial-owner authorization review already exists';
  end if;

  insert into app_private.control_owner_authorization_requests (
    case_id,
    requested_by_user_id,
    reviewer_user_id,
    executor_user_id,
    requested_case_version,
    recipient_email,
    recipient_email_fingerprint,
    recipient_verifier,
    reason_code,
    review_deadline_at,
    created_request_id
  ) values (
    onboarding_case.id,
    actor_user_id,
    onboarding_case.reviewer_user_id,
    onboarding_case.executor_user_id,
    onboarding_case.version,
    normalized_email,
    app_private.access_email_fingerprint(normalized_email),
    command_context.recipient_verifier,
    authorization_reason_code,
    statement_timestamp() + interval '24 hours',
    request_identifier
  )
  returning * into strict new_authorization;

  update app_private.control_onboarding_cases
  set case_state = 'owner_authorization_review_pending',
      version = version + 1
  where id = onboarding_case.id
  returning * into strict onboarding_case;

  response_payload := jsonb_build_object(
    'authorization_request_id', new_authorization.id,
    'authorization_status', new_authorization.authorization_status,
    'case_version', onboarding_case.version
  );

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.initial_owner.request',
    'succeeded',
    request_identifier,
    authorization_reason_code,
    onboarding_case.version,
    command_context.input_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.initial_owner.request',
    actor_user_id,
    command_context.input_digest,
    command_context.recipient_verifier,
    'succeeded',
    response_payload
  );

  return query select new_authorization.id, new_authorization.authorization_status, onboarding_case.version;
exception
  when others then
    if sqlstate <> '42501' then
      raise log 'AVENIX_CONTROL_SENSITIVE_RPC_FAILURE command=control.initial_owner.request sqlstate=%', sqlstate;
    end if;
    raise;
end;
$$;

create or replace function public.control_review_initial_owner_authorization(
  target_authorization_request_id uuid,
  expected_case_version integer,
  verified_owner_email text,
  review_decision text,
  review_reason_code text,
  request_identifier uuid
)
returns table (
  authorization_request_id uuid,
  authorization_status text,
  case_version integer
)
language plpgsql
volatile
security definer
set search_path = ''
set log_min_error_statement = 'panic'
set log_error_verbosity = 'terse'
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  normalized_email text;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  owner_request app_private.control_owner_authorization_requests%rowtype;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
  approval_digest bytea;
begin
  actor_user_id := app_private.control_require_operator('reviewer', true);

  if target_authorization_request_id is null
    or expected_case_version is null
    or request_identifier is null
    or review_decision not in ('approve', 'return')
    or review_reason_code <> (case review_decision
      when 'approve' then 'verified_recipient_approved'
      when 'return' then 'recipient_correction_required'
    end) then
    raise exception using errcode = '22023', message = 'A fixed recipient review decision is required';
  end if;

  normalized_email := app_private.normalize_access_email(verified_owner_email);

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.initial_owner.review',
    'authorization_request_id', target_authorization_request_id,
    'expected_case_version', expected_case_version,
    'decision', review_decision,
    'reason_code', review_reason_code,
    'has_recipient', true
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.initial_owner.review',
    actor_user_id,
    canonical_input,
    normalized_email
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'authorization_request_id')::uuid,
      command_context.prior_response ->> 'authorization_status',
      (command_context.prior_response ->> 'case_version')::integer;
    return;
  end if;

  select candidate.* into strict owner_request
  from app_private.control_owner_authorization_requests as candidate
  where candidate.id = target_authorization_request_id
  for update;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = owner_request.case_id
  for update;

  if onboarding_case.reviewer_user_id <> actor_user_id
    or owner_request.reviewer_user_id <> actor_user_id
    or actor_user_id in (owner_request.requested_by_user_id, owner_request.executor_user_id) then
    perform app_private.control_log_denial('control.initial_owner.reviewer_assignment_required');
  end if;

  if onboarding_case.version <> expected_case_version then
    raise exception using errcode = '40001', message = 'Onboarding case version is stale';
  end if;

  if onboarding_case.case_state <> 'owner_authorization_review_pending'
    or owner_request.authorization_status <> 'review_pending' then
    raise exception using errcode = '55000', message = 'Only a pending owner authorization may be reviewed';
  end if;

  if owner_request.review_deadline_at <= statement_timestamp() then
    update app_private.control_owner_authorization_requests
    set authorization_status = 'expired',
        recipient_email = null,
        recipient_email_fingerprint = null,
        recipient_verifier = null
    where id = owner_request.id
    returning * into strict owner_request;

    update app_private.control_onboarding_cases
    set case_state = 'shell_created',
        version = version + 1
    where id = onboarding_case.id
    returning * into strict onboarding_case;

    response_payload := jsonb_build_object(
      'authorization_request_id', owner_request.id,
      'authorization_status', owner_request.authorization_status,
      'case_version', onboarding_case.version
    );

    perform app_private.control_write_audit(
      actor_user_id,
      onboarding_case.id,
      'control.initial_owner.review',
      'denied',
      request_identifier,
      'initial_owner.review_expired',
      onboarding_case.version,
      command_context.input_digest
    );

    perform app_private.control_complete_command(
      request_identifier,
      'control.initial_owner.review',
      actor_user_id,
      command_context.input_digest,
      command_context.recipient_verifier,
      'denied',
      response_payload
    );

    return query select owner_request.id, owner_request.authorization_status, onboarding_case.version;
    return;
  end if;

  if extensions.crypt(
      app_private.access_email_verifier_input(normalized_email),
      owner_request.recipient_verifier
    ) <> owner_request.recipient_verifier
    or app_private.access_email_fingerprint(normalized_email)
      <> owner_request.recipient_email_fingerprint then
    perform app_private.control_log_denial('control.initial_owner.recipient_mismatch');
  end if;

  approval_digest := app_private.control_input_digest(jsonb_build_object(
    'schema_version', 1,
    'authorization_request_id', owner_request.id,
    'case_id', onboarding_case.id,
    'case_payload_digest', pg_catalog.encode(onboarding_case.payload_digest, 'hex'),
    'requested_case_version', owner_request.requested_case_version
  ));

  insert into app_private.control_case_approvals (
    case_id,
    approval_kind,
    decision,
    decided_by_user_id,
    reviewed_case_version,
    approved_payload_digest,
    reason_code,
    request_id
  ) values (
    onboarding_case.id,
    'initial_owner_authorize',
    case review_decision when 'approve' then 'approved' else 'returned' end,
    actor_user_id,
    onboarding_case.version,
    approval_digest,
    review_reason_code,
    request_identifier
  );

  if review_decision = 'approve' then
    update app_private.control_owner_authorization_requests
    set authorization_status = 'approved',
        reviewed_by_user_id = actor_user_id,
        reviewed_at = statement_timestamp(),
        approval_expires_at = statement_timestamp() + interval '15 minutes'
    where id = owner_request.id
    returning * into strict owner_request;

    update app_private.control_onboarding_cases
    set case_state = 'owner_authorization_approved',
        version = version + 1
    where id = onboarding_case.id
    returning * into strict onboarding_case;
  else
    update app_private.control_owner_authorization_requests
    set authorization_status = 'denied',
        recipient_email = null,
        recipient_email_fingerprint = null,
        recipient_verifier = null,
        reviewed_by_user_id = actor_user_id,
        reviewed_at = statement_timestamp()
    where id = owner_request.id
    returning * into strict owner_request;

    update app_private.control_onboarding_cases
    set case_state = 'shell_created',
        version = version + 1
    where id = onboarding_case.id
    returning * into strict onboarding_case;
  end if;

  response_payload := jsonb_build_object(
    'authorization_request_id', owner_request.id,
    'authorization_status', owner_request.authorization_status,
    'case_version', onboarding_case.version
  );

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.initial_owner.review',
    'succeeded',
    request_identifier,
    review_reason_code,
    onboarding_case.version,
    approval_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.initial_owner.review',
    actor_user_id,
    command_context.input_digest,
    command_context.recipient_verifier,
    'succeeded',
    response_payload
  );

  return query select owner_request.id, owner_request.authorization_status, onboarding_case.version;
exception
  when others then
    if sqlstate <> '42501' then
      raise log 'AVENIX_CONTROL_SENSITIVE_RPC_FAILURE command=control.initial_owner.review sqlstate=%', sqlstate;
    end if;
    raise;
end;
$$;

create or replace function public.control_execute_initial_owner_authorization(
  target_authorization_request_id uuid,
  expected_case_version integer,
  execution_reason_code text,
  request_identifier uuid
)
returns table (
  authorization_request_id uuid,
  request_id uuid,
  request_status text
)
language plpgsql
volatile
security definer
set search_path = ''
set log_min_error_statement = 'panic'
set log_error_verbosity = 'terse'
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  owner_request app_private.control_owner_authorization_requests%rowtype;
  capability app_private.initial_owner_capabilities%rowtype;
  owner_role_id uuid;
  new_invitation app_private.access_invitations%rowtype;
  approval_digest bytea;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
  denied_reason text;
  reviewer_principal app_private.control_operator_principals%rowtype;
  reviewer_authority_checked_at timestamptz;
begin
  actor_user_id := app_private.control_require_operator('executor', true);

  if target_authorization_request_id is null
    or expected_case_version is null
    or request_identifier is null
    or execution_reason_code <> 'approved_initial_owner_execution' then
    raise exception using errcode = '22023', message = 'Approved initial-owner execution inputs are required';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.initial_owner.execute',
    'authorization_request_id', target_authorization_request_id,
    'expected_case_version', expected_case_version,
    'reason_code', execution_reason_code
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.initial_owner.execute',
    actor_user_id,
    canonical_input,
    null
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'authorization_request_id')::uuid,
      (command_context.prior_response ->> 'request_id')::uuid,
      command_context.prior_response ->> 'request_status';
    return;
  end if;

  select candidate.* into strict owner_request
  from app_private.control_owner_authorization_requests as candidate
  where candidate.id = target_authorization_request_id
  for update;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = owner_request.case_id
  for update;

  if onboarding_case.executor_user_id <> actor_user_id
    or owner_request.executor_user_id <> actor_user_id
    or actor_user_id in (owner_request.requested_by_user_id, owner_request.reviewer_user_id) then
    perform app_private.control_log_denial('control.initial_owner.executor_assignment_required');
  end if;

  if onboarding_case.version <> expected_case_version then
    raise exception using errcode = '40001', message = 'Onboarding case version is stale';
  end if;

  if onboarding_case.case_state <> 'owner_authorization_approved'
    or onboarding_case.tenant_kind <> 'customer'
    or owner_request.authorization_status <> 'approved' then
    raise exception using errcode = '55000', message = 'Only an approved customer owner authorization may execute';
  end if;

  -- Lock the approving reviewer's authority row before evaluating it. The
  -- wall-clock check happens after any row-lock wait, so an approval cannot be
  -- executed on the strength of a reviewer whose authorization expired while
  -- the executor was waiting. A concurrent suspension/revocation either wins
  -- before this lock (and execution fails) or waits until issuance commits.
  select reviewer_candidate.*
    into reviewer_principal
  from app_private.control_operator_principals as reviewer_candidate
  where reviewer_candidate.user_id = owner_request.reviewer_user_id
  for share;
  reviewer_authority_checked_at := clock_timestamp();

  if not found
    or reviewer_principal.operator_role <> 'reviewer'
    or reviewer_principal.principal_status <> 'active'
    or reviewer_principal.active_from > reviewer_authority_checked_at
    or reviewer_principal.expires_at <= reviewer_authority_checked_at
    or exists (
    select 1
    from public.organization_memberships as membership
    where membership.user_id = owner_request.reviewer_user_id
  ) then
    perform app_private.control_log_denial(
      'control.initial_owner.reviewer_authority_required'
    );
  end if;

  approval_digest := app_private.control_input_digest(jsonb_build_object(
    'schema_version', 1,
    'authorization_request_id', owner_request.id,
    'case_id', onboarding_case.id,
    'case_payload_digest', pg_catalog.encode(onboarding_case.payload_digest, 'hex'),
    'requested_case_version', owner_request.requested_case_version
  ));

  if not exists (
    select 1
    from app_private.control_case_approvals as approval
    where approval.case_id = onboarding_case.id
      and approval.approval_kind = 'initial_owner_authorize'
      and approval.decision = 'approved'
      and approval.decided_by_user_id = owner_request.reviewer_user_id
      and approval.approved_payload_digest = approval_digest
  ) then
    perform app_private.control_log_denial('control.initial_owner.independent_approval_required');
  end if;

  if owner_request.approval_expires_at <= statement_timestamp() then
    denied_reason := 'initial_owner.approval_expired';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      pg_catalog.encode(owner_request.recipient_email_fingerprint, 'hex'),
      2026082003
    )
  );

  if denied_reason is null and exists (
    select 1
    from public.organization_memberships as membership
    join auth.users as existing_user
      on existing_user.id = membership.user_id
    where lower(btrim(existing_user.email)) = owner_request.recipient_email
  ) then
    denied_reason := 'initial_owner.identity_history_unavailable';
  end if;

  if denied_reason is null and exists (
    select 1
    from app_private.access_invitations as invitation
    where invitation.recipient_email_fingerprint = owner_request.recipient_email_fingerprint
      and invitation.invitation_status = 'pending'
  ) then
    denied_reason := 'initial_owner.pending_authorization_unavailable';
  end if;

  select capability_row.* into strict capability
  from app_private.initial_owner_capabilities as capability_row
  where capability_row.organization_id = onboarding_case.organization_id
    and capability_row.property_id = onboarding_case.property_id
  for update;

  if denied_reason is null and capability.capability_status <> 'dormant' then
    denied_reason := 'initial_owner.capability_unavailable';
  end if;

  if denied_reason is null and exists (
    select 1
    from public.organization_memberships as membership
    join public.organization_roles as role
      on role.organization_id = membership.organization_id
     and role.id = membership.role_id
    where membership.organization_id = onboarding_case.organization_id
      and role.external_key = 'owner'
  ) then
    denied_reason := 'initial_owner.owner_already_exists';
  end if;

  response_payload := jsonb_build_object(
    'authorization_request_id', owner_request.id,
    'request_id', request_identifier,
    'request_status', 'received'
  );

  if denied_reason is null then
    select role.id into strict owner_role_id
    from public.organization_roles as role
    where role.organization_id = onboarding_case.organization_id
      and role.external_key = 'owner'
      and role.is_privileged
      and role.lifecycle_status = 'active';

    begin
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
        onboarding_case.organization_id,
        onboarding_case.property_id,
        owner_role_id,
        'initial_owner',
        owner_request.recipient_email,
        owner_request.recipient_email_fingerprint,
        'bootstrap',
        request_identifier,
        statement_timestamp() + interval '30 minutes'
      )
      returning * into strict new_invitation;
    exception
      when sqlstate 'P7501' then
        denied_reason := 'initial_owner.issuance_quota_exhausted';
        update app_private.control_initial_owner_issuance_counters
        set denied_count = least(denied_count + 1, 100000),
            updated_at = statement_timestamp()
        where organization_id = onboarding_case.organization_id
          and property_id = onboarding_case.property_id;
    end;
  end if;

  if denied_reason is not null then
    update app_private.control_owner_authorization_requests
    set authorization_status = 'denied',
        recipient_email = null,
        recipient_email_fingerprint = null,
        recipient_verifier = null
    where id = owner_request.id;

    update app_private.control_onboarding_cases
    set case_state = 'shell_created',
        version = version + 1
    where id = onboarding_case.id
    returning * into strict onboarding_case;

    perform app_private.control_write_audit(
      actor_user_id,
      onboarding_case.id,
      'control.initial_owner.execute',
      'denied',
      request_identifier,
      denied_reason,
      onboarding_case.version,
      approval_digest
    );

    perform app_private.control_complete_command(
      request_identifier,
      'control.initial_owner.execute',
      actor_user_id,
      command_context.input_digest,
      null,
      'denied',
      response_payload
    );

    return query select owner_request.id, request_identifier, 'received'::text;
    return;
  end if;

  update app_private.initial_owner_capabilities
  set capability_status = 'invitation_issued',
      authorized_at = statement_timestamp(),
      authorization_expires_at = new_invitation.expires_at,
      authorized_email_fingerprint = new_invitation.recipient_email_fingerprint,
      invitation_id = new_invitation.id,
      authorization_request_id = request_identifier
  where organization_id = onboarding_case.organization_id
    and property_id = onboarding_case.property_id
    and capability_status = 'dormant';

  if not found then
    raise exception using errcode = '40001', message = 'Initial-owner capability changed concurrently';
  end if;

  update app_private.control_owner_authorization_requests
  set authorization_status = 'executed',
      recipient_email = null,
      recipient_email_fingerprint = null,
      recipient_verifier = null,
      executed_at = statement_timestamp(),
      invitation_id = new_invitation.id
  where id = owner_request.id
  returning * into strict owner_request;

  update app_private.control_onboarding_cases
  set case_state = 'owner_invitation_pending',
      version = version + 1
  where id = onboarding_case.id
  returning * into strict onboarding_case;

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.initial_owner.execute',
    'succeeded',
    request_identifier,
    execution_reason_code,
    onboarding_case.version,
    approval_digest
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.initial_owner.execute',
    actor_user_id,
    command_context.input_digest,
    null,
    'succeeded',
    response_payload
  );

  return query select owner_request.id, request_identifier, 'received'::text;
exception
  when others then
    if sqlstate <> '42501' then
      raise log 'AVENIX_CONTROL_SENSITIVE_RPC_FAILURE command=control.initial_owner.execute sqlstate=%', sqlstate;
    end if;
    raise;
end;
$$;

create or replace function public.control_sweep_expired_owner_authorizations(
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
#variable_conflict error
declare
  input_digest bytea := app_private.control_input_digest(jsonb_build_object(
    'schema_version', 1,
    'command', 'control.initial_owner.expiry.sweep'
  ));
  prior_receipt app_private.control_maintenance_receipts%rowtype;
  target record;
  owner_request app_private.control_owner_authorization_requests%rowtype;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  expiry_reason text;
  response_payload jsonb;
begin
  -- Production requires an approved scheduler to call this RPC with a fresh
  -- UUID on every run. Installing the function does not configure a schedule.
  if coalesce((select auth.role()), '') <> 'service_role' then
    perform app_private.control_log_denial('control.maintenance.service_role_required');
  end if;

  if request_identifier is null then
    raise exception using errcode = '22023', message = 'A maintenance request identifier is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082402)
  );

  select receipt.*
    into prior_receipt
  from app_private.control_maintenance_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.command_name <> 'control.initial_owner.expiry.sweep'
      or prior_receipt.input_digest <> input_digest then
      raise exception using
        errcode = '22000',
        message = 'Maintenance request identifier conflicts with prior input';
    end if;

    return query select
      (prior_receipt.response ->> 'request_id')::uuid,
      prior_receipt.response ->> 'request_status';
    return;
  end if;

  for target in
    select candidate.id
    from app_private.control_owner_authorization_requests as candidate
    where (
      candidate.authorization_status = 'review_pending'
      and candidate.review_deadline_at <= statement_timestamp()
    ) or (
      candidate.authorization_status = 'approved'
      and candidate.approval_expires_at <= statement_timestamp()
    )
    order by candidate.requested_at, candidate.id
  loop
    select candidate.*
      into strict owner_request
    from app_private.control_owner_authorization_requests as candidate
    where candidate.id = target.id
    for update;

    if owner_request.authorization_status = 'review_pending'
      and owner_request.review_deadline_at <= statement_timestamp() then
      expiry_reason := 'initial_owner.review_expired';
    elsif owner_request.authorization_status = 'approved'
      and owner_request.approval_expires_at <= statement_timestamp() then
      expiry_reason := 'initial_owner.approval_expired';
    else
      continue;
    end if;

    select candidate.*
      into strict onboarding_case
    from app_private.control_onboarding_cases as candidate
    where candidate.id = owner_request.case_id
    for update;

    if onboarding_case.case_state <> (
      case expiry_reason
        when 'initial_owner.review_expired' then 'owner_authorization_review_pending'
        else 'owner_authorization_approved'
      end
    ) then
      raise exception using
        errcode = '23514',
        message = 'Expired owner authorization and onboarding case are inconsistent';
    end if;

    update app_private.control_owner_authorization_requests
    set authorization_status = 'expired',
        recipient_email = null,
        recipient_email_fingerprint = null,
        recipient_verifier = null
    where id = owner_request.id;

    update app_private.control_onboarding_cases
    set case_state = 'shell_created',
        version = version + 1
    where id = onboarding_case.id
    returning * into strict onboarding_case;

    insert into app_private.control_system_events (
      actor_kind,
      case_id,
      action,
      outcome,
      request_id,
      reason_code,
      case_version,
      payload_digest
    ) values (
      'trusted_maintenance',
      onboarding_case.id,
      'control.initial_owner.authorization.expired',
      'succeeded',
      request_identifier,
      expiry_reason,
      onboarding_case.version,
      onboarding_case.payload_digest
    );
  end loop;

  response_payload := jsonb_build_object(
    'request_id', request_identifier,
    'request_status', 'received'
  );

  insert into app_private.control_maintenance_receipts (
    request_id,
    command_name,
    input_digest,
    outcome,
    response
  ) values (
    request_identifier,
    'control.initial_owner.expiry.sweep',
    input_digest,
    'succeeded',
    response_payload
  );

  return query select request_identifier, 'received'::text;
end;
$$;

create or replace function public.control_evaluate_onboarding_readiness(
  target_case_id uuid,
  request_identifier uuid
)
returns table (
  case_id uuid,
  ready_for_activation boolean,
  blocker_codes text[],
  case_version integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  onboarding_case app_private.control_onboarding_cases%rowtype;
  blockers text[] := array[]::text[];
begin
  actor_user_id := app_private.control_require_operator(null, false);

  if target_case_id is null
    or request_identifier is null
    or not app_private.control_case_is_assigned(actor_user_id, target_case_id) then
    perform app_private.control_log_denial('control.case.assignment_required');
  end if;

  select candidate.* into strict onboarding_case
  from app_private.control_onboarding_cases as candidate
  where candidate.id = target_case_id;

  if onboarding_case.tenant_kind <> 'customer' then
    blockers := array_append(blockers, 'tenant_kind_not_customer');
  end if;

  if onboarding_case.organization_id is null or onboarding_case.property_id is null then
    blockers := array_append(blockers, 'tenant_shell_not_created');
  else
    if not exists (
      select 1
      from app_private.initial_owner_capabilities as capability
      where capability.organization_id = onboarding_case.organization_id
        and capability.property_id = onboarding_case.property_id
        and capability.capability_status = 'activated'
        and capability.activated_user_id is not null
    ) then
      blockers := array_append(blockers, 'initial_owner_not_claimed');
    end if;

    if not exists (
      select 1
      from public.organization_onboardings as assertion
      where assertion.organization_id = onboarding_case.organization_id
        and assertion.id = onboarding_case.onboarding_id
        and assertion.confirmation_status = 'confirmed_by_customer'
        and assertion.confirmed_by_user_id is not null
        and assertion.confirmed_at is not null
    ) then
      blockers := array_append(blockers, 'assertions_not_customer_confirmed');
    end if;

    if onboarding_case.timezone_name is null
      or not exists (
        select 1
        from pg_catalog.pg_timezone_names as timezone
        where timezone.name = onboarding_case.timezone_name
      ) then
      blockers := array_append(blockers, 'timezone_not_confirmed');
    end if;

    if (
      select coalesce(sum(category.declared_unit_count), 0)
      from public.unit_categories as category
      where category.organization_id = onboarding_case.organization_id
        and category.property_id = onboarding_case.property_id
        and category.lifecycle_status = 'active'
    ) <> onboarding_case.declared_unit_count then
      blockers := array_append(blockers, 'category_total_mismatch');
    end if;

    if (
      select count(*)
      from public.units as unit
      where unit.organization_id = onboarding_case.organization_id
        and unit.property_id = onboarding_case.property_id
        and unit.lifecycle_status in ('active', 'out_of_service')
    ) <> onboarding_case.declared_unit_count
      or exists (
        select 1
        from public.unit_categories as category
        left join public.units as unit
          on unit.organization_id = category.organization_id
         and unit.property_id = category.property_id
         and unit.unit_category_id = category.id
         and unit.lifecycle_status in ('active', 'out_of_service')
        where category.organization_id = onboarding_case.organization_id
          and category.property_id = onboarding_case.property_id
          and category.lifecycle_status = 'active'
        group by category.id, category.declared_unit_count
        having count(unit.id) <> category.declared_unit_count
      ) then
      blockers := array_append(blockers, 'exact_inventory_not_reconciled');
    end if;
  end if;

  -- No command in this reduced slice records external admission evidence.
  -- Keeping this blocker unconditional prevents an operator from interpreting
  -- database configuration as production/legal approval.
  blockers := array_append(blockers, 'external_admission_evidence_not_implemented');

  perform app_private.control_write_audit(
    actor_user_id,
    onboarding_case.id,
    'control.onboarding.readiness.evaluate',
    'succeeded',
    request_identifier,
    'readiness_evaluated',
    onboarding_case.version,
    onboarding_case.payload_digest
  );

  return query select onboarding_case.id, false, blockers, onboarding_case.version;
end;
$$;

create or replace function public.control_rotate_demo_generation(
  target_demo_slot_id uuid,
  expected_generation_id uuid,
  reset_reason_code text,
  request_identifier uuid
)
returns table (
  request_id uuid,
  reset_status text,
  blocker_code text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  actor_user_id uuid;
  command_context record;
  canonical_input jsonb;
  response_payload jsonb;
begin
  actor_user_id := app_private.control_require_operator('executor', true);

  if target_demo_slot_id is null
    or expected_generation_id is null
    or request_identifier is null
    or reset_reason_code <> 'scheduled_synthetic_reset' then
    raise exception using errcode = '22023', message = 'Exact demo slot, generation, request, and fixed reason are required';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.demo_generation.rotate',
    'demo_slot_id', target_demo_slot_id,
    'expected_generation_id', expected_generation_id,
    'reason_code', reset_reason_code
  );

  select * into strict command_context
  from app_private.control_begin_command(
    request_identifier,
    'control.demo_generation.rotate',
    actor_user_id,
    canonical_input,
    null
  );

  if command_context.is_replay then
    return query select
      (command_context.prior_response ->> 'request_id')::uuid,
      command_context.prior_response ->> 'reset_status',
      command_context.prior_response ->> 'blocker_code';
    return;
  end if;

  response_payload := jsonb_build_object(
    'request_id', request_identifier,
    'reset_status', 'blocked',
    'blocker_code', 'demo_reset_not_implemented'
  );

  perform app_private.control_write_audit(
    actor_user_id,
    null,
    'control.demo_generation.rotate',
    'denied',
    request_identifier,
    'demo_reset_not_implemented'
  );

  perform app_private.control_complete_command(
    request_identifier,
    'control.demo_generation.rotate',
    actor_user_id,
    command_context.input_digest,
    null,
    'denied',
    response_payload
  );

  return query select request_identifier, 'blocked'::text, 'demo_reset_not_implemented'::text;
end;
$$;

alter function public.control_operator_context() owner to postgres;
alter function public.control_list_onboarding_cases(uuid, text, integer) owner to postgres;
alter function public.control_list_assignable_operators(uuid) owner to postgres;
alter function public.control_get_onboarding_case(uuid, uuid) owner to postgres;
alter function public.control_create_onboarding_draft(
  uuid, text, text, text, text, text, text, text, text, integer,
  jsonb, text, date, uuid, uuid
) owner to postgres;
alter function public.control_submit_onboarding_case(uuid, integer, text, uuid) owner to postgres;
alter function public.control_review_onboarding_case(uuid, integer, text, text, uuid) owner to postgres;
alter function public.control_execute_tenant_shell(uuid, integer, text, uuid) owner to postgres;
alter function public.control_request_initial_owner_authorization(uuid, integer, text, text, uuid)
  owner to postgres;
alter function public.control_review_initial_owner_authorization(
  uuid, integer, text, text, text, uuid
) owner to postgres;
alter function public.control_execute_initial_owner_authorization(uuid, integer, text, uuid)
  owner to postgres;
alter function public.control_sweep_expired_owner_authorizations(uuid) owner to postgres;
alter function public.control_evaluate_onboarding_readiness(uuid, uuid) owner to postgres;
alter function public.control_rotate_demo_generation(uuid, uuid, text, uuid) owner to postgres;

revoke all on function public.control_operator_context()
  from public, anon, authenticated, service_role;
revoke all on function public.control_list_onboarding_cases(uuid, text, integer)
  from public, anon, authenticated, service_role;
revoke all on function public.control_list_assignable_operators(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_get_onboarding_case(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_create_onboarding_draft(
  uuid, text, text, text, text, text, text, text, text, integer,
  jsonb, text, date, uuid, uuid
) from public, anon, authenticated, service_role;
revoke all on function public.control_submit_onboarding_case(uuid, integer, text, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_review_onboarding_case(uuid, integer, text, text, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_execute_tenant_shell(uuid, integer, text, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_request_initial_owner_authorization(uuid, integer, text, text, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_review_initial_owner_authorization(
  uuid, integer, text, text, text, uuid
) from public, anon, authenticated, service_role;
revoke all on function public.control_execute_initial_owner_authorization(uuid, integer, text, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_sweep_expired_owner_authorizations(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_evaluate_onboarding_readiness(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.control_rotate_demo_generation(uuid, uuid, text, uuid)
  from public, anon, authenticated, service_role;

grant execute on function public.control_operator_context() to authenticated;
grant execute on function public.control_list_onboarding_cases(uuid, text, integer)
  to authenticated;
grant execute on function public.control_list_assignable_operators(uuid)
  to authenticated;
grant execute on function public.control_get_onboarding_case(uuid, uuid)
  to authenticated;
grant execute on function public.control_create_onboarding_draft(
  uuid, text, text, text, text, text, text, text, text, integer,
  jsonb, text, date, uuid, uuid
) to authenticated;
grant execute on function public.control_submit_onboarding_case(uuid, integer, text, uuid)
  to authenticated;
grant execute on function public.control_review_onboarding_case(uuid, integer, text, text, uuid)
  to authenticated;
grant execute on function public.control_execute_tenant_shell(uuid, integer, text, uuid)
  to authenticated;
grant execute on function public.control_request_initial_owner_authorization(uuid, integer, text, text, uuid)
  to authenticated;
grant execute on function public.control_review_initial_owner_authorization(
  uuid, integer, text, text, text, uuid
) to authenticated;
grant execute on function public.control_execute_initial_owner_authorization(uuid, integer, text, uuid)
  to authenticated;
grant execute on function public.control_sweep_expired_owner_authorizations(uuid)
  to service_role;
grant execute on function public.control_evaluate_onboarding_readiness(uuid, uuid)
  to authenticated;
grant execute on function public.control_rotate_demo_generation(uuid, uuid, text, uuid)
  to authenticated;

-- Explicit absence is part of the reduced contract. No function named
-- control_activate_onboarding, support, impersonate, delete customer, or
-- arbitrary reset is introduced by this proposal.

commit;
