-- DISPOSABLE-DATABASE ONLY two-session finance race fixture.
-- This setup commits so sessions 014 and 015 observe the same synthetic rows.
-- Never run it against production. Always run 016 after both sessions finish.
\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '3s';

do $setup$
begin
  if exists (
    select 1 from public.organizations
    where id = '53000000-0000-4000-8000-000000000001'
       or external_key = 'concurrency-only-finance-tenant'
  ) or exists (
    select 1 from auth.users
    where id = '53000000-0000-4000-8000-000000000007'
  ) or to_regclass('public.avenix_finance_concurrency_evidence') is not null then
    raise exception 'Reserved finance concurrency fixture already exists; inspect before continuing';
  end if;

  insert into public.organizations (id, external_key, display_name, lifecycle_status)
  values (
    '53000000-0000-4000-8000-000000000001',
    'concurrency-only-finance-tenant',
    'Concurrency-only finance tenant',
    'onboarding'
  );

  insert into public.organization_onboardings (
    id, organization_id, external_key, source_kind, source_reference,
    asserted_on, confirmation_status
  ) values (
    '53000000-0000-4000-8000-000000000002',
    '53000000-0000-4000-8000-000000000001',
    'concurrency-only-finance-source',
    'customer_confirmation',
    'Disposable finance concurrency verification',
    current_date,
    'pending_customer_confirmation'
  );

  insert into public.properties (
    id, organization_id, onboarding_id, external_key, display_name, city,
    country_code, timezone_name, declared_unit_count, lifecycle_status
  ) values (
    '53000000-0000-4000-8000-000000000003',
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000002',
    'concurrency-only-finance-property',
    'Concurrency-only finance property',
    'Synthetic city', 'MA', 'Africa/Casablanca', 1, 'onboarding'
  );

  insert into public.unit_categories (
    id, organization_id, property_id, onboarding_id, external_key,
    display_name, declared_unit_count, lifecycle_status
  ) values (
    '53000000-0000-4000-8000-000000000004',
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000003',
    '53000000-0000-4000-8000-000000000002',
    'synthetic_unit', 'Synthetic unit', 1, 'active'
  );

  insert into public.units (
    id, organization_id, property_id, onboarding_id, unit_category_id,
    external_key, display_label, lifecycle_status
  ) values (
    '53000000-0000-4000-8000-000000000005',
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000003',
    '53000000-0000-4000-8000-000000000002',
    '53000000-0000-4000-8000-000000000004',
    'synthetic-unit-1', 'Synthetic Unit 1', 'active'
  );

  insert into auth.users (
    id, aud, role, email, email_confirmed_at, raw_app_meta_data,
    raw_user_meta_data, created_at, updated_at
  ) values (
    '53000000-0000-4000-8000-000000000007',
    'authenticated', 'authenticated', 'finance-race@example.invalid',
    statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{}'::jsonb, statement_timestamp(), statement_timestamp()
  );

  insert into public.organization_roles (
    id, organization_id, external_key, display_name, is_privileged, lifecycle_status
  ) values (
    '53000000-0000-4000-8000-000000000006',
    '53000000-0000-4000-8000-000000000001',
    'finance_race_owner', 'Finance race owner', true, 'active'
  );

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  )
  select
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000006',
    p_permission.permission_key
  from (values
    ('finance.tax.configure'),
    ('finance.numbering.configure'),
    ('finance.folio.manage'),
    ('finance.document.reserve'),
    ('finance.document.issue'),
    ('compliance.template.configure')
  ) as p_permission(permission_key);

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values (
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000007',
    '53000000-0000-4000-8000-000000000006',
    'active'
  );

  insert into public.property_assignments (organization_id, property_id, user_id)
  values (
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000003',
    '53000000-0000-4000-8000-000000000007'
  );

  insert into app_private.room_allocations (
    id, organization_id, property_id, unit_id, allocation_kind,
    allocation_status, starts_on, ends_on, booking_kind,
    created_by_user_id, updated_by_user_id
  ) values (
    '53000000-0000-4000-8000-000000000008',
    '53000000-0000-4000-8000-000000000001',
    '53000000-0000-4000-8000-000000000003',
    '53000000-0000-4000-8000-000000000005',
    'reservation', 'confirmed', date '2041-01-10', date '2041-01-12',
    'advance',
    '53000000-0000-4000-8000-000000000007',
    '53000000-0000-4000-8000-000000000007'
  );

  set constraints
    public.properties_inventory_total_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  immediate;
end;
$setup$;

create table public.avenix_finance_concurrency_evidence (
  fixture_id boolean primary key default true check (fixture_id),
  lock_wait_observed boolean not null default false,
  invoice_rejected boolean not null default false
);
revoke all on table public.avenix_finance_concurrency_evidence
  from public, anon, authenticated, service_role;
insert into public.avenix_finance_concurrency_evidence default values;

select set_config(
  'request.jwt.claims',
  '{"sub":"53000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

select public.finance_register_tax_configuration(
  '53000000-0000-4000-8000-000000000003',
  date '2041-01-01',
  'SYNTHETIC-FINANCE-RACE-001',
  jsonb_build_array(jsonb_build_object(
    'charge_key', 'synthetic_charge',
    'display_label', 'Synthetic charge',
    'rules', '[]'::jsonb
  )),
  '53100000-0000-4000-8000-000000000001'
);

select public.finance_register_number_series(
  '53000000-0000-4000-8000-000000000003',
  'invoice', 'synthetic_race_invoice', date '2041-01-01', 1,
  'SYNTHETIC-FINANCE-RACE-002',
  '53100000-0000-4000-8000-000000000002'
);

select public.compliance_register_export_template(
  '53000000-0000-4000-8000-000000000003',
  'synthetic_race_invoice', 'invoice', date '2041-01-01',
  'synthetic.race.invoice.v1', decode(repeat('61', 32), 'hex'), 1::smallint,
  'SYNTHETIC-FINANCE-RACE-003',
  '53100000-0000-4000-8000-000000000003'
);

select public.finance_open_folio(
  '53000000-0000-4000-8000-000000000008',
  '53100000-0000-4000-8000-000000000004'
) as folio_id \gset

select public.finance_add_charge(
  :'folio_id'::uuid,
  date '2041-01-10', 'synthetic_charge', 1, 100.00,
  '53100000-0000-4000-8000-000000000005'
) as charge_id \gset

select public.finance_reserve_document_number(
  :'folio_id'::uuid,
  'invoice', date '2041-01-10', null,
  '53100000-0000-4000-8000-000000000006'
);

reset role;
commit;
