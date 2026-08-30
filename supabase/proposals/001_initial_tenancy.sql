-- LOCAL PROPOSAL ONLY. Do not apply directly to production.
-- Create the final migration filename with `supabase migration new initial_tenancy`.
--
-- Founder-provided onboarding facts represented below:
--   Riad Tifawt, Ouarzazate, 12 declared units: 7 rooms and 5 suites.
-- No guests, bookings, contacts, rates, PII, or individual unit labels are seeded.

begin;

do $preflight$
declare
  migration_role_bypasses_rls boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Initial tenancy proposal must be reviewed and run as the Supabase postgres migration owner';
  end if;

  select rolbypassrls
    into strict migration_role_bypasses_rls
  from pg_catalog.pg_roles
  where rolname = current_user;

  if not migration_role_bypasses_rls then
    raise exception 'The migration owner must have BYPASSRLS so private authorization helpers do not recurse under forced RLS';
  end if;

  if to_regnamespace('app_private') is not null then
    raise exception 'app_private already exists; stop and audit its owner, grants, objects, and Data API exposure before adapting this proposal';
  end if;
end;
$preflight$;

set local search_path = '';

create schema app_private authorization postgres;

comment on schema app_private is
  'Unexposed application helpers and security-sensitive records. Never add this schema to Supabase Data API exposed schemas.';

revoke all on schema app_private from public, anon, authenticated, service_role;
grant usage on schema app_private to authenticated, service_role;

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  external_key text not null,
  display_name text not null,
  lifecycle_status text not null default 'onboarding',
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint organizations_external_key_uq unique (external_key),
  constraint organizations_external_key_format_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:_-]{2,127}$'),
  constraint organizations_display_name_ck
    check (char_length(btrim(display_name)) between 1 and 160),
  constraint organizations_lifecycle_status_ck
    check (lifecycle_status in ('onboarding', 'active', 'suspended', 'closed'))
);

comment on table public.organizations is
  'Top-level customer tenant. A row is not proof of a signed contract or completed customer verification.';

create table public.organization_onboardings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  external_key text not null,
  source_kind text not null,
  source_reference text not null,
  asserted_on date not null,
  confirmation_status text not null default 'pending_customer_confirmation',
  confirmed_at timestamptz,
  confirmed_by_user_id uuid,
  confirmation_reference text,
  recorded_at timestamptz not null default statement_timestamp(),

  constraint organization_onboardings_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict
    on delete restrict,
  constraint organization_onboardings_confirmed_by_user_fk
    foreign key (confirmed_by_user_id)
    references auth.users (id)
    on update restrict
    on delete restrict,
  constraint organization_onboardings_external_key_uq
    unique (organization_id, external_key),
  constraint organization_onboardings_tenant_identity_uq
    unique (organization_id, id),
  constraint organization_onboardings_external_key_format_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:_-]{2,127}$'),
  constraint organization_onboardings_source_kind_ck
    check (source_kind in ('project_lead_instruction', 'customer_confirmation', 'approved_import')),
  constraint organization_onboardings_source_reference_ck
    check (char_length(btrim(source_reference)) between 1 and 240),
  constraint organization_onboardings_confirmation_status_ck
    check (confirmation_status in (
      'pending_customer_confirmation',
      'confirmed_by_customer',
      'disputed',
      'superseded'
    )),
  constraint organization_onboardings_confirmation_evidence_ck
    check (
      (
        confirmation_status = 'pending_customer_confirmation'
        and confirmed_at is null
        and confirmed_by_user_id is null
        and confirmation_reference is null
      )
      or (
        confirmation_status = 'confirmed_by_customer'
        and confirmed_at is not null
        and confirmed_by_user_id is not null
        and char_length(btrim(confirmation_reference)) between 1 and 240
      )
      or (
        confirmation_status in ('disputed', 'superseded')
        and confirmation_reference is null
        and confirmed_at is null
        and confirmed_by_user_id is null
      )
    )
);

comment on table public.organization_onboardings is
  'Source and customer-confirmation status for onboarding facts; no contact details or raw source documents belong here.';

create table public.properties (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  onboarding_id uuid not null,
  external_key text not null,
  display_name text not null,
  city text not null,
  country_code text not null,
  timezone_name text,
  declared_unit_count integer not null,
  lifecycle_status text not null default 'onboarding',
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint properties_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict
    on delete restrict,
  constraint properties_organization_onboarding_fk
    foreign key (organization_id, onboarding_id)
    references public.organization_onboardings (organization_id, id)
    on update restrict
    on delete restrict,
  constraint properties_external_key_uq
    unique (organization_id, external_key),
  constraint properties_tenant_identity_uq
    unique (organization_id, id),
  constraint properties_tenant_onboarding_identity_uq
    unique (organization_id, id, onboarding_id),
  constraint properties_external_key_format_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:_-]{2,127}$'),
  constraint properties_display_name_ck
    check (char_length(btrim(display_name)) between 1 and 160),
  constraint properties_city_ck
    check (char_length(btrim(city)) between 1 and 120),
  constraint properties_country_code_ck
    check (country_code ~ '^[A-Z]{2}$'),
  constraint properties_timezone_name_ck
    check (
      timezone_name is null
      or char_length(btrim(timezone_name)) between 1 and 80
    ),
  constraint properties_declared_unit_count_ck
    check (declared_unit_count between 1 and 10000),
  constraint properties_lifecycle_status_ck
    check (lifecycle_status in ('onboarding', 'active', 'suspended', 'closed'))
);

comment on column public.properties.timezone_name is
  'Must be an approved IANA timezone before activation. It remains null in the initial Riad Tifawt seed because customer confirmation is pending.';

create table public.unit_categories (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  onboarding_id uuid not null,
  external_key text not null,
  display_name text not null,
  declared_unit_count integer not null,
  sort_order integer not null default 0,
  lifecycle_status text not null default 'active',
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint unit_categories_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint unit_categories_property_onboarding_fk
    foreign key (organization_id, property_id, onboarding_id)
    references public.properties (organization_id, id, onboarding_id)
    on update restrict
    on delete restrict,
  constraint unit_categories_onboarding_fk
    foreign key (organization_id, onboarding_id)
    references public.organization_onboardings (organization_id, id)
    on update restrict
    on delete restrict,
  constraint unit_categories_external_key_uq
    unique (organization_id, property_id, external_key),
  constraint unit_categories_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint unit_categories_external_key_format_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:_-]{1,127}$'),
  constraint unit_categories_display_name_ck
    check (char_length(btrim(display_name)) between 1 and 120),
  constraint unit_categories_declared_unit_count_ck
    check (declared_unit_count between 1 and 10000),
  constraint unit_categories_sort_order_ck
    check (sort_order between 0 and 10000),
  constraint unit_categories_lifecycle_status_ck
    check (lifecycle_status in ('active', 'retired'))
);

comment on table public.unit_categories is
  'Declared inventory categories. Counts are onboarding assertions until the linked source is customer-confirmed.';

create table public.units (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  onboarding_id uuid not null,
  unit_category_id uuid not null,
  external_key text not null,
  display_label text not null,
  lifecycle_status text not null default 'active',
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint units_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint units_property_onboarding_fk
    foreign key (organization_id, property_id, onboarding_id)
    references public.properties (organization_id, id, onboarding_id)
    on update restrict
    on delete restrict,
  constraint units_category_fk
    foreign key (organization_id, property_id, unit_category_id)
    references public.unit_categories (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint units_external_key_uq
    unique (organization_id, property_id, external_key),
  constraint units_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint units_external_key_format_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:_-]{1,127}$'),
  constraint units_display_label_ck
    check (char_length(btrim(display_label)) between 1 and 120),
  constraint units_lifecycle_status_ck
    check (lifecycle_status in ('active', 'out_of_service', 'retired'))
);

comment on table public.units is
  'Physical accommodation-unit declarations linked to onboarding provenance. Treat them as customer-confirmed only when the linked onboarding is confirmed; no rows are seeded initially.';

create table public.organization_roles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  external_key text not null,
  display_name text not null,
  is_privileged boolean not null default false,
  lifecycle_status text not null default 'draft',
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint organization_roles_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict
    on delete restrict,
  constraint organization_roles_external_key_uq
    unique (organization_id, external_key),
  constraint organization_roles_tenant_identity_uq
    unique (organization_id, id),
  constraint organization_roles_external_key_format_ck
    check (external_key ~ '^[a-z0-9][a-z0-9:._-]{2,127}$'),
  constraint organization_roles_display_name_ck
    check (char_length(btrim(display_name)) between 1 and 120),
  constraint organization_roles_lifecycle_status_ck
    check (lifecycle_status in ('draft', 'active', 'retired'))
);

comment on table public.organization_roles is
  'Tenant-scoped roles. The table is intentionally unseeded until the project lead approves the role/action matrix.';

create table public.organization_role_permissions (
  organization_id uuid not null,
  role_id uuid not null,
  permission_key text not null,
  created_at timestamptz not null default statement_timestamp(),

  constraint organization_role_permissions_pk
    primary key (organization_id, role_id, permission_key),
  constraint organization_role_permissions_role_fk
    foreign key (organization_id, role_id)
    references public.organization_roles (organization_id, id)
    on update restrict
    on delete restrict,
  constraint organization_role_permissions_permission_key_ck
    check (permission_key ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$')
);

comment on table public.organization_role_permissions is
  'Deny-by-default role permission assignments. Permission keys are application contracts, not JWT user metadata.';

create table public.organization_memberships (
  organization_id uuid not null,
  user_id uuid not null,
  role_id uuid not null,
  membership_status text not null default 'active',
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint organization_memberships_pk
    primary key (organization_id, user_id),
  constraint organization_memberships_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict
    on delete restrict,
  constraint organization_memberships_user_fk
    foreign key (user_id)
    references auth.users (id)
    on update restrict
    on delete restrict,
  constraint organization_memberships_role_fk
    foreign key (organization_id, role_id)
    references public.organization_roles (organization_id, id)
    on update restrict
    on delete restrict,
  constraint organization_memberships_tenant_role_uq
    unique (organization_id, user_id, role_id),
  constraint organization_memberships_status_ck
    check (membership_status in ('active', 'suspended', 'revoked'))
);

comment on table public.organization_memberships is
  'Explicit Auth-user membership in one organization. No invitation email or other PII is stored here.';

alter table public.organization_onboardings
  add constraint organization_onboardings_confirmer_membership_fk
  foreign key (organization_id, confirmed_by_user_id)
  references public.organization_memberships (organization_id, user_id)
  on update restrict
  on delete restrict;

create table public.property_assignments (
  organization_id uuid not null,
  property_id uuid not null,
  user_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),

  constraint property_assignments_pk
    primary key (organization_id, property_id, user_id),
  constraint property_assignments_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint property_assignments_membership_fk
    foreign key (organization_id, user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict
);

comment on table public.property_assignments is
  'Explicit property scope for an organization member. No role receives implicit all-property access.';

create table app_private.audit_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid,
  property_id uuid,
  actor_user_id uuid,
  actor_kind text not null,
  action text not null,
  outcome text not null,
  target_type text,
  target_id uuid,
  request_id uuid,
  reason_code text,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint audit_events_organization_fk
    foreign key (organization_id)
    references public.organizations (id)
    on update restrict
    on delete restrict,
  constraint audit_events_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint audit_events_tenant_pair_ck
    check (
      (organization_id is null and property_id is null)
      or organization_id is not null
    ),
  constraint audit_events_actor_kind_ck
    check (actor_kind in ('user', 'service', 'system')),
  constraint audit_events_action_ck
    check (action ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint audit_events_outcome_ck
    check (outcome in ('allowed', 'denied', 'succeeded', 'failed')),
  constraint audit_events_target_type_ck
    check (
      target_type is null
      or target_type ~ '^[a-z][a-z0-9_]*$'
    ),
  constraint audit_events_target_pair_ck
    check (
      (target_type is null and target_id is null)
      or (target_type is not null and target_id is not null)
    ),
  constraint audit_events_reason_code_ck
    check (
      reason_code is null
      or reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    )
);

comment on table app_private.audit_events is
  'PII-minimized append-only security/business audit events. Actor UUIDs are deliberately not foreign-keyed so account deletion cannot erase attribution.';

create index organization_onboardings_organization_idx
  on public.organization_onboardings (organization_id, recorded_at desc);

create index organization_onboardings_confirmer_membership_idx
  on public.organization_onboardings (organization_id, confirmed_by_user_id)
  where confirmed_by_user_id is not null;

create index properties_onboarding_idx
  on public.properties (organization_id, onboarding_id);

create index unit_categories_onboarding_idx
  on public.unit_categories (organization_id, onboarding_id);

create index unit_categories_property_onboarding_idx
  on public.unit_categories (organization_id, property_id, onboarding_id);

create index units_category_idx
  on public.units (organization_id, property_id, unit_category_id);

create index units_property_onboarding_idx
  on public.units (organization_id, property_id, onboarding_id);

create index organization_roles_status_idx
  on public.organization_roles (organization_id, lifecycle_status);

create index organization_memberships_user_status_idx
  on public.organization_memberships (user_id, membership_status, organization_id);

create index organization_memberships_role_idx
  on public.organization_memberships (organization_id, role_id);

create index property_assignments_user_idx
  on public.property_assignments (user_id, organization_id, property_id);

create index property_assignments_membership_idx
  on public.property_assignments (organization_id, user_id);

create index audit_events_organization_time_idx
  on app_private.audit_events (organization_id, occurred_at desc);

create index audit_events_property_time_idx
  on app_private.audit_events (organization_id, property_id, occurred_at desc)
  where property_id is not null;

create index audit_events_actor_time_idx
  on app_private.audit_events (actor_user_id, occurred_at desc)
  where actor_user_id is not null;

create or replace function app_private.set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := statement_timestamp();
  return new;
end;
$$;

alter function app_private.set_updated_at() owner to postgres;
revoke all on function app_private.set_updated_at() from public, anon, authenticated, service_role;

create trigger organizations_set_updated_at
before update on public.organizations
for each row execute function app_private.set_updated_at();

create trigger organization_roles_set_updated_at
before update on public.organization_roles
for each row execute function app_private.set_updated_at();

create trigger organization_memberships_set_updated_at
before update on public.organization_memberships
for each row execute function app_private.set_updated_at();

create trigger properties_set_updated_at
before update on public.properties
for each row execute function app_private.set_updated_at();

create trigger unit_categories_set_updated_at
before update on public.unit_categories
for each row execute function app_private.set_updated_at();

create trigger units_set_updated_at
before update on public.units
for each row execute function app_private.set_updated_at();

create or replace function app_private.assert_property_inventory()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  target_organization_id uuid;
  target_property_id uuid;
  expected_total integer;
  property_status text;
  organization_status text;
  property_onboarding_id uuid;
  property_timezone_name text;
  onboarding_is_confirmed boolean;
  category_total bigint;
  unit_total bigint;
  category_mismatch_exists boolean;
begin
  if tg_table_name = 'properties' then
    target_organization_id := coalesce(new.organization_id, old.organization_id);
    target_property_id := coalesce(new.id, old.id);
  else
    target_organization_id := coalesce(new.organization_id, old.organization_id);
    target_property_id := coalesce(new.property_id, old.property_id);
  end if;

  select
    p.declared_unit_count,
    p.lifecycle_status,
    p.onboarding_id,
    p.timezone_name,
    o.lifecycle_status
    into
      expected_total,
      property_status,
      property_onboarding_id,
      property_timezone_name,
      organization_status
  from public.properties as p
  join public.organizations as o
    on o.id = p.organization_id
  where p.organization_id = target_organization_id
    and p.id = target_property_id
  for update;

  if not found then
    return null;
  end if;

  select coalesce(sum(c.declared_unit_count), 0)
    into category_total
  from public.unit_categories as c
  where c.organization_id = target_organization_id
    and c.property_id = target_property_id
    and c.lifecycle_status = 'active';

  if category_total <> expected_total then
    raise exception using
      errcode = '23514',
      message = format(
        'Declared active category count %s does not equal property declared count %s',
        category_total,
        expected_total
      );
  end if;

  if property_status = 'active' then
    if organization_status <> 'active' then
      raise exception using
        errcode = '23514',
        message = 'An active property requires an active organization';
    end if;

    if property_timezone_name is null
      or not exists (
        select 1
        from pg_catalog.pg_timezone_names as tz
        where tz.name = property_timezone_name
      ) then
      raise exception using
        errcode = '23514',
        message = 'An active property requires a valid IANA timezone name';
    end if;

    select exists (
      select 1
      from public.organization_onboardings as onboarding
      where onboarding.organization_id = target_organization_id
        and onboarding.id = property_onboarding_id
        and onboarding.confirmation_status = 'confirmed_by_customer'
        and onboarding.confirmed_at is not null
        and onboarding.confirmed_by_user_id is not null
        and char_length(btrim(onboarding.confirmation_reference)) between 1 and 240
    ) into onboarding_is_confirmed;

    if not onboarding_is_confirmed then
      raise exception using
        errcode = '23514',
        message = 'An active property requires customer-confirmed onboarding evidence from a same-tenant member';
    end if;

    select count(*)
      into unit_total
    from public.units as u
    where u.organization_id = target_organization_id
      and u.property_id = target_property_id
      and u.lifecycle_status in ('active', 'out_of_service');

    select exists (
      select 1
      from public.unit_categories as c
      left join public.units as u
       on u.organization_id = c.organization_id
       and u.property_id = c.property_id
       and u.unit_category_id = c.id
       and u.lifecycle_status in ('active', 'out_of_service')
      where c.organization_id = target_organization_id
        and c.property_id = target_property_id
        and c.lifecycle_status = 'active'
      group by c.id, c.declared_unit_count
      having count(u.id) <> c.declared_unit_count
    ) into category_mismatch_exists;

    if unit_total <> expected_total or category_mismatch_exists then
      raise exception using
        errcode = '23514',
        message = 'An active property must have provenance-linked unit rows matching every declared category count';
    end if;
  end if;

  return null;
end;
$$;

alter function app_private.assert_property_inventory() owner to postgres;
revoke all on function app_private.assert_property_inventory() from public, anon, authenticated, service_role;

create constraint trigger properties_inventory_total_check
after insert or update of declared_unit_count, lifecycle_status, timezone_name
on public.properties
deferrable initially deferred
for each row execute function app_private.assert_property_inventory();

create or replace function app_private.assert_onboarding_for_active_properties()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  current_onboarding public.organization_onboardings%rowtype;
begin
  -- A deferred row trigger can retain an earlier transition tuple when the
  -- same onboarding row changes again in one transaction. Re-read the
  -- authoritative row so activation validates committed-intent state rather
  -- than a stale INSERT/UPDATE image.
  select onboarding.*
    into current_onboarding
  from public.organization_onboardings as onboarding
  where onboarding.organization_id = new.organization_id
    and onboarding.id = new.id;

  if not found then
    return null;
  end if;

  if current_onboarding.confirmation_status = 'confirmed_by_customer'
    and not exists (
      select 1
      from public.organization_memberships as confirmer
      where confirmer.organization_id = current_onboarding.organization_id
        and confirmer.user_id = current_onboarding.confirmed_by_user_id
        and confirmer.membership_status = 'active'
    ) then
    raise exception using
      errcode = '23514',
      message = 'Customer confirmation must be attributed to an active same-tenant membership';
  end if;

  if (
    current_onboarding.confirmation_status <> 'confirmed_by_customer'
    or current_onboarding.confirmed_at is null
    or current_onboarding.confirmed_by_user_id is null
    or char_length(btrim(current_onboarding.confirmation_reference)) not between 1 and 240
  ) and exists (
    select 1
    from public.properties as p
    where p.organization_id = current_onboarding.organization_id
      and p.onboarding_id = current_onboarding.id
      and p.lifecycle_status = 'active'
  ) then
    raise exception using
      errcode = '23514',
      message = 'Customer-confirmed onboarding evidence cannot be removed while an active property depends on it';
  end if;

  return null;
end;
$$;

alter function app_private.assert_onboarding_for_active_properties() owner to postgres;
revoke all on function app_private.assert_onboarding_for_active_properties()
  from public, anon, authenticated, service_role;

create constraint trigger organization_onboardings_active_property_check
after insert or update of
  confirmation_status,
  confirmed_at,
  confirmed_by_user_id,
  confirmation_reference
on public.organization_onboardings
deferrable initially deferred
for each row execute function app_private.assert_onboarding_for_active_properties();

create constraint trigger unit_categories_inventory_total_check
after insert or update or delete
on public.unit_categories
deferrable initially deferred
for each row execute function app_private.assert_property_inventory();

create constraint trigger units_inventory_total_check
after insert or update or delete
on public.units
deferrable initially deferred
for each row execute function app_private.assert_property_inventory();

create or replace function app_private.prevent_audit_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  raise exception using
    errcode = '55000',
    message = 'Audit events are append-only';
end;
$$;

alter function app_private.prevent_audit_mutation() owner to postgres;
revoke all on function app_private.prevent_audit_mutation() from public, anon, authenticated, service_role;

create trigger audit_events_prevent_update_delete
before update or delete on app_private.audit_events
for each row execute function app_private.prevent_audit_mutation();

create trigger audit_events_prevent_truncate
before truncate on app_private.audit_events
for each statement execute function app_private.prevent_audit_mutation();

create or replace function app_private.prevent_identity_reparenting()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  raise exception using
    errcode = '55000',
    message = format(
      'Stable identity or tenant-parent fields cannot be rewritten on %I.%I; use an explicit reviewed transition',
      tg_table_schema,
      tg_table_name
    );
end;
$$;

alter function app_private.prevent_identity_reparenting() owner to postgres;
revoke all on function app_private.prevent_identity_reparenting()
  from public, anon, authenticated, service_role;

create trigger organizations_prevent_identity_reparenting
before update of id, external_key on public.organizations
for each row
when (
  old.id is distinct from new.id
  or old.external_key is distinct from new.external_key
)
execute function app_private.prevent_identity_reparenting();

create trigger organization_onboardings_prevent_identity_reparenting
before update of id, organization_id, external_key, source_kind, source_reference, asserted_on
on public.organization_onboardings
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.external_key is distinct from new.external_key
  or old.source_kind is distinct from new.source_kind
  or old.source_reference is distinct from new.source_reference
  or old.asserted_on is distinct from new.asserted_on
)
execute function app_private.prevent_identity_reparenting();

create trigger properties_prevent_identity_reparenting
before update of id, organization_id, onboarding_id, external_key
on public.properties
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.onboarding_id is distinct from new.onboarding_id
  or old.external_key is distinct from new.external_key
)
execute function app_private.prevent_identity_reparenting();

create trigger unit_categories_prevent_identity_reparenting
before update of id, organization_id, property_id, onboarding_id, external_key
on public.unit_categories
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.onboarding_id is distinct from new.onboarding_id
  or old.external_key is distinct from new.external_key
)
execute function app_private.prevent_identity_reparenting();

create trigger units_prevent_identity_reparenting
before update of id, organization_id, property_id, onboarding_id, external_key
on public.units
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.onboarding_id is distinct from new.onboarding_id
  or old.external_key is distinct from new.external_key
)
execute function app_private.prevent_identity_reparenting();

create trigger organization_roles_prevent_identity_reparenting
before update of id, organization_id, external_key on public.organization_roles
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.external_key is distinct from new.external_key
)
execute function app_private.prevent_identity_reparenting();

create trigger organization_role_permissions_prevent_identity_reparenting
before update of organization_id, role_id, permission_key
on public.organization_role_permissions
for each row
when (
  old.organization_id is distinct from new.organization_id
  or old.role_id is distinct from new.role_id
  or old.permission_key is distinct from new.permission_key
)
execute function app_private.prevent_identity_reparenting();

create trigger organization_memberships_prevent_identity_reparenting
before update of organization_id, user_id on public.organization_memberships
for each row
when (
  old.organization_id is distinct from new.organization_id
  or old.user_id is distinct from new.user_id
)
execute function app_private.prevent_identity_reparenting();

create trigger property_assignments_prevent_identity_reparenting
before update of organization_id, property_id, user_id
on public.property_assignments
for each row
when (
  old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.user_id is distinct from new.user_id
)
execute function app_private.prevent_identity_reparenting();

create or replace function app_private.is_active_organization_member(target_organization_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.organization_memberships as m
      join public.organizations as o
        on o.id = m.organization_id
      where m.organization_id = target_organization_id
        and m.user_id = (select auth.uid())
        and m.membership_status = 'active'
        and o.lifecycle_status in ('onboarding', 'active')
    );
$$;

alter function app_private.is_active_organization_member(uuid) owner to postgres;
revoke all on function app_private.is_active_organization_member(uuid)
  from public, anon, authenticated, service_role;
grant execute on function app_private.is_active_organization_member(uuid)
  to authenticated;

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
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.organization_memberships as m
      join public.organizations as o
        on o.id = m.organization_id
      join public.organization_roles as r
        on r.organization_id = m.organization_id
       and r.id = m.role_id
      join public.organization_role_permissions as rp
        on rp.organization_id = r.organization_id
       and rp.role_id = r.id
      where m.organization_id = target_organization_id
        and m.user_id = (select auth.uid())
        and m.membership_status = 'active'
        and o.lifecycle_status in ('onboarding', 'active')
        and r.lifecycle_status = 'active'
        and rp.permission_key = required_permission
    );
$$;

alter function app_private.has_organization_permission(uuid, text) owner to postgres;
revoke all on function app_private.has_organization_permission(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function app_private.has_organization_permission(uuid, text)
  to authenticated;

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
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.organization_memberships as m
      join public.organizations as o
        on o.id = m.organization_id
      join public.organization_roles as r
        on r.organization_id = m.organization_id
       and r.id = m.role_id
      join public.organization_role_permissions as rp
        on rp.organization_id = r.organization_id
       and rp.role_id = r.id
      join public.property_assignments as pa
        on pa.organization_id = m.organization_id
       and pa.user_id = m.user_id
      join public.properties as p
        on p.organization_id = pa.organization_id
       and p.id = pa.property_id
      where m.organization_id = target_organization_id
        and pa.property_id = target_property_id
        and m.user_id = (select auth.uid())
        and m.membership_status = 'active'
        and o.lifecycle_status in ('onboarding', 'active')
        and p.lifecycle_status in ('onboarding', 'active')
        and r.lifecycle_status = 'active'
        and rp.permission_key = required_permission
    );
$$;

alter function app_private.has_property_permission(uuid, uuid, text) owner to postgres;
revoke all on function app_private.has_property_permission(uuid, uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function app_private.has_property_permission(uuid, uuid, text)
  to authenticated;

alter table public.organizations enable row level security;
alter table public.organizations force row level security;
alter table public.organization_onboardings enable row level security;
alter table public.organization_onboardings force row level security;
alter table public.properties enable row level security;
alter table public.properties force row level security;
alter table public.unit_categories enable row level security;
alter table public.unit_categories force row level security;
alter table public.units enable row level security;
alter table public.units force row level security;
alter table public.organization_roles enable row level security;
alter table public.organization_roles force row level security;
alter table public.organization_role_permissions enable row level security;
alter table public.organization_role_permissions force row level security;
alter table public.organization_memberships enable row level security;
alter table public.organization_memberships force row level security;
alter table public.property_assignments enable row level security;
alter table public.property_assignments force row level security;
alter table app_private.audit_events enable row level security;
alter table app_private.audit_events force row level security;

create policy organizations_select_authorized
on public.organizations
for select
to authenticated
using (app_private.has_organization_permission(id, 'organization.read'));

create policy organization_onboardings_select_authorized
on public.organization_onboardings
for select
to authenticated
using (
  app_private.has_organization_permission(
    organization_id,
    'organization.onboarding.read'
  )
);

create policy properties_select_authorized
on public.properties
for select
to authenticated
using (
  app_private.has_property_permission(
    organization_id,
    id,
    'property.read'
  )
);

create policy unit_categories_select_authorized
on public.unit_categories
for select
to authenticated
using (
  app_private.has_property_permission(
    organization_id,
    property_id,
    'inventory.read'
  )
);

create policy units_select_authorized
on public.units
for select
to authenticated
using (
  app_private.has_property_permission(
    organization_id,
    property_id,
    'inventory.read'
  )
);

create policy organization_roles_select_authorized
on public.organization_roles
for select
to authenticated
using (
  exists (
    select 1
    from public.organization_memberships as own_membership
    where own_membership.organization_id = organization_roles.organization_id
      and own_membership.user_id = (select auth.uid())
      and own_membership.role_id = organization_roles.id
      and own_membership.membership_status = 'active'
      and app_private.is_active_organization_member(
        organization_roles.organization_id
      )
  )
  or app_private.has_organization_permission(
    organization_id,
    'membership.read'
  )
);

create policy organization_role_permissions_select_authorized
on public.organization_role_permissions
for select
to authenticated
using (
  exists (
    select 1
    from public.organization_memberships as own_membership
    where own_membership.organization_id = organization_role_permissions.organization_id
      and own_membership.user_id = (select auth.uid())
      and own_membership.role_id = organization_role_permissions.role_id
      and own_membership.membership_status = 'active'
      and app_private.is_active_organization_member(
        organization_role_permissions.organization_id
      )
  )
  or app_private.has_organization_permission(
    organization_id,
    'membership.read'
  )
);

create policy organization_memberships_select_authorized
on public.organization_memberships
for select
to authenticated
using (
  (
    user_id = (select auth.uid())
    and app_private.is_active_organization_member(organization_id)
  )
  or app_private.has_organization_permission(
    organization_id,
    'membership.read'
  )
);

create policy property_assignments_select_authorized
on public.property_assignments
for select
to authenticated
using (
  (
    user_id = (select auth.uid())
    and app_private.is_active_organization_member(organization_id)
  )
  or app_private.has_organization_permission(
    organization_id,
    'membership.read'
  )
);

-- Explicit Data API object privileges. These do not rely on changing 2026
-- Supabase project defaults and therefore do not alter unrelated objects.
revoke all privileges on table
  public.organizations,
  public.organization_onboardings,
  public.properties,
  public.unit_categories,
  public.units,
  public.organization_roles,
  public.organization_role_permissions,
  public.organization_memberships,
  public.property_assignments
from public, anon, authenticated, service_role;

grant select on table
  public.organizations,
  public.organization_onboardings,
  public.properties,
  public.unit_categories,
  public.units,
  public.organization_roles,
  public.organization_role_permissions,
  public.organization_memberships,
  public.property_assignments
to authenticated;

grant select, insert, update, delete on table
  public.organizations,
  public.organization_onboardings,
  public.properties,
  public.unit_categories,
  public.units,
  public.organization_roles,
  public.organization_role_permissions,
  public.organization_memberships,
  public.property_assignments
to service_role;

revoke all privileges on table app_private.audit_events
  from public, anon, authenticated, service_role;
grant select, insert on table app_private.audit_events to service_role;

-- Idempotent, conflict-detecting onboarding seed. Existing facts are never
-- silently overwritten. Any conflict aborts the transaction for review.
do $seed$
declare
  seed_organization_id uuid;
  seed_onboarding_id uuid;
  seed_property_id uuid;
  seed_value text;
  seed_integer integer;
  seed_lifecycle_status text;
  seed_source_kind text;
  seed_source_reference text;
  seed_confirmation_status text;
  seeded_category_count integer;
begin
  insert into public.organizations (
    external_key,
    display_name,
    lifecycle_status
  ) values (
    'riad-tifawt',
    'Riad Tifawt',
    'onboarding'
  )
  on conflict (external_key) do nothing;

  select id, display_name, lifecycle_status
    into strict seed_organization_id, seed_value, seed_lifecycle_status
  from public.organizations
  where external_key = 'riad-tifawt';

  if seed_value <> 'Riad Tifawt' or seed_lifecycle_status <> 'onboarding' then
    raise exception 'Existing riad-tifawt organization conflicts with the founder-provided onboarding facts';
  end if;

  insert into public.organization_onboardings (
    organization_id,
    external_key,
    source_kind,
    source_reference,
    asserted_on,
    confirmation_status
  ) values (
    seed_organization_id,
    'project-lead-instruction-2026-08-13',
    'project_lead_instruction',
    'Active project conversation dated 2026-08-13',
    date '2026-08-13',
    'pending_customer_confirmation'
  )
  on conflict (organization_id, external_key) do nothing;

  select id, source_kind, source_reference, confirmation_status
    into strict
      seed_onboarding_id,
      seed_source_kind,
      seed_source_reference,
      seed_confirmation_status
  from public.organization_onboardings
  where organization_id = seed_organization_id
    and external_key = 'project-lead-instruction-2026-08-13'
    and asserted_on = date '2026-08-13';

  if seed_source_kind <> 'project_lead_instruction'
    or seed_source_reference <> 'Active project conversation dated 2026-08-13'
    or seed_confirmation_status <> 'pending_customer_confirmation' then
    raise exception 'Existing Riad Tifawt onboarding source conflicts with the recorded founder instruction';
  end if;

  insert into public.properties (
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
    seed_organization_id,
    seed_onboarding_id,
    'riad-tifawt-ouarzazate',
    'Riad Tifawt',
    'Ouarzazate',
    'MA',
    null,
    12,
    'onboarding'
  )
  on conflict (organization_id, external_key) do nothing;

  select id, display_name, declared_unit_count, lifecycle_status
    into strict seed_property_id, seed_value, seed_integer, seed_lifecycle_status
  from public.properties
  where organization_id = seed_organization_id
    and external_key = 'riad-tifawt-ouarzazate'
    and onboarding_id = seed_onboarding_id
    and city = 'Ouarzazate'
    and country_code = 'MA';

  if seed_value <> 'Riad Tifawt'
    or seed_integer <> 12
    or seed_lifecycle_status <> 'onboarding' then
    raise exception 'Existing Riad Tifawt property conflicts with the founder-provided facts';
  end if;

  insert into public.unit_categories (
    organization_id,
    property_id,
    onboarding_id,
    external_key,
    display_name,
    declared_unit_count,
    sort_order
  ) values
    (
      seed_organization_id,
      seed_property_id,
      seed_onboarding_id,
      'room',
      'Room',
      7,
      10
    ),
    (
      seed_organization_id,
      seed_property_id,
      seed_onboarding_id,
      'suite',
      'Suite',
      5,
      20
    )
  on conflict (organization_id, property_id, external_key) do nothing;

  select count(*)
    into seeded_category_count
  from public.unit_categories
  where organization_id = seed_organization_id
    and property_id = seed_property_id
    and onboarding_id = seed_onboarding_id
    and lifecycle_status = 'active'
    and (
      (external_key = 'room' and display_name = 'Room' and declared_unit_count = 7)
      or (external_key = 'suite' and display_name = 'Suite' and declared_unit_count = 5)
    );

  if seeded_category_count <> 2 then
    raise exception 'Existing Riad Tifawt category data conflicts with the founder-provided 7 room / 5 suite split';
  end if;

end;
$seed$;

commit;
