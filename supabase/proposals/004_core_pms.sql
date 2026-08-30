-- LOCAL PROPOSAL ONLY. Do not apply directly to any Supabase project.
-- Depends on ordered migrations 20260820000001_initial_tenancy.sql and
-- 20260820000002_access_control.sql. The access migration supersedes the older
-- invitation proposals with access_invitations + initial_owner_capabilities.
--
-- Core, single-property PMS operations using only synthetic or explicitly
-- customer-entered records. This proposal deliberately defines no passport,
-- CIN, STDN, tax, invoice, payment, contact, rate, or raw-image field. Those
-- contracts remain unavailable until the project authorities approve them.
--
-- Rollback: the proposal is one transaction and rolls back completely if any
-- statement fails. After operational rows exist, rollback must be a reviewed
-- forward migration/export, never an ad-hoc DROP that destroys business data.
-- Runtime secret contract: mutation RPCs fail closed until Supabase Vault has
-- exactly one `avenix-pms-command-hmac-v1` secret containing 32 random bytes
-- in standard base64. No migration or test fixture is a production key source.

begin;

do $preflight$
declare
  required_relation text;
  required_function text;
  migration_role_bypasses_rls boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Core PMS proposal must be reviewed and run as the Supabase postgres migration owner';
  end if;

  select role.rolbypassrls
    into strict migration_role_bypasses_rls
  from pg_catalog.pg_roles as role
  where role.rolname = current_user;

  if not migration_role_bypasses_rls then
    raise exception 'The postgres migration owner must retain BYPASSRLS for forced-RLS command functions';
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
    'app_private.audit_events',
    'app_private.access_invitations',
    'app_private.initial_owner_capabilities'
  ] loop
    if to_regclass(required_relation) is null then
      raise exception 'Required relation % is missing; apply and verify ordered migrations 001-002 first', required_relation;
    end if;
  end loop;

  foreach required_function in array array[
    'app_private.set_updated_at()',
    'app_private.prevent_audit_mutation()',
    'app_private.prevent_identity_reparenting()',
    'app_private.has_property_permission(uuid,uuid,text)'
  ] loop
    if to_regprocedure(required_function) is null then
      raise exception 'Required function % is missing; apply and verify ordered migrations 001-002 first', required_function;
    end if;
  end loop;

  if to_regprocedure('extensions.hmac(bytea,bytea,text)') is null then
    raise exception 'pgcrypto hmac(bytea,bytea,text) must exist in the extensions schema';
  end if;

  if to_regclass('vault.decrypted_secrets') is not null
    and (
      has_table_privilege('anon', 'vault.decrypted_secrets', 'SELECT')
      or has_table_privilege('authenticated', 'vault.decrypted_secrets', 'SELECT')
      or has_table_privilege('service_role', 'vault.decrypted_secrets', 'SELECT')
    ) then
    raise exception 'Supabase Vault decrypted secrets must not be readable by API roles';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_class as relation
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = relation.relnamespace
    where namespace.nspname = 'app_private'
      and relation.relname in (
        'room_allocations',
        'reservation_occupants',
        'unit_operational_statuses',
        'pms_command_ledger',
        'pms_business_events'
      )
  ) then
    raise exception 'A core PMS relation already exists; stop and reconcile migration history';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc as procedure
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = procedure.pronamespace
    where namespace.nspname = 'public'
      and procedure.proname like 'pms_%'
  ) then
    raise exception 'A public pms_* routine already exists; stop and reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

create extension if not exists btree_gist with schema extensions;

-- These are product permissions, not grants inferred from a user-controlled
-- JWT. Proposal 003 establishes the two pilot roles before this additive set.
insert into public.organization_role_permissions (
  organization_id,
  role_id,
  permission_key
)
select role.organization_id, role.id, permission.permission_key
from public.organization_roles as role
join public.organizations as organization
  on organization.id = role.organization_id
cross join lateral (
  values
    ('pms.workspace.read'),
    ('pms.reservation.manage'),
    ('pms.occupant.read'),
    ('pms.occupant.manage'),
    ('pms.stay.transition'),
    ('pms.unit_status.manage'),
    ('pms.unit_block.manage')
) as permission(permission_key)
where role.external_key in ('owner', 'receptionist')
  and role.lifecycle_status = 'active'
  and organization.external_key = 'riad-tifawt'
on conflict (organization_id, role_id, permission_key) do nothing;

insert into public.organization_role_permissions (
  organization_id,
  role_id,
  permission_key
)
select role.organization_id, role.id, permission.permission_key
from public.organization_roles as role
join public.organizations as organization
  on organization.id = role.organization_id
cross join lateral (
  values
    ('pms.inventory.configure'),
    ('pms.audit.read')
) as permission(permission_key)
where role.external_key = 'owner'
  and role.is_privileged
  and role.lifecycle_status = 'active'
  and organization.external_key = 'riad-tifawt'
on conflict (organization_id, role_id, permission_key) do nothing;

do $verify_pilot_permissions$
declare
  observed_owner_permissions text[];
  observed_receptionist_permissions text[];
begin
  select array_agg(permission.permission_key order by permission.permission_key)
    into strict observed_owner_permissions
  from public.organizations as organization
  join public.organization_roles as role
    on role.organization_id = organization.id
   and role.external_key = 'owner'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
  where organization.external_key = 'riad-tifawt';

  if observed_owner_permissions is distinct from array[
    'inventory.read',
    'membership.read',
    'membership.reception.manage',
    'organization.onboarding.read',
    'organization.read',
    'pms.audit.read',
    'pms.inventory.configure',
    'pms.occupant.manage',
    'pms.occupant.read',
    'pms.reservation.manage',
    'pms.stay.transition',
    'pms.unit_block.manage',
    'pms.unit_status.manage',
    'pms.workspace.read',
    'property.read'
  ]::text[] then
    raise exception 'Owner permissions differ from the exact reviewed core PMS set';
  end if;

  select array_agg(permission.permission_key order by permission.permission_key)
    into strict observed_receptionist_permissions
  from public.organizations as organization
  join public.organization_roles as role
    on role.organization_id = organization.id
   and role.external_key = 'receptionist'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
  where organization.external_key = 'riad-tifawt';

  if observed_receptionist_permissions is distinct from array[
    'inventory.read',
    'organization.onboarding.read',
    'organization.read',
    'pms.occupant.manage',
    'pms.occupant.read',
    'pms.reservation.manage',
    'pms.stay.transition',
    'pms.unit_block.manage',
    'pms.unit_status.manage',
    'pms.workspace.read',
    'property.read'
  ]::text[] then
    raise exception 'Receptionist permissions differ from the exact reviewed core PMS set';
  end if;
end;
$verify_pilot_permissions$;

create unique index units_property_display_label_ci_uq
  on public.units (
    organization_id,
    property_id,
    lower(btrim(display_label))
  )
  where lifecycle_status <> 'retired';

-- Reservations and room blocks deliberately share one allocation relation.
-- This is what lets one exclusion constraint protect availability across both
-- domains under concurrent inserts and updates.
create table app_private.room_allocations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  unit_id uuid not null,
  allocation_kind text not null,
  allocation_status text not null,
  starts_on date not null,
  ends_on date not null,
  occupied_dates daterange generated always as (
    daterange(starts_on, ends_on, '[)')
  ) stored,
  booking_kind text,
  block_reason_code text,
  created_by_user_id uuid not null,
  updated_by_user_id uuid not null,
  status_changed_at timestamptz not null default statement_timestamp(),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  version bigint not null default 1,

  constraint room_allocations_unit_fk
    foreign key (organization_id, property_id, unit_id)
    references public.units (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint room_allocations_created_actor_fk
    foreign key (organization_id, created_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint room_allocations_updated_actor_fk
    foreign key (organization_id, updated_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint room_allocations_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint room_allocations_kind_ck
    check (allocation_kind in ('reservation', 'block')),
  constraint room_allocations_status_ck
    check (allocation_status in (
      'confirmed',
      'checked_in',
      'checked_out',
      'cancelled',
      'no_show',
      'blocked',
      'released'
    )),
  constraint room_allocations_dates_ck
    check (ends_on > starts_on),
  constraint room_allocations_shape_ck
    check (
      (
        allocation_kind = 'reservation'
        and allocation_status in (
          'confirmed', 'checked_in', 'checked_out', 'cancelled', 'no_show'
        )
        and booking_kind in ('advance', 'walk_in')
        and block_reason_code is null
      )
      or (
        allocation_kind = 'block'
        and allocation_status in ('blocked', 'released')
        and booking_kind is null
        and block_reason_code in (
          'maintenance',
          'deep_cleaning',
          'safety_inspection',
          'owner_use',
          'operational_hold'
        )
      )
    ),
  constraint room_allocations_version_ck
    check (version > 0),
  constraint room_allocations_no_active_overlap_excl
    exclude using gist (
      organization_id with =,
      property_id with =,
      unit_id with =,
      occupied_dates with &&
    )
    where (allocation_status in ('confirmed', 'checked_in', 'blocked'))
    deferrable initially immediate
);

comment on table app_private.room_allocations is
  'Private reservation/block allocation ledger. Dates are property business dates with half-open [start,end) semantics.';
comment on column app_private.room_allocations.block_reason_code is
  'Controlled operational code only: maintenance, deep_cleaning, safety_inspection, owner_use, or operational_hold. Human free text is deliberately unsupported.';

create table app_private.reservation_occupants (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  reservation_id uuid not null,
  given_names text not null,
  family_name text not null,
  is_primary boolean not null default false,
  created_by_user_id uuid not null,
  updated_by_user_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  version bigint not null default 1,

  constraint reservation_occupants_reservation_fk
    foreign key (organization_id, property_id, reservation_id)
    references app_private.room_allocations (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint reservation_occupants_created_actor_fk
    foreign key (organization_id, created_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint reservation_occupants_updated_actor_fk
    foreign key (organization_id, updated_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint reservation_occupants_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint reservation_occupants_given_names_ck
    check (
      char_length(btrim(given_names)) between 1 and 120
      and given_names !~ '[[:cntrl:]]'
    ),
  constraint reservation_occupants_family_name_ck
    check (
      char_length(btrim(family_name)) between 1 and 120
      and family_name !~ '[[:cntrl:]]'
    ),
  constraint reservation_occupants_version_ck
    check (version > 0)
);

comment on table app_private.reservation_occupants is
  'Reservation-scoped minimum operational names. This is not an STDN/legal identity schema and stores no document number, document image, nationality, birth data, contact detail, or reusable guest profile.';

create unique index reservation_occupants_one_primary_uq
  on app_private.reservation_occupants (
    organization_id,
    property_id,
    reservation_id
  )
  where is_primary;

create table app_private.unit_operational_statuses (
  organization_id uuid not null,
  property_id uuid not null,
  unit_id uuid not null,
  operational_status text not null,
  changed_by_user_id uuid not null,
  changed_at timestamptz not null default statement_timestamp(),
  version bigint not null default 1,

  constraint unit_operational_statuses_pk
    primary key (organization_id, property_id, unit_id),
  constraint unit_operational_statuses_unit_fk
    foreign key (organization_id, property_id, unit_id)
    references public.units (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint unit_operational_statuses_actor_fk
    foreign key (organization_id, changed_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint unit_operational_statuses_status_ck
    check (operational_status in (
      'ready', 'dirty', 'cleaning', 'inspection_required'
    )),
  constraint unit_operational_statuses_version_ck
    check (version > 0)
);

comment on table app_private.unit_operational_statuses is
  'Current operator-confirmed room readiness. Availability blocks remain separate allocations and unit retirement remains public.units lifecycle state.';

create table app_private.pms_command_ledger (
  organization_id uuid not null,
  property_id uuid not null,
  actor_user_id uuid not null,
  request_id uuid not null,
  command_name text not null,
  request_hmac_key_version smallint not null,
  request_hmac_sha256 bytea not null,
  response_body jsonb not null,
  completed_at timestamptz not null default statement_timestamp(),

  constraint pms_command_ledger_pk
    primary key (organization_id, actor_user_id, request_id),
  constraint pms_command_ledger_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint pms_command_ledger_actor_fk
    foreign key (organization_id, actor_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint pms_command_ledger_actor_request_uq
    unique (actor_user_id, request_id),
  constraint pms_command_ledger_command_name_ck
    check (command_name ~ '^pms\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint pms_command_ledger_request_hmac_ck
    check (
      request_hmac_key_version > 0
      and octet_length(request_hmac_sha256) = 32
    ),
  constraint pms_command_ledger_response_ck
    check (
      jsonb_typeof(response_body) = 'object'
      and case
        when command_name = 'pms.inventory.configure' then
          response_body ?& array['property_id', 'configured_unit_count']
          and response_body - array['property_id', 'configured_unit_count'] = '{}'::jsonb
          and jsonb_typeof(response_body -> 'property_id') = 'string'
          and jsonb_typeof(response_body -> 'configured_unit_count') = 'number'
          and (response_body ->> 'configured_unit_count')::integer > 0
        when command_name = 'pms.property.activate' then
          response_body ?& array[
            'organization_id', 'property_id', 'lifecycle_status',
            'timezone_name', 'onboarding_confirmation_status'
          ]
          and response_body - array[
            'organization_id', 'property_id', 'lifecycle_status',
            'timezone_name', 'onboarding_confirmation_status'
          ] = '{}'::jsonb
          and response_body ->> 'lifecycle_status' = 'active'
          and response_body ->> 'onboarding_confirmation_status' = 'confirmed_by_customer'
          and jsonb_typeof(response_body -> 'timezone_name') = 'string'
        when command_name in (
          'pms.reservation.create',
          'pms.reservation.update',
          'pms.reservation.transition',
          'pms.unit_block.create',
          'pms.unit_block.release'
        ) then
          response_body ?& array[
            'id', 'unit_id', 'allocation_kind', 'status', 'start_date',
            'end_date', 'booking_kind', 'version'
          ]
          and response_body - array[
            'id', 'unit_id', 'allocation_kind', 'status', 'start_date',
            'end_date', 'booking_kind', 'version'
          ] = '{}'::jsonb
          and jsonb_typeof(response_body -> 'id') = 'string'
          and jsonb_typeof(response_body -> 'unit_id') = 'string'
          and jsonb_typeof(response_body -> 'version') = 'number'
          and (response_body ->> 'version')::bigint > 0
          and (
            (
              command_name like 'pms.reservation.%'
              and response_body ->> 'allocation_kind' = 'reservation'
              and response_body ->> 'status' in (
                'confirmed', 'checked_in', 'checked_out', 'cancelled', 'no_show'
              )
              and response_body ->> 'booking_kind' in ('advance', 'walk_in')
            )
            or (
              command_name like 'pms.unit_block.%'
              and response_body ->> 'allocation_kind' = 'block'
              and response_body ->> 'status' in ('blocked', 'released')
              and response_body -> 'booking_kind' = 'null'::jsonb
            )
          )
        when command_name = 'pms.unit_status.set' then
          response_body ?& array['unit_id', 'operational_status', 'version']
          and response_body - array['unit_id', 'operational_status', 'version'] = '{}'::jsonb
          and jsonb_typeof(response_body -> 'unit_id') = 'string'
          and response_body ->> 'operational_status' in (
            'ready', 'dirty', 'cleaning', 'inspection_required'
          )
          and jsonb_typeof(response_body -> 'version') = 'number'
          and (response_body ->> 'version')::bigint > 0
        when command_name in ('pms.occupant.add', 'pms.occupant.update') then
          response_body ?& array['id', 'reservation_id', 'is_primary', 'version']
          and response_body - array['id', 'reservation_id', 'is_primary', 'version'] = '{}'::jsonb
          and jsonb_typeof(response_body -> 'id') = 'string'
          and jsonb_typeof(response_body -> 'reservation_id') = 'string'
          and jsonb_typeof(response_body -> 'is_primary') = 'boolean'
          and jsonb_typeof(response_body -> 'version') = 'number'
          and (response_body ->> 'version')::bigint > 0
        when command_name = 'pms.occupant.remove' then
          response_body ?& array['occupant_id', 'reservation_id', 'removed']
          and response_body - array['occupant_id', 'reservation_id', 'removed'] = '{}'::jsonb
          and jsonb_typeof(response_body -> 'occupant_id') = 'string'
          and jsonb_typeof(response_body -> 'reservation_id') = 'string'
          and response_body -> 'removed' = 'true'::jsonb
        else false
      end
    )
);

comment on table app_private.pms_command_ledger is
  'Immutable successful-command ledger. Full normalized inputs are compared through a versioned server-keyed HMAC; raw names, labels, confirmation references, and other caller input are never stored in this ledger.';

create table app_private.pms_business_events (
  id bigint generated always as identity primary key,
  organization_id uuid not null,
  property_id uuid not null,
  actor_user_id uuid not null,
  event_type text not null,
  entity_kind text not null,
  entity_id uuid not null,
  from_state text,
  to_state text,
  request_id uuid not null,
  event_details jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint pms_business_events_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint pms_business_events_actor_fk
    foreign key (organization_id, actor_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint pms_business_events_event_type_ck
    check (event_type ~ '^pms\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint pms_business_events_entity_kind_ck
    check (entity_kind in ('property', 'unit', 'reservation', 'block', 'occupant')),
  constraint pms_business_events_state_ck
    check (
      (from_state is null or from_state ~ '^[a-z][a-z0-9_]*$')
      and (to_state is null or to_state ~ '^[a-z][a-z0-9_]*$')
    ),
  constraint pms_business_events_details_ck
    check (jsonb_typeof(event_details) = 'object')
);

comment on table app_private.pms_business_events is
  'Append-only, PII-minimized business state evidence. Names, block reasons, document fields, contacts, and free text do not belong in event_details.';

create index room_allocations_property_period_idx
  on app_private.room_allocations using gist (
    organization_id,
    property_id,
    occupied_dates
  );

create index room_allocations_unit_status_idx
  on app_private.room_allocations (
    organization_id,
    property_id,
    unit_id,
    allocation_status,
    starts_on,
    ends_on
  );

create index reservation_occupants_reservation_idx
  on app_private.reservation_occupants (
    organization_id,
    property_id,
    reservation_id,
    is_primary desc,
    created_at
  );

create index pms_business_events_property_time_idx
  on app_private.pms_business_events (
    organization_id,
    property_id,
    occurred_at desc,
    id desc
  );

create index pms_business_events_entity_idx
  on app_private.pms_business_events (
    organization_id,
    property_id,
    entity_kind,
    entity_id,
    id
  );

create trigger room_allocations_set_updated_at
before update on app_private.room_allocations
for each row execute function app_private.set_updated_at();

create trigger reservation_occupants_set_updated_at
before update on app_private.reservation_occupants
for each row execute function app_private.set_updated_at();

create trigger room_allocations_prevent_identity_reparenting
before update of id, organization_id, property_id, allocation_kind
on app_private.room_allocations
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.allocation_kind is distinct from new.allocation_kind
)
execute function app_private.prevent_identity_reparenting();

create trigger reservation_occupants_prevent_identity_reparenting
before update of id, organization_id, property_id, reservation_id
on app_private.reservation_occupants
for each row
when (
  old.id is distinct from new.id
  or old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.reservation_id is distinct from new.reservation_id
)
execute function app_private.prevent_identity_reparenting();

create trigger unit_operational_statuses_prevent_identity_reparenting
before update of organization_id, property_id, unit_id
on app_private.unit_operational_statuses
for each row
when (
  old.organization_id is distinct from new.organization_id
  or old.property_id is distinct from new.property_id
  or old.unit_id is distinct from new.unit_id
)
execute function app_private.prevent_identity_reparenting();

create trigger pms_command_ledger_prevent_update_delete
before update or delete on app_private.pms_command_ledger
for each row execute function app_private.prevent_audit_mutation();

create trigger pms_command_ledger_prevent_truncate
before truncate on app_private.pms_command_ledger
for each statement execute function app_private.prevent_audit_mutation();

create trigger pms_business_events_prevent_update_delete
before update or delete on app_private.pms_business_events
for each row execute function app_private.prevent_audit_mutation();

create trigger pms_business_events_prevent_truncate
before truncate on app_private.pms_business_events
for each statement execute function app_private.prevent_audit_mutation();

create or replace function app_private.assert_reservation_occupant_parent()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if not exists (
    select 1
    from app_private.room_allocations as allocation
    where allocation.organization_id = new.organization_id
      and allocation.property_id = new.property_id
      and allocation.id = new.reservation_id
      and allocation.allocation_kind = 'reservation'
  ) then
    raise exception using
      errcode = '23514',
      message = 'An occupant must belong to a same-tenant reservation allocation';
  end if;

  return new;
end;
$$;

alter function app_private.assert_reservation_occupant_parent() owner to postgres;
revoke all on function app_private.assert_reservation_occupant_parent()
  from public, anon, authenticated, service_role;

create trigger reservation_occupants_assert_parent
before insert or update of organization_id, property_id, reservation_id
on app_private.reservation_occupants
for each row execute function app_private.assert_reservation_occupant_parent();

create or replace function app_private.log_pms_denial(
  p_reason_code text,
  p_resource_kind text,
  p_resource_id uuid,
  p_request_identifier uuid default null
)
returns void
language plpgsql
volatile
security invoker
set search_path = ''
as $$
#variable_conflict error
declare
  safe_reason_code text;
  safe_resource_kind text;
  correlation_id uuid := coalesce(p_request_identifier, gen_random_uuid());
begin
  safe_reason_code := case
    when p_reason_code in (
      'authentication.aal2_required',
      'authorization.invalid_request',
      'authorization.property_access_denied',
      'authorization.resource_access_denied'
    ) then p_reason_code
    else 'authorization.unspecified'
  end;

  safe_resource_kind := case
    when p_resource_kind in (
      'property', 'reservation', 'block', 'unit', 'occupant'
    ) then p_resource_kind
    else 'unknown'
  end;

  -- PostgreSQL LOG output is external to the transaction and therefore
  -- survives the fail-closed exception that follows. Values are typed UUIDs
  -- and fixed codes only: never add email, name, reason text, request bodies,
  -- JWTs, or other caller-controlled text to this event.
  raise log '%', jsonb_build_object(
    'schema_version', 1,
    'event_code', 'avenix.authorization.denied',
    'reason_code', safe_reason_code,
    'actor_user_id', (select auth.uid()),
    'resource_kind', safe_resource_kind,
    'resource_id', p_resource_id,
    'correlation_id', correlation_id
  )::text;
end;
$$;

alter function app_private.log_pms_denial(text, text, uuid, uuid) owner to postgres;
revoke all on function app_private.log_pms_denial(text, text, uuid, uuid)
  from public, anon, authenticated, service_role;

comment on function app_private.log_pms_denial(text, text, uuid, uuid) is
  'Fixed-schema, PII-free authorization-denial telemetry. Production release requires restricted log export, retention, repeated-denial alerts, redaction tests, and an alert-delivery exercise.';

create or replace function app_private.require_pms_property_permission(
  p_target_property_id uuid,
  p_required_permission text,
  p_request_identifier uuid
)
returns table (
  actor_user_id uuid,
  actor_organization_id uuid,
  actor_property_id uuid,
  property_lifecycle_status text,
  property_timezone_name text,
  property_onboarding_id uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  resolved_actor_user_id uuid := (select auth.uid());
  resolved_organization_id uuid;
  resolved_property_lifecycle_status text;
  resolved_property_timezone_name text;
  resolved_property_onboarding_id uuid;
begin
  if resolved_actor_user_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    perform app_private.log_pms_denial(
      'authentication.aal2_required',
      'property',
      p_target_property_id,
      p_request_identifier
    );
    raise exception using
      errcode = '42501',
      message = 'Authenticated AAL2 access is required';
  end if;

  if p_target_property_id is null
    or p_required_permission !~ '^pms\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$' then
    perform app_private.log_pms_denial(
      'authorization.invalid_request',
      'property',
      p_target_property_id,
      p_request_identifier
    );
    raise exception using
      errcode = '22023',
      message = 'A property and valid PMS permission are required';
  end if;

  select
    property.organization_id,
    property.lifecycle_status,
    property.timezone_name,
    property.onboarding_id
    into
      resolved_organization_id,
      resolved_property_lifecycle_status,
      resolved_property_timezone_name,
      resolved_property_onboarding_id
  from public.properties as property
  join public.organizations as organization
    on organization.id = property.organization_id
  join public.property_assignments as assignment
    on assignment.organization_id = property.organization_id
   and assignment.property_id = property.id
   and assignment.user_id = resolved_actor_user_id
  join public.organization_memberships as membership
    on membership.organization_id = assignment.organization_id
   and membership.user_id = assignment.user_id
   and membership.membership_status = 'active'
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
   and role.lifecycle_status = 'active'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
   and permission.permission_key = p_required_permission
  where property.id = p_target_property_id
    and organization.lifecycle_status in ('onboarding', 'active')
    and property.lifecycle_status in ('onboarding', 'active');

  if not found then
    perform app_private.log_pms_denial(
      'authorization.property_access_denied',
      'property',
      p_target_property_id,
      p_request_identifier
    );
    raise exception using
      errcode = '42501',
      message = 'Property access is not authorized';
  end if;

  return query select
    resolved_actor_user_id,
    resolved_organization_id,
    p_target_property_id,
    resolved_property_lifecycle_status,
    resolved_property_timezone_name,
    resolved_property_onboarding_id;
end;
$$;

alter function app_private.require_pms_property_permission(uuid, text, uuid) owner to postgres;
revoke all on function app_private.require_pms_property_permission(uuid, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.pms_active_command_hmac_key_version()
returns smallint
language sql
immutable
security invoker
set search_path = ''
as $$
  -- Rotation is a reviewed migration: add the new Vault secret first, change
  -- this value, and retain old versions while their idempotency receipts live.
  select 1::smallint;
$$;

alter function app_private.pms_active_command_hmac_key_version() owner to postgres;
revoke all on function app_private.pms_active_command_hmac_key_version()
  from public, anon, authenticated, service_role;

create or replace function app_private.pms_command_hmac_key(
  p_key_version smallint
)
returns bytea
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  secret_name text := 'avenix-pms-command-hmac-v' || p_key_version::text;
  secret_count bigint;
  encoded_secret text;
  decoded_secret bytea;
begin
  if p_key_version is null or p_key_version <= 0 then
    raise exception using
      errcode = '55000',
      message = 'PMS command integrity key is unavailable';
  end if;

  -- Supabase Vault is the production key contract. No key or fallback value
  -- is committed in this migration. The decrypted view must remain denied to
  -- API roles; only this postgres-owned, non-executable helper reads it.
  if to_regclass('vault.decrypted_secrets') is null then
    raise exception using
      errcode = '55000',
      message = 'PMS command integrity key is unavailable';
  end if;

  if has_table_privilege('anon', 'vault.decrypted_secrets', 'SELECT')
    or has_table_privilege('authenticated', 'vault.decrypted_secrets', 'SELECT')
    or has_table_privilege('service_role', 'vault.decrypted_secrets', 'SELECT') then
    raise exception using
      errcode = '55000',
      message = 'PMS command integrity key is unavailable';
  end if;

  execute
    'select count(*), min(decrypted_secret::text) from vault.decrypted_secrets where name = $1'
    into strict secret_count, encoded_secret
    using secret_name;

  if secret_count <> 1
    or encoded_secret is null
    or char_length(encoded_secret) <> 44
    or encoded_secret !~ '^[A-Za-z0-9+/]{43}=$' then
    raise exception using
      errcode = '55000',
      message = 'PMS command integrity key is unavailable';
  end if;

  begin
    decoded_secret := decode(encoded_secret, 'base64');
  exception
    when others then
      raise exception using
        errcode = '55000',
        message = 'PMS command integrity key is unavailable';
  end;

  if octet_length(decoded_secret) <> 32 then
    raise exception using
      errcode = '55000',
      message = 'PMS command integrity key is unavailable';
  end if;

  return decoded_secret;
end;
$$;

alter function app_private.pms_command_hmac_key(smallint) owner to postgres;
revoke all on function app_private.pms_command_hmac_key(smallint)
  from public, anon, authenticated, service_role;

comment on function app_private.pms_command_hmac_key(smallint) is
  'Fail-closed key resolver for the unique Supabase Vault secret avenix-pms-command-hmac-v{version}. The secret is exactly 32 random bytes encoded as 44-character standard base64.';

create or replace function app_private.pms_request_hmac(
  p_normalized_request jsonb,
  p_key_version smallint
)
returns bytea
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
begin
  if jsonb_typeof(p_normalized_request) <> 'object' then
    raise exception using
      errcode = '22023',
      message = 'A normalized command object is required';
  end if;

  return extensions.hmac(
    convert_to(p_normalized_request::text, 'UTF8'),
    app_private.pms_command_hmac_key(p_key_version),
    'sha256'
  );
end;
$$;

alter function app_private.pms_request_hmac(jsonb, smallint) owner to postgres;
revoke all on function app_private.pms_request_hmac(jsonb, smallint)
  from public, anon, authenticated, service_role;

comment on function app_private.pms_request_hmac(jsonb, smallint) is
  'Computes HMAC-SHA-256 over PostgreSQL jsonb canonical text. Callers pass every normalized command input; the raw object is compared transiently and never written to the idempotency ledger.';

create or replace function app_private.begin_pms_command(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_actor_user_id uuid,
  p_request_identifier uuid,
  p_requested_command_name text,
  p_normalized_request jsonb
)
returns table (
  is_replay boolean,
  cached_response jsonb,
  request_hmac_key_version smallint,
  request_hmac_sha256 bytea
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  existing_command_name text;
  existing_property_id uuid;
  existing_hmac_key_version smallint;
  existing_request_hmac bytea;
  existing_response jsonb;
  selected_hmac_key_version smallint;
  selected_request_hmac bytea;
begin
  if p_target_organization_id is null
    or p_target_property_id is null
    or p_actor_user_id is null
    or p_request_identifier is null
    or p_requested_command_name !~ '^pms\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'
    or jsonb_typeof(p_normalized_request) <> 'object' then
    raise exception using
      errcode = '22023',
      message = 'A complete idempotent command identity is required';
  end if;

  -- A command takes exactly one advisory lock before any row lock. This makes
  -- replay races deterministic without creating multi-lock deadlock cycles.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      p_actor_user_id::text || ':' || p_request_identifier::text,
      0
    )
  );

  select
    ledger.command_name,
    ledger.property_id,
    ledger.request_hmac_key_version,
    ledger.request_hmac_sha256,
    ledger.response_body
    into
      existing_command_name,
      existing_property_id,
      existing_hmac_key_version,
      existing_request_hmac,
      existing_response
  from app_private.pms_command_ledger as ledger
  where ledger.organization_id = p_target_organization_id
    and ledger.actor_user_id = p_actor_user_id
    and ledger.request_id = p_request_identifier;

  if found then
    selected_request_hmac := app_private.pms_request_hmac(
      p_normalized_request,
      existing_hmac_key_version
    );

    if existing_command_name <> p_requested_command_name
      or existing_property_id <> p_target_property_id
      or existing_request_hmac <> selected_request_hmac then
      raise exception using
        errcode = '22023',
        message = 'The request identifier is already bound to a different command';
    end if;

    return query select
      true,
      existing_response,
      existing_hmac_key_version,
      existing_request_hmac;
    return;
  end if;

  selected_hmac_key_version := app_private.pms_active_command_hmac_key_version();
  selected_request_hmac := app_private.pms_request_hmac(
    p_normalized_request,
    selected_hmac_key_version
  );

  return query select
    false,
    null::jsonb,
    selected_hmac_key_version,
    selected_request_hmac;
end;
$$;

alter function app_private.begin_pms_command(uuid, uuid, uuid, uuid, text, jsonb) owner to postgres;
revoke all on function app_private.begin_pms_command(uuid, uuid, uuid, uuid, text, jsonb)
  from public, anon, authenticated, service_role;

create or replace function app_private.find_pms_command_replay(
  p_actor_user_id uuid,
  p_request_identifier uuid,
  p_requested_command_name text,
  p_normalized_request jsonb
)
returns table (
  replay_found boolean,
  replay_organization_id uuid,
  replay_property_id uuid,
  replay_response jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  existing_record app_private.pms_command_ledger%rowtype;
begin
  if p_actor_user_id is null
    or p_actor_user_id <> (select auth.uid())
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2'
    or p_request_identifier is null
    or p_requested_command_name !~ '^pms\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'
    or jsonb_typeof(p_normalized_request) <> 'object' then
    raise exception using
      errcode = '42501',
      message = 'Authenticated AAL2 command replay access is required';
  end if;

  select ledger.*
    into existing_record
  from app_private.pms_command_ledger as ledger
  where ledger.actor_user_id = p_actor_user_id
    and ledger.request_id = p_request_identifier;

  if not found then
    return query select false, null::uuid, null::uuid, null::jsonb;
    return;
  end if;

  if existing_record.command_name <> p_requested_command_name
    or existing_record.request_hmac_sha256 <> app_private.pms_request_hmac(
      p_normalized_request,
      existing_record.request_hmac_key_version
    ) then
    raise exception using
      errcode = '22023',
      message = 'The request identifier is already bound to a different command';
  end if;

  return query select
    true,
    existing_record.organization_id,
    existing_record.property_id,
    existing_record.response_body;
end;
$$;

alter function app_private.find_pms_command_replay(uuid, uuid, text, jsonb) owner to postgres;
revoke all on function app_private.find_pms_command_replay(uuid, uuid, text, jsonb)
  from public, anon, authenticated, service_role;

create or replace function app_private.lock_pms_request(
  p_actor_user_id uuid,
  p_request_identifier uuid,
  p_resource_kind text default 'unknown',
  p_resource_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
begin
  if p_actor_user_id is null
    or p_actor_user_id <> (select auth.uid())
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    perform app_private.log_pms_denial(
      'authentication.aal2_required',
      p_resource_kind,
      p_resource_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Authenticated AAL2 command access is required';
  end if;

  if p_request_identifier is null then
    perform app_private.log_pms_denial(
      'authorization.invalid_request',
      p_resource_kind,
      p_resource_id,
      null
    );
    raise exception using errcode = '22023', message = 'A command request identifier is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      p_actor_user_id::text || ':' || p_request_identifier::text,
      0
    )
  );
end;
$$;

alter function app_private.lock_pms_request(uuid, uuid, text, uuid) owner to postgres;
revoke all on function app_private.lock_pms_request(uuid, uuid, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.complete_pms_command(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_actor_user_id uuid,
  p_request_identifier uuid,
  p_completed_command_name text,
  p_completed_hmac_key_version smallint,
  p_completed_request_hmac bytea,
  p_completed_response jsonb
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into app_private.pms_command_ledger (
    organization_id,
    property_id,
    actor_user_id,
    request_id,
    command_name,
    request_hmac_key_version,
    request_hmac_sha256,
    response_body
  ) values (
    p_target_organization_id,
    p_target_property_id,
    p_actor_user_id,
    p_request_identifier,
    p_completed_command_name,
    p_completed_hmac_key_version,
    p_completed_request_hmac,
    p_completed_response
  );
$$;

alter function app_private.complete_pms_command(uuid, uuid, uuid, uuid, text, smallint, bytea, jsonb) owner to postgres;
revoke all on function app_private.complete_pms_command(uuid, uuid, uuid, uuid, text, smallint, bytea, jsonb)
  from public, anon, authenticated, service_role;

create or replace function app_private.record_pms_business_event(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_actor_user_id uuid,
  p_recorded_event_type text,
  p_recorded_entity_kind text,
  p_recorded_entity_id uuid,
  p_recorded_from_state text,
  p_recorded_to_state text,
  p_request_identifier uuid,
  p_recorded_details jsonb default '{}'::jsonb
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  recorded_event_id bigint;
begin
  insert into app_private.pms_business_events (
    organization_id,
    property_id,
    actor_user_id,
    event_type,
    entity_kind,
    entity_id,
    from_state,
    to_state,
    request_id,
    event_details
  ) values (
    p_target_organization_id,
    p_target_property_id,
    p_actor_user_id,
    p_recorded_event_type,
    p_recorded_entity_kind,
    p_recorded_entity_id,
    p_recorded_from_state,
    p_recorded_to_state,
    p_request_identifier,
    coalesce(p_recorded_details, '{}'::jsonb)
  )
  returning id into strict recorded_event_id;

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id
  ) values (
    p_target_organization_id,
    p_target_property_id,
    p_actor_user_id,
    'user',
    p_recorded_event_type,
    'succeeded',
    p_recorded_entity_kind,
    p_recorded_entity_id,
    p_request_identifier
  );

  return recorded_event_id;
end;
$$;

alter function app_private.record_pms_business_event(uuid, uuid, uuid, text, text, uuid, text, text, uuid, jsonb) owner to postgres;
revoke all on function app_private.record_pms_business_event(uuid, uuid, uuid, text, text, uuid, text, text, uuid, jsonb)
  from public, anon, authenticated, service_role;

create or replace function public.pms_get_workspace(
  p_target_property_id uuid,
  p_range_start date,
  p_range_end date
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  access_record record;
  response_body jsonb;
begin
  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    p_target_property_id,
    'pms.workspace.read',
    null
  );

  if p_range_start is null
    or p_range_end is null
    or p_range_end <= p_range_start
    or p_range_end - p_range_start > 366 then
    raise exception using
      errcode = '22023',
      message = 'The workspace range must be a positive half-open interval of at most 366 days';
  end if;

  select jsonb_build_object(
    'property', jsonb_build_object(
      'id', property.id,
      'organization_id', property.organization_id,
      'display_name', property.display_name,
      'city', property.city,
      'country_code', property.country_code,
      'timezone_name', property.timezone_name,
      'lifecycle_status', property.lifecycle_status,
      'onboarding_confirmation_status', onboarding.confirmation_status
    ),
    'categories', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', category.id,
          'external_key', category.external_key,
          'display_name', category.display_name,
          'declared_unit_count', category.declared_unit_count,
          'sort_order', category.sort_order,
          'lifecycle_status', category.lifecycle_status
        )
        order by category.sort_order, category.display_name, category.id
      )
      from public.unit_categories as category
      where category.organization_id = property.organization_id
        and category.property_id = property.id
    ), '[]'::jsonb),
    'units', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', unit.id,
          'category_id', unit.unit_category_id,
          'category_external_key', category.external_key,
          'external_key', unit.external_key,
          'display_label', unit.display_label,
          'lifecycle_status', unit.lifecycle_status,
          'operational_status', status.operational_status,
          'status_version', status.version
        )
        order by category.sort_order, unit.display_label, unit.id
      )
      from public.units as unit
      join public.unit_categories as category
        on category.organization_id = unit.organization_id
       and category.property_id = unit.property_id
       and category.id = unit.unit_category_id
      left join app_private.unit_operational_statuses as status
        on status.organization_id = unit.organization_id
       and status.property_id = unit.property_id
       and status.unit_id = unit.id
      where unit.organization_id = property.organization_id
        and unit.property_id = property.id
    ), '[]'::jsonb),
    'allocations', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', allocation.id,
          'unit_id', allocation.unit_id,
          'allocation_kind', allocation.allocation_kind,
          'status', allocation.allocation_status,
          'start_date', allocation.starts_on,
          'end_date', allocation.ends_on,
          'booking_kind', allocation.booking_kind,
          'block_reason_code', allocation.block_reason_code,
          'version', allocation.version
        )
        order by allocation.starts_on, allocation.ends_on, allocation.id
      )
      from app_private.room_allocations as allocation
      where allocation.organization_id = property.organization_id
        and allocation.property_id = property.id
        and allocation.occupied_dates && daterange(p_range_start, p_range_end, '[)')
    ), '[]'::jsonb),
    'unavailable', jsonb_build_object(
      'structured_identity_fields', 'unavailable_pending_authoritative_requirements',
      'stdn_export', 'unavailable_pending_authoritative_requirements',
      'tax_invoice_fields', 'unavailable_pending_authoritative_requirements',
      'raw_identity_images', 'not_supported'
    )
  )
    into response_body
  from public.properties as property
  join public.organization_onboardings as onboarding
    on onboarding.organization_id = property.organization_id
   and onboarding.id = property.onboarding_id
  where property.organization_id = access_record.actor_organization_id
    and property.id = p_target_property_id;

  return response_body;
end;
$$;

alter function public.pms_get_workspace(uuid, date, date) owner to postgres;
revoke all on function public.pms_get_workspace(uuid, date, date)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_get_workspace(uuid, date, date)
  to authenticated;

create or replace function public.pms_configure_property_units(
  p_target_property_id uuid,
  p_exact_units jsonb,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  access_record record;
  property_record public.properties%rowtype;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  observed_count integer;
begin
  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    p_target_property_id,
    'pms.inventory.configure',
    p_request_identifier
  );

  select property.*
    into strict property_record
  from public.properties as property
  where property.organization_id = access_record.actor_organization_id
    and property.id = p_target_property_id;

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.inventory.configure',
    'property_id', p_target_property_id,
    'exact_units', case
      when jsonb_typeof(p_exact_units) = 'array' then (
        select coalesce(jsonb_agg(
          jsonb_build_object(
            'external_key', item.value ->> 'external_key',
            'display_label', btrim(item.value ->> 'display_label'),
            'category_external_key', item.value ->> 'category_external_key',
            'operational_status', item.value ->> 'operational_status'
          ) order by
            item.value ->> 'external_key',
            item.value ->> 'category_external_key',
            btrim(item.value ->> 'display_label'),
            item.ordinality
        ), '[]'::jsonb)
        from jsonb_array_elements(p_exact_units) with ordinality as item(value, ordinality)
      )
      else p_exact_units
    end
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    p_target_property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.inventory.configure',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select property.*
    into strict property_record
  from public.properties as property
  where property.organization_id = access_record.actor_organization_id
    and property.id = p_target_property_id
  for update;

  if property_record.lifecycle_status <> 'onboarding' then
    raise exception using
      errcode = '55000',
      message = 'Unit configuration is allowed only while the property is onboarding';
  end if;

  if jsonb_typeof(p_exact_units) <> 'array'
    or jsonb_array_length(p_exact_units) <> property_record.declared_unit_count then
    raise exception using
      errcode = '22023',
      message = 'The exact unit list must match the declared property unit count';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_exact_units) as item(value)
    where jsonb_typeof(item.value) <> 'object'
      or (select count(*) from jsonb_object_keys(item.value)) <> 4
      or coalesce(item.value ->> 'external_key', '') !~ '^[a-z0-9][a-z0-9:_-]{1,127}$'
      or char_length(btrim(coalesce(item.value ->> 'display_label', ''))) not between 1 and 120
      or (item.value ->> 'display_label') ~ '[[:cntrl:]]'
      or coalesce(item.value ->> 'category_external_key', '') !~ '^[a-z0-9][a-z0-9:_-]{1,127}$'
      or coalesce(item.value ->> 'operational_status', '') not in (
        'ready', 'dirty', 'cleaning', 'inspection_required'
      )
  ) then
    raise exception using
      errcode = '22023',
      message = 'Every unit requires exactly external_key, display_label, category_external_key, and operational_status';
  end if;

  select count(*)
    into observed_count
  from (
    select item.value ->> 'external_key'
    from jsonb_array_elements(p_exact_units) as item(value)
    group by item.value ->> 'external_key'
  ) as distinct_external_keys;

  if observed_count <> property_record.declared_unit_count then
    raise exception using
      errcode = '22023',
      message = 'Unit external keys must be unique within the property';
  end if;

  select count(*)
    into observed_count
  from (
    select lower(btrim(item.value ->> 'display_label'))
    from jsonb_array_elements(p_exact_units) as item(value)
    group by lower(btrim(item.value ->> 'display_label'))
  ) as distinct_labels;

  if observed_count <> property_record.declared_unit_count then
    raise exception using
      errcode = '22023',
      message = 'Unit display labels must be unique within the property';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_exact_units) as item(value)
    where not exists (
      select 1
      from public.unit_categories as category
      where category.organization_id = property_record.organization_id
        and category.property_id = property_record.id
        and category.external_key = item.value ->> 'category_external_key'
        and category.lifecycle_status = 'active'
    )
  ) or exists (
    select 1
    from public.unit_categories as category
    where category.organization_id = property_record.organization_id
      and category.property_id = property_record.id
      and category.lifecycle_status = 'active'
      and category.declared_unit_count <> (
        select count(*)
        from jsonb_array_elements(p_exact_units) as item(value)
        where item.value ->> 'category_external_key' = category.external_key
      )
  ) then
    raise exception using
      errcode = '22023',
      message = 'The exact unit list must match every declared active category count';
  end if;

  if exists (
    select 1
    from public.units as unit
    where unit.organization_id = property_record.organization_id
      and unit.property_id = property_record.id
  ) then
    raise exception using
      errcode = '55000',
      message = 'Unit rows already exist; use a separately reviewed inventory-change workflow';
  end if;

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
    item.value ->> 'external_key',
    btrim(item.value ->> 'display_label'),
    'active'
  from jsonb_array_elements(p_exact_units) as item(value)
  join public.unit_categories as category
    on category.organization_id = property_record.organization_id
   and category.property_id = property_record.id
   and category.external_key = item.value ->> 'category_external_key'
   and category.lifecycle_status = 'active';

  insert into app_private.unit_operational_statuses (
    organization_id,
    property_id,
    unit_id,
    operational_status,
    changed_by_user_id
  )
  select
    unit.organization_id,
    unit.property_id,
    unit.id,
    item.value ->> 'operational_status',
    access_record.actor_user_id
  from jsonb_array_elements(p_exact_units) as item(value)
  join public.units as unit
    on unit.organization_id = property_record.organization_id
   and unit.property_id = property_record.id
   and unit.external_key = item.value ->> 'external_key';

  response_body := jsonb_build_object(
    'property_id', property_record.id,
    'configured_unit_count', property_record.declared_unit_count
  );

  perform app_private.record_pms_business_event(
    property_record.organization_id,
    property_record.id,
    access_record.actor_user_id,
    'pms.inventory.configured',
    'property',
    property_record.id,
    'unconfigured',
    'configured',
    p_request_identifier,
    jsonb_build_object('unit_count', property_record.declared_unit_count)
  );

  perform app_private.complete_pms_command(
    property_record.organization_id,
    property_record.id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.inventory.configure',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_configure_property_units(uuid, jsonb, uuid) owner to postgres;
revoke all on function public.pms_configure_property_units(uuid, jsonb, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_configure_property_units(uuid, jsonb, uuid)
  to authenticated;

create or replace function public.pms_activate_property(
  p_target_property_id uuid,
  p_timezone_name text,
  p_confirmation_reference text,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  access_record record;
  property_record public.properties%rowtype;
  requested_timezone_name text := btrim(p_timezone_name);
  requested_confirmation_reference text := btrim(p_confirmation_reference);
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  observed_count integer;
begin
  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    p_target_property_id,
    'pms.inventory.configure',
    p_request_identifier
  );

  select property.*
    into strict property_record
  from public.properties as property
  where property.organization_id = access_record.actor_organization_id
    and property.id = p_target_property_id;

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.property.activate',
    'property_id', p_target_property_id,
    'timezone_name', requested_timezone_name,
    'confirmation_reference', requested_confirmation_reference
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    property_record.organization_id,
    property_record.id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.property.activate',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select property.*
    into strict property_record
  from public.properties as property
  where property.organization_id = access_record.actor_organization_id
    and property.id = p_target_property_id
  for update;

  if property_record.lifecycle_status <> 'onboarding'
    or char_length(coalesce(requested_confirmation_reference, '')) not between 1 and 240
    or requested_confirmation_reference ~ '[[:cntrl:]]'
    or not exists (
      select 1
      from pg_catalog.pg_timezone_names as timezone
      where timezone.name = requested_timezone_name
    ) then
    raise exception using
      errcode = '22023',
      message = 'Activation requires onboarding state, an exact confirmation reference, and a valid IANA timezone';
  end if;

  select count(*)
    into observed_count
  from public.units as unit
  join app_private.unit_operational_statuses as status
    on status.organization_id = unit.organization_id
   and status.property_id = unit.property_id
   and status.unit_id = unit.id
  where unit.organization_id = property_record.organization_id
    and unit.property_id = property_record.id
    and unit.lifecycle_status = 'active';

  if observed_count <> property_record.declared_unit_count then
    raise exception using
      errcode = '55000',
      message = 'Every declared unit requires an exact label and operational status before activation';
  end if;

  update public.organization_onboardings
  set confirmation_status = 'confirmed_by_customer',
      confirmed_at = statement_timestamp(),
      confirmed_by_user_id = access_record.actor_user_id,
      confirmation_reference = requested_confirmation_reference
  where organization_id = property_record.organization_id
    and id = property_record.onboarding_id
    and confirmation_status = 'pending_customer_confirmation';

  if not found then
    raise exception using
      errcode = '55000',
      message = 'The onboarding source is not pending customer confirmation';
  end if;

  update public.organizations
  set lifecycle_status = 'active'
  where id = property_record.organization_id
    and lifecycle_status in ('onboarding', 'active');

  if not found then
    raise exception using
      errcode = '55000',
      message = 'The organization cannot be activated from its current state';
  end if;

  update public.properties
  set timezone_name = requested_timezone_name,
      lifecycle_status = 'active'
  where organization_id = property_record.organization_id
    and id = property_record.id
    and lifecycle_status = 'onboarding';

  if not found then
    raise exception using
      errcode = '40001',
      message = 'The property activation state changed concurrently';
  end if;

  set constraints
    public.properties_inventory_total_check,
    public.organization_onboardings_active_property_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  immediate;

  response_body := jsonb_build_object(
    'organization_id', property_record.organization_id,
    'property_id', property_record.id,
    'lifecycle_status', 'active',
    'timezone_name', requested_timezone_name,
    'onboarding_confirmation_status', 'confirmed_by_customer'
  );

  perform app_private.record_pms_business_event(
    property_record.organization_id,
    property_record.id,
    access_record.actor_user_id,
    'pms.property.activated',
    'property',
    property_record.id,
    'onboarding',
    'active',
    p_request_identifier
  );

  perform app_private.complete_pms_command(
    property_record.organization_id,
    property_record.id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.property.activate',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_activate_property(uuid, text, text, uuid) owner to postgres;
revoke all on function public.pms_activate_property(uuid, text, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_activate_property(uuid, text, text, uuid)
  to authenticated;

create or replace function app_private.resolve_authorized_pms_allocation(
  p_allocation_id uuid,
  p_allocation_kind text,
  p_required_permission text,
  p_request_identifier uuid
)
returns app_private.room_allocations
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  resolved_allocation app_private.room_allocations%rowtype;
  resolved_actor_id uuid := (select auth.uid());
begin
  if resolved_actor_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    perform app_private.log_pms_denial(
      'authentication.aal2_required',
      p_allocation_kind,
      p_allocation_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Resource not found or not authorized';
  end if;

  select allocation.*
    into resolved_allocation
  from app_private.room_allocations as allocation
  join public.properties as property
    on property.organization_id = allocation.organization_id
   and property.id = allocation.property_id
   and property.lifecycle_status in ('onboarding', 'active')
  join public.organizations as organization
    on organization.id = allocation.organization_id
   and organization.lifecycle_status in ('onboarding', 'active')
  join public.property_assignments as assignment
    on assignment.organization_id = allocation.organization_id
   and assignment.property_id = allocation.property_id
   and assignment.user_id = resolved_actor_id
  join public.organization_memberships as membership
    on membership.organization_id = assignment.organization_id
   and membership.user_id = assignment.user_id
   and membership.membership_status = 'active'
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
   and role.lifecycle_status = 'active'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
   and permission.permission_key = p_required_permission
  where allocation.id = p_allocation_id
    and allocation.allocation_kind = p_allocation_kind;

  if not found then
    perform app_private.log_pms_denial(
      'authorization.resource_access_denied',
      p_allocation_kind,
      p_allocation_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Resource not found or not authorized';
  end if;

  return resolved_allocation;
end;
$$;

alter function app_private.resolve_authorized_pms_allocation(uuid, text, text, uuid) owner to postgres;
revoke all on function app_private.resolve_authorized_pms_allocation(uuid, text, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.resolve_authorized_pms_unit(
  p_unit_id uuid,
  p_required_permission text,
  p_request_identifier uuid
)
returns public.units
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  resolved_unit public.units%rowtype;
  resolved_actor_id uuid := (select auth.uid());
begin
  if resolved_actor_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    perform app_private.log_pms_denial(
      'authentication.aal2_required',
      'unit',
      p_unit_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Resource not found or not authorized';
  end if;

  select unit.*
    into resolved_unit
  from public.units as unit
  join public.properties as property
    on property.organization_id = unit.organization_id
   and property.id = unit.property_id
   and property.lifecycle_status in ('onboarding', 'active')
  join public.organizations as organization
    on organization.id = unit.organization_id
   and organization.lifecycle_status in ('onboarding', 'active')
  join public.property_assignments as assignment
    on assignment.organization_id = unit.organization_id
   and assignment.property_id = unit.property_id
   and assignment.user_id = resolved_actor_id
  join public.organization_memberships as membership
    on membership.organization_id = assignment.organization_id
   and membership.user_id = assignment.user_id
   and membership.membership_status = 'active'
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
   and role.lifecycle_status = 'active'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
   and permission.permission_key = p_required_permission
  where unit.id = p_unit_id;

  if not found then
    perform app_private.log_pms_denial(
      'authorization.resource_access_denied',
      'unit',
      p_unit_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Resource not found or not authorized';
  end if;

  return resolved_unit;
end;
$$;

alter function app_private.resolve_authorized_pms_unit(uuid, text, uuid) owner to postgres;
revoke all on function app_private.resolve_authorized_pms_unit(uuid, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.resolve_authorized_pms_occupant(
  p_occupant_id uuid,
  p_required_permission text,
  p_request_identifier uuid
)
returns app_private.reservation_occupants
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  resolved_occupant app_private.reservation_occupants%rowtype;
  resolved_actor_id uuid := (select auth.uid());
begin
  if resolved_actor_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    perform app_private.log_pms_denial(
      'authentication.aal2_required',
      'occupant',
      p_occupant_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Resource not found or not authorized';
  end if;

  select occupant.*
    into resolved_occupant
  from app_private.reservation_occupants as occupant
  join app_private.room_allocations as allocation
    on allocation.organization_id = occupant.organization_id
   and allocation.property_id = occupant.property_id
   and allocation.id = occupant.reservation_id
   and allocation.allocation_kind = 'reservation'
  join public.properties as property
    on property.organization_id = occupant.organization_id
   and property.id = occupant.property_id
   and property.lifecycle_status in ('onboarding', 'active')
  join public.organizations as organization
    on organization.id = occupant.organization_id
   and organization.lifecycle_status in ('onboarding', 'active')
  join public.property_assignments as assignment
    on assignment.organization_id = occupant.organization_id
   and assignment.property_id = occupant.property_id
   and assignment.user_id = resolved_actor_id
  join public.organization_memberships as membership
    on membership.organization_id = assignment.organization_id
   and membership.user_id = assignment.user_id
   and membership.membership_status = 'active'
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
   and role.lifecycle_status = 'active'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
   and permission.permission_key = p_required_permission
  where occupant.id = p_occupant_id;

  if not found then
    perform app_private.log_pms_denial(
      'authorization.resource_access_denied',
      'occupant',
      p_occupant_id,
      p_request_identifier
    );
    raise exception using errcode = '42501', message = 'Resource not found or not authorized';
  end if;

  return resolved_occupant;
end;
$$;

alter function app_private.resolve_authorized_pms_occupant(uuid, text, uuid) owner to postgres;
revoke all on function app_private.resolve_authorized_pms_occupant(uuid, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.pms_allocation_response(
  p_organization_id uuid,
  p_property_id uuid,
  p_allocation_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', allocation.id,
    'unit_id', allocation.unit_id,
    'allocation_kind', allocation.allocation_kind,
    'status', allocation.allocation_status,
    'start_date', allocation.starts_on,
    'end_date', allocation.ends_on,
    'booking_kind', allocation.booking_kind,
    'version', allocation.version
  )
  from app_private.room_allocations as allocation
  where allocation.organization_id = p_organization_id
    and allocation.property_id = p_property_id
    and allocation.id = p_allocation_id;
$$;

alter function app_private.pms_allocation_response(uuid, uuid, uuid) owner to postgres;
revoke all on function app_private.pms_allocation_response(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.pms_occupant_response(
  p_organization_id uuid,
  p_property_id uuid,
  p_occupant_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', occupant.id,
    'reservation_id', occupant.reservation_id,
    'is_primary', occupant.is_primary,
    'version', occupant.version
  )
  from app_private.reservation_occupants as occupant
  where occupant.organization_id = p_organization_id
    and occupant.property_id = p_property_id
    and occupant.id = p_occupant_id;
$$;

alter function app_private.pms_occupant_response(uuid, uuid, uuid) owner to postgres;
revoke all on function app_private.pms_occupant_response(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.pms_get_reservation_detail(
  p_target_reservation_id uuid,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  reservation_record app_private.room_allocations%rowtype;
  access_record record;
  detail_response jsonb;
  sensitive_read_event_id bigint;
  correlation_id uuid := coalesce(p_request_identifier, gen_random_uuid());
begin
  reservation_record := app_private.resolve_authorized_pms_allocation(
    p_target_reservation_id,
    'reservation',
    'pms.occupant.read',
    correlation_id
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    reservation_record.property_id,
    'pms.occupant.read',
    correlation_id
  );

  select jsonb_build_object(
    'reservation', app_private.pms_allocation_response(
      reservation_record.organization_id,
      reservation_record.property_id,
      reservation_record.id
    ),
    'occupants', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', occupant.id,
          'reservation_id', occupant.reservation_id,
          'given_names', occupant.given_names,
          'family_name', occupant.family_name,
          'is_primary', occupant.is_primary,
          'version', occupant.version
        )
        order by occupant.is_primary desc, occupant.created_at, occupant.id
      )
      from app_private.reservation_occupants as occupant
      where occupant.organization_id = reservation_record.organization_id
        and occupant.property_id = reservation_record.property_id
        and occupant.reservation_id = reservation_record.id
    ), '[]'::jsonb)
  ) into detail_response;

  -- Sensitive reads are deliberately not idempotency-replayed. The identity
  -- column on pms_business_events supplies a new server-generated event ID for
  -- every successful execution, even when a caller repeats its correlation ID.
  sensitive_read_event_id := app_private.record_pms_business_event(
    reservation_record.organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    'pms.reservation.detail_read',
    'reservation',
    reservation_record.id,
    null,
    null,
    correlation_id,
    jsonb_build_object(
      'occupant_count', jsonb_array_length(detail_response -> 'occupants')
    )
  );

  if sensitive_read_event_id is null then
    raise exception using
      errcode = '55000',
      message = 'Sensitive-read audit evidence was not created';
  end if;

  return detail_response;
end;
$$;

alter function public.pms_get_reservation_detail(uuid, uuid) owner to postgres;
revoke all on function public.pms_get_reservation_detail(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_get_reservation_detail(uuid, uuid)
  to authenticated;

create or replace function public.pms_create_reservation(
  p_target_property_id uuid,
  p_target_unit_id uuid,
  p_arrival_date date,
  p_departure_date date,
  p_booking_kind text,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  access_record record;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  reservation_id uuid := gen_random_uuid();
  property_business_date date;
begin
  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    p_target_property_id,
    'pms.reservation.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.reservation.create',
    'property_id', p_target_property_id,
    'unit_id', p_target_unit_id,
    'arrival_date', p_arrival_date,
    'departure_date', p_departure_date,
    'booking_kind', p_booking_kind
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    p_target_property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.reservation.create',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  if access_record.property_lifecycle_status <> 'active'
    or access_record.property_timezone_name is null then
    raise exception using
      errcode = '55000',
      message = 'Reservations require an active property with an approved timezone';
  end if;

  property_business_date := (
    statement_timestamp() at time zone access_record.property_timezone_name
  )::date;

  if p_arrival_date is null
    or p_departure_date is null
    or p_departure_date <= p_arrival_date
    or p_booking_kind not in ('advance', 'walk_in')
    or p_arrival_date < property_business_date
    or (p_booking_kind = 'walk_in' and p_arrival_date <> property_business_date) then
    raise exception using
      errcode = '22023',
      message = 'Reservation dates or booking kind are invalid for the property business date';
  end if;

  if not exists (
    select 1
    from public.units as unit
    join app_private.unit_operational_statuses as status
      on status.organization_id = unit.organization_id
     and status.property_id = unit.property_id
     and status.unit_id = unit.id
    where unit.organization_id = access_record.actor_organization_id
      and unit.property_id = p_target_property_id
      and unit.id = p_target_unit_id
      and unit.lifecycle_status = 'active'
  ) then
    raise exception using
      errcode = '22023',
      message = 'The target unit is not an active configured unit in this property';
  end if;

  begin
    insert into app_private.room_allocations (
      id,
      organization_id,
      property_id,
      unit_id,
      allocation_kind,
      allocation_status,
      starts_on,
      ends_on,
      booking_kind,
      created_by_user_id,
      updated_by_user_id
    ) values (
      reservation_id,
      access_record.actor_organization_id,
      p_target_property_id,
      p_target_unit_id,
      'reservation',
      'confirmed',
      p_arrival_date,
      p_departure_date,
      p_booking_kind,
      access_record.actor_user_id,
      access_record.actor_user_id
    );
  exception
    when exclusion_violation then
      raise exception using
        errcode = '23P01',
        message = 'The unit is not available for the requested half-open date range';
  end;

  response_body := app_private.pms_allocation_response(
    access_record.actor_organization_id,
    p_target_property_id,
    reservation_id
  );

  perform app_private.record_pms_business_event(
    access_record.actor_organization_id,
    p_target_property_id,
    access_record.actor_user_id,
    'pms.reservation.created',
    'reservation',
    reservation_id,
    null,
    'confirmed',
    p_request_identifier,
    jsonb_build_object('booking_kind', p_booking_kind)
  );

  perform app_private.complete_pms_command(
    access_record.actor_organization_id,
    p_target_property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.reservation.create',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_create_reservation(uuid, uuid, date, date, text, uuid) owner to postgres;
revoke all on function public.pms_create_reservation(uuid, uuid, date, date, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_create_reservation(uuid, uuid, date, date, text, uuid)
  to authenticated;

create or replace function public.pms_update_reservation(
  p_target_reservation_id uuid,
  p_target_unit_id uuid,
  p_arrival_date date,
  p_departure_date date,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  access_record record;
  reservation_record app_private.room_allocations%rowtype;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  property_business_date date;
begin
  reservation_record := app_private.resolve_authorized_pms_allocation(
    p_target_reservation_id,
    'reservation',
    'pms.reservation.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    reservation_record.property_id,
    'pms.reservation.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.reservation.update',
    'reservation_id', p_target_reservation_id,
    'unit_id', p_target_unit_id,
    'arrival_date', p_arrival_date,
    'departure_date', p_departure_date,
    'expected_version', p_expected_version
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.reservation.update',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select allocation.*
    into strict reservation_record
  from app_private.room_allocations as allocation
  where allocation.organization_id = access_record.actor_organization_id
    and allocation.property_id = access_record.actor_property_id
    and allocation.id = p_target_reservation_id
    and allocation.allocation_kind = 'reservation'
  for update;

  property_business_date := (
    statement_timestamp() at time zone access_record.property_timezone_name
  )::date;

  if access_record.property_lifecycle_status <> 'active'
    or reservation_record.allocation_status <> 'confirmed'
    or p_expected_version is null
    or reservation_record.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The reservation state or version changed; reload before editing';
  end if;

  if p_arrival_date is null
    or p_departure_date is null
    or p_departure_date <= p_arrival_date
    or p_arrival_date < property_business_date
    or (
      reservation_record.booking_kind = 'walk_in'
      and p_arrival_date <> property_business_date
    ) then
    raise exception using
      errcode = '22023',
      message = 'Reservation dates are invalid for the property business date';
  end if;

  if not exists (
    select 1
    from public.units as unit
    where unit.organization_id = reservation_record.organization_id
      and unit.property_id = reservation_record.property_id
      and unit.id = p_target_unit_id
      and unit.lifecycle_status = 'active'
  ) then
    raise exception using
      errcode = '22023',
      message = 'The target unit is not active in this property';
  end if;

  if reservation_record.unit_id is distinct from p_target_unit_id
    or reservation_record.starts_on is distinct from p_arrival_date
    or reservation_record.ends_on is distinct from p_departure_date then
    begin
      update app_private.room_allocations
      set unit_id = p_target_unit_id,
          starts_on = p_arrival_date,
          ends_on = p_departure_date,
          updated_by_user_id = access_record.actor_user_id,
          version = version + 1
      where organization_id = reservation_record.organization_id
        and property_id = reservation_record.property_id
        and id = reservation_record.id;
    exception
      when exclusion_violation then
        raise exception using
          errcode = '23P01',
          message = 'The unit is not available for the requested half-open date range';
    end;

    perform app_private.record_pms_business_event(
      reservation_record.organization_id,
      reservation_record.property_id,
      access_record.actor_user_id,
      'pms.reservation.updated',
      'reservation',
      reservation_record.id,
      'confirmed',
      'confirmed',
      p_request_identifier,
      jsonb_build_object(
        'previous_version', reservation_record.version,
        'previous_unit_id', reservation_record.unit_id,
        'new_unit_id', p_target_unit_id,
        'previous_start_date', reservation_record.starts_on,
        'previous_end_date', reservation_record.ends_on,
        'new_start_date', p_arrival_date,
        'new_end_date', p_departure_date
      )
    );
  end if;

  response_body := app_private.pms_allocation_response(
    reservation_record.organization_id,
    reservation_record.property_id,
    p_target_reservation_id
  );

  perform app_private.complete_pms_command(
    reservation_record.organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.reservation.update',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_update_reservation(uuid, uuid, date, date, bigint, uuid) owner to postgres;
revoke all on function public.pms_update_reservation(uuid, uuid, date, date, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_update_reservation(uuid, uuid, date, date, bigint, uuid)
  to authenticated;

create or replace function public.pms_transition_reservation(
  p_target_reservation_id uuid,
  p_transition text,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  access_record record;
  reservation_record app_private.room_allocations%rowtype;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  property_business_date date;
  next_status text;
  current_unit_status text;
begin
  reservation_record := app_private.resolve_authorized_pms_allocation(
    p_target_reservation_id,
    'reservation',
    'pms.stay.transition',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    reservation_record.property_id,
    'pms.stay.transition',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.reservation.transition',
    'reservation_id', p_target_reservation_id,
    'transition', p_transition,
    'expected_version', p_expected_version
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.reservation.transition',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select allocation.*
    into strict reservation_record
  from app_private.room_allocations as allocation
  where allocation.organization_id = access_record.actor_organization_id
    and allocation.property_id = access_record.actor_property_id
    and allocation.id = p_target_reservation_id
    and allocation.allocation_kind = 'reservation'
  for update;

  if access_record.property_lifecycle_status <> 'active'
    or access_record.property_timezone_name is null
    or p_expected_version is null
    or reservation_record.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The reservation state or version changed; reload before transitioning';
  end if;

  property_business_date := (
    statement_timestamp() at time zone access_record.property_timezone_name
  )::date;

  if p_transition = 'check_in' and reservation_record.allocation_status = 'confirmed' then
    if property_business_date < reservation_record.starts_on
      or property_business_date >= reservation_record.ends_on then
      raise exception using
        errcode = '55000',
        message = 'Check-in is outside the confirmed reservation business-date interval';
    end if;

    select status.operational_status
      into current_unit_status
    from app_private.unit_operational_statuses as status
    where status.organization_id = reservation_record.organization_id
      and status.property_id = reservation_record.property_id
      and status.unit_id = reservation_record.unit_id
    for update;

    if current_unit_status <> 'ready' then
      raise exception using
        errcode = '55000',
        message = 'Check-in requires an operator-confirmed ready unit';
    end if;

    if not exists (
      select 1
      from app_private.reservation_occupants as occupant
      where occupant.organization_id = reservation_record.organization_id
        and occupant.property_id = reservation_record.property_id
        and occupant.reservation_id = reservation_record.id
        and occupant.is_primary
    ) then
      raise exception using
        errcode = '55000',
        message = 'Check-in requires one explicitly confirmed primary occupant';
    end if;

    next_status := 'checked_in';
  elsif p_transition = 'check_out'
    and reservation_record.allocation_status = 'checked_in' then
    select status.operational_status
      into current_unit_status
    from app_private.unit_operational_statuses as status
    where status.organization_id = reservation_record.organization_id
      and status.property_id = reservation_record.property_id
      and status.unit_id = reservation_record.unit_id
    for update;

    if not found then
      raise exception using
        errcode = '55000',
        message = 'The checked-out unit is missing its operational status';
    end if;

    next_status := 'checked_out';
  elsif p_transition = 'cancel'
    and reservation_record.allocation_status = 'confirmed' then
    next_status := 'cancelled';
  elsif p_transition = 'no_show'
    and reservation_record.allocation_status = 'confirmed' then
    if property_business_date < reservation_record.starts_on then
      raise exception using
        errcode = '55000',
        message = 'No-show cannot be recorded before the arrival business date';
    end if;
    next_status := 'no_show';
  else
    raise exception using
      errcode = '55000',
      message = 'The requested reservation transition is not valid from the current state';
  end if;

  update app_private.room_allocations
  set allocation_status = next_status,
      status_changed_at = statement_timestamp(),
      updated_by_user_id = access_record.actor_user_id,
      version = version + 1
  where organization_id = reservation_record.organization_id
    and property_id = reservation_record.property_id
    and id = reservation_record.id;

  if next_status = 'checked_out' and current_unit_status <> 'dirty' then
    update app_private.unit_operational_statuses
    set operational_status = 'dirty',
        changed_by_user_id = access_record.actor_user_id,
        changed_at = statement_timestamp(),
        version = version + 1
    where organization_id = reservation_record.organization_id
      and property_id = reservation_record.property_id
      and unit_id = reservation_record.unit_id;

    if not found then
      raise exception using
        errcode = '55000',
        message = 'The checked-out unit is missing its operational status';
    end if;

    perform app_private.record_pms_business_event(
      reservation_record.organization_id,
      reservation_record.property_id,
      access_record.actor_user_id,
      'pms.unit_status.changed',
      'unit',
      reservation_record.unit_id,
      current_unit_status,
      'dirty',
      p_request_identifier,
      jsonb_build_object('cause', 'checkout')
    );
  end if;

  response_body := app_private.pms_allocation_response(
    reservation_record.organization_id,
    reservation_record.property_id,
    p_target_reservation_id
  );

  perform app_private.record_pms_business_event(
    reservation_record.organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    'pms.reservation.transitioned',
    'reservation',
    reservation_record.id,
    reservation_record.allocation_status,
    next_status,
    p_request_identifier,
    jsonb_build_object('transition', p_transition)
  );

  perform app_private.complete_pms_command(
    reservation_record.organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.reservation.transition',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_transition_reservation(uuid, text, bigint, uuid) owner to postgres;
revoke all on function public.pms_transition_reservation(uuid, text, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_transition_reservation(uuid, text, bigint, uuid)
  to authenticated;

create or replace function public.pms_set_unit_status(
  p_target_unit_id uuid,
  p_operational_status text,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  unit_record public.units%rowtype;
  access_record record;
  current_status_record app_private.unit_operational_statuses%rowtype;
  requested_operational_status text := p_operational_status;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  status_changed boolean := false;
begin
  unit_record := app_private.resolve_authorized_pms_unit(
    p_target_unit_id,
    'pms.unit_status.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    unit_record.property_id,
    'pms.unit_status.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.unit_status.set',
    'unit_id', p_target_unit_id,
    'operational_status', requested_operational_status,
    'expected_version', p_expected_version
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    unit_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.unit_status.set',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select status.*
    into strict current_status_record
  from app_private.unit_operational_statuses as status
  where status.organization_id = access_record.actor_organization_id
    and status.property_id = unit_record.property_id
    and status.unit_id = p_target_unit_id
  for update;

  if access_record.property_lifecycle_status <> 'active'
    or unit_record.organization_id <> access_record.actor_organization_id
    or unit_record.lifecycle_status <> 'active'
    or requested_operational_status not in (
      'ready', 'dirty', 'cleaning', 'inspection_required'
    ) then
    raise exception using
      errcode = '22023',
      message = 'The requested unit status is not valid for an active unit';
  end if;

  if p_expected_version is null
    or current_status_record.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The unit status version changed; reload before updating';
  end if;

  if current_status_record.operational_status <> requested_operational_status then
    update app_private.unit_operational_statuses
    set operational_status = requested_operational_status,
        changed_by_user_id = access_record.actor_user_id,
        changed_at = statement_timestamp(),
        version = version + 1
    where organization_id = current_status_record.organization_id
      and property_id = current_status_record.property_id
      and unit_id = current_status_record.unit_id;
    status_changed := true;
  end if;

  select jsonb_build_object(
    'unit_id', status.unit_id,
    'operational_status', status.operational_status,
    'version', status.version
  )
    into response_body
  from app_private.unit_operational_statuses as status
  where status.organization_id = current_status_record.organization_id
    and status.property_id = current_status_record.property_id
    and status.unit_id = current_status_record.unit_id;

  if status_changed then
    perform app_private.record_pms_business_event(
      current_status_record.organization_id,
      current_status_record.property_id,
      access_record.actor_user_id,
      'pms.unit_status.changed',
      'unit',
      current_status_record.unit_id,
      current_status_record.operational_status,
      requested_operational_status,
      p_request_identifier
    );
  end if;

  perform app_private.complete_pms_command(
    current_status_record.organization_id,
    current_status_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.unit_status.set',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_set_unit_status(uuid, text, bigint, uuid) owner to postgres;
revoke all on function public.pms_set_unit_status(uuid, text, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_set_unit_status(uuid, text, bigint, uuid)
  to authenticated;

create or replace function public.pms_create_unit_block(
  p_target_unit_id uuid,
  p_start_date date,
  p_end_date date,
  p_reason_code text,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  unit_record public.units%rowtype;
  access_record record;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  block_id uuid := gen_random_uuid();
  property_business_date date;
  requested_reason_code text := btrim(p_reason_code);
begin
  unit_record := app_private.resolve_authorized_pms_unit(
    p_target_unit_id,
    'pms.unit_block.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    unit_record.property_id,
    'pms.unit_block.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.unit_block.create',
    'unit_id', p_target_unit_id,
    'start_date', p_start_date,
    'end_date', p_end_date,
    'reason_code', requested_reason_code
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    unit_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.unit_block.create',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  property_business_date := (
    statement_timestamp() at time zone access_record.property_timezone_name
  )::date;

  if access_record.property_lifecycle_status <> 'active'
    or unit_record.organization_id <> access_record.actor_organization_id
    or unit_record.lifecycle_status <> 'active'
    or p_start_date is null
    or p_end_date is null
    or p_end_date <= p_start_date
    or p_start_date < property_business_date
    or requested_reason_code not in (
      'maintenance',
      'deep_cleaning',
      'safety_inspection',
      'owner_use',
      'operational_hold'
    ) then
    raise exception using
      errcode = '22023',
      message = 'The room block requires an active unit, valid future dates, and an approved operational reason code';
  end if;

  begin
    insert into app_private.room_allocations (
      id,
      organization_id,
      property_id,
      unit_id,
      allocation_kind,
      allocation_status,
      starts_on,
      ends_on,
      block_reason_code,
      created_by_user_id,
      updated_by_user_id
    ) values (
      block_id,
      access_record.actor_organization_id,
      unit_record.property_id,
      unit_record.id,
      'block',
      'blocked',
      p_start_date,
      p_end_date,
      requested_reason_code,
      access_record.actor_user_id,
      access_record.actor_user_id
    );
  exception
    when exclusion_violation then
      raise exception using
        errcode = '23P01',
        message = 'The unit already has an active allocation in the requested half-open date range';
  end;

  response_body := app_private.pms_allocation_response(
    access_record.actor_organization_id,
    unit_record.property_id,
    block_id
  );

  perform app_private.record_pms_business_event(
    access_record.actor_organization_id,
    unit_record.property_id,
    access_record.actor_user_id,
    'pms.unit_block.created',
    'block',
    block_id,
    null,
    'blocked',
    p_request_identifier
  );

  perform app_private.complete_pms_command(
    access_record.actor_organization_id,
    unit_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.unit_block.create',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_create_unit_block(uuid, date, date, text, uuid) owner to postgres;
revoke all on function public.pms_create_unit_block(uuid, date, date, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_create_unit_block(uuid, date, date, text, uuid)
  to authenticated;

create or replace function public.pms_release_unit_block(
  p_target_block_id uuid,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  block_record app_private.room_allocations%rowtype;
  access_record record;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
begin
  block_record := app_private.resolve_authorized_pms_allocation(
    p_target_block_id,
    'block',
    'pms.unit_block.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    block_record.property_id,
    'pms.unit_block.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.unit_block.release',
    'block_id', p_target_block_id,
    'expected_version', p_expected_version
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    block_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.unit_block.release',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select allocation.*
    into strict block_record
  from app_private.room_allocations as allocation
  where allocation.organization_id = access_record.actor_organization_id
    and allocation.property_id = access_record.actor_property_id
    and allocation.id = p_target_block_id
    and allocation.allocation_kind = 'block'
  for update;

  if block_record.allocation_status <> 'blocked'
    or p_expected_version is null
    or block_record.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The room block state or version changed; reload before releasing';
  end if;

  update app_private.room_allocations
  set allocation_status = 'released',
      status_changed_at = statement_timestamp(),
      updated_by_user_id = access_record.actor_user_id,
      version = version + 1
  where organization_id = block_record.organization_id
    and property_id = block_record.property_id
    and id = block_record.id;

  response_body := app_private.pms_allocation_response(
    block_record.organization_id,
    block_record.property_id,
    block_record.id
  );

  perform app_private.record_pms_business_event(
    block_record.organization_id,
    block_record.property_id,
    access_record.actor_user_id,
    'pms.unit_block.released',
    'block',
    block_record.id,
    'blocked',
    'released',
    p_request_identifier
  );

  perform app_private.complete_pms_command(
    block_record.organization_id,
    block_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.unit_block.release',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_release_unit_block(uuid, bigint, uuid) owner to postgres;
revoke all on function public.pms_release_unit_block(uuid, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_release_unit_block(uuid, bigint, uuid)
  to authenticated;

create or replace function public.pms_add_occupant(
  p_target_reservation_id uuid,
  p_given_names text,
  p_family_name text,
  p_is_primary boolean,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  reservation_record app_private.room_allocations%rowtype;
  access_record record;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  occupant_id uuid := gen_random_uuid();
  requested_given_names text := btrim(p_given_names);
  requested_family_name text := btrim(p_family_name);
  requested_is_primary boolean := p_is_primary;
  demoted_occupant_id uuid;
begin
  reservation_record := app_private.resolve_authorized_pms_allocation(
    p_target_reservation_id,
    'reservation',
    'pms.occupant.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    reservation_record.property_id,
    'pms.occupant.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.occupant.add',
    'reservation_id', p_target_reservation_id,
    'given_names', requested_given_names,
    'family_name', requested_family_name,
    'is_primary', requested_is_primary
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.occupant.add',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select allocation.*
    into strict reservation_record
  from app_private.room_allocations as allocation
  where allocation.organization_id = access_record.actor_organization_id
    and allocation.property_id = access_record.actor_property_id
    and allocation.id = p_target_reservation_id
    and allocation.allocation_kind = 'reservation'
  for update;

  if reservation_record.allocation_status not in ('confirmed', 'checked_in') then
    raise exception using
      errcode = '55000',
      message = 'Occupants cannot be added after the reservation stay is closed';
  end if;

  if char_length(requested_given_names) not between 1 and 120
    or char_length(requested_family_name) not between 1 and 120
    or requested_given_names ~ '[[:cntrl:]]'
    or requested_family_name ~ '[[:cntrl:]]'
    or requested_is_primary is null then
    raise exception using
      errcode = '22023',
      message = 'An occupant requires structured given and family names and an explicit primary flag';
  end if;

  if requested_is_primary then
    select occupant.id
      into demoted_occupant_id
    from app_private.reservation_occupants as occupant
    where occupant.organization_id = reservation_record.organization_id
      and occupant.property_id = reservation_record.property_id
      and occupant.reservation_id = reservation_record.id
      and occupant.is_primary
    for update;

    update app_private.reservation_occupants
    set is_primary = false,
        updated_by_user_id = access_record.actor_user_id,
        version = version + 1
    where organization_id = reservation_record.organization_id
      and property_id = reservation_record.property_id
      and reservation_id = reservation_record.id
      and is_primary;

    if demoted_occupant_id is not null then
      perform app_private.record_pms_business_event(
        reservation_record.organization_id,
        reservation_record.property_id,
        access_record.actor_user_id,
        'pms.occupant.primary_demoted',
        'occupant',
        demoted_occupant_id,
        'primary',
        'additional',
        p_request_identifier,
        jsonb_build_object('reservation_id', reservation_record.id)
      );
    end if;
  end if;

  insert into app_private.reservation_occupants (
    id,
    organization_id,
    property_id,
    reservation_id,
    given_names,
    family_name,
    is_primary,
    created_by_user_id,
    updated_by_user_id
  ) values (
    occupant_id,
    reservation_record.organization_id,
    reservation_record.property_id,
    reservation_record.id,
    requested_given_names,
    requested_family_name,
    requested_is_primary,
    access_record.actor_user_id,
    access_record.actor_user_id
  );

  response_body := app_private.pms_occupant_response(
    reservation_record.organization_id,
    reservation_record.property_id,
    occupant_id
  );

  perform app_private.record_pms_business_event(
    reservation_record.organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    'pms.occupant.added',
    'occupant',
    occupant_id,
    null,
    case when requested_is_primary then 'primary' else 'additional' end,
    p_request_identifier,
    jsonb_build_object('reservation_id', reservation_record.id)
  );

  perform app_private.complete_pms_command(
    reservation_record.organization_id,
    reservation_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.occupant.add',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_add_occupant(uuid, text, text, boolean, uuid) owner to postgres;
revoke all on function public.pms_add_occupant(uuid, text, text, boolean, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_add_occupant(uuid, text, text, boolean, uuid)
  to authenticated;

create or replace function public.pms_update_occupant(
  p_target_occupant_id uuid,
  p_given_names text,
  p_family_name text,
  p_is_primary boolean,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  occupant_record app_private.reservation_occupants%rowtype;
  reservation_record app_private.room_allocations%rowtype;
  access_record record;
  normalized_request jsonb;
  command_record record;
  response_body jsonb;
  requested_given_names text := btrim(p_given_names);
  requested_family_name text := btrim(p_family_name);
  requested_is_primary boolean := p_is_primary;
  demoted_occupant_id uuid;
begin
  occupant_record := app_private.resolve_authorized_pms_occupant(
    p_target_occupant_id,
    'pms.occupant.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    occupant_record.property_id,
    'pms.occupant.manage',
    p_request_identifier
  );

  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.occupant.update',
    'occupant_id', p_target_occupant_id,
    'given_names', requested_given_names,
    'family_name', requested_family_name,
    'is_primary', requested_is_primary,
    'expected_version', p_expected_version
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    occupant_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.occupant.update',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select allocation.*
    into strict reservation_record
  from app_private.room_allocations as allocation
  where allocation.organization_id = access_record.actor_organization_id
    and allocation.property_id = access_record.actor_property_id
    and allocation.id = occupant_record.reservation_id
    and allocation.allocation_kind = 'reservation'
  for update;

  select occupant.*
    into strict occupant_record
  from app_private.reservation_occupants as occupant
  where occupant.organization_id = access_record.actor_organization_id
    and occupant.property_id = access_record.actor_property_id
    and occupant.id = p_target_occupant_id
    and occupant.reservation_id = reservation_record.id
  for update;

  if reservation_record.allocation_status not in ('confirmed', 'checked_in') then
    raise exception using
      errcode = '55000',
      message = 'Occupants cannot be changed after the reservation stay is closed';
  end if;

  if p_expected_version is null
    or occupant_record.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The occupant version changed; reload before updating';
  end if;

  if char_length(requested_given_names) not between 1 and 120
    or char_length(requested_family_name) not between 1 and 120
    or requested_given_names ~ '[[:cntrl:]]'
    or requested_family_name ~ '[[:cntrl:]]'
    or requested_is_primary is null then
    raise exception using
      errcode = '22023',
      message = 'An occupant requires structured given and family names and an explicit primary flag';
  end if;

  if occupant_record.is_primary
    and not requested_is_primary
    and reservation_record.allocation_status = 'checked_in' then
    raise exception using
      errcode = '55000',
      message = 'A checked-in stay must retain one primary occupant';
  end if;

  if occupant_record.given_names = requested_given_names
    and occupant_record.family_name = requested_family_name
    and occupant_record.is_primary = requested_is_primary then
    response_body := app_private.pms_occupant_response(
      occupant_record.organization_id,
      occupant_record.property_id,
      occupant_record.id
    );

    perform app_private.complete_pms_command(
      occupant_record.organization_id,
      occupant_record.property_id,
      access_record.actor_user_id,
      p_request_identifier,
      'pms.occupant.update',
      command_record.request_hmac_key_version,
      command_record.request_hmac_sha256,
      response_body
    );

    return response_body;
  end if;

  if requested_is_primary and not occupant_record.is_primary then
    select occupant.id
      into demoted_occupant_id
    from app_private.reservation_occupants as occupant
    where occupant.organization_id = occupant_record.organization_id
      and occupant.property_id = occupant_record.property_id
      and occupant.reservation_id = occupant_record.reservation_id
      and occupant.id <> occupant_record.id
      and occupant.is_primary
    for update;

    update app_private.reservation_occupants
    set is_primary = false,
        updated_by_user_id = access_record.actor_user_id,
        version = version + 1
    where organization_id = occupant_record.organization_id
      and property_id = occupant_record.property_id
      and reservation_id = occupant_record.reservation_id
      and id <> occupant_record.id
      and is_primary;

    if demoted_occupant_id is not null then
      perform app_private.record_pms_business_event(
        occupant_record.organization_id,
        occupant_record.property_id,
        access_record.actor_user_id,
        'pms.occupant.primary_demoted',
        'occupant',
        demoted_occupant_id,
        'primary',
        'additional',
        p_request_identifier,
        jsonb_build_object('reservation_id', occupant_record.reservation_id)
      );
    end if;
  end if;

  update app_private.reservation_occupants
  set given_names = requested_given_names,
      family_name = requested_family_name,
      is_primary = requested_is_primary,
      updated_by_user_id = access_record.actor_user_id,
      version = version + 1
  where organization_id = occupant_record.organization_id
    and property_id = occupant_record.property_id
    and id = occupant_record.id;

  response_body := app_private.pms_occupant_response(
    occupant_record.organization_id,
    occupant_record.property_id,
    occupant_record.id
  );

  perform app_private.record_pms_business_event(
    occupant_record.organization_id,
    occupant_record.property_id,
    access_record.actor_user_id,
    'pms.occupant.updated',
    'occupant',
    occupant_record.id,
    case when occupant_record.is_primary then 'primary' else 'additional' end,
    case when requested_is_primary then 'primary' else 'additional' end,
    p_request_identifier,
    jsonb_build_object(
      'reservation_id', occupant_record.reservation_id,
      'previous_version', occupant_record.version
    )
  );

  perform app_private.complete_pms_command(
    occupant_record.organization_id,
    occupant_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.occupant.update',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_update_occupant(uuid, text, text, boolean, bigint, uuid) owner to postgres;
revoke all on function public.pms_update_occupant(uuid, text, text, boolean, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_update_occupant(uuid, text, text, boolean, bigint, uuid)
  to authenticated;

create or replace function public.pms_remove_occupant(
  p_target_occupant_id uuid,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  occupant_record app_private.reservation_occupants%rowtype;
  reservation_record app_private.room_allocations%rowtype;
  access_record record;
  normalized_request jsonb;
  command_record record;
  replay_record record;
  response_body jsonb;
  resolved_actor_user_id uuid := (select auth.uid());
begin
  normalized_request := jsonb_build_object(
    'schema_version', 1,
    'command', 'pms.occupant.remove',
    'occupant_id', p_target_occupant_id,
    'expected_version', p_expected_version
  );

  perform app_private.lock_pms_request(
    resolved_actor_user_id,
    p_request_identifier,
    'occupant',
    p_target_occupant_id
  );

  select *
    into strict replay_record
  from app_private.find_pms_command_replay(
    resolved_actor_user_id,
    p_request_identifier,
    'pms.occupant.remove',
    normalized_request
  );

  if replay_record.replay_found then
    select *
      into strict access_record
    from app_private.require_pms_property_permission(
      replay_record.replay_property_id,
      'pms.occupant.manage',
      p_request_identifier
    );

    if access_record.actor_organization_id <> replay_record.replay_organization_id then
      perform app_private.log_pms_denial(
        'authorization.resource_access_denied',
        'occupant',
        p_target_occupant_id,
        p_request_identifier
      );
      raise exception using errcode = '42501', message = 'Resource not found or not authorized';
    end if;

    return replay_record.replay_response;
  end if;

  occupant_record := app_private.resolve_authorized_pms_occupant(
    p_target_occupant_id,
    'pms.occupant.manage',
    p_request_identifier
  );

  select *
    into strict access_record
  from app_private.require_pms_property_permission(
    occupant_record.property_id,
    'pms.occupant.manage',
    p_request_identifier
  );

  select *
    into strict command_record
  from app_private.begin_pms_command(
    access_record.actor_organization_id,
    occupant_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.occupant.remove',
    normalized_request
  );

  if command_record.is_replay then
    return command_record.cached_response;
  end if;

  select allocation.*
    into strict reservation_record
  from app_private.room_allocations as allocation
  where allocation.organization_id = access_record.actor_organization_id
    and allocation.property_id = access_record.actor_property_id
    and allocation.id = occupant_record.reservation_id
    and allocation.allocation_kind = 'reservation'
  for update;

  select occupant.*
    into strict occupant_record
  from app_private.reservation_occupants as occupant
  where occupant.organization_id = access_record.actor_organization_id
    and occupant.property_id = access_record.actor_property_id
    and occupant.id = p_target_occupant_id
    and occupant.reservation_id = reservation_record.id
  for update;

  if reservation_record.allocation_status <> 'confirmed' then
    raise exception using
      errcode = '55000',
      message = 'An occupant can be removed only before check-in';
  end if;

  if p_expected_version is null
    or occupant_record.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The occupant version changed; reload before removing';
  end if;

  delete from app_private.reservation_occupants
  where organization_id = occupant_record.organization_id
    and property_id = occupant_record.property_id
    and id = occupant_record.id;

  response_body := jsonb_build_object(
    'occupant_id', occupant_record.id,
    'reservation_id', occupant_record.reservation_id,
    'removed', true
  );

  perform app_private.record_pms_business_event(
    occupant_record.organization_id,
    occupant_record.property_id,
    access_record.actor_user_id,
    'pms.occupant.removed',
    'occupant',
    occupant_record.id,
    case when occupant_record.is_primary then 'primary' else 'additional' end,
    'removed',
    p_request_identifier,
    jsonb_build_object('reservation_id', occupant_record.reservation_id)
  );

  perform app_private.complete_pms_command(
    occupant_record.organization_id,
    occupant_record.property_id,
    access_record.actor_user_id,
    p_request_identifier,
    'pms.occupant.remove',
    command_record.request_hmac_key_version,
    command_record.request_hmac_sha256,
    response_body
  );

  return response_body;
end;
$$;

alter function public.pms_remove_occupant(uuid, bigint, uuid) owner to postgres;
revoke all on function public.pms_remove_occupant(uuid, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.pms_remove_occupant(uuid, bigint, uuid)
  to authenticated;

alter table app_private.room_allocations enable row level security;
alter table app_private.room_allocations force row level security;
alter table app_private.reservation_occupants enable row level security;
alter table app_private.reservation_occupants force row level security;
alter table app_private.unit_operational_statuses enable row level security;
alter table app_private.unit_operational_statuses force row level security;
alter table app_private.pms_command_ledger enable row level security;
alter table app_private.pms_command_ledger force row level security;
alter table app_private.pms_business_events enable row level security;
alter table app_private.pms_business_events force row level security;

create policy room_allocations_select_authorized_aal2
on app_private.room_allocations
for select
to authenticated
using (
  coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
  and app_private.has_property_permission(
    organization_id,
    property_id,
    'pms.workspace.read'
  )
);

create policy reservation_occupants_select_authorized_aal2
on app_private.reservation_occupants
for select
to authenticated
using (
  coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
  and app_private.has_property_permission(
    organization_id,
    property_id,
    'pms.occupant.read'
  )
);

create policy unit_operational_statuses_select_authorized_aal2
on app_private.unit_operational_statuses
for select
to authenticated
using (
  coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
  and app_private.has_property_permission(
    organization_id,
    property_id,
    'pms.workspace.read'
  )
);

create policy pms_business_events_select_authorized_aal2
on app_private.pms_business_events
for select
to authenticated
using (
  coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
  and app_private.has_property_permission(
    organization_id,
    property_id,
    'pms.audit.read'
  )
);

-- There is intentionally no authenticated command-ledger policy. Idempotency
-- results are returned only by the command that owns the request UUID.
revoke all privileges on table
  app_private.room_allocations,
  app_private.reservation_occupants,
  app_private.unit_operational_statuses,
  app_private.pms_command_ledger,
  app_private.pms_business_events
from public, anon, authenticated, service_role;

-- The private schema must remain outside the Data API exposed-schema list.
-- These SELECT grants make forced RLS independently testable and preserve a
-- deny-by-default result if that deployment guardrail is ever misconfigured.
grant select on table
  app_private.room_allocations,
  app_private.unit_operational_statuses,
  app_private.pms_business_events
to authenticated;

-- Future, separately approved finance/compliance slices may reference these
-- stable tenant-composite identities without adding guessed fields here:
--   reservation: (organization_id, property_id, room_allocations.id)
--   occupant:    (organization_id, property_id, reservation_occupants.id)
--   command:     request_id + actor_user_id + organization_id
-- Folios, immutable invoice numbering, effective-dated tax rules, recorded
-- non-card payment outcomes, credit notes, and human-reviewed versioned export
-- jobs require their own authority, immutable lifecycle, outbox, and tests.

commit;
