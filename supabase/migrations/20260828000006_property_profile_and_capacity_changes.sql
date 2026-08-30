-- Audited property-profile corrections and owner-led add-only capacity changes.
--
-- This forward migration does not create a customer, Auth identity, invitation,
-- subscription, price, invoice, payment, guest, or reservation. It installs two
-- narrow commands:
--   1. a platform-owner correction command while a property is still onboarding
--      and has no hotel user or unit rows; and
--   2. an authenticated hotel-owner command that adds exact accommodation units
--      to an active property without deleting or rewriting prior inventory.

begin;

do $preflight$
declare
  migration_role_bypasses_rls boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Property-change migration must run as postgres';
  end if;

  select rolbypassrls
    into strict migration_role_bypasses_rls
  from pg_catalog.pg_roles
  where rolname = current_user;

  if not migration_role_bypasses_rls then
    raise exception 'Migration owner must have BYPASSRLS';
  end if;

  if to_regclass('public.properties') is null
    or to_regclass('public.unit_categories') is null
    or to_regclass('public.units') is null
    or to_regclass('app_private.audit_events') is null
    or to_regclass('app_private.control_platform_owners') is null
    or to_regclass('app_private.control_platform_audit_events') is null
    or to_regclass('app_private.control_property_create_receipts') is null
    or to_regprocedure('app_private.is_active_control_platform_owner(uuid)') is null
    or to_regprocedure('app_private.is_owner_for_property(uuid,uuid,text)') is null
    or to_regprocedure('app_private.is_aal2()') is null then
    raise exception 'Property migrations 001 through 005 must be applied first';
  end if;

  if to_regclass('app_private.control_property_profile_change_receipts') is not null
    or to_regclass('app_private.property_capacity_change_receipts') is not null
    or to_regprocedure('public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)') is not null
    or to_regprocedure('public.property_expand_inventory(uuid,jsonb,uuid)') is not null then
    raise exception 'Property-change objects already exist; reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

create table app_private.control_property_profile_change_receipts (
  request_id uuid primary key,
  actor_user_id uuid not null,
  organization_id uuid not null,
  property_id uuid not null,
  input_digest bytea not null,
  previous_profile_digest bytea not null,
  current_profile_digest bytea not null,
  previous_unit_count integer not null,
  current_unit_count integer not null,
  result_status text not null,
  property_updated_at timestamptz not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint control_property_profile_change_receipts_actor_fk
    foreign key (actor_user_id)
    references app_private.control_platform_owners (user_id)
    on update restrict on delete restrict,
  constraint control_property_profile_change_receipts_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict on delete restrict,
  constraint control_property_profile_change_receipts_input_digest_ck
    check (octet_length(input_digest) = 32),
  constraint control_property_profile_change_receipts_previous_digest_ck
    check (octet_length(previous_profile_digest) = 32),
  constraint control_property_profile_change_receipts_current_digest_ck
    check (octet_length(current_profile_digest) = 32),
  constraint control_property_profile_change_receipts_counts_ck
    check (previous_unit_count between 1 and 10000
      and current_unit_count between 1 and 10000),
  constraint control_property_profile_change_receipts_status_ck
    check (result_status in ('updated', 'unchanged'))
);

comment on table app_private.control_property_profile_change_receipts is
  'Append-only, PII-minimized receipts for pre-operations property fact corrections. Exact names are not duplicated in the receipt ledger.';

create trigger control_property_profile_change_receipts_append_only
before update or delete on app_private.control_property_profile_change_receipts
for each row execute function app_private.prevent_audit_mutation();

create trigger control_property_profile_change_receipts_no_truncate
before truncate on app_private.control_property_profile_change_receipts
for each statement execute function app_private.prevent_audit_mutation();

alter table app_private.control_property_profile_change_receipts enable row level security;
alter table app_private.control_property_profile_change_receipts force row level security;
revoke all on table app_private.control_property_profile_change_receipts
  from public, anon, authenticated, service_role;

create table app_private.property_capacity_change_receipts (
  request_id uuid primary key,
  actor_user_id uuid not null,
  organization_id uuid not null,
  property_id uuid not null,
  input_digest bytea not null,
  previous_unit_count integer not null,
  added_unit_count integer not null,
  current_unit_count integer not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint property_capacity_change_receipts_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict on delete restrict,
  constraint property_capacity_change_receipts_digest_ck
    check (octet_length(input_digest) = 32),
  constraint property_capacity_change_receipts_counts_ck
    check (
      previous_unit_count between 1 and 9999
      and added_unit_count between 1 and 100
      and current_unit_count = previous_unit_count + added_unit_count
      and current_unit_count between 2 and 10000
    )
);

comment on table app_private.property_capacity_change_receipts is
  'Append-only receipts for hotel-owner add-only capacity changes. Unit labels are represented only by a private input digest; this is not a billing or invoice ledger.';

create trigger property_capacity_change_receipts_append_only
before update or delete on app_private.property_capacity_change_receipts
for each row execute function app_private.prevent_audit_mutation();

create trigger property_capacity_change_receipts_no_truncate
before truncate on app_private.property_capacity_change_receipts
for each statement execute function app_private.prevent_audit_mutation();

alter table app_private.property_capacity_change_receipts enable row level security;
alter table app_private.property_capacity_change_receipts force row level security;
revoke all on table app_private.property_capacity_change_receipts
  from public, anon, authenticated, service_role;

create or replace function public.control_update_onboarding_property(
  target_property_id uuid,
  expected_property_updated_at timestamptz,
  organization_name text,
  property_name text,
  property_city text,
  property_timezone_name text,
  category_declarations jsonb,
  request_identifier uuid
)
returns table (
  request_id uuid,
  property_id uuid,
  result_status text,
  property_updated_at timestamptz,
  declared_unit_count integer
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  command_actor_user_id uuid := (select auth.uid());
  property_record public.properties%rowtype;
  organization_record public.organizations%rowtype;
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
  normalized_categories jsonb;
  current_categories jsonb;
  canonical_input jsonb;
  previous_profile jsonb;
  current_profile jsonb;
  input_digest_value bytea;
  previous_profile_digest_value bytea;
  current_profile_digest_value bytea;
  declared_total bigint;
  prior_receipt app_private.control_property_profile_change_receipts%rowtype;
  command_result_status text;
begin
  if target_property_id is null
    or expected_property_updated_at is null
    or organization_name is null
    or property_name is null
    or property_city is null
    or property_timezone_name is null
    or category_declarations is null
    or request_identifier is null
    or jsonb_typeof(category_declarations) <> 'array'
    or jsonb_array_length(category_declarations) not between 1 and 20 then
    raise exception using errcode = '22023', message = 'Complete bounded property facts are required';
  end if;

  if not app_private.has_recent_totp_step_up(600)
    or not app_private.is_active_control_platform_owner(command_actor_user_id) then
    raise exception using errcode = '42501', message = 'Recent platform-owner TOTP verification is required';
  end if;

  if char_length(normalized_organization_name) not between 1 and 160
    or normalized_organization_name ~ '[[:cntrl:]]'
    or char_length(normalized_property_name) not between 1 and 160
    or normalized_property_name ~ '[[:cntrl:]]'
    or normalized_city <> 'Ouarzazate'
    or normalized_timezone_name <> 'Africa/Casablanca'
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
          'declared_unit_count', category.declared_unit_count,
          'sort_order', category.ordinality::integer * 10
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
        declared_unit_count integer,
        sort_order integer
      )
      where category.external_key is null
        or category.display_name is null
        or category.declared_unit_count is null
        or category.external_key !~ '^[a-z0-9][a-z0-9:_-]{1,127}$'
        or char_length(category.display_name) not between 1 and 120
        or category.display_name ~ '[[:cntrl:]]'
        or category.declared_unit_count not between 1 and 10000
    )
    or (
      select count(*)
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text, display_name text, declared_unit_count integer, sort_order integer
      )
    ) <> (
      select count(distinct category.external_key)
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text, display_name text, declared_unit_count integer, sort_order integer
      )
    )
    or (
      select count(*)
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text, display_name text, declared_unit_count integer, sort_order integer
      )
    ) <> (
      select count(distinct lower(category.display_name))
      from jsonb_to_recordset(normalized_categories) as category(
        external_key text, display_name text, declared_unit_count integer, sort_order integer
      )
    ) then
    raise exception using errcode = '22023', message = 'Category totals or identities are invalid';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'control.property_profile.correct',
    'property_id', target_property_id,
    'expected_property_updated_at', expected_property_updated_at,
    'organization_name', normalized_organization_name,
    'property_name', normalized_property_name,
    'city', normalized_city,
    'country_code', 'MA',
    'timezone_name', normalized_timezone_name,
    'declared_unit_count', declared_total,
    'categories', normalized_categories
  );
  input_digest_value := extensions.digest(
    pg_catalog.convert_to(canonical_input::text, 'UTF8'),
    'sha256'
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(command_actor_user_id::text, 2026082801)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(request_identifier::text, 2026082802)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(target_property_id::text, 2026082803)
  );

  select receipt.*
    into prior_receipt
  from app_private.control_property_profile_change_receipts as receipt
  where receipt.request_id = request_identifier;

  if found then
    if prior_receipt.actor_user_id <> command_actor_user_id
      or prior_receipt.property_id <> target_property_id
      or prior_receipt.input_digest <> input_digest_value then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return query select
      request_identifier,
      prior_receipt.property_id,
      prior_receipt.result_status,
      prior_receipt.property_updated_at,
      prior_receipt.current_unit_count;
    return;
  end if;

  select property.*
    into strict property_record
  from public.properties as property
  where property.id = target_property_id
  for update;

  select organization.*
    into strict organization_record
  from public.organizations as organization
  where organization.id = property_record.organization_id
  for update;

  if property_record.updated_at <> expected_property_updated_at then
    raise exception using errcode = '40001', message = 'Property facts changed after this page was loaded';
  end if;

  if property_record.lifecycle_status <> 'onboarding'
    or organization_record.lifecycle_status <> 'onboarding'
    or property_record.country_code <> 'MA'
    or exists (
      select 1
      from public.units as unit
      where unit.organization_id = property_record.organization_id
        and unit.property_id = property_record.id
    )
    or exists (
      select 1
      from public.organization_memberships as membership
      where membership.organization_id = property_record.organization_id
    ) then
    raise exception using errcode = '55000', message = 'Property facts can be corrected only before hotel operations begin';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(normalized_categories) as incoming(
      external_key text, display_name text, declared_unit_count integer, sort_order integer
    )
    join public.unit_categories as category
      on category.organization_id = property_record.organization_id
     and category.property_id = property_record.id
     and category.external_key = incoming.external_key
    where category.lifecycle_status <> 'active'
  ) then
    raise exception using errcode = '22023', message = 'Retired category identities cannot be reused';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'external_key', category.external_key,
      'display_name', category.display_name,
      'declared_unit_count', category.declared_unit_count,
      'sort_order', category.sort_order
    ) order by category.sort_order, category.external_key
  ), '[]'::jsonb)
    into current_categories
  from public.unit_categories as category
  where category.organization_id = property_record.organization_id
    and category.property_id = property_record.id
    and category.lifecycle_status = 'active';

  previous_profile := jsonb_build_object(
    'organization_name', organization_record.display_name,
    'property_name', property_record.display_name,
    'city', property_record.city,
    'country_code', property_record.country_code,
    'timezone_name', property_record.timezone_name,
    'declared_unit_count', property_record.declared_unit_count,
    'categories', current_categories
  );
  previous_profile_digest_value := extensions.digest(
    pg_catalog.convert_to(previous_profile::text, 'UTF8'),
    'sha256'
  );

  current_profile := jsonb_build_object(
    'organization_name', normalized_organization_name,
    'property_name', normalized_property_name,
    'city', normalized_city,
    'country_code', 'MA',
    'timezone_name', normalized_timezone_name,
    'declared_unit_count', declared_total,
    'categories', normalized_categories
  );
  current_profile_digest_value := extensions.digest(
    pg_catalog.convert_to(current_profile::text, 'UTF8'),
    'sha256'
  );

  if previous_profile_digest_value = current_profile_digest_value then
    command_result_status := 'unchanged';
  else
    command_result_status := 'updated';

    update public.organizations
    set display_name = normalized_organization_name
    where id = organization_record.id;

    update public.unit_categories as category
    set lifecycle_status = 'retired'
    where category.organization_id = property_record.organization_id
      and category.property_id = property_record.id
      and category.lifecycle_status = 'active'
      and not exists (
        select 1
        from jsonb_to_recordset(normalized_categories) as incoming(
          external_key text, display_name text, declared_unit_count integer, sort_order integer
        )
        where incoming.external_key = category.external_key
      );

    update public.unit_categories as category
    set display_name = incoming.display_name,
        declared_unit_count = incoming.declared_unit_count,
        sort_order = incoming.sort_order
    from jsonb_to_recordset(normalized_categories) as incoming(
      external_key text,
      display_name text,
      declared_unit_count integer,
      sort_order integer
    )
    where category.organization_id = property_record.organization_id
      and category.property_id = property_record.id
      and category.external_key = incoming.external_key
      and category.lifecycle_status = 'active';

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
      property_record.organization_id,
      property_record.id,
      property_record.onboarding_id,
      incoming.external_key,
      incoming.display_name,
      incoming.declared_unit_count,
      incoming.sort_order,
      'active'
    from jsonb_to_recordset(normalized_categories) as incoming(
      external_key text,
      display_name text,
      declared_unit_count integer,
      sort_order integer
    )
    where not exists (
      select 1
      from public.unit_categories as category
      where category.organization_id = property_record.organization_id
        and category.property_id = property_record.id
        and category.external_key = incoming.external_key
    );

    update public.properties
    set display_name = normalized_property_name,
        city = normalized_city,
        timezone_name = normalized_timezone_name,
        declared_unit_count = declared_total::integer
    where organization_id = property_record.organization_id
      and id = property_record.id
    returning * into strict property_record;

    set constraints
      public.properties_inventory_total_check,
      public.unit_categories_inventory_total_check,
      public.units_inventory_total_check
    immediate;

    set constraints
      public.properties_inventory_total_check,
      public.unit_categories_inventory_total_check,
      public.units_inventory_total_check
    deferred;
  end if;

  insert into app_private.control_property_profile_change_receipts (
    request_id,
    actor_user_id,
    organization_id,
    property_id,
    input_digest,
    previous_profile_digest,
    current_profile_digest,
    previous_unit_count,
    current_unit_count,
    result_status,
    property_updated_at
  ) values (
    request_identifier,
    command_actor_user_id,
    property_record.organization_id,
    property_record.id,
    input_digest_value,
    previous_profile_digest_value,
    current_profile_digest_value,
    (previous_profile ->> 'declared_unit_count')::integer,
    declared_total::integer,
    command_result_status,
    property_record.updated_at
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
    property_record.organization_id,
    property_record.id,
    'control.property_profile.correct',
    'succeeded',
    request_identifier,
    case
      when command_result_status = 'updated' then 'verified.client_facts_corrected'
      else 'verified.no_change_required'
    end
  );

  return query select
    request_identifier,
    property_record.id,
    command_result_status,
    property_record.updated_at,
    declared_total::integer;
end;
$$;

alter function public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)
  owner to postgres;
revoke all on function public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)
  to authenticated;

create or replace function public.property_expand_inventory(
  p_target_property_id uuid,
  p_new_units jsonb,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  command_actor_user_id uuid := (select auth.uid());
  property_record public.properties%rowtype;
  normalized_units jsonb;
  canonical_input jsonb;
  input_digest_value bytea;
  prior_receipt app_private.property_capacity_change_receipts%rowtype;
  inserted_unit record;
  added_count integer;
  new_total integer;
  response_body jsonb;
begin
  if p_target_property_id is null
    or p_new_units is null
    or p_request_identifier is null
    or jsonb_typeof(p_new_units) <> 'array'
    or jsonb_array_length(p_new_units) not between 1 and 100 then
    raise exception using errcode = '22023', message = 'Between 1 and 100 exact units are required';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_new_units) as item(value)
    where jsonb_typeof(item.value) <> 'object'
      or not item.value ?& array['display_label', 'category_external_key']
      or exists (
        select 1
        from jsonb_object_keys(item.value) as object_key(key_name)
        where object_key.key_name not in ('display_label', 'category_external_key')
      )
      or char_length(pg_catalog.regexp_replace(
        btrim(coalesce(item.value ->> 'display_label', '')), '[[:space:]]+', ' ', 'g'
      )) not between 1 and 120
      or coalesce(item.value ->> 'display_label', '') ~ '[[:cntrl:]]'
      or coalesce(item.value ->> 'category_external_key', '') !~ '^[a-z0-9][a-z0-9:_-]{1,127}$'
  ) then
    raise exception using errcode = '22023', message = 'Every unit requires an exact label and existing category';
  end if;

  select jsonb_agg(
    jsonb_build_object(
      'display_label', pg_catalog.regexp_replace(
        btrim(item.value ->> 'display_label'), '[[:space:]]+', ' ', 'g'
      ),
      'category_external_key', lower(btrim(item.value ->> 'category_external_key'))
    ) order by
      lower(pg_catalog.regexp_replace(
        btrim(item.value ->> 'display_label'), '[[:space:]]+', ' ', 'g'
      )),
      lower(btrim(item.value ->> 'category_external_key')),
      item.ordinality
  )
    into strict normalized_units
  from jsonb_array_elements(p_new_units) with ordinality as item(value, ordinality);

  if (
    select count(*)
    from jsonb_array_elements(normalized_units)
  ) <> (
    select count(distinct lower(item.value ->> 'display_label'))
    from jsonb_array_elements(normalized_units) as item(value)
  ) then
    raise exception using errcode = '22023', message = 'Unit labels must be unique within the command';
  end if;

  canonical_input := jsonb_build_object(
    'schema_version', 1,
    'command', 'property.inventory.expand',
    'property_id', p_target_property_id,
    'new_units', normalized_units
  );
  input_digest_value := extensions.digest(
    pg_catalog.convert_to(canonical_input::text, 'UTF8'),
    'sha256'
  );

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_request_identifier::text, 2026082804)
  );
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_target_property_id::text, 2026082805)
  );

  select property.*
    into property_record
  from public.properties as property
  where property.id = p_target_property_id
  for update;

  if not found
    or property_record.lifecycle_status <> 'active'
    or not app_private.is_owner_for_property(
      property_record.organization_id,
      property_record.id,
      'inventory.read'
    ) then
    raise exception using errcode = '42501', message = 'Active hotel-owner access is required';
  end if;

  if to_regclass('app_private.unit_operational_statuses') is null then
    raise exception using
      errcode = '55000',
      message = 'The core PMS inventory status module is required before capacity can expand';
  end if;

  select receipt.*
    into prior_receipt
  from app_private.property_capacity_change_receipts as receipt
  where receipt.request_id = p_request_identifier;

  if found then
    if prior_receipt.actor_user_id <> command_actor_user_id
      or prior_receipt.property_id <> p_target_property_id
      or prior_receipt.input_digest <> input_digest_value then
      raise exception using errcode = '22000', message = 'Request identifier conflicts with a different command';
    end if;

    return jsonb_build_object(
      'property_id', prior_receipt.property_id,
      'previous_unit_count', prior_receipt.previous_unit_count,
      'added_unit_count', prior_receipt.added_unit_count,
      'current_unit_count', prior_receipt.current_unit_count
    );
  end if;

  added_count := jsonb_array_length(normalized_units);
  new_total := property_record.declared_unit_count + added_count;
  if new_total > 10000 then
    raise exception using errcode = '22023', message = 'Property capacity cannot exceed 10000 units';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(normalized_units) as item(value)
    where not exists (
      select 1
      from public.unit_categories as category
      where category.organization_id = property_record.organization_id
        and category.property_id = property_record.id
        and category.external_key = item.value ->> 'category_external_key'
        and category.lifecycle_status = 'active'
    )
  ) then
    raise exception using errcode = '22023', message = 'Every unit must use an active property category';
  end if;

  if exists (
    select 1
    from public.units as unit
    join jsonb_array_elements(normalized_units) as item(value)
      on lower(btrim(unit.display_label)) = lower(item.value ->> 'display_label')
    where unit.organization_id = property_record.organization_id
      and unit.property_id = property_record.id
  ) then
    raise exception using errcode = '23505', message = 'A unit label already exists in this property';
  end if;

  for inserted_unit in
    insert into public.units (
      organization_id,
      property_id,
      onboarding_id,
      unit_category_id,
      external_key,
      display_label,
      lifecycle_status
    )
    select
      property_record.organization_id,
      property_record.id,
      property_record.onboarding_id,
      category.id,
      'unit-' || replace(gen_random_uuid()::text, '-', ''),
      item.value ->> 'display_label',
      'active'
    from jsonb_array_elements(normalized_units) as item(value)
    join public.unit_categories as category
      on category.organization_id = property_record.organization_id
     and category.property_id = property_record.id
     and category.external_key = item.value ->> 'category_external_key'
     and category.lifecycle_status = 'active'
    returning organization_id, property_id, id
  loop
    -- The command fails before writing when this separately promoted core PMS
    -- module is absent. Every accepted unit therefore begins unavailable for
    -- sale until the hotel's inspection workflow explicitly clears it.
    execute $status_insert$
      insert into app_private.unit_operational_statuses (
        organization_id,
        property_id,
        unit_id,
        operational_status,
        changed_by_user_id
      ) values ($1, $2, $3, 'inspection_required', $4)
    $status_insert$
    using
      inserted_unit.organization_id,
      inserted_unit.property_id,
      inserted_unit.id,
      command_actor_user_id;
  end loop;

  update public.unit_categories as category
  set declared_unit_count = category.declared_unit_count + additions.added_count
  from (
    select
      item.value ->> 'category_external_key' as category_external_key,
      count(*)::integer as added_count
    from jsonb_array_elements(normalized_units) as item(value)
    group by item.value ->> 'category_external_key'
  ) as additions
  where category.organization_id = property_record.organization_id
    and category.property_id = property_record.id
    and category.external_key = additions.category_external_key
    and category.lifecycle_status = 'active';

  update public.properties
  set declared_unit_count = new_total
  where organization_id = property_record.organization_id
    and id = property_record.id;

  set constraints
    public.properties_inventory_total_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  immediate;

  set constraints
    public.properties_inventory_total_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  deferred;

  insert into app_private.property_capacity_change_receipts (
    request_id,
    actor_user_id,
    organization_id,
    property_id,
    input_digest,
    previous_unit_count,
    added_unit_count,
    current_unit_count
  ) values (
    p_request_identifier,
    command_actor_user_id,
    property_record.organization_id,
    property_record.id,
    input_digest_value,
    property_record.declared_unit_count,
    added_count,
    new_total
  );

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
    property_record.organization_id,
    property_record.id,
    command_actor_user_id,
    'user',
    'inventory.capacity.expand',
    'succeeded',
    'property',
    property_record.id,
    p_request_identifier,
    'owner.added.sellable_units'
  );

  response_body := jsonb_build_object(
    'property_id', property_record.id,
    'previous_unit_count', property_record.declared_unit_count,
    'added_unit_count', added_count,
    'current_unit_count', new_total
  );
  return response_body;
end;
$$;

alter function public.property_expand_inventory(uuid,jsonb,uuid) owner to postgres;
revoke all on function public.property_expand_inventory(uuid,jsonb,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.property_expand_inventory(uuid,jsonb,uuid)
  to authenticated;

do $postflight$
begin
  if not has_function_privilege(
      'authenticated',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'authenticated',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Property-change function grants are incorrect';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.control_property_profile_change_receipts'::regclass
    )
    or not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.property_capacity_change_receipts'::regclass
    ) then
    raise exception 'Property-change receipts must use forced RLS';
  end if;

  if (select count(*) from app_private.control_property_profile_change_receipts) <> 0
    or (select count(*) from app_private.property_capacity_change_receipts) <> 0 then
    raise exception 'Migration must not create a property change';
  end if;
end;
$postflight$;

commit;
