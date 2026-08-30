-- Transactional write-path verification for migration 005.
-- Uses synthetic .invalid identities and rolls back every row.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '3s';
set local search_path = '';

do $setup$
begin
  if exists (
    select 1
    from app_private.control_platform_owners
    where principal_status = 'active'
      and active_from <= statement_timestamp()
      and expires_at > statement_timestamp()
  ) then
    raise exception 'Write test requires an isolated database without a registered platform owner';
  end if;

  insert into auth.users (id, email)
  values
    ('65000000-0000-4000-8000-000000000001', 'platform-owner-650@example.invalid'),
    ('65000000-0000-4000-8000-000000000002', 'non-owner-650@example.invalid');

  insert into app_private.control_platform_owners (
    user_id,
    principal_status,
    authority_reference,
    expires_at
  ) values (
    '65000000-0000-4000-8000-000000000001',
    'active',
    'test:generic-property-650',
    statement_timestamp() + interval '1 day'
  );
end;
$setup$;

update app_private.control_property_onboarding_release
set property_creation_enabled = true,
    authority_reference = 'test:generic-property-650',
    enabled_at = statement_timestamp()
where singleton
  and not property_creation_enabled;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '65000000-0000-4000-8000-000000000001',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

select
  request_id::text as created_request_id,
  organization_id::text as created_organization_id,
  property_id::text as created_property_id,
  result_status as created_result_status
from public.control_create_property_shell(
  'Synthetic Operator 650',
  'Synthetic Property 650',
  'Ouarzazate',
  'Africa/Casablanca',
  'operator-intake:65000000-0000-4000-8000-000000000010',
  (statement_timestamp() at time zone 'Africa/Casablanca')::date,
  '[
    {"external_key":"category-001","display_name":"Room","declared_unit_count":2},
    {"external_key":"category-002","display_name":"Suite","declared_unit_count":1}
  ]'::jsonb,
  '65000000-0000-4000-8000-000000000010'
)
\gset

reset role;
select set_config('avenix_test.created_organization_id', :'created_organization_id', true);
select set_config('avenix_test.created_property_id', :'created_property_id', true);
select set_config('avenix_test.created_result_status', :'created_result_status', true);
set local role authenticated;

do $replay$
declare
  replay record;
begin
  select * into strict replay
  from public.control_create_property_shell(
    'Synthetic Operator 650',
    'Synthetic Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000010',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[
      {"external_key":"category-001","display_name":"Room","declared_unit_count":2},
      {"external_key":"category-002","display_name":"Suite","declared_unit_count":1}
    ]'::jsonb,
    '65000000-0000-4000-8000-000000000010'
  );

  if replay.result_status <> 'existing'
    or replay.organization_id <>
      current_setting('avenix_test.created_organization_id')::uuid
    or replay.property_id <>
      current_setting('avenix_test.created_property_id')::uuid then
    raise exception 'Idempotent replay did not return the original property shell';
  end if;
end;
$replay$;

do $duplicate_identity$
begin
  perform public.control_create_property_shell(
    'Synthetic Operator 650',
    'Synthetic Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000011',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[{"external_key":"category-001","display_name":"Room","declared_unit_count":3}]'::jsonb,
    '65000000-0000-4000-8000-000000000011'
  );
  raise exception 'A duplicate property identity was accepted';
exception
  when unique_violation then null;
end;
$duplicate_identity$;

do $request_conflict$
begin
  perform public.control_create_property_shell(
    'Changed Synthetic Operator 650',
    'Synthetic Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000010',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[{"external_key":"category-001","display_name":"Room","declared_unit_count":3}]'::jsonb,
    '65000000-0000-4000-8000-000000000010'
  );
  raise exception 'A request identifier was reused with different input';
exception
  when sqlstate '22000' then null;
end;
$request_conflict$;

do $invalid_categories$
begin
  perform public.control_create_property_shell(
    'Another Synthetic Operator 650',
    'Another Synthetic Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000012',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[
      {"external_key":"category-001","display_name":"Room","declared_unit_count":2},
      {"external_key":"category-002","display_name":"room","declared_unit_count":1}
    ]'::jsonb,
    '65000000-0000-4000-8000-000000000012'
  );
  raise exception 'Case-insensitive duplicate categories were accepted';
exception
  when invalid_parameter_value then null;
end;
$invalid_categories$;

do $mismatched_source_reference$
begin
  perform public.control_create_property_shell(
    'Mismatched Source Operator 650',
    'Mismatched Source Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000099',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
    '65000000-0000-4000-8000-000000000017'
  );
  raise exception 'A mismatched automatic source reference was accepted';
exception
  when invalid_parameter_value then null;
end;
$mismatched_source_reference$;

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '65000000-0000-4000-8000-000000000001',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp() - interval '11 minutes')
    ))
  )::text,
  true
);
set local role authenticated;

do $stale_totp_is_valid_for_aal2_session$
begin
  perform public.control_create_property_shell(
    'Stale TOTP Operator 650',
    'Stale TOTP Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000013',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
    '65000000-0000-4000-8000-000000000013'
  );
end;
$stale_totp_is_valid_for_aal2_session$;

do $stale_totp_cannot_invite_owner$
begin
  perform public.control_prepare_initial_owner_access(
    current_setting('avenix_test.created_property_id')::uuid,
    'stale-owner-650@example.invalid',
    '65000000-0000-4000-8000-000000000018'
  );
  raise exception 'A stale-TOTP owner invitation was accepted';
exception
  when insufficient_privilege then null;
end;
$stale_totp_cannot_invite_owner$;

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '65000000-0000-4000-8000-000000000001',
    'role', 'authenticated',
    'aal', 'aal1',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'password',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $aal1_owner$
begin
  perform public.control_create_property_shell(
    'AAL1 Operator 650',
    'AAL1 Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000016',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
    '65000000-0000-4000-8000-000000000016'
  );
  raise exception 'An AAL1 platform-owner command was accepted';
exception
  when insufficient_privilege then null;
end;
$aal1_owner$;

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '65000000-0000-4000-8000-000000000002',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $non_owner$
begin
  perform public.control_create_property_shell(
    'Unauthorized Operator 650',
    'Unauthorized Property 650',
    'Ouarzazate',
    'Africa/Casablanca',
    'operator-intake:65000000-0000-4000-8000-000000000014',
    (statement_timestamp() at time zone 'Africa/Casablanca')::date,
    '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
    '65000000-0000-4000-8000-000000000014'
  );
  raise exception 'A non-platform-owner command was accepted';
exception
  when insufficient_privilege then null;
end;
$non_owner$;

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '65000000-0000-4000-8000-000000000001',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

select *
from public.control_prepare_initial_owner_access(
  current_setting('avenix_test.created_property_id')::uuid,
  'initial.owner-650@example.invalid',
  '65000000-0000-4000-8000-000000000015'
);

do $quota_boundary$
declare
  property_number integer;
begin
  for property_number in 3..25 loop
    perform public.control_create_property_shell(
      'Synthetic Operator 650 ' || property_number::text,
      'Synthetic Property 650 ' || property_number::text,
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:65000000-0000-4001-8000-' ||
        lpad(property_number::text, 12, '0'),
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
      (
        '65000000-0000-4001-8000-' ||
        lpad(property_number::text, 12, '0')
      )::uuid
    );
  end loop;

  begin
    perform public.control_create_property_shell(
      'Synthetic Operator 650 26',
      'Synthetic Property 650 26',
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:65000000-0000-4001-8000-000000000026',
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
      '65000000-0000-4001-8000-000000000026'
    );
    raise exception 'The twenty-sixth property creation was accepted inside 24 hours';
  exception
    when sqlstate '42901' then null;
  end;
end;
$quota_boundary$;

set constraints all immediate;
reset role;

do $assertions$
begin
  if current_setting('avenix_test.created_result_status') <> 'created'
    or (select count(*)
        from app_private.control_property_create_receipts
        where request_id = '65000000-0000-4000-8000-000000000010'
          and organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and property_id = current_setting('avenix_test.created_property_id')::uuid) <> 1
    or (select count(*)
        from public.organizations
        where id = current_setting('avenix_test.created_organization_id')::uuid
          and lifecycle_status = 'onboarding') <> 1
    or (select count(*)
        from public.organization_onboardings as onboarding
        join public.properties as property
          on property.organization_id = onboarding.organization_id
         and property.onboarding_id = onboarding.id
        where onboarding.organization_id =
            current_setting('avenix_test.created_organization_id')::uuid
          and property.id = current_setting('avenix_test.created_property_id')::uuid
          and onboarding.source_reference =
            'operator-intake:65000000-0000-4000-8000-000000000010') <> 1
    or (select count(*)
        from public.properties
        where organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and id = current_setting('avenix_test.created_property_id')::uuid
          and country_code = 'MA'
          and timezone_name = 'Africa/Casablanca'
          and declared_unit_count = 3
          and lifecycle_status = 'onboarding') <> 1
    or (select count(*)
        from public.unit_categories
        where organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and property_id = current_setting('avenix_test.created_property_id')::uuid
          and lifecycle_status = 'active') <> 2
    or (select sum(declared_unit_count)
        from public.unit_categories
        where organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and property_id = current_setting('avenix_test.created_property_id')::uuid) <> 3
    or (select count(*)
        from public.organization_roles
        where organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and external_key in ('owner', 'receptionist')) <> 2
    or (select count(*)
        from public.organization_role_permissions
        where organization_id = current_setting('avenix_test.created_organization_id')::uuid) <> 10
    or (select count(*)
        from app_private.initial_owner_capabilities
        where organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and property_id = current_setting('avenix_test.created_property_id')::uuid
          and capability_status = 'invitation_issued') <> 1
    or (select count(*)
        from app_private.access_invitations
        where created_request_id = '65000000-0000-4000-8000-000000000015'
          and organization_id = current_setting('avenix_test.created_organization_id')::uuid
          and property_id = current_setting('avenix_test.created_property_id')::uuid
          and invitation_status = 'pending') <> 1
    or (select count(*)
        from app_private.control_platform_audit_events
        where request_id = '65000000-0000-4000-8000-000000000010'
          and action = 'control.property_shell.create'
          and outcome = 'succeeded') <> 1 then
    raise exception 'Generic property write-path invariants failed';
  end if;

  if (select count(*)
      from app_private.control_property_create_receipts
      where actor_user_id = '65000000-0000-4000-8000-000000000001'
        and occurred_at >= statement_timestamp() - interval '24 hours') <> 25 then
    raise exception 'Property-creation quota boundary did not stop at twenty-five receipts';
  end if;
end;
$assertions$;

rollback;

select 'PASS 036_generic_property_onboarding.write-test' as result;
