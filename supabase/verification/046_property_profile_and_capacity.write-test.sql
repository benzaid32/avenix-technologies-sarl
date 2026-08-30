-- Rollback-only behavioral verification for migration 006.
-- Run only on a disposable database with migrations 001 through 006.
-- All created identities and records are reserved synthetic fixtures.

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';

do $setup_control$
declare
  target_property_id uuid;
  target_updated_at timestamptz;
  platform_owner_user_id uuid;
  corrected_categories jsonb;
begin
  select owner_principal.user_id
    into strict platform_owner_user_id
  from app_private.control_platform_owners as owner_principal
  where owner_principal.principal_status = 'active';

  select property.id, property.updated_at
    into strict target_property_id, target_updated_at
  from public.properties as property
  where property.lifecycle_status = 'onboarding'
    and not exists (
      select 1
      from public.organization_memberships as membership
      where membership.organization_id = property.organization_id
    )
    and not exists (
      select 1
      from public.units as unit
      where unit.organization_id = property.organization_id
        and unit.property_id = property.id
    )
  order by property.created_at
  limit 1;

  select jsonb_agg(
    jsonb_build_object(
      'external_key', category.external_key,
      'display_name', category.display_name,
      'declared_unit_count', category.declared_unit_count +
        case when category.sort_order = (
          select min(candidate.sort_order)
          from public.unit_categories as candidate
          where candidate.organization_id = category.organization_id
            and candidate.property_id = category.property_id
            and candidate.lifecycle_status = 'active'
        ) then 1 else 0 end
    ) order by category.sort_order, category.external_key
  )
    into strict corrected_categories
  from public.unit_categories as category
  where category.property_id = target_property_id
    and category.lifecycle_status = 'active';

  perform set_config('avenix_test.control_property_id', target_property_id::text, true);
  perform set_config('avenix_test.control_updated_at', target_updated_at::text, true);
  perform set_config('avenix_test.control_owner_id', platform_owner_user_id::text, true);
  perform set_config('avenix_test.corrected_categories', corrected_categories::text, true);
end;
$setup_control$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_owner_id'),
    'role', 'authenticated',
    'aal', 'aal1'
  )::text,
  true
);
set local role authenticated;

do $control_aal1_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.control_update_onboarding_property(
      current_setting('avenix_test.control_property_id')::uuid,
      current_setting('avenix_test.control_updated_at')::timestamptz,
      'Synthetic corrected operator',
      'Synthetic corrected property',
      'Ouarzazate',
      'Africa/Casablanca',
      current_setting('avenix_test.corrected_categories')::jsonb,
      '66000000-0000-4000-8000-000000000001'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'AAL1 platform access changed property facts';
  end if;
end;
$control_aal1_denial$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_owner_id'),
    'role', 'authenticated',
    'aal', 'aal2'
  )::text,
  true
);

do $control_stale_totp_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.control_update_onboarding_property(
      current_setting('avenix_test.control_property_id')::uuid,
      current_setting('avenix_test.control_updated_at')::timestamptz,
      'Synthetic corrected operator',
      'Synthetic corrected property',
      'Ouarzazate',
      'Africa/Casablanca',
      current_setting('avenix_test.corrected_categories')::jsonb,
      '66000000-0000-4000-8000-000000000004'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'A platform owner without a recent TOTP step-up changed property facts';
  end if;
end;
$control_stale_totp_denial$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_owner_id'),
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(
      jsonb_build_object(
        'method', 'totp',
        'timestamp', extract(epoch from statement_timestamp())
      )
    )
  )::text,
  true
);

do $control_behavior$
declare
  first_receipt record;
  replay_receipt record;
  stale_denied boolean := false;
begin
  select *
    into strict first_receipt
  from public.control_update_onboarding_property(
    current_setting('avenix_test.control_property_id')::uuid,
    current_setting('avenix_test.control_updated_at')::timestamptz,
    'Synthetic corrected operator',
    'Synthetic corrected property',
    'Ouarzazate',
    'Africa/Casablanca',
    current_setting('avenix_test.corrected_categories')::jsonb,
    '66000000-0000-4000-8000-000000000002'
  );

  if first_receipt.result_status <> 'updated'
    or first_receipt.declared_unit_count <> 13 then
    raise exception 'Control correction returned an invalid receipt';
  end if;

  select *
    into strict replay_receipt
  from public.control_update_onboarding_property(
    current_setting('avenix_test.control_property_id')::uuid,
    current_setting('avenix_test.control_updated_at')::timestamptz,
    'Synthetic corrected operator',
    'Synthetic corrected property',
    'Ouarzazate',
    'Africa/Casablanca',
    current_setting('avenix_test.corrected_categories')::jsonb,
    '66000000-0000-4000-8000-000000000002'
  );

  if row(first_receipt.request_id, first_receipt.property_id, first_receipt.result_status,
      first_receipt.property_updated_at, first_receipt.declared_unit_count)
    is distinct from
    row(replay_receipt.request_id, replay_receipt.property_id, replay_receipt.result_status,
      replay_receipt.property_updated_at, replay_receipt.declared_unit_count) then
    raise exception 'Control correction replay changed its receipt';
  end if;

  begin
    perform public.control_update_onboarding_property(
      current_setting('avenix_test.control_property_id')::uuid,
      current_setting('avenix_test.control_updated_at')::timestamptz,
      'Synthetic stale operator',
      'Synthetic corrected property',
      'Ouarzazate',
      'Africa/Casablanca',
      current_setting('avenix_test.corrected_categories')::jsonb,
      '66000000-0000-4000-8000-000000000003'
    );
  exception when serialization_failure then
    stale_denied := true;
  end;
  if not stale_denied then
    raise exception 'A stale Control page overwrote newer property facts';
  end if;
end;
$control_behavior$;

reset role;

do $assert_control$
declare
  target_property_id uuid := current_setting('avenix_test.control_property_id')::uuid;
begin
  if (select declared_unit_count from public.properties where id = target_property_id) <> 13
    or (select sum(declared_unit_count) from public.unit_categories
        where property_id = target_property_id and lifecycle_status = 'active') <> 13
    or (select count(*) from app_private.control_property_profile_change_receipts
        where property_id = target_property_id) <> 1
    or (select count(*) from app_private.control_platform_audit_events
        where property_id = target_property_id
          and action = 'control.property_profile.correct'
          and request_id = '66000000-0000-4000-8000-000000000002') <> 1 then
    raise exception 'Control correction did not preserve totals, receipt, and audit evidence';
  end if;
end;
$assert_control$;

do $setup_hotel$
declare
  fixture_organization_id constant uuid := '66000000-0000-4000-8000-000000000100';
  fixture_onboarding_id constant uuid := '66000000-0000-4000-8000-000000000101';
  fixture_property_id constant uuid := '66000000-0000-4000-8000-000000000102';
  room_category_id constant uuid := '66000000-0000-4000-8000-000000000103';
  suite_category_id constant uuid := '66000000-0000-4000-8000-000000000104';
  owner_role_id constant uuid := '66000000-0000-4000-8000-000000000105';
  reception_role_id constant uuid := '66000000-0000-4000-8000-000000000106';
  owner_user_id constant uuid := '66000000-0000-4000-8000-000000000107';
  reception_user_id constant uuid := '66000000-0000-4000-8000-000000000108';
begin
  if exists (
    select 1 from auth.users where id in (owner_user_id, reception_user_id)
  ) then
    raise exception 'Reserved migration-006 verification identities already exist';
  end if;

  insert into auth.users (
    id, aud, role, email, email_confirmed_at
  ) values
    (
      owner_user_id, 'authenticated', 'authenticated', 'owner-006@example.invalid',
      statement_timestamp()
    ),
    (
      reception_user_id, 'authenticated', 'authenticated', 'reception-006@example.invalid',
      statement_timestamp()
    );

  insert into public.organizations (id, external_key, display_name, lifecycle_status)
  values (fixture_organization_id, 'verification-capacity-006', 'Synthetic capacity tenant', 'onboarding');

  insert into public.organization_onboardings (
    id, organization_id, external_key, source_kind, source_reference, asserted_on,
    confirmation_status
  ) values (
    fixture_onboarding_id, fixture_organization_id, 'verification-capacity-006',
    'customer_confirmation', 'rollback-only-capacity-006', current_date,
    'pending_customer_confirmation'
  );

  insert into public.properties (
    id, organization_id, onboarding_id, external_key, display_name, city, country_code,
    timezone_name, declared_unit_count, lifecycle_status
  ) values (
    fixture_property_id, fixture_organization_id, fixture_onboarding_id, 'verification-property-006',
    'Synthetic capacity property', 'Ouarzazate', 'MA', 'Africa/Casablanca', 2, 'onboarding'
  );

  insert into public.unit_categories (
    id, organization_id, property_id, onboarding_id, external_key, display_name,
    declared_unit_count, sort_order, lifecycle_status
  ) values
    (room_category_id, fixture_organization_id, fixture_property_id, fixture_onboarding_id, 'rooms', 'Rooms', 1, 10, 'active'),
    (suite_category_id, fixture_organization_id, fixture_property_id, fixture_onboarding_id, 'suites', 'Suites', 1, 20, 'active');

  insert into public.units (
    organization_id, property_id, onboarding_id, unit_category_id, external_key,
    display_label, lifecycle_status
  ) values
    (fixture_organization_id, fixture_property_id, fixture_onboarding_id, room_category_id, 'room-001', 'Room 1', 'active'),
    (fixture_organization_id, fixture_property_id, fixture_onboarding_id, suite_category_id, 'suite-001', 'Suite 1', 'active');

  insert into public.organization_roles (
    id, organization_id, external_key, display_name, is_privileged, lifecycle_status
  ) values
    (owner_role_id, fixture_organization_id, 'owner', 'Owner', true, 'active'),
    (reception_role_id, fixture_organization_id, 'receptionist', 'Receptionist', false, 'active');

  insert into public.organization_role_permissions (organization_id, role_id, permission_key)
  values
    (fixture_organization_id, owner_role_id, 'inventory.read'),
    (fixture_organization_id, reception_role_id, 'inventory.read');

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values
    (fixture_organization_id, owner_user_id, owner_role_id, 'active'),
    (fixture_organization_id, reception_user_id, reception_role_id, 'active');

  insert into public.property_assignments (organization_id, property_id, user_id)
  values
    (fixture_organization_id, fixture_property_id, owner_user_id),
    (fixture_organization_id, fixture_property_id, reception_user_id);

  update public.organization_onboardings
  set confirmation_status = 'confirmed_by_customer',
      confirmed_at = statement_timestamp(),
      confirmed_by_user_id = owner_user_id,
      confirmation_reference = 'rollback-only-capacity-006-confirmed'
  where organization_onboardings.organization_id = fixture_organization_id
    and organization_onboardings.id = fixture_onboarding_id;

  update public.organizations
  set lifecycle_status = 'active'
  where organizations.id = fixture_organization_id;

  update public.properties
  set lifecycle_status = 'active'
  where properties.id = fixture_property_id;

  set constraints all immediate;
  set constraints all deferred;

  perform set_config('avenix_test.capacity_property_id', fixture_property_id::text, true);
  perform set_config('avenix_test.capacity_owner_id', owner_user_id::text, true);
  perform set_config('avenix_test.capacity_reception_id', reception_user_id::text, true);
end;
$setup_hotel$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.capacity_reception_id'),
    'role', 'authenticated',
    'aal', 'aal2'
  )::text,
  true
);
set local role authenticated;

do $reception_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.property_expand_inventory(
      current_setting('avenix_test.capacity_property_id')::uuid,
      '[{"display_label":"Room denied","category_external_key":"rooms"}]'::jsonb,
      '66000000-0000-4000-8000-000000000201'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'A receptionist expanded property capacity';
  end if;
end;
$reception_denial$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.capacity_owner_id'),
    'role', 'authenticated',
    'aal', 'aal1'
  )::text,
  true
);

do $owner_aal1_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.property_expand_inventory(
      current_setting('avenix_test.capacity_property_id')::uuid,
      '[{"display_label":"Room denied","category_external_key":"rooms"}]'::jsonb,
      '66000000-0000-4000-8000-000000000202'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'An AAL1 owner expanded property capacity';
  end if;
end;
$owner_aal1_denial$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.capacity_owner_id'),
    'role', 'authenticated',
    'aal', 'aal2'
  )::text,
  true
);

do $missing_status_module_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.property_expand_inventory(
      current_setting('avenix_test.capacity_property_id')::uuid,
      '[{"display_label":"Room denied","category_external_key":"rooms"}]'::jsonb,
      '66000000-0000-4000-8000-000000000205'
    );
  exception when object_not_in_prerequisite_state then
    denied := true;
  end;
  if not denied then
    raise exception 'Capacity expanded without the canonical PMS operational-status module';
  end if;
end;
$missing_status_module_denial$;

reset role;

-- Transaction-scoped compatibility shim for the separately promoted core PMS
-- status module. The previous assertion proves that migration 006 fails closed
-- before this canonical dependency exists.
create table app_private.unit_operational_statuses (
  organization_id uuid not null,
  property_id uuid not null,
  unit_id uuid not null,
  operational_status text not null,
  changed_by_user_id uuid not null,
  primary key (organization_id, property_id, unit_id)
);

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.capacity_owner_id'),
    'role', 'authenticated',
    'aal', 'aal2'
  )::text,
  true
);
set local role authenticated;

do $capacity_behavior$
declare
  first_receipt jsonb;
  replay_receipt jsonb;
  duplicate_denied boolean := false;
begin
  first_receipt := public.property_expand_inventory(
    current_setting('avenix_test.capacity_property_id')::uuid,
    '[
      {"display_label":"Room 2","category_external_key":"rooms"},
      {"display_label":"Suite 2","category_external_key":"suites"}
    ]'::jsonb,
    '66000000-0000-4000-8000-000000000203'
  );

  if first_receipt <> jsonb_build_object(
    'property_id', current_setting('avenix_test.capacity_property_id')::uuid,
    'previous_unit_count', 2,
    'added_unit_count', 2,
    'current_unit_count', 4
  ) then
    raise exception 'Capacity expansion returned an invalid receipt';
  end if;

  replay_receipt := public.property_expand_inventory(
    current_setting('avenix_test.capacity_property_id')::uuid,
    '[
      {"display_label":"Suite 2","category_external_key":"suites"},
      {"display_label":"Room 2","category_external_key":"rooms"}
    ]'::jsonb,
    '66000000-0000-4000-8000-000000000203'
  );

  if replay_receipt <> first_receipt then
    raise exception 'Capacity command replay changed its receipt';
  end if;

  begin
    perform public.property_expand_inventory(
      current_setting('avenix_test.capacity_property_id')::uuid,
      '[{"display_label":"Room 2","category_external_key":"rooms"}]'::jsonb,
      '66000000-0000-4000-8000-000000000204'
    );
  exception when unique_violation then
    duplicate_denied := true;
  end;
  if not duplicate_denied then
    raise exception 'A duplicate historical unit label was accepted';
  end if;
end;
$capacity_behavior$;

reset role;

do $assert_capacity$
declare
  fixture_property_id uuid := current_setting('avenix_test.capacity_property_id')::uuid;
begin
  if (select declared_unit_count from public.properties where id = fixture_property_id) <> 4
    or (select count(*) from public.units as unit where unit.property_id = fixture_property_id) <> 4
    or (select sum(declared_unit_count) from public.unit_categories
        where unit_categories.property_id = fixture_property_id and lifecycle_status = 'active') <> 4
    or (select count(*) from app_private.property_capacity_change_receipts
        where property_capacity_change_receipts.property_id = fixture_property_id) <> 1
    or (select count(*) from app_private.unit_operational_statuses as unit_status
        where unit_status.property_id = fixture_property_id
          and unit_status.operational_status = 'inspection_required'
          and unit_status.changed_by_user_id =
            current_setting('avenix_test.capacity_owner_id')::uuid) <> 2
    or (select count(*) from app_private.audit_events
        where audit_events.property_id = fixture_property_id
          and action = 'inventory.capacity.expand'
          and request_id = '66000000-0000-4000-8000-000000000203') <> 1 then
    raise exception 'Capacity expansion did not preserve inventory, receipt, and audit invariants';
  end if;
end;
$assert_capacity$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.capacity_owner_id'),
    'role', 'authenticated',
    'aal', 'aal1'
  )::text,
  true
);
set local role authenticated;

do $aal1_replay_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.property_expand_inventory(
      current_setting('avenix_test.capacity_property_id')::uuid,
      '[
        {"display_label":"Suite 2","category_external_key":"suites"},
        {"display_label":"Room 2","category_external_key":"rooms"}
      ]'::jsonb,
      '66000000-0000-4000-8000-000000000203'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'An AAL1 former session replayed a capacity receipt';
  end if;
end;
$aal1_replay_denial$;

reset role;

update public.organization_memberships
set membership_status = 'revoked'
where organization_id = '66000000-0000-4000-8000-000000000100'
  and user_id = current_setting('avenix_test.capacity_owner_id')::uuid;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.capacity_owner_id'),
    'role', 'authenticated',
    'aal', 'aal2'
  )::text,
  true
);
set local role authenticated;

do $revoked_owner_replay_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.property_expand_inventory(
      current_setting('avenix_test.capacity_property_id')::uuid,
      '[
        {"display_label":"Suite 2","category_external_key":"suites"},
        {"display_label":"Room 2","category_external_key":"rooms"}
      ]'::jsonb,
      '66000000-0000-4000-8000-000000000203'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'A revoked hotel owner replayed a capacity receipt';
  end if;
end;
$revoked_owner_replay_denial$;

reset role;

rollback;
