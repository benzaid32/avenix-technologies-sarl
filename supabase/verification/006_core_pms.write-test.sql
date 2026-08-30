-- Rollback-only behavioral verification for proposals/004_core_pms.sql.
-- It creates reserved synthetic fixtures only and leaves no durable data.
-- Run after the read-only catalog verification. Never replace .invalid names
-- or reserved UUIDs below with a real guest, employee, or property record.

begin;
set local statement_timeout = '30s';
set local lock_timeout = '3s';
set local search_path = public, extensions, pg_catalog;

-- Local PostgreSQL does not ship Supabase Vault. This rollback-scoped shim
-- emulates only the two columns used by the production resolver and contains
-- a deterministic synthetic key generated in-place. If the real Vault view
-- exists, the test never creates or modifies it and requires the named v1
-- deployment secret to have already been provisioned.
do $local_vault_bootstrap$
begin
  if to_regclass('vault.decrypted_secrets') is null then
    execute 'create schema if not exists vault authorization postgres';
    execute $ddl$
      create table vault.decrypted_secrets (
        name text not null,
        decrypted_secret text not null
      )
    $ddl$;
    execute $seed$
      insert into vault.decrypted_secrets (name, decrypted_secret)
      values (
        'avenix-pms-command-hmac-v1',
        encode(convert_to(repeat('V', 32), 'UTF8'), 'base64')
      )
    $seed$;
    revoke all privileges on table vault.decrypted_secrets
      from public, anon, authenticated, service_role;
    revoke all on schema vault from public, anon, authenticated, service_role;
    perform set_config('avenix_test.local_vault_shim', 'created', true);
  elsif not exists (
    select 1
    from vault.decrypted_secrets as secret
    where secret.name = 'avenix-pms-command-hmac-v1'
  ) then
    raise exception 'The versioned PMS command HMAC key is not provisioned in Vault';
  else
    perform set_config('avenix_test.local_vault_shim', 'real', true);
  end if;
end;
$local_vault_bootstrap$;

do $setup$
declare
  organization_id constant uuid := '40000000-0000-4000-8000-000000000001';
  onboarding_id constant uuid := '40000000-0000-4000-8000-000000000002';
  property_id constant uuid := '40000000-0000-4000-8000-000000000003';
  owner_role_id constant uuid := '40000000-0000-4000-8000-000000000004';
  receptionist_role_id constant uuid := '40000000-0000-4000-8000-000000000005';
  owner_user_id constant uuid := '40000000-0000-4000-8000-000000000006';
  receptionist_user_id constant uuid := '40000000-0000-4000-8000-000000000007';
  other_organization_id constant uuid := '40000000-0000-4000-8000-000000000008';
  other_onboarding_id constant uuid := '40000000-0000-4000-8000-000000000009';
  other_property_id constant uuid := '40000000-0000-4000-8000-00000000000a';
  other_role_id constant uuid := '40000000-0000-4000-8000-00000000000b';
  other_user_id constant uuid := '40000000-0000-4000-8000-00000000000c';
  suspended_user_id constant uuid := '40000000-0000-4000-8000-00000000000d';
  revoked_user_id constant uuid := '40000000-0000-4000-8000-00000000000e';
begin
  if exists (
    select 1 from public.organizations
    where id in (organization_id, other_organization_id)
  ) or exists (
    select 1 from auth.users
    where id in (
      owner_user_id, receptionist_user_id, other_user_id,
      suspended_user_id, revoked_user_id
    )
  ) then
    raise exception 'Reserved core PMS verification fixture already exists';
  end if;

  insert into public.organizations (id, external_key, display_name, lifecycle_status)
  values
    (organization_id, 'rollback-only-pms-tenant', 'Rollback-only PMS tenant', 'onboarding'),
    (other_organization_id, 'rollback-only-pms-other', 'Rollback-only PMS other tenant', 'onboarding');

  insert into public.organization_onboardings (
    id, organization_id, external_key, source_kind, source_reference,
    asserted_on, confirmation_status
  ) values
    (
      onboarding_id, organization_id, 'rollback-only-pms-source',
      'customer_confirmation', 'Rollback-only synthetic PMS verification',
      current_date, 'pending_customer_confirmation'
    ),
    (
      other_onboarding_id, other_organization_id, 'rollback-only-pms-other-source',
      'customer_confirmation', 'Rollback-only synthetic isolation verification',
      current_date, 'pending_customer_confirmation'
    );

  insert into public.properties (
    id, organization_id, onboarding_id, external_key, display_name, city,
    country_code, declared_unit_count, lifecycle_status
  ) values
    (
      property_id, organization_id, onboarding_id, 'rollback-only-pms-property',
      'Rollback-only PMS property', 'Synthetic city', 'MA', 2, 'onboarding'
    ),
    (
      other_property_id, other_organization_id, other_onboarding_id,
      'rollback-only-pms-other-property', 'Rollback-only PMS other property',
      'Synthetic city', 'MA', 1, 'onboarding'
    );

  insert into public.unit_categories (
    organization_id, property_id, onboarding_id, external_key, display_name,
    declared_unit_count, sort_order, lifecycle_status
  ) values
    (organization_id, property_id, onboarding_id, 'room', 'Synthetic room', 1, 10, 'active'),
    (organization_id, property_id, onboarding_id, 'suite', 'Synthetic suite', 1, 20, 'active'),
    (
      other_organization_id, other_property_id, other_onboarding_id,
      'room', 'Synthetic room', 1, 10, 'active'
    );

  insert into auth.users (
    id, aud, role, email, email_confirmed_at, raw_app_meta_data,
    raw_user_meta_data, created_at, updated_at
  ) values
    (
      owner_user_id, 'authenticated', 'authenticated',
      'pms-owner@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      receptionist_user_id, 'authenticated', 'authenticated',
      'pms-reception@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      other_user_id, 'authenticated', 'authenticated',
      'pms-other-tenant@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      suspended_user_id, 'authenticated', 'authenticated',
      'pms-suspended@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      revoked_user_id, 'authenticated', 'authenticated',
      'pms-revoked@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    );

  insert into public.organization_roles (
    id, organization_id, external_key, display_name, is_privileged, lifecycle_status
  ) values
    (owner_role_id, organization_id, 'verification_owner', 'Verification owner', true, 'active'),
    (
      receptionist_role_id, organization_id, 'verification_receptionist',
      'Verification receptionist', false, 'active'
    ),
    (
      other_role_id, other_organization_id, 'verification_other',
      'Verification other role', false, 'active'
    );

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  )
  select organization_id, owner_role_id, permission.permission_key
  from (values
    ('pms.workspace.read'),
    ('pms.inventory.configure'),
    ('pms.reservation.manage'),
    ('pms.occupant.read'),
    ('pms.occupant.manage'),
    ('pms.stay.transition'),
    ('pms.unit_status.manage'),
    ('pms.unit_block.manage'),
    ('pms.audit.read')
  ) as permission(permission_key);

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  )
  select organization_id, receptionist_role_id, permission.permission_key
  from (values
    ('pms.workspace.read'),
    ('pms.reservation.manage'),
    ('pms.occupant.read'),
    ('pms.occupant.manage'),
    ('pms.stay.transition'),
    ('pms.unit_status.manage'),
    ('pms.unit_block.manage')
  ) as permission(permission_key);

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  ) values (
    other_organization_id, other_role_id, 'pms.workspace.read'
  );

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values
    (organization_id, owner_user_id, owner_role_id, 'active'),
    (organization_id, receptionist_user_id, receptionist_role_id, 'active'),
    (organization_id, suspended_user_id, receptionist_role_id, 'suspended'),
    (organization_id, revoked_user_id, receptionist_role_id, 'revoked'),
    (other_organization_id, other_user_id, other_role_id, 'active');

  insert into public.property_assignments (organization_id, property_id, user_id)
  values
    (organization_id, property_id, owner_user_id),
    (organization_id, property_id, receptionist_user_id),
    (organization_id, property_id, suspended_user_id),
    (organization_id, property_id, revoked_user_id),
    (other_organization_id, other_property_id, other_user_id);

  perform set_config('avenix_test.organization_id', organization_id::text, true);
  perform set_config('avenix_test.property_id', property_id::text, true);
  perform set_config('avenix_test.other_organization_id', other_organization_id::text, true);
  perform set_config('avenix_test.other_property_id', other_property_id::text, true);
end;
$setup$;

select set_config(
  'request.jwt.claims',
  '{"sub":"40000000-0000-4000-8000-000000000006","role":"authenticated","aal":"aal1"}',
  true
);
set local role authenticated;

do $aal1_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.pms_get_workspace(
      current_setting('avenix_test.property_id')::uuid,
      current_date,
      current_date + 7
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'AAL1 read was not denied';
  end if;
end;
$aal1_denial$;

select set_config(
  'request.jwt.claims',
  '{"sub":"40000000-0000-4000-8000-00000000000d","role":"authenticated","aal":"aal2"}',
  true
);

do $suspended_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.pms_get_workspace(
      current_setting('avenix_test.property_id')::uuid,
      current_date,
      current_date + 1
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'Suspended membership retained PMS read access';
  end if;
end;
$suspended_denial$;

select set_config(
  'request.jwt.claims',
  '{"sub":"40000000-0000-4000-8000-00000000000e","role":"authenticated","aal":"aal2"}',
  true
);

do $revoked_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.pms_get_workspace(
      current_setting('avenix_test.property_id')::uuid,
      current_date,
      current_date + 1
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'Revoked membership retained PMS read access';
  end if;
end;
$revoked_denial$;

select set_config(
  'request.jwt.claims',
  '{"sub":"40000000-0000-4000-8000-00000000000c","role":"authenticated","aal":"aal2"}',
  true
);

do $second_tenant_identity$
declare
  denied boolean := false;
  own_workspace jsonb;
begin
  own_workspace := public.pms_get_workspace(
    current_setting('avenix_test.other_property_id')::uuid,
    current_date,
    current_date + 1
  );

  if own_workspace -> 'property' ->> 'id'
      <> current_setting('avenix_test.other_property_id') then
    raise exception 'Second active tenant identity could not read its own assigned property';
  end if;

  begin
    perform public.pms_get_workspace(
      current_setting('avenix_test.property_id')::uuid,
      current_date,
      current_date + 1
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'Second active tenant identity crossed into the primary tenant';
  end if;
end;
$second_tenant_identity$;

select set_config(
  'request.jwt.claims',
  '{"sub":"40000000-0000-4000-8000-000000000006","role":"authenticated","aal":"aal2"}',
  true
);

do $behavior$
declare
  property_id uuid := current_setting('avenix_test.property_id')::uuid;
  today date := (statement_timestamp() at time zone 'Africa/Casablanca')::date;
  configured jsonb;
  replayed jsonb;
  activated jsonb;
  workspace jsonb;
  first_unit_id uuid;
  second_unit_id uuid;
  future_reservation jsonb;
  adjacent_reservation jsonb;
  walk_in_reservation jsonb;
  no_show_reservation jsonb;
  block_response jsonb;
  released_block jsonb;
  post_release_reservation jsonb;
  primary_occupant jsonb;
  additional_occupant jsonb;
  reservation_detail jsonb;
  removed_occupant jsonb;
  no_op_status jsonb;
  no_op_reservation jsonb;
  no_op_occupant jsonb;
  demoted_primary_version bigint;
  denied boolean;
  observed_count integer;
begin
  configured := public.pms_configure_property_units(
    property_id,
    jsonb_build_array(
      jsonb_build_object(
        'external_key', 'synthetic-room-a',
        'display_label', 'Synthetic Room A',
        'category_external_key', 'room',
        'operational_status', 'ready'
      ),
      jsonb_build_object(
        'external_key', 'synthetic-suite-b',
        'display_label', 'Synthetic Suite B',
        'category_external_key', 'suite',
        'operational_status', 'ready'
      )
    ),
    '41000000-0000-4000-8000-000000000001'
  );

  if (configured ->> 'configured_unit_count')::integer <> 2 then
    raise exception 'Exact unit configuration did not create two units';
  end if;

  if configured - array['property_id', 'configured_unit_count'] <> '{}'::jsonb then
    raise exception 'Unit configuration returned more than the minimal immutable receipt';
  end if;

  replayed := public.pms_configure_property_units(
    property_id,
    jsonb_build_array(
      jsonb_build_object(
        'external_key', 'synthetic-room-a',
        'display_label', 'Synthetic Room A',
        'category_external_key', 'room',
        'operational_status', 'ready'
      ),
      jsonb_build_object(
        'external_key', 'synthetic-suite-b',
        'display_label', 'Synthetic Suite B',
        'category_external_key', 'suite',
        'operational_status', 'ready'
      )
    ),
    '41000000-0000-4000-8000-000000000001'
  );

  if replayed <> configured then
    raise exception 'Exact command replay did not return its cached response';
  end if;

  replayed := public.pms_configure_property_units(
    property_id,
    jsonb_build_array(
      jsonb_build_object(
        'external_key', 'synthetic-suite-b',
        'display_label', 'Synthetic Suite B',
        'category_external_key', 'suite',
        'operational_status', 'ready'
      ),
      jsonb_build_object(
        'external_key', 'synthetic-room-a',
        'display_label', 'Synthetic Room A',
        'category_external_key', 'room',
        'operational_status', 'ready'
      )
    ),
    '41000000-0000-4000-8000-000000000001'
  );

  if replayed <> configured then
    raise exception 'Normalized inventory replay depended on client array ordering';
  end if;

  denied := false;
  begin
    perform public.pms_configure_property_units(
      property_id,
      '[]'::jsonb,
      '41000000-0000-4000-8000-000000000001'
    );
  exception when invalid_parameter_value then
    denied := true;
  end;
  if not denied then
    raise exception 'Request UUID reuse with a different body was not denied';
  end if;

  activated := public.pms_activate_property(
    property_id,
    'Africa/Casablanca',
    'Rollback-only synthetic customer confirmation',
    '41000000-0000-4000-8000-000000000002'
  );

  if activated ->> 'lifecycle_status' <> 'active'
    or activated ->> 'onboarding_confirmation_status' <> 'confirmed_by_customer' then
    raise exception 'Property activation did not return the confirmed active state';
  end if;

  workspace := public.pms_get_workspace(property_id, today, today + 1);

  select (unit.value ->> 'id')::uuid
    into strict first_unit_id
  from jsonb_array_elements(workspace -> 'units') as unit(value)
  where unit.value ->> 'external_key' = 'synthetic-room-a';

  select (unit.value ->> 'id')::uuid
    into strict second_unit_id
  from jsonb_array_elements(workspace -> 'units') as unit(value)
  where unit.value ->> 'external_key' = 'synthetic-suite-b';

  perform set_config('avenix_test.first_unit_id', first_unit_id::text, true);
  perform set_config('avenix_test.second_unit_id', second_unit_id::text, true);

  -- All day-to-day commands below are executed as the actual receptionist
  -- fixture, independently from the owner who configured and activated.
  perform set_config(
    'request.jwt.claims',
    '{"sub":"40000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal2"}',
    true
  );

  no_op_status := public.pms_set_unit_status(
    first_unit_id, 'ready', 1,
    '41000000-0000-4000-8000-000000000020'
  );

  if no_op_status ->> 'operational_status' <> 'ready'
    or (no_op_status ->> 'version')::bigint <> 1 then
    raise exception 'No-op unit readiness command changed the unit status version';
  end if;

  future_reservation := public.pms_create_reservation(
    property_id, first_unit_id, today + 1, today + 3, 'advance',
    '41000000-0000-4000-8000-000000000003'
  );

  replayed := public.pms_create_reservation(
    property_id, first_unit_id, today + 1, today + 3, 'advance',
    '41000000-0000-4000-8000-000000000003'
  );

  if replayed <> future_reservation then
    raise exception 'Reservation idempotency replay changed the result';
  end if;

  adjacent_reservation := public.pms_create_reservation(
    property_id, first_unit_id, today + 3, today + 4, 'advance',
    '41000000-0000-4000-8000-000000000004'
  );

  denied := false;
  begin
    perform public.pms_update_reservation(
      (adjacent_reservation ->> 'id')::uuid,
      second_unit_id,
      today + 4,
      today + 5,
      0,
      '41000000-0000-4000-8000-000000000021'
    );
  exception when serialization_failure then
    denied := true;
  end;
  if not denied then
    raise exception 'Stale reservation version was not rejected';
  end if;

  adjacent_reservation := public.pms_update_reservation(
    (adjacent_reservation ->> 'id')::uuid,
    second_unit_id,
    today + 4,
    today + 5,
    (adjacent_reservation ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000022'
  );

  no_op_reservation := public.pms_update_reservation(
    (adjacent_reservation ->> 'id')::uuid,
    second_unit_id,
    today + 4,
    today + 5,
    (adjacent_reservation ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000027'
  );

  if no_op_reservation <> adjacent_reservation then
    raise exception 'No-op reservation update changed its state or version';
  end if;

  denied := false;
  begin
    perform public.pms_create_reservation(
      property_id, first_unit_id, today + 2, today + 4, 'advance',
      '41000000-0000-4000-8000-000000000005'
    );
  exception when exclusion_violation then
    denied := true;
  end;
  if not denied then
    raise exception 'Overlapping active reservations were not rejected';
  end if;

  denied := false;
  begin
    perform public.pms_create_unit_block(
      second_unit_id, today + 5, today + 7,
      'Synthetic maintenance verification',
      '41000000-0000-4000-8000-00000000002b'
    );
  exception when invalid_parameter_value then
    denied := true;
  end;
  if not denied then
    raise exception 'Free-text room-block reason was not rejected';
  end if;

  block_response := public.pms_create_unit_block(
    second_unit_id, today + 5, today + 7,
    'maintenance',
    '41000000-0000-4000-8000-000000000006'
  );

  denied := false;
  begin
    perform public.pms_create_reservation(
      property_id, second_unit_id, today + 6, today + 8, 'advance',
      '41000000-0000-4000-8000-000000000007'
    );
  exception when exclusion_violation then
    denied := true;
  end;
  if not denied then
    raise exception 'Reservation overlap with an active room block was not rejected';
  end if;

  released_block := public.pms_release_unit_block(
    (block_response ->> 'id')::uuid,
    (block_response ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000025'
  );

  replayed := public.pms_release_unit_block(
    (block_response ->> 'id')::uuid,
    (block_response ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000025'
  );

  if released_block ->> 'status' <> 'released'
    or replayed <> released_block then
    raise exception 'Room-block release did not transition and replay exactly';
  end if;

  post_release_reservation := public.pms_create_reservation(
    property_id, second_unit_id, today + 5, today + 7, 'advance',
    '41000000-0000-4000-8000-000000000026'
  );

  if post_release_reservation ->> 'status' <> 'confirmed' then
    raise exception 'Released room block continued to exclude availability';
  end if;

  walk_in_reservation := public.pms_create_reservation(
    property_id, second_unit_id, today, today + 1, 'walk_in',
    '41000000-0000-4000-8000-000000000008'
  );

  primary_occupant := public.pms_add_occupant(
    (walk_in_reservation ->> 'id')::uuid,
    'Synthetic', 'Primary', true,
    '41000000-0000-4000-8000-000000000009'
  );

  if primary_occupant ? 'given_names' or primary_occupant ? 'family_name' then
    raise exception 'Occupant mutation response exposed names';
  end if;

  denied := false;
  begin
    perform public.pms_add_occupant(
      (walk_in_reservation ->> 'id')::uuid,
      'Different Synthetic', 'Primary', true,
      '41000000-0000-4000-8000-000000000009'
    );
  exception when invalid_parameter_value then
    denied := true;
  end;
  if not denied then
    raise exception 'Request UUID reuse with different occupant names was not rejected';
  end if;

  additional_occupant := public.pms_add_occupant(
    (walk_in_reservation ->> 'id')::uuid,
    'Synthetic', 'Additional', true,
    '41000000-0000-4000-8000-00000000000a'
  );

  if additional_occupant ? 'given_names' or additional_occupant ? 'family_name' then
    raise exception 'Second occupant mutation response exposed names';
  end if;

  reservation_detail := public.pms_get_reservation_detail(
    (walk_in_reservation ->> 'id')::uuid,
    '41000000-0000-4000-8000-000000000023'
  );

  if jsonb_array_length(reservation_detail -> 'occupants') <> 2
    or not (reservation_detail -> 'occupants')::text like '%Synthetic%'
    or not (reservation_detail -> 'occupants')::text like '%Primary%'
    or not (reservation_detail -> 'occupants')::text like '%Additional%' then
    raise exception 'Audited reservation detail did not return the selected reservation occupants';
  end if;

  replayed := public.pms_get_reservation_detail(
    (walk_in_reservation ->> 'id')::uuid,
    '41000000-0000-4000-8000-000000000023'
  );

  if replayed <> reservation_detail then
    raise exception 'Repeated sensitive detail read changed the selected live representation';
  end if;

  select (occupant.value ->> 'version')::bigint
    into strict demoted_primary_version
  from jsonb_array_elements(reservation_detail -> 'occupants') as occupant(value)
  where occupant.value ->> 'id' = primary_occupant ->> 'id';

  denied := false;
  begin
    perform 1
    from app_private.reservation_occupants as occupant
    where occupant.reservation_id = (walk_in_reservation ->> 'id')::uuid;
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'Receptionist retained a broad direct occupant-name SELECT path';
  end if;

  additional_occupant := public.pms_update_occupant(
    (additional_occupant ->> 'id')::uuid,
    'Synthetic Updated', 'Additional', false,
    (additional_occupant ->> 'version')::bigint,
    '41000000-0000-4000-8000-00000000000b'
  );

  if additional_occupant ? 'given_names' or additional_occupant ? 'family_name' then
    raise exception 'Updated occupant mutation response exposed names';
  end if;

  removed_occupant := public.pms_remove_occupant(
    (additional_occupant ->> 'id')::uuid,
    (additional_occupant ->> 'version')::bigint,
    '41000000-0000-4000-8000-00000000000c'
  );

  replayed := public.pms_remove_occupant(
    (additional_occupant ->> 'id')::uuid,
    (additional_occupant ->> 'version')::bigint,
    '41000000-0000-4000-8000-00000000000c'
  );

  if replayed <> removed_occupant then
    raise exception 'Exact occupant-removal retry after deletion changed its receipt';
  end if;

  primary_occupant := public.pms_update_occupant(
    (primary_occupant ->> 'id')::uuid,
    'Synthetic', 'Primary', true,
    demoted_primary_version,
    '41000000-0000-4000-8000-000000000024'
  );

  no_op_occupant := public.pms_update_occupant(
    (primary_occupant ->> 'id')::uuid,
    'Synthetic', 'Primary', true,
    (primary_occupant ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000028'
  );

  if no_op_occupant <> primary_occupant then
    raise exception 'No-op occupant update changed its state or version';
  end if;

  walk_in_reservation := public.pms_transition_reservation(
    (walk_in_reservation ->> 'id')::uuid,
    'check_in',
    (walk_in_reservation ->> 'version')::bigint,
    '41000000-0000-4000-8000-00000000000d'
  );

  no_op_status := public.pms_set_unit_status(
    second_unit_id, 'dirty', 1,
    '41000000-0000-4000-8000-000000000029'
  );

  walk_in_reservation := public.pms_transition_reservation(
    (walk_in_reservation ->> 'id')::uuid,
    'check_out',
    (walk_in_reservation ->> 'version')::bigint,
    '41000000-0000-4000-8000-00000000000e'
  );

  if walk_in_reservation ->> 'status' <> 'checked_out' then
    raise exception 'Walk-in did not complete check-in/check-out transitions';
  end if;

  no_show_reservation := public.pms_create_reservation(
    property_id, second_unit_id, today, today + 1, 'advance',
    '41000000-0000-4000-8000-00000000000f'
  );

  no_show_reservation := public.pms_transition_reservation(
    (no_show_reservation ->> 'id')::uuid,
    'no_show',
    (no_show_reservation ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000010'
  );

  if no_show_reservation ->> 'status' <> 'no_show' then
    raise exception 'No-show transition did not release the allocation';
  end if;

  future_reservation := public.pms_transition_reservation(
    (future_reservation ->> 'id')::uuid,
    'cancel',
    (future_reservation ->> 'version')::bigint,
    '41000000-0000-4000-8000-000000000011'
  );

  denied := false;
  begin
    perform public.pms_transition_reservation(
      (adjacent_reservation ->> 'id')::uuid,
      'no_show',
      (adjacent_reservation ->> 'version')::bigint,
      '41000000-0000-4000-8000-000000000012'
    );
  exception when object_not_in_prerequisite_state then
    denied := true;
  end;
  if not denied then
    raise exception 'Future arrival was incorrectly accepted as a no-show';
  end if;

  workspace := public.pms_get_workspace(property_id, today, today + 10);
  if jsonb_array_length(workspace -> 'units') <> 2
    or jsonb_array_length(workspace -> 'allocations') < 5
    or workspace ? 'occupants'
    or workspace -> 'unavailable' ->> 'raw_identity_images' <> 'not_supported'
    or workspace -> 'unavailable' ->> 'stdn_export'
      <> 'unavailable_pending_authoritative_requirements' then
    raise exception 'Workspace payload is incomplete or does not fail closed';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(workspace -> 'allocations') as item(value)
    where item.value ? 'block_reason'
  ) or not exists (
    select 1
    from jsonb_array_elements(workspace -> 'allocations') as item(value)
    where item.value ->> 'allocation_kind' = 'block'
      and item.value ->> 'block_reason_code' = 'maintenance'
  ) then
    raise exception 'Workspace did not expose only the controlled room-block reason code';
  end if;

  denied := false;
  begin
    perform public.pms_get_workspace(
      current_setting('avenix_test.other_property_id')::uuid,
      today,
      today + 1
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'A same-session actor crossed into a separate tenant';
  end if;

  perform set_config(
    'request.jwt.claims',
    '{"sub":"40000000-0000-4000-8000-00000000000c","role":"authenticated","aal":"aal2"}',
    true
  );

  select count(*)
    into observed_count
  from app_private.room_allocations as allocation
  where allocation.organization_id = current_setting('avenix_test.organization_id')::uuid;

  if observed_count <> 0 then
    raise exception 'Forced RLS exposed another tenant room allocation directly';
  end if;

  select count(*)
    into observed_count
  from app_private.unit_operational_statuses as status
  where status.organization_id = current_setting('avenix_test.organization_id')::uuid;

  if observed_count <> 0 then
    raise exception 'Forced RLS exposed another tenant operational status directly';
  end if;

  select count(*)
    into observed_count
  from app_private.pms_business_events as event
  where event.organization_id = current_setting('avenix_test.organization_id')::uuid;

  if observed_count <> 0 then
    raise exception 'Forced RLS exposed another tenant business event directly';
  end if;

  denied := false;
  begin
    perform 1 from app_private.reservation_occupants limit 1;
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'Direct occupant table access unexpectedly became available';
  end if;

  denied := false;
  begin
    perform public.pms_set_unit_status(
      first_unit_id, 'ready', 1,
      '41000000-0000-4000-8000-00000000002a'
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'Cross-tenant unit mutation was not denied';
  end if;
end;
$behavior$;

reset role;

set local role service_role;
do $service_role_configuration_denial$
declare
  denied boolean := false;
begin
  begin
    update public.units
    set display_label = display_label
    where id = current_setting('avenix_test.first_unit_id')::uuid;
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'Service role retained direct inventory configuration DML';
  end if;
end;
$service_role_configuration_denial$;
reset role;

do $postconditions$
declare
  target_organization_id uuid := current_setting('avenix_test.organization_id')::uuid;
  target_property_id uuid := current_setting('avenix_test.property_id')::uuid;
  denied boolean := false;
  observed_count integer;
  observed_hmac bytea;
  expected_hmac bytea;
begin
  select count(*)
    into observed_count
  from app_private.pms_command_ledger
  where organization_id = target_organization_id
    and property_id = target_property_id
    and request_id = '41000000-0000-4000-8000-000000000003';

  if observed_count <> 1 then
    raise exception 'Idempotent reservation replay created more than one command record';
  end if;

  if exists (
    select 1
    from app_private.pms_command_ledger as ledger
    where ledger.organization_id = target_organization_id
      and (
        ledger.request_hmac_key_version <> 1
        or octet_length(ledger.request_hmac_sha256) <> 32
        or ledger.response_body::text ~ '(Rollback-only|Synthetic|Different|maintenance)'
      )
  ) then
    raise exception 'Command ledger retained raw synthetic input or malformed versioned HMAC material';
  end if;

  select ledger.request_hmac_sha256
    into strict observed_hmac
  from app_private.pms_command_ledger as ledger
  where ledger.organization_id = target_organization_id
    and ledger.request_id = '41000000-0000-4000-8000-000000000009';

  expected_hmac := app_private.pms_request_hmac(
    jsonb_build_object(
      'schema_version', 1,
      'command', 'pms.occupant.add',
      'reservation_id', (
        select event.entity_id
        from app_private.pms_business_events as event
        where event.organization_id = target_organization_id
          and event.request_id = '41000000-0000-4000-8000-00000000000d'
          and event.event_type = 'pms.reservation.transitioned'
        limit 1
      ),
      'given_names', 'Synthetic',
      'family_name', 'Primary',
      'is_primary', true
    ),
    1::smallint
  );

  if observed_hmac <> expected_hmac then
    raise exception 'Stored occupant command HMAC does not cover the complete normalized name input';
  end if;

  select count(*)
    into observed_count
  from app_private.pms_business_events as event
  where event.organization_id = target_organization_id
    and event.property_id = target_property_id
    and event.request_id = '41000000-0000-4000-8000-000000000023'
    and event.event_type = 'pms.reservation.detail_read';

  if observed_count <> 2 then
    raise exception 'Repeated sensitive detail reads did not create two independent business audit events';
  end if;

  select count(*)
    into observed_count
  from app_private.audit_events as event
  where event.organization_id = target_organization_id
    and event.property_id = target_property_id
    and event.request_id = '41000000-0000-4000-8000-000000000023'
    and event.action = 'pms.reservation.detail_read'
    and event.outcome = 'succeeded';

  if observed_count <> 2 then
    raise exception 'Repeated sensitive detail reads did not create two independent security audit events';
  end if;

  if exists (
    select 1
    from app_private.pms_business_events as event
    where event.organization_id = target_organization_id
      and event.property_id = target_property_id
      and (
        event.request_id in (
          '41000000-0000-4000-8000-000000000020',
          '41000000-0000-4000-8000-000000000027',
          '41000000-0000-4000-8000-000000000028'
        )
        or (
          event.request_id = '41000000-0000-4000-8000-00000000000e'
          and event.event_type = 'pms.unit_status.changed'
        )
      )
  ) then
    raise exception 'A no-op command or dirty-to-dirty checkout emitted a false state-change event';
  end if;

  begin
    update app_private.pms_business_events
    set event_type = event_type
    where organization_id = target_organization_id
      and property_id = target_property_id;
  exception when object_not_in_prerequisite_state then
    denied := true;
  end;

  if not denied then
    raise exception 'Append-only business events accepted an update';
  end if;

  denied := false;
  begin
    insert into app_private.reservation_occupants (
      organization_id, property_id, reservation_id, given_names, family_name,
      is_primary, created_by_user_id, updated_by_user_id
    ) values (
      current_setting('avenix_test.other_organization_id')::uuid,
      current_setting('avenix_test.other_property_id')::uuid,
      (
        select id from app_private.room_allocations
        where organization_id = target_organization_id
          and property_id = target_property_id
        limit 1
      ),
      'Synthetic', 'Cross Tenant', false,
      '40000000-0000-4000-8000-000000000006',
      '40000000-0000-4000-8000-000000000006'
    );
  exception when check_violation or foreign_key_violation then
    denied := true;
  end;

  if not denied then
    raise exception 'Tenant-composite occupant relationship accepted a cross-tenant reservation';
  end if;

  if current_setting('avenix_test.local_vault_shim') = 'created' then
    execute 'grant usage on schema vault to authenticated';
    execute 'grant select on table vault.decrypted_secrets to authenticated';

    denied := false;
    begin
      perform app_private.pms_request_hmac(
        '{"schema_version":1,"command":"pms.verification.privilege_probe"}'::jsonb,
        1::smallint
      );
    exception when object_not_in_prerequisite_state then
      denied := true;
    end;

    execute 'revoke select on table vault.decrypted_secrets from authenticated';
    execute 'revoke usage on schema vault from authenticated';

    if not denied then
      raise exception 'Command HMAC helper did not fail closed when an API role could read the Vault view';
    end if;
  end if;

  if current_setting('avenix_test.local_vault_shim') = 'created' then
    delete from vault.decrypted_secrets
    where name = 'avenix-pms-command-hmac-v1';

    denied := false;
    begin
      perform app_private.pms_request_hmac(
        '{"schema_version":1,"command":"pms.verification.probe"}'::jsonb,
        1::smallint
      );
    exception when object_not_in_prerequisite_state then
      denied := true;
    end;

    if not denied then
      raise exception 'Command HMAC helper did not fail closed when its Vault key disappeared';
    end if;
  end if;
end;
$postconditions$;

rollback;
