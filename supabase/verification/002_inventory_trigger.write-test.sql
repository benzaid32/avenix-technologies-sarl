-- Transactional write tests for the deferred inventory integrity trigger.
-- All changes are rolled back. Run only on a disposable development branch.

begin;
set local statement_timeout = '15s';
set local lock_timeout = '2s';

do $test$
declare
  target_organization_id uuid;
  target_onboarding_id uuid;
  target_property_id uuid;
  room_category_id uuid;
  suite_category_id uuid;
  index_integer integer;
  expected_violation_seen boolean := false;
begin
  select id
    into strict target_organization_id
  from public.organizations
  where external_key = 'riad-tifawt';

  select id
    into strict target_onboarding_id
  from public.organization_onboardings
  where organization_id = target_organization_id
    and external_key = 'project-lead-instruction-2026-08-13';

  select id
    into strict target_property_id
  from public.properties
  where organization_id = target_organization_id
    and external_key = 'riad-tifawt-ouarzazate';

  -- Regression: updating the properties row must not reference a nonexistent
  -- NEW.property_id field. The trigger must resolve properties.id instead.
  update public.properties
  set declared_unit_count = declared_unit_count
  where organization_id = target_organization_id
    and id = target_property_id;
  set constraints properties_inventory_total_check immediate;
  set constraints properties_inventory_total_check deferred;

  -- Negative: category totals cannot be committed below the declared 12.
  begin
    update public.unit_categories
    set declared_unit_count = 6
    where organization_id = target_organization_id
      and property_id = target_property_id
      and external_key = 'room';

    set constraints unit_categories_inventory_total_check immediate;
  exception
    when check_violation then
      expected_violation_seen := true;
  end;

  if not expected_violation_seen then
    raise exception 'Expected category-total mismatch to raise check_violation';
  end if;

  -- Positive: the original 7 + 5 aggregate remains valid.
  set constraints unit_categories_inventory_total_check immediate;
  set constraints unit_categories_inventory_total_check deferred;

  select id into strict room_category_id
  from public.unit_categories
  where organization_id = target_organization_id
    and property_id = target_property_id
    and external_key = 'room';

  select id into strict suite_category_id
  from public.unit_categories
  where organization_id = target_organization_id
    and property_id = target_property_id
    and external_key = 'suite';

  -- Temporary verification-only unit keys are not customer data and never
  -- leave this transaction. They exercise provenance and inventory constraints.
  for index_integer in 1..7 loop
    insert into public.units (
      organization_id,
      property_id,
      onboarding_id,
      unit_category_id,
      external_key,
      display_label
    ) values (
      target_organization_id,
      target_property_id,
      target_onboarding_id,
      room_category_id,
      format('verification-room-%s', index_integer),
      format('Verification room %s', index_integer)
    );
  end loop;

  for index_integer in 1..5 loop
    insert into public.units (
      organization_id,
      property_id,
      onboarding_id,
      unit_category_id,
      external_key,
      display_label
    ) values (
      target_organization_id,
      target_property_id,
      target_onboarding_id,
      suite_category_id,
      format('verification-suite-%s', index_integer),
      format('Verification suite %s', index_integer)
    );
  end loop;

  if (
    select count(*)
    from public.units
    where organization_id = target_organization_id
      and property_id = target_property_id
  ) <> 12 then
    raise exception 'Expected exactly 12 temporary provenance-linked units';
  end if;

  set constraints units_inventory_total_check immediate;
  set constraints units_inventory_total_check deferred;

  -- Negative: exact inventory is insufficient for activation. The organization
  -- must be active, timezone valid, and onboarding independently confirmed.
  update public.organizations
  set lifecycle_status = 'active'
  where id = target_organization_id;

  expected_violation_seen := false;
  begin
    update public.properties
    set lifecycle_status = 'active',
        timezone_name = 'Africa/Casablanca'
    where organization_id = target_organization_id
      and id = target_property_id;

    set constraints properties_inventory_total_check immediate;
  exception
    when check_violation then
      expected_violation_seen := true;
  end;

  if not expected_violation_seen then
    raise exception 'Expected pending customer confirmation to block property activation';
  end if;

  -- Negative: category identity cannot be moved to a different property.
  expected_violation_seen := false;
  begin
    update public.unit_categories
    set property_id = gen_random_uuid()
    where organization_id = target_organization_id
      and property_id = target_property_id
      and external_key = 'room';
  exception
    when object_not_in_prerequisite_state then
      expected_violation_seen := true;
  end;

  if not expected_violation_seen then
    raise exception 'Expected immutable category parent fields to reject reparenting';
  end if;
end;
$test$;

-- Regression: a deferred INSERT/UPDATE event must tolerate an otherwise
-- unreferenced onboarding row being removed later in the same transaction.
-- The trigger re-reads authoritative current state instead of treating its
-- earlier transition tuple as durable state.
do $deleted_onboarding$
declare
  synthetic_organization_id constant uuid := '10000000-0000-4000-8000-000000000901';
  synthetic_onboarding_id constant uuid := '10000000-0000-4000-8000-000000000902';
begin
  insert into public.organizations (
    id,
    external_key,
    display_name,
    lifecycle_status
  ) values (
    synthetic_organization_id,
    'verification-deferred-delete',
    'Rollback-only deferred trigger verification',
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
    synthetic_onboarding_id,
    synthetic_organization_id,
    'verification-deferred-delete-source',
    'approved_import',
    'Rollback-only deferred trigger verification',
    current_date,
    'pending_customer_confirmation'
  );

  delete from public.organization_onboardings
  where organization_id = synthetic_organization_id
    and id = synthetic_onboarding_id;

  set constraints organization_onboardings_active_property_check immediate;

  delete from public.organizations
  where id = synthetic_organization_id;
end;
$deleted_onboarding$;

rollback;
