-- Read-only verification for proposals/001_initial_tenancy.sql.
-- Run only on a disposable development branch after applying the proposal.

begin transaction read only;
set local statement_timeout = '10s';
set local lock_timeout = '2s';

do $verify$
declare
  target_organization_id uuid;
  target_property_id uuid;
  observed_integer integer;
  observed_boolean boolean;
begin
  select id
    into strict target_organization_id
  from public.organizations
  where external_key = 'riad-tifawt'
    and display_name = 'Riad Tifawt';

  select id
    into strict target_property_id
  from public.properties
  where organization_id = target_organization_id
    and external_key = 'riad-tifawt-ouarzazate'
    and display_name = 'Riad Tifawt'
    and city = 'Ouarzazate'
    and country_code = 'MA'
    and timezone_name is null
    and declared_unit_count = 12
    and lifecycle_status = 'onboarding';

  select count(*)
    into observed_integer
  from public.organization_onboardings
  where organization_id = target_organization_id
    and external_key = 'project-lead-instruction-2026-08-13'
    and source_kind = 'project_lead_instruction'
    and asserted_on = date '2026-08-13'
    and confirmation_status = 'pending_customer_confirmation'
    and confirmed_at is null
    and confirmed_by_user_id is null
    and confirmation_reference is null
    and source_reference = 'Active project conversation dated 2026-08-13';

  if observed_integer <> 1 then
    raise exception 'Expected exactly one pending founder-instruction onboarding source';
  end if;

  select count(*)
    into observed_integer
  from public.unit_categories
  where organization_id = target_organization_id
    and property_id = target_property_id
    and lifecycle_status = 'active'
    and (
      (external_key = 'room' and display_name = 'Room' and declared_unit_count = 7)
      or (external_key = 'suite' and display_name = 'Suite' and declared_unit_count = 5)
    );

  if observed_integer <> 2 then
    raise exception 'Expected only the verified 7-room and 5-suite category assertions';
  end if;

  select sum(declared_unit_count)
    into observed_integer
  from public.unit_categories
  where organization_id = target_organization_id
    and property_id = target_property_id
    and lifecycle_status = 'active';

  if observed_integer <> 12 then
    raise exception 'Declared category counts must total 12';
  end if;

  select count(*)
    into observed_integer
  from public.units
  where organization_id = target_organization_id
    and property_id = target_property_id;

  if observed_integer <> 0 then
    raise exception 'No individual Riad Tifawt unit may exist before customer-confirmed identifiers are entered';
  end if;

  select count(*)
    into observed_integer
  from public.organization_roles
  where organization_id = target_organization_id;

  if observed_integer <> 0 then
    raise exception 'No role may be invented before the role/action matrix is approved';
  end if;

  select count(*)
    into observed_integer
  from public.organization_memberships
  where organization_id = target_organization_id;

  if observed_integer <> 0 then
    raise exception 'No staff identity may be invented by the onboarding seed';
  end if;

  select bool_and(c.relrowsecurity and c.relforcerowsecurity)
    into observed_boolean
  from pg_catalog.pg_class as c
  join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
  where (n.nspname, c.relname) in (
    ('public', 'organizations'),
    ('public', 'organization_onboardings'),
    ('public', 'properties'),
    ('public', 'unit_categories'),
    ('public', 'units'),
    ('public', 'organization_roles'),
    ('public', 'organization_role_permissions'),
    ('public', 'organization_memberships'),
    ('public', 'property_assignments'),
    ('app_private', 'audit_events')
  );

  if observed_boolean is distinct from true then
    raise exception 'Every created table must have ENABLE and FORCE RLS';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_class as c
  join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
  where (n.nspname, c.relname) in (
    ('public', 'organizations'),
    ('public', 'organization_onboardings'),
    ('public', 'properties'),
    ('public', 'unit_categories'),
    ('public', 'units'),
    ('public', 'organization_roles'),
    ('public', 'organization_role_permissions'),
    ('public', 'organization_memberships'),
    ('public', 'property_assignments'),
    ('app_private', 'audit_events')
  )
    and c.relkind = 'r';

  if observed_integer <> 10 then
    raise exception 'Expected all ten proposal tables to exist';
  end if;

  select exists (
    select 1
    from pg_catalog.pg_namespace as n
    join pg_catalog.pg_roles as owner on owner.oid = n.nspowner
    where n.nspname = 'app_private'
      and owner.rolname = 'postgres'
  ) into observed_boolean;

  if observed_boolean is distinct from true then
    raise exception 'app_private must be owned by postgres';
  end if;

  select exists (
    select 1
    from pg_catalog.pg_roles
    where rolname = 'postgres'
      and rolbypassrls
  ) into observed_boolean;

  if observed_boolean is distinct from true then
    raise exception 'postgres must retain BYPASSRLS for the pinned forced-RLS helper strategy';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_policies
  where schemaname = 'public'
    and tablename in (
      'organizations',
      'organization_onboardings',
      'properties',
      'unit_categories',
      'units',
      'organization_roles',
      'organization_role_permissions',
      'organization_memberships',
      'property_assignments'
    )
    and cmd = 'SELECT'
    and 'authenticated' = any(roles);

  if observed_integer <> 9 then
    raise exception 'Expected one authenticated SELECT policy on each of the nine public tables';
  end if;

  if has_table_privilege('anon', 'public.organizations', 'select')
    or has_table_privilege('anon', 'public.properties', 'select')
    or has_table_privilege('anon', 'public.units', 'select') then
    raise exception 'anon must have no access to tenant or inventory tables';
  end if;

  select exists (
    select 1
    from pg_catalog.pg_class as c
    join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
    cross join lateral pg_catalog.aclexplode(
      coalesce(c.relacl, pg_catalog.acldefault('r', c.relowner))
    ) as privilege
    where (n.nspname, c.relname) in (
      ('public', 'organizations'),
      ('public', 'organization_onboardings'),
      ('public', 'properties'),
      ('public', 'unit_categories'),
      ('public', 'units'),
      ('public', 'organization_roles'),
      ('public', 'organization_role_permissions'),
      ('public', 'organization_memberships'),
      ('public', 'property_assignments'),
      ('app_private', 'audit_events')
    )
      and privilege.grantee = 0
  ) into observed_boolean;

  if observed_boolean then
    raise exception 'PUBLIC must have no table privileges on proposal objects';
  end if;

  if not has_table_privilege('authenticated', 'public.organizations', 'select')
    or not has_table_privilege('authenticated', 'public.properties', 'select')
    or not has_table_privilege('authenticated', 'public.units', 'select') then
    raise exception 'authenticated must have explicit SELECT grants for RLS-filtered reads';
  end if;

  if has_table_privilege('authenticated', 'public.organizations', 'insert')
    or has_table_privilege('authenticated', 'public.properties', 'update')
    or has_table_privilege('authenticated', 'public.units', 'delete') then
    raise exception 'authenticated must have no direct write privileges';
  end if;

  if has_table_privilege('authenticated', 'app_private.audit_events', 'select')
    or has_table_privilege('authenticated', 'app_private.audit_events', 'insert')
    or has_table_privilege('anon', 'app_private.audit_events', 'select') then
    raise exception 'Private audit events must not be accessible to browser roles';
  end if;

  if not has_table_privilege('service_role', 'app_private.audit_events', 'select')
    or not has_table_privilege('service_role', 'app_private.audit_events', 'insert')
    or has_table_privilege('service_role', 'app_private.audit_events', 'update')
    or has_table_privilege('service_role', 'app_private.audit_events', 'delete') then
    raise exception 'service_role audit grants must be append/read only';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_proc as p
  join pg_catalog.pg_namespace as n on n.oid = p.pronamespace
  where p.prosecdef
    and n.nspname = 'public'
    and p.proname in (
      'is_active_organization_member',
      'has_organization_permission',
      'has_property_permission'
    );

  if observed_integer <> 0 then
    raise exception 'Authorization SECURITY DEFINER helpers must exist only in app_private';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_proc as p
  join pg_catalog.pg_namespace as n on n.oid = p.pronamespace
  join pg_catalog.pg_roles as owner on owner.oid = p.proowner
  where n.nspname = 'app_private'
    and p.proname in (
      'is_active_organization_member',
      'has_organization_permission',
      'has_property_permission'
    )
    and p.prosecdef
    and owner.rolname = 'postgres';

  if observed_integer <> 3 then
    raise exception 'Expected three postgres-owned SECURITY DEFINER authorization helpers in app_private';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_constraint
  where conname in (
    'properties_organization_onboarding_fk',
    'unit_categories_property_fk',
    'unit_categories_property_onboarding_fk',
    'unit_categories_onboarding_fk',
    'units_property_fk',
    'units_property_onboarding_fk',
    'units_category_fk',
    'organization_roles_organization_fk',
    'organization_role_permissions_role_fk',
    'organization_memberships_role_fk',
    'organization_onboardings_confirmer_membership_fk',
    'property_assignments_property_fk',
    'property_assignments_membership_fk',
    'audit_events_organization_fk',
    'audit_events_property_fk'
  )
    and contype = 'f';

  if observed_integer <> 15 then
    raise exception 'Expected composite tenant foreign-key protections are incomplete';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_trigger as t
  join pg_catalog.pg_class as c on c.oid = t.tgrelid
  join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
  where n.nspname = 'app_private'
    and c.relname = 'audit_events'
    and not t.tgisinternal
    and t.tgname in (
      'audit_events_prevent_update_delete',
      'audit_events_prevent_truncate'
    );

  if observed_integer <> 2 then
    raise exception 'Append-only audit mutation triggers are missing';
  end if;
end;
$verify$;

-- With no JWT context, authenticated has no authorized tenant. This query must
-- return zero rows while proving the Data API role has object access.
set local role authenticated;
select count(*) as expected_zero_visible_organizations
from public.organizations;
reset role;

rollback;
