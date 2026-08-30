-- Generic founder-operated customer property onboarding.
--
-- This forward migration does not create a customer, Auth identity, invitation,
-- guest, reservation, payment, or operational record. It adds one narrowly
-- scoped, authenticated command for future property shells and generalizes the
-- initial-owner authorization to the selected eligible property.

begin;

do $preflight$
declare
  migration_role_bypasses_rls boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Generic property onboarding migration must run as postgres';
  end if;

  select rolbypassrls
    into strict migration_role_bypasses_rls
  from pg_catalog.pg_roles
  where rolname = current_user;

  if not migration_role_bypasses_rls then
    raise exception 'Migration owner must have BYPASSRLS';
  end if;

  if to_regclass('public.organizations') is null
    or to_regclass('public.organization_onboardings') is null
    or to_regclass('public.properties') is null
    or to_regclass('public.unit_categories') is null
    or to_regclass('public.organization_roles') is null
    or to_regclass('public.organization_role_permissions') is null
    or to_regclass('app_private.initial_owner_capabilities') is null
    or to_regclass('app_private.access_invitations') is null
    or to_regclass('app_private.control_platform_owners') is null
    or to_regclass('app_private.control_platform_audit_events') is null
    or to_regprocedure('app_private.is_active_control_platform_owner(uuid)') is null
    or to_regprocedure('app_private.is_aal2()') is null
    or to_regprocedure('app_private.has_recent_totp_step_up(integer)') is null
    or to_regprocedure('app_private.normalize_access_email(text)') is null
    or to_regprocedure('app_private.access_email_fingerprint(text)') is null
    or to_regprocedure('app_private.access_input_digest(text)') is null
    or to_regprocedure('app_private.expire_access_invitations(uuid,uuid)') is null
    or to_regprocedure('public.control_prepare_initial_owner_access(uuid,text,uuid)') is null then
    raise exception 'Founder control migrations 001 through 004 must be applied first';
  end if;

  if to_regclass('app_private.control_property_create_receipts') is not null
    or to_regclass('app_private.control_property_onboarding_release') is not null
    or to_regprocedure('public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)') is not null
    or to_regprocedure('app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)') is not null then
    raise exception 'Generic property onboarding objects already exist; reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

alter table public.organization_onboardings
  drop constraint organization_onboardings_source_kind_ck,
  add constraint organization_onboardings_source_kind_ck
  check (source_kind in (
    'project_lead_instruction',
    'customer_confirmation',
    'approved_import',
    'platform_recorded_customer_statement'
  ));

comment on constraint organization_onboardings_source_kind_ck
  on public.organization_onboardings is
  'Onboarding provenance is explicit. Platform-recorded customer statements remain pending until the customer confirms them.';

create table app_private.control_property_onboarding_release (
  singleton boolean primary key default true,
  property_creation_enabled boolean not null default false,
  allowed_city text not null default 'Ouarzazate',
  daily_creation_limit integer not null default 25,
  authority_reference text,
  enabled_at timestamptz,

  constraint control_property_onboarding_release_singleton_ck check (singleton),
  constraint control_property_onboarding_release_scope_ck
    check (allowed_city = 'Ouarzazate' and daily_creation_limit = 25),
  constraint control_property_onboarding_release_authority_ck
    check (
      (
        not property_creation_enabled
        and authority_reference is null
        and enabled_at is null
      )
      or (
        property_creation_enabled
        and authority_reference ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
        and enabled_at is not null
      )
    )
);

comment on table app_private.control_property_onboarding_release is
  'Database release gate for founder-operated property creation. Migration 005 installs the command disabled; a separately approved operation enables the fixed Ouarzazate scope.';

insert into app_private.control_property_onboarding_release (singleton)
values (true);

create trigger control_property_onboarding_release_no_delete
before delete on app_private.control_property_onboarding_release
for each row execute function app_private.prevent_audit_mutation();

create trigger control_property_onboarding_release_no_truncate
before truncate on app_private.control_property_onboarding_release
for each statement execute function app_private.prevent_audit_mutation();

alter table app_private.control_property_onboarding_release enable row level security;
alter table app_private.control_property_onboarding_release force row level security;
revoke all on table app_private.control_property_onboarding_release
  from public, anon, authenticated, service_role;

create table app_private.control_property_create_receipts (
  request_id uuid primary key,
  actor_user_id uuid not null,
  organization_id uuid not null unique,
  property_id uuid not null unique,
  input_digest bytea not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_property_create_receipts_actor_fk
    foreign key (actor_user_id)
    references app_private.control_platform_owners (user_id)
    on update restrict on delete restrict,
  constraint control_property_create_receipts_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict on delete restrict,
  constraint control_property_create_receipts_digest_ck
    check (octet_length(input_digest) = 32)
);

comment on table app_private.control_property_create_receipts is
  'Append-only idempotency receipts for atomic customer property-shell creation. No contact address or free-form note is stored.';

create trigger control_property_create_receipts_append_only
before update or delete on app_private.control_property_create_receipts
for each row execute function app_private.prevent_audit_mutation();

create trigger control_property_create_receipts_no_truncate
before truncate on app_private.control_property_create_receipts
for each statement execute function app_private.prevent_audit_mutation();

alter table app_private.control_property_create_receipts enable row level security;
alter table app_private.control_property_create_receipts force row level security;
revoke all on table app_private.control_property_create_receipts
  from public, anon, authenticated, service_role;

create or replace function public.control_create_property_shell(
  organization_name text,
  property_name text,
  property_city text,
  property_timezone_name text,
  evidence_reference text,
  evidence_asserted_on date,
  category_declarations jsonb,
  request_identifier uuid
)
returns table (
  request_id uuid,
  organization_id uuid,
  property_id uuid,
  result_status text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  command_actor_user_id uuid := (select auth.uid());
  normalized_organization_name text := pg_catalog.regexp_replace(
    btrim(organization_name), '[[:space:]]+', ' ', 'g'
  );
  normalized_property_name text := pg_catalog.regexp_replace(
    btrim(property_name), '[[:space:]]+', ' ', 'g'
  );
  normalized_city text := pg_catalog.regexp_replace(
    btrim(property_city), '[[:space:]]+', ' ', 'g'
  );
  normalized_timezone_name text := btrim(property_timezone_name);
  normalized_evidence_reference text := btrim(evidence_reference);
  normalized_categories jsonb;
  declared_total bigint;
  canonical_input jsonb;
  input_digest_value bytea;
  prior_receipt app_private.control_property_create_receipts%rowtype;
  release_setting app_private.control_property_onboarding_release%rowtype;
  new_organization_id uuid := gen_random_uuid();
  new_onboarding_id uuid := gen_random_uuid();
  new_property_id uuid := gen_random_uuid();
  owner_role_id uuid := gen_random_uuid();
  receptionist_role_id uuid := gen_random_uuid();
begin
  if organization_name is null
    or property_name is null
    or property_city is null
    or property_timezone_name is null
    or evidence_reference is null
    or category_declarations is null
    or request_identifier is null
    or evidence_asserted_on is null
    or evidence_asserted_on < date '2000-01-01'
    or evidence_asserted_on >
      (statement_timestamp() at time zone 'Africa/Casablanca')::date
    or jsonb_typeof(category_declarations) <> 'array'
    or jsonb_array_length(category_declarations) not between 1 and 20 then
    raise exception using errcode = '22023', message = 'Complete bounded property facts are required';
  end if;

  if not app_private.is_aal2()
    or not app_private.is_active_control_platform_owner(command_actor_user_id) then
    raise exception using errcode = '42501', message = 'Platform-owner AAL2 access is required';
  end if;

  select setting.*
    into strict release_setting
  from app_private.control_property_onboarding_release as setting
  where setting.singleton;

  if not release_setting.property_creation_enabled then
    raise exception using errcode = '55000', message = 'Property creation is not enabled for this release';
  end if;

  if char_length(normalized_organization_name) not between 1 and 160
    or normalized_organization_name ~ '[[:cntrl:]]'
    or char_length(normalized_property_name) not between 1 and 160
    or normalized_property_name ~ '[[:cntrl:]]'
    or char_length(normalized_city) not between 1 and 120
    or normalized_city ~ '[[:cntrl:]]'
    or normalized_city <> release_setting.allowed_city
    or normalized_timezone_name <> 'Africa/Casablanca'
    or normalized_evidence_reference !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{2,119}$'
    or normalized_evidence_reference <>
      pg_catalog.concat('operator-intake:', request_identifier::text)
    or not exists (
      select 1
      from pg_catalog.pg_timezone_names as timezone
      where timezone.name = normalized_timezone_name
    ) then
    raise exception using errcode = '22023', message = 'Normalized property facts are invalid';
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
          'display_name', pg_catalog.regexp_replace(
            btrim(category.display_name), '[[:space:]]+', ' ', 'g'
          ),
          'declared_unit_count', category.declared_unit_count
        ) order by category.ordinality
      ),
      sum(category.declared_unit_count)
      into strict normalized_categories, declared_total
    from rows from (
      jsonb_to_recordset(category_declarations) as (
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
  exception
    when invalid_text_representation or numeric_value_out_of_range then
      raise exception using errcode = '22023', message = 'Category declarations are invalid';
  end;

  if normalized_categories is null
    or declared_total is null
    or declared_total not between 1 and 10000
    or exists (
      select 1
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text,
        display_name text,
        declared_unit_count integer
      )
      where category.external_key is null
        or category.display_name is null
        or category.declared_unit_count is null
        or category.external_key !~ '^category-[0-9]{3}$'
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
    )
    or (
      select count(*)
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text,
        display_name text,
        declared_unit_count integer
      )
    ) <> (
      select count(distinct lower(category.display_name))
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text,
        display_name text,
        declared_unit_count integer
      )
    ) then
    raise exception using errcode = '22023', message = 'Category totals or identities are invalid';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.property_shell.create',
    'organization_name', normalized_organization_name,
    'property_name', normalized_property_name,
    'city', normalized_city,
    'country_code', 'MA',
    'timezone_name', normalized_timezone_name,
    'declared_unit_count', declared_total,
    'categories', normalized_categories,
    'source_reference', normalized_evidence_reference,
    'asserted_on', evidence_asserted_on
  );
  input_digest_value := extensions.digest(
    pg_catalog.convert_to(canonical_input::text, 'UTF8'),
    'sha256'
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(command_actor_user_id::text, 2026082704)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082705)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      lower(normalized_organization_name) || '|' ||
      lower(normalized_property_name) || '|' || lower(normalized_city),
      2026082706
    )
  );

  select receipt.*
    into prior_receipt
  from app_private.control_property_create_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.actor_user_id <> command_actor_user_id
      or prior_receipt.input_digest <> input_digest_value then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return query select
      request_identifier,
      prior_receipt.organization_id,
      prior_receipt.property_id,
      'existing'::text;
    return;
  end if;

  if (
    select count(*)
    from app_private.control_property_create_receipts as receipt
    where receipt.actor_user_id = command_actor_user_id
      and receipt.occurred_at >= statement_timestamp() - interval '24 hours'
  ) >= release_setting.daily_creation_limit then
    raise exception using errcode = '42901', message = 'The property creation limit has been reached';
  end if;

  if exists (
    select 1
    from public.organizations as organization
    join public.properties as property
      on property.organization_id = organization.id
    where lower(btrim(organization.display_name)) = lower(normalized_organization_name)
      and lower(btrim(property.display_name)) = lower(normalized_property_name)
      and lower(btrim(property.city)) = lower(normalized_city)
      and organization.lifecycle_status <> 'closed'
      and property.lifecycle_status <> 'closed'
  ) then
    raise exception using errcode = '23505', message = 'A matching property shell already exists';
  end if;

  insert into public.organizations (
    id, external_key, display_name, lifecycle_status
  ) values (
    new_organization_id,
    'customer-' || replace(new_organization_id::text, '-', ''),
    normalized_organization_name,
    'onboarding'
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
    'control-' || replace(new_onboarding_id::text, '-', ''),
    'platform_recorded_customer_statement',
    normalized_evidence_reference,
    evidence_asserted_on,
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
    'property-' || replace(new_property_id::text, '-', ''),
    normalized_property_name,
    normalized_city,
    'MA',
    normalized_timezone_name,
    declared_total::integer,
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
    category.ordinality::integer * 10,
    'active'
  from rows from (
    jsonb_to_recordset(normalized_categories) as (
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
    organization_id, property_id, capability_status
  ) values (
    new_organization_id, new_property_id, 'dormant'
  );

  insert into app_private.control_property_create_receipts (
    request_id,
    actor_user_id,
    organization_id,
    property_id,
    input_digest
  ) values (
    request_identifier,
    command_actor_user_id,
    new_organization_id,
    new_property_id,
    input_digest_value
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
    command_actor_user_id,
    new_organization_id,
    new_property_id,
    'control.property_shell.create',
    'succeeded',
    request_identifier,
    'verified.client_facts_recorded'
  );

  -- These existing constraint triggers are SECURITY INVOKER and need the
  -- trusted command owner's table-lock privileges. Fire them before the
  -- security-definer boundary returns instead of deferring them to commit
  -- under the browser role.
  set constraints
    public.properties_inventory_total_check,
    public.organization_onboardings_active_property_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  immediate;

  set constraints
    public.properties_inventory_total_check,
    public.organization_onboardings_active_property_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  deferred;

  return query select
    request_identifier,
    new_organization_id,
    new_property_id,
    'created'::text;
end;
$$;

alter function public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)
  owner to postgres;
revoke all on function public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_create_property_shell(text,text,text,text,text,date,jsonb,uuid)
  to authenticated;

create or replace function app_private.authorize_initial_owner_for_property(
  target_property_id uuid,
  candidate_email text,
  request_identifier uuid,
  authorizing_user_id uuid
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
#variable_conflict error
declare
  normalized_email text;
  email_fingerprint bytea;
  target_organization_id uuid;
  owner_role_id uuid;
  capability app_private.initial_owner_capabilities%rowtype;
  existing_invitation app_private.access_invitations%rowtype;
  new_invitation app_private.access_invitations%rowtype;
  capability_updated_count integer;
begin
  if current_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'Only the trusted command owner may authorize the initial owner';
  end if;

  if target_property_id is null
    or request_identifier is null
    or authorizing_user_id is null then
    raise exception using errcode = '22023', message = 'Property, request, and actor identifiers are required';
  end if;

  normalized_email := app_private.normalize_access_email(candidate_email);
  email_fingerprint := app_private.access_email_fingerprint(normalized_email);

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082707)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(target_property_id::text, 2026082708)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(pg_catalog.encode(email_fingerprint, 'hex'), 2026082003)
  );

  select invitation.*
    into existing_invitation
  from app_private.access_invitations as invitation
  where invitation.created_request_id = request_identifier;

  if found then
    if existing_invitation.invitation_kind <> 'initial_owner'
      or existing_invitation.property_id <> target_property_id
      or existing_invitation.recipient_email_fingerprint <> email_fingerprint then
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

    return query select
      existing_invitation.id,
      existing_invitation.invitation_status,
      existing_invitation.expires_at;
    return;
  end if;

  select organization.id, role.id
    into strict target_organization_id, owner_role_id
  from public.organizations as organization
  join public.properties as property
    on property.organization_id = organization.id
  join public.organization_roles as role
    on role.organization_id = organization.id
   and role.external_key = 'owner'
   and role.is_privileged
   and role.lifecycle_status = 'active'
  join app_private.initial_owner_capabilities as capability_row
    on capability_row.organization_id = organization.id
   and capability_row.property_id = property.id
  where property.id = target_property_id
    and organization.lifecycle_status in ('onboarding', 'active')
    and property.lifecycle_status in ('onboarding', 'active')
    and capability_row.capability_status in ('dormant', 'invitation_issued');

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
      and invitation.organization_id = target_organization_id
      and invitation.property_id = target_property_id
    for update;

    if existing_invitation.invitation_status = 'pending'
      and existing_invitation.expires_at > statement_timestamp() then
      if existing_invitation.created_request_id <> request_identifier then
        raise exception using
          errcode = '55000',
          message = 'A live initial-owner authorization already exists; reuse the original request identifier';
      end if;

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
    authorizing_user_id,
    'user',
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

alter function app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)
  owner to postgres;
revoke all on function app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)
  from public, anon, authenticated, service_role;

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
#variable_conflict error
declare
  command_actor_user_id uuid := (select auth.uid());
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

  if not app_private.is_active_control_platform_owner(command_actor_user_id)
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
  where auth_user.id = command_actor_user_id
    and auth_user.email is not null;

  if normalized_email = actor_email then
    raise exception using
      errcode = '22023',
      message = 'The hotel owner must use a separate account from the platform owner';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082709)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(pg_catalog.encode(email_fingerprint, 'hex'), 2026082003)
  );

  select receipt.*
    into prior_receipt
  from app_private.control_owner_access_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.actor_user_id <> command_actor_user_id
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
    where receipt.actor_user_id = command_actor_user_id
      and receipt.property_id = target_property_id
      and receipt.occurred_at >= statement_timestamp() - interval '24 hours'
  ) >= 5 then
    raise exception using errcode = '42901', message = 'The owner-access request limit has been reached';
  end if;

  select authorization_result.*
    into strict owner_authorization
  from app_private.authorize_initial_owner_for_property(
    target_property_id,
    normalized_email,
    request_identifier,
    command_actor_user_id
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
    command_actor_user_id,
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
    command_actor_user_id,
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

alter function public.control_prepare_initial_owner_access(uuid,text,uuid) owner to postgres;
revoke all on function public.control_prepare_initial_owner_access(uuid,text,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_prepare_initial_owner_access(uuid,text,uuid)
  to authenticated;

do $postflight$
begin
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
    )
    or not has_function_privilege(
      'authenticated',
      'public.control_prepare_initial_owner_access(uuid,text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_prepare_initial_owner_access(uuid,text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.control_prepare_initial_owner_access(uuid,text,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'authenticated',
      'app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'app_private.authorize_initial_owner_for_property(uuid,text,uuid,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Generic property onboarding function grants are incorrect';
  end if;

  if not (
      select relrowsecurity and relforcerowsecurity
      from pg_catalog.pg_class
      where oid = 'app_private.control_property_create_receipts'::regclass
    ) then
    raise exception 'Property creation receipts must use forced RLS';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.control_property_onboarding_release'::regclass
    )
    or (select count(*)
        from app_private.control_property_onboarding_release
        where singleton
          and not property_creation_enabled
          and allowed_city = 'Ouarzazate'
          and daily_creation_limit = 25
          and authority_reference is null
          and enabled_at is null) <> 1 then
    raise exception 'Property creation release gate must install disabled in the Ouarzazate scope';
  end if;

  if (select count(*) from app_private.control_property_create_receipts) <> 0 then
    raise exception 'Migration must not create a property shell';
  end if;
end;
$postflight$;

commit;
