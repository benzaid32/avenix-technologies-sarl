-- Rollback-only behavioral verification for proposal 006.
-- All identities, addresses, properties, and references are reserved synthetic
-- fixtures. No production/customer data or external delivery is used.

begin;
set local statement_timeout = '30s';
set local lock_timeout = '2s';
set local search_path = '';

do $setup$
declare
  requester_id constant uuid := '61000000-0000-4000-8000-000000000001';
  reviewer_id constant uuid := '61000000-0000-4000-8000-000000000002';
  executor_id constant uuid := '61000000-0000-4000-8000-000000000003';
  other_requester_id constant uuid := '61000000-0000-4000-8000-000000000004';
  tenant_history_user_id constant uuid := '61000000-0000-4000-8000-000000000005';
  riad_organization_id uuid;
  riad_owner_role_id uuid;
  separation_denied boolean := false;
begin
  if exists (
    select 1 from auth.users
    where id in (
      requester_id, reviewer_id, executor_id,
      other_requester_id, tenant_history_user_id
    )
  ) then
    raise exception 'Reserved control-plane verification Auth UUID already exists';
  end if;

  insert into auth.users (
    id, aud, role, email, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) values
    (
      requester_id, 'authenticated', 'authenticated',
      'control-requester@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      reviewer_id, 'authenticated', 'authenticated',
      'control-reviewer@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      executor_id, 'authenticated', 'authenticated',
      'control-executor@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      other_requester_id, 'authenticated', 'authenticated',
      'control-other-requester@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    ),
    (
      tenant_history_user_id, 'authenticated', 'authenticated',
      'tenant-history@example.invalid', statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
      statement_timestamp(), statement_timestamp()
    );

  insert into app_private.control_operator_principals (
    user_id, operator_role, authority_reference, expires_at
  ) values
    (requester_id, 'requester', 'synthetic-authority-requester', statement_timestamp() + interval '30 days'),
    (reviewer_id, 'reviewer', 'synthetic-authority-reviewer', statement_timestamp() + interval '30 days'),
    (executor_id, 'executor', 'synthetic-authority-executor', statement_timestamp() + interval '30 days'),
    (other_requester_id, 'requester', 'synthetic-authority-other', statement_timestamp() + interval '30 days');

  select organization.id into strict riad_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt';

  select role.id into strict riad_owner_role_id
  from public.organization_roles as role
  where role.organization_id = riad_organization_id
    and role.external_key = 'owner';

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values (
    riad_organization_id, tenant_history_user_id, riad_owner_role_id, 'revoked'
  );

  begin
    insert into app_private.control_operator_principals (
      user_id, operator_role, authority_reference, expires_at
    ) values (
      tenant_history_user_id,
      'requester',
      'synthetic-invalid-cross-plane',
      statement_timestamp() + interval '30 days'
    );
  exception
    when check_violation then
      separation_denied := true;
  end;

  if not separation_denied then
    raise exception 'Tenant membership history became a platform principal';
  end if;

  perform set_config('avenix_test.control_requester_id', requester_id::text, true);
  perform set_config('avenix_test.control_reviewer_id', reviewer_id::text, true);
  perform set_config('avenix_test.control_executor_id', executor_id::text, true);
  perform set_config('avenix_test.control_other_requester_id', other_requester_id::text, true);
  perform set_config('avenix_test.control_tenant_user_id', tenant_history_user_id::text, true);
end;
$setup$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
    'role', 'authenticated',
    'aal', 'aal1'
  )::text,
  true
);
set local role authenticated;

do $aal1_denial$
declare
  context_denied boolean := false;
  create_denied boolean := false;
  initial_statement_logging text := current_setting('log_min_error_statement');
  initial_error_verbosity text := current_setting('log_error_verbosity');
begin
  begin
    perform public.control_operator_context();
  exception when insufficient_privilege then
    context_denied := true;
  end;

  begin
    perform public.control_create_onboarding_draft(
      '61000000-0000-4000-8000-000000000101',
      'customer',
      'aal1-denied-org', 'AAL1 denied organization',
      'aal1-denied-property', 'AAL1 denied property',
      'Synthetic city', 'MA', 'Africa/Casablanca', 1,
      '[{"external_key":"room","display_name":"Room","declared_unit_count":1}]'::jsonb,
      'synthetic-aal1-denial', current_date,
      current_setting('avenix_test.control_reviewer_id')::uuid,
      current_setting('avenix_test.control_executor_id')::uuid
    );
  exception when insufficient_privilege then
    create_denied := true;
  end;

  if not context_denied or not create_denied then
    raise exception 'AAL1 accessed or mutated the control plane';
  end if;

  if current_setting('log_min_error_statement') <> initial_statement_logging
    or current_setting('log_error_verbosity') <> initial_error_verbosity then
    raise exception 'Denial logging settings leaked into the authenticated session';
  end if;
end;
$aal1_denial$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp() - interval '11 minutes')
    ))
  )::text,
  true
);

do $stale_totp_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.control_create_onboarding_draft(
      '61000000-0000-4000-8000-000000000102',
      'customer',
      'stale-totp-org', 'Stale TOTP organization',
      'stale-totp-property', 'Stale TOTP property',
      'Synthetic city', 'MA', 'Africa/Casablanca', 1,
      '[{"external_key":"room","display_name":"Room","declared_unit_count":1}]'::jsonb,
      'synthetic-stale-totp', current_date,
      current_setting('avenix_test.control_reviewer_id')::uuid,
      current_setting('avenix_test.control_executor_id')::uuid
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'Stale TOTP authorized a control mutation';
  end if;
end;
$stale_totp_denial$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);

do $requester_create_and_submit$
declare
  context_row record;
  created record;
  replay record;
  submitted record;
  conflict_denied boolean := false;
  production_demo_denied boolean := false;
  future_evidence_denied boolean := false;
  requester_review_denied boolean := false;
  list_count integer;
  assignable_count integer;
  detail_row record;
begin
  select * into strict context_row
  from public.control_operator_context();

  if context_row.operator_role <> 'requester'
    or context_row.assurance_level <> 'aal2'
    or not context_row.recent_totp then
    raise exception 'Operator context did not reflect the current requester assurance';
  end if;

  select count(*) into strict assignable_count
  from public.control_list_assignable_operators(
    '61000000-0000-4000-8000-000000000108'
  ) as option
  where option.operator_role in ('reviewer', 'executor')
    and option.operator_user_id in (
      current_setting('avenix_test.control_reviewer_id')::uuid,
      current_setting('avenix_test.control_executor_id')::uuid
    );

  perform public.control_list_assignable_operators(
    '61000000-0000-4000-8000-000000000109'
  );

  if assignable_count <> 2
    or exists (
      select 1
      from public.control_list_assignable_operators(
        '61000000-0000-4000-8000-000000000107'
      ) as option
      where option.operator_role not in ('reviewer', 'executor')
    ) then
    raise exception 'Assignable-operator list included the wrong role or omitted an active assignee';
  end if;

  select * into strict created
  from public.control_create_onboarding_draft(
    '61000000-0000-4000-8000-000000000110',
    'customer',
    'control-test-customer', 'Synthetic Control Customer',
    'control-test-property', 'Synthetic Control Property',
    'Ouarzazate', 'MA', 'Africa/Casablanca', 3,
    '[
      {"external_key":"suite","display_name":"Suite","declared_unit_count":1},
      {"external_key":"room","display_name":"Room","declared_unit_count":2}
    ]'::jsonb,
    'synthetic-contract-reference-110', current_date,
    current_setting('avenix_test.control_reviewer_id')::uuid,
    current_setting('avenix_test.control_executor_id')::uuid
  );

  if created.case_state <> 'draft' or created.case_version <> 1 then
    raise exception 'Control draft was not created in version-1 draft state';
  end if;

  perform set_config('avenix_test.control_case_id', created.case_id::text, true);

  select * into strict replay
  from public.control_create_onboarding_draft(
    '61000000-0000-4000-8000-000000000110',
    'customer',
    'control-test-customer', 'Synthetic Control Customer',
    'control-test-property', 'Synthetic Control Property',
    'Ouarzazate', 'MA', 'Africa/Casablanca', 3,
    '[
      {"external_key":"room","display_name":"Room","declared_unit_count":2},
      {"external_key":"suite","display_name":"Suite","declared_unit_count":1}
    ]'::jsonb,
    'synthetic-contract-reference-110', current_date,
    current_setting('avenix_test.control_reviewer_id')::uuid,
    current_setting('avenix_test.control_executor_id')::uuid
  );

  if replay.case_id <> created.case_id or replay.case_version <> 1 then
    raise exception 'Canonical draft replay was not response-stable';
  end if;

  begin
    perform public.control_create_onboarding_draft(
      '61000000-0000-4000-8000-000000000110',
      'customer',
      'control-test-customer', 'Changed Customer Name',
      'control-test-property', 'Synthetic Control Property',
      'Ouarzazate', 'MA', 'Africa/Casablanca', 3,
      '[
        {"external_key":"room","display_name":"Room","declared_unit_count":2},
        {"external_key":"suite","display_name":"Suite","declared_unit_count":1}
      ]'::jsonb,
      'synthetic-contract-reference-110', current_date,
      current_setting('avenix_test.control_reviewer_id')::uuid,
      current_setting('avenix_test.control_executor_id')::uuid
    );
  exception when data_exception then
    conflict_denied := true;
  end;

  begin
    perform public.control_create_onboarding_draft(
      '61000000-0000-4000-8000-000000000116',
      'customer',
      'future-evidence-denied-org', 'Future Evidence Denied Organization',
      'future-evidence-denied-property', 'Future Evidence Denied Property',
      'Synthetic city', 'MA', 'Africa/Casablanca', 1,
      '[{"external_key":"room","display_name":"Room","declared_unit_count":1}]'::jsonb,
      'synthetic-future-evidence-denial', current_date + 1,
      current_setting('avenix_test.control_reviewer_id')::uuid,
      current_setting('avenix_test.control_executor_id')::uuid
    );
  exception when data_exception then
    future_evidence_denied := true;
  end;

  begin
    perform public.control_create_onboarding_draft(
      '61000000-0000-4000-8000-000000000111',
      'synthetic_demo',
      'control-demo-production-denied', 'Synthetic Demo Denied',
      'control-demo-property-denied', 'Synthetic Demo Property Denied',
      'Synthetic city', 'MA', 'Africa/Casablanca', 1,
      '[{"external_key":"room","display_name":"Room","declared_unit_count":1}]'::jsonb,
      'synthetic-demo-production-denial', current_date,
      current_setting('avenix_test.control_reviewer_id')::uuid,
      current_setting('avenix_test.control_executor_id')::uuid
    );
  exception when insufficient_privilege then
    production_demo_denied := true;
  end;

  if not conflict_denied or not production_demo_denied or not future_evidence_denied then
    raise exception 'Input conflict, future evidence, or production synthetic-tenant restriction failed';
  end if;

  select count(*) into strict list_count
  from public.control_list_onboarding_cases(
    '61000000-0000-4000-8000-000000000112', null, 50
  ) as listed
  where listed.case_id = created.case_id
    and listed.organization_name = 'Synthetic Control Customer'
    and listed.required_action = 'submit_for_review';

  if list_count <> 1 then
    raise exception 'Assigned case list omitted or altered the synthetic draft';
  end if;

  select * into strict detail_row
  from public.control_get_onboarding_case(
    created.case_id,
    '61000000-0000-4000-8000-000000000113'
  );

  if detail_row.category_declarations <> '[
      {"external_key":"room","display_name":"Room","declared_unit_count":2},
      {"external_key":"suite","display_name":"Suite","declared_unit_count":1}
    ]'::jsonb
    or detail_row.owner_authorization_request_id is not null
    or detail_row.activation_status <> 'not_implemented' then
    raise exception 'Case detail changed normalized declarations or implied activation support';
  end if;

  select * into strict submitted
  from public.control_submit_onboarding_case(
    created.case_id,
    1,
    'ready_for_independent_review',
    '61000000-0000-4000-8000-000000000114'
  );

  if submitted.case_state <> 'review_pending' or submitted.case_version <> 2 then
    raise exception 'Draft submission did not advance exactly one version';
  end if;

  begin
    perform public.control_review_onboarding_case(
      created.case_id,
      2,
      'approve',
      'verified_facts_approved',
      '61000000-0000-4000-8000-000000000115'
    );
  exception when insufficient_privilege then
    requester_review_denied := true;
  end;

  if not requester_review_denied then
    raise exception 'Requester self-approved a tenant shell';
  end if;
end;
$requester_create_and_submit$;

reset role;

-- Advance the approved shell before testing the separate owner-authorization
-- workflow. The same request identifiers are replayed after later state
-- transitions below to prove that receipts are immutable and response-stable.
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_reviewer_id'),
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

do $advance_shell_review$
declare
  reviewed record;
  pending_detail record;
  unsupported_return_denied boolean := false;
  assignable_list_denied boolean := false;
begin
  begin
    perform public.control_list_assignable_operators(
      '61000000-0000-4000-8000-000000000117'
    );
  exception when insufficient_privilege then
    assignable_list_denied := true;
  end;

  begin
    perform public.control_review_onboarding_case(
      current_setting('avenix_test.control_case_id')::uuid,
      2,
      'return',
      'correction_required',
      '61000000-0000-4000-8000-000000000119'
    );
  exception when data_exception then
    unsupported_return_denied := true;
  end;

  select * into strict pending_detail
  from public.control_get_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    '61000000-0000-4000-8000-000000000118'
  );

  if not assignable_list_denied
    or not unsupported_return_denied
    or pending_detail.case_state <> 'review_pending'
    or pending_detail.case_version <> 2 then
    raise exception 'Unsupported correction return changed or stranded the case';
  end if;

  select * into strict reviewed
  from public.control_review_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    2,
    'approve',
    'verified_facts_approved',
    '61000000-0000-4000-8000-000000000121'
  );

  if reviewed.case_state <> 'approved' or reviewed.case_version <> 3 then
    raise exception 'Independent shell review did not approve version 3';
  end if;
end;
$advance_shell_review$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_executor_id'),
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

do $advance_shell_execution$
declare
  executed record;
begin
  select * into strict executed
  from public.control_execute_tenant_shell(
    current_setting('avenix_test.control_case_id')::uuid,
    3,
    'approved_shell_execution',
    '61000000-0000-4000-8000-000000000130'
  );

  if executed.case_state <> 'shell_created' or executed.case_version <> 4 then
    raise exception 'Independent executor did not create the approved shell';
  end if;

  perform set_config('avenix_test.control_org_id', executed.organization_id::text, true);
  perform set_config('avenix_test.control_property_id', executed.property_id::text, true);
end;
$advance_shell_execution$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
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

do $request_owner_authorization$
declare
  requested record;
  replay record;
  recipient_conflict_denied boolean := false;
begin
  select * into strict requested
  from public.control_request_initial_owner_authorization(
    current_setting('avenix_test.control_case_id')::uuid,
    4,
    'initial-owner-610@example.invalid',
    'verified_initial_owner_request',
    '61000000-0000-4000-8000-000000000140'
  );

  select * into strict replay
  from public.control_request_initial_owner_authorization(
    current_setting('avenix_test.control_case_id')::uuid,
    4,
    'INITIAL-OWNER-610@EXAMPLE.INVALID',
    'verified_initial_owner_request',
    '61000000-0000-4000-8000-000000000140'
  );

  begin
    perform public.control_request_initial_owner_authorization(
      current_setting('avenix_test.control_case_id')::uuid,
      4,
      'different-owner-610@example.invalid',
      'verified_initial_owner_request',
      '61000000-0000-4000-8000-000000000140'
    );
  exception when data_exception then
    recipient_conflict_denied := true;
  end;

  if requested.authorization_status <> 'review_pending'
    or requested.case_version <> 5
    or replay.authorization_request_id <> requested.authorization_request_id
    or replay.case_version <> requested.case_version
    or not recipient_conflict_denied then
    raise exception 'Initial-owner request replay or recipient binding failed';
  end if;

  perform set_config(
    'avenix_test.control_owner_authorization_id',
    requested.authorization_request_id::text,
    true
  );
  perform set_config(
    'avenix_test.control_expired_owner_authorization_id',
    requested.authorization_request_id::text,
    true
  );
end;
$request_owner_authorization$;

reset role;

-- Simulate the passage of the bounded review window without sleeping. The
-- expired review must persist a terminal request, return the case to
-- shell_created, and permit a fresh requester command.
update app_private.control_owner_authorization_requests
set requested_at = statement_timestamp() - interval '25 hours',
    review_deadline_at = statement_timestamp() - interval '1 hour'
where id = current_setting('avenix_test.control_owner_authorization_id')::uuid;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_reviewer_id'),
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

do $expire_owner_authorization$
declare
  expired record;
  replay record;
  detail_row record;
begin
  select * into strict detail_row
  from public.control_get_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    '61000000-0000-4000-8000-000000000149'
  );

  if detail_row.owner_authorization_request_id
      <> current_setting('avenix_test.control_owner_authorization_id')::uuid
    or detail_row.owner_access_status <> 'review_pending' then
    raise exception 'Assigned reviewer case detail omitted the current owner authorization identifier';
  end if;

  select * into strict expired
  from public.control_review_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    5,
    'initial-owner-610@example.invalid',
    'approve',
    'verified_recipient_approved',
    '61000000-0000-4000-8000-000000000148'
  );

  select * into strict replay
  from public.control_review_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    5,
    'INITIAL-OWNER-610@EXAMPLE.INVALID',
    'approve',
    'verified_recipient_approved',
    '61000000-0000-4000-8000-000000000148'
  );

  if expired.authorization_status <> 'expired'
    or expired.case_version <> 6
    or replay.authorization_request_id <> expired.authorization_request_id
    or replay.case_version <> expired.case_version then
    raise exception 'Expired owner review did not persist or replay its recovery transition';
  end if;
end;
$expire_owner_authorization$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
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

do $replace_expired_owner_authorization$
declare
  requested record;
begin
  select * into strict requested
  from public.control_request_initial_owner_authorization(
    current_setting('avenix_test.control_case_id')::uuid,
    6,
    'replacement-owner-610@example.invalid',
    'verified_initial_owner_request',
    '61000000-0000-4000-8000-000000000152'
  );

  if requested.authorization_status <> 'review_pending'
    or requested.case_version <> 7 then
    raise exception 'Requester could not recover with a new bounded owner authorization';
  end if;

  perform set_config(
    'avenix_test.control_owner_authorization_id',
    requested.authorization_request_id::text,
    true
  );
end;
$replace_expired_owner_authorization$;

reset role;

-- The scheduled path must also recover an untouched review_pending request,
-- independently of a reviewer visiting the case.
select set_config(
  'avenix_test.control_swept_review_owner_authorization_id',
  current_setting('avenix_test.control_owner_authorization_id'),
  true
);

update app_private.control_owner_authorization_requests
set requested_at = statement_timestamp() - interval '25 hours',
    review_deadline_at = statement_timestamp() - interval '1 hour'
where id = current_setting('avenix_test.control_swept_review_owner_authorization_id')::uuid;

select set_config(
  'request.jwt.claims',
  jsonb_build_object('role', 'service_role')::text,
  true
);
set local role service_role;

do $sweep_pending_owner_review$
declare
  swept record;
  replay record;
begin
  select * into strict swept
  from public.control_sweep_expired_owner_authorizations(
    '61000000-0000-4000-8000-000000000170'
  );

  select * into strict replay
  from public.control_sweep_expired_owner_authorizations(
    '61000000-0000-4000-8000-000000000170'
  );

  if swept.request_status <> 'received'
    or replay.request_id <> swept.request_id
    or replay.request_status <> swept.request_status then
    raise exception 'Scheduled pending-review expiry receipt was not stable';
  end if;
end;
$sweep_pending_owner_review$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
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

do $request_owner_after_pending_sweep$
declare
  requested record;
begin
  select * into strict requested
  from public.control_request_initial_owner_authorization(
    current_setting('avenix_test.control_case_id')::uuid,
    8,
    'approved-path-owner-610@example.invalid',
    'verified_initial_owner_request',
    '61000000-0000-4000-8000-000000000171'
  );

  if requested.authorization_status <> 'review_pending'
    or requested.case_version <> 9 then
    raise exception 'Requester could not recover after scheduled pending-review expiry';
  end if;

  perform set_config(
    'avenix_test.control_owner_authorization_id',
    requested.authorization_request_id::text,
    true
  );
end;
$request_owner_after_pending_sweep$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_reviewer_id'),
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

do $review_owner_authorization$
declare
  reviewed record;
  replay record;
  detail_row record;
  wrong_recipient_denied boolean := false;
begin
  select * into strict detail_row
  from public.control_get_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    '61000000-0000-4000-8000-000000000153'
  );

  if detail_row.owner_authorization_request_id
      <> current_setting('avenix_test.control_owner_authorization_id')::uuid
    or detail_row.owner_access_status <> 'review_pending' then
    raise exception 'Replacement authorization identifier was not visible to the assigned reviewer';
  end if;

  begin
    perform public.control_review_initial_owner_authorization(
      current_setting('avenix_test.control_owner_authorization_id')::uuid,
      9,
      'wrong-owner-610@example.invalid',
      'approve',
      'verified_recipient_approved',
      '61000000-0000-4000-8000-000000000150'
    );
  exception when insufficient_privilege then
    wrong_recipient_denied := true;
  end;

  select * into strict reviewed
  from public.control_review_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    9,
    'approved-path-owner-610@example.invalid',
    'approve',
    'verified_recipient_approved',
    '61000000-0000-4000-8000-000000000151'
  );

  select * into strict replay
  from public.control_review_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    9,
    'APPROVED-PATH-OWNER-610@EXAMPLE.INVALID',
    'approve',
    'verified_recipient_approved',
    '61000000-0000-4000-8000-000000000151'
  );

  if not wrong_recipient_denied
    or reviewed.authorization_status <> 'approved'
    or reviewed.case_version <> 10
    or replay.authorization_request_id <> reviewed.authorization_request_id
    or replay.case_version <> reviewed.case_version then
    raise exception 'Independent recipient review, exact recipient match, or replay failed';
  end if;
end;
$review_owner_authorization$;

reset role;

-- Approved authorization expiry must recover without a reviewer/executor
-- action. Backdate the bounded approval and invoke the trusted scheduled path.
select set_config(
  'avenix_test.control_swept_owner_authorization_id',
  current_setting('avenix_test.control_owner_authorization_id'),
  true
);

update app_private.control_owner_authorization_requests
set reviewed_at = statement_timestamp() - interval '16 minutes',
    approval_expires_at = statement_timestamp() - interval '1 minute'
where id = current_setting('avenix_test.control_swept_owner_authorization_id')::uuid;

select set_config(
  'request.jwt.claims',
  jsonb_build_object('role', 'service_role')::text,
  true
);
set local role service_role;

do $sweep_approved_owner_authorization$
declare
  swept record;
  replay record;
begin
  select * into strict swept
  from public.control_sweep_expired_owner_authorizations(
    '61000000-0000-4000-8000-000000000153'
  );

  select * into strict replay
  from public.control_sweep_expired_owner_authorizations(
    '61000000-0000-4000-8000-000000000153'
  );

  if swept.request_id <> '61000000-0000-4000-8000-000000000153'::uuid
    or swept.request_status <> 'received'
    or replay.request_id <> swept.request_id
    or replay.request_status <> swept.request_status then
    raise exception 'Scheduled owner-authorization expiry receipt was not stable';
  end if;
end;
$sweep_approved_owner_authorization$;

reset role;

do $swept_owner_authorization_evidence$
begin
  if (select count(*)
      from app_private.control_owner_authorization_requests as owner_request
      where owner_request.id = current_setting('avenix_test.control_swept_owner_authorization_id')::uuid
        and owner_request.authorization_status = 'expired'
        and owner_request.recipient_email is null
        and owner_request.recipient_email_fingerprint is null
        and owner_request.recipient_verifier is null) <> 1
    or (select count(*)
        from app_private.control_onboarding_cases as onboarding_case
        where onboarding_case.id = current_setting('avenix_test.control_case_id')::uuid
          and onboarding_case.case_state = 'shell_created'
          and onboarding_case.version = 11) <> 1 then
    raise exception 'Scheduled approval expiry did not scrub recipient data and recover the case';
  end if;
end;
$swept_owner_authorization_evidence$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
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

do $request_owner_after_sweep$
declare
  requested record;
begin
  select * into strict requested
  from public.control_request_initial_owner_authorization(
    current_setting('avenix_test.control_case_id')::uuid,
    11,
    'terminal-owner-610@example.invalid',
    'verified_initial_owner_request',
    '61000000-0000-4000-8000-000000000154'
  );

  if requested.authorization_status <> 'review_pending'
    or requested.case_version <> 12 then
    raise exception 'Requester could not recover after scheduled approval expiry';
  end if;

  perform set_config(
    'avenix_test.control_owner_authorization_id',
    requested.authorization_request_id::text,
    true
  );
end;
$request_owner_after_sweep$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_reviewer_id'),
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

do $review_owner_after_sweep$
declare
  reviewed record;
begin
  select * into strict reviewed
  from public.control_review_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    12,
    'terminal-owner-610@example.invalid',
    'approve',
    'verified_recipient_approved',
    '61000000-0000-4000-8000-000000000155'
  );

  if reviewed.authorization_status <> 'approved'
    or reviewed.case_version <> 13 then
    raise exception 'Independent review after scheduled expiry failed';
  end if;
end;
$review_owner_after_sweep$;

reset role;

-- An approval is not a durable substitute for current reviewer authority.
-- The executor must fail closed when the approving reviewer is suspended or
-- expired, without issuing an invitation or consuming the command key.
update app_private.control_operator_principals
set principal_status = 'suspended'
where user_id = current_setting('avenix_test.control_reviewer_id')::uuid;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_executor_id'),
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

do $suspended_reviewer_execution_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.control_execute_initial_owner_authorization(
      current_setting('avenix_test.control_owner_authorization_id')::uuid,
      13,
      'approved_initial_owner_execution',
      '61000000-0000-4000-8000-000000000158'
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'A suspended approving reviewer remained executable';
  end if;
end;
$suspended_reviewer_execution_denial$;

reset role;

update app_private.control_operator_principals
set principal_status = 'active',
    expires_at = statement_timestamp() - interval '1 second'
where user_id = current_setting('avenix_test.control_reviewer_id')::uuid;

set local role authenticated;

do $expired_reviewer_execution_denial$
declare
  denied boolean := false;
begin
  begin
    perform public.control_execute_initial_owner_authorization(
      current_setting('avenix_test.control_owner_authorization_id')::uuid,
      13,
      'approved_initial_owner_execution',
      '61000000-0000-4000-8000-000000000159'
    );
  exception when insufficient_privilege then
    denied := true;
  end;

  if not denied then
    raise exception 'An expired approving reviewer remained executable';
  end if;
end;
$expired_reviewer_execution_denial$;

reset role;

update app_private.control_operator_principals
set expires_at = statement_timestamp() + interval '30 days'
where user_id = current_setting('avenix_test.control_reviewer_id')::uuid;

do $reviewer_denial_state_assertions$
begin
  if (select count(*)
      from app_private.control_owner_authorization_requests as owner_request
      where owner_request.id = current_setting('avenix_test.control_owner_authorization_id')::uuid
        and owner_request.authorization_status = 'approved') <> 1
    or (select count(*)
        from app_private.control_onboarding_cases as onboarding_case
        where onboarding_case.id = current_setting('avenix_test.control_case_id')::uuid
          and onboarding_case.case_state = 'owner_authorization_approved'
          and onboarding_case.version = 13) <> 1
    or exists (
      select 1
      from app_private.control_command_receipts as receipt
      where receipt.request_id in (
        '61000000-0000-4000-8000-000000000158'::uuid,
        '61000000-0000-4000-8000-000000000159'::uuid
      )
    )
    or exists (
      select 1
      from app_private.access_invitations as invitation
      where invitation.organization_id = current_setting('avenix_test.control_org_id')::uuid
        and invitation.property_id = current_setting('avenix_test.control_property_id')::uuid
        and invitation.invitation_kind = 'initial_owner'
    ) then
    raise exception 'Reviewer-authority denial mutated owner authorization state';
  end if;
end;
$reviewer_denial_state_assertions$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_executor_id'),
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

do $execute_owner_authorization_and_readiness$
declare
  executed record;
  replay record;
  readiness record;
  demo_result record;
  demo_replay record;
  before_org_count bigint;
  after_org_count bigint;
  before_property_count bigint;
  after_property_count bigint;
begin
  select * into strict executed
  from public.control_execute_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    13,
    'approved_initial_owner_execution',
    '61000000-0000-4000-8000-000000000160'
  );

  select * into strict replay
  from public.control_execute_initial_owner_authorization(
    current_setting('avenix_test.control_owner_authorization_id')::uuid,
    13,
    'approved_initial_owner_execution',
    '61000000-0000-4000-8000-000000000160'
  );

  if executed.request_status <> 'received'
    or replay.authorization_request_id <> executed.authorization_request_id
    or replay.request_id <> executed.request_id
    or replay.request_status <> 'received' then
    raise exception 'Initial-owner execution response leaked branch state or replay changed';
  end if;

  select * into strict readiness
  from public.control_evaluate_onboarding_readiness(
    current_setting('avenix_test.control_case_id')::uuid,
    '61000000-0000-4000-8000-000000000161'
  );

  if readiness.ready_for_activation
    or not readiness.blocker_codes @> array[
      'initial_owner_not_claimed',
      'assertions_not_customer_confirmed',
      'exact_inventory_not_reconciled',
      'external_admission_evidence_not_implemented'
    ]::text[]
    or readiness.case_version <> 14 then
    raise exception 'Readiness implied activation without owner, inventory, assertion, and admission evidence';
  end if;

  select count(*) into strict before_org_count from public.organizations;
  select count(*) into strict before_property_count from public.properties;

  select * into strict demo_result
  from public.control_rotate_demo_generation(
    '61000000-0000-4000-8000-000000000162',
    '61000000-0000-4000-8000-000000000163',
    'scheduled_synthetic_reset',
    '61000000-0000-4000-8000-000000000164'
  );

  select * into strict demo_replay
  from public.control_rotate_demo_generation(
    '61000000-0000-4000-8000-000000000162',
    '61000000-0000-4000-8000-000000000163',
    'scheduled_synthetic_reset',
    '61000000-0000-4000-8000-000000000164'
  );

  select count(*) into strict after_org_count from public.organizations;
  select count(*) into strict after_property_count from public.properties;

  if demo_result.reset_status <> 'blocked'
    or demo_result.blocker_code <> 'demo_reset_not_implemented'
    or demo_replay.request_id <> demo_result.request_id
    or before_org_count <> after_org_count
    or before_property_count <> after_property_count then
    raise exception 'Demo reset did not fail closed without destructive DML';
  end if;
end;
$execute_owner_authorization_and_readiness$;

reset role;

-- The access lifecycle owns invitation terminalization. A terminal transition
-- must synchronously return the control case to shell_created and release the
-- dormant initial-owner capability so a new bounded authorization can start.
update app_private.access_invitations
set invitation_status = 'expired',
    delivery_status = 'terminal',
    recipient_email = null,
    recipient_email_fingerprint = null,
    expired_at = statement_timestamp()
where id = (
  select owner_request.invitation_id
  from app_private.control_owner_authorization_requests as owner_request
  where owner_request.id = current_setting('avenix_test.control_owner_authorization_id')::uuid
);

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_requester_id'),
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

do $request_owner_after_terminal_invitation$
declare
  detail_row record;
  requested record;
begin
  select * into strict detail_row
  from public.control_get_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    '61000000-0000-4000-8000-000000000165'
  );

  if detail_row.case_state <> 'shell_created'
    or detail_row.case_version <> 15
    or detail_row.owner_access_status <> 'not_requested'
    or detail_row.owner_authorization_request_id is not null then
    raise exception 'Terminal invitation left stale current owner authorization detail';
  end if;

  select * into strict requested
  from public.control_request_initial_owner_authorization(
    current_setting('avenix_test.control_case_id')::uuid,
    15,
    'recovered-owner-610@example.invalid',
    'verified_initial_owner_request',
    '61000000-0000-4000-8000-000000000166'
  );

  if requested.authorization_status <> 'review_pending'
    or requested.case_version <> 16 then
    raise exception 'Fresh owner authorization remained blocked after terminal invitation';
  end if;

  perform set_config(
    'avenix_test.control_recovery_owner_authorization_id',
    requested.authorization_request_id::text,
    true
  );
end;
$request_owner_after_terminal_invitation$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_reviewer_id'),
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

do $review_shell$
declare
  reviewed record;
  replay record;
begin
  select * into strict reviewed
  from public.control_review_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    2,
    'approve',
    'verified_facts_approved',
    '61000000-0000-4000-8000-000000000121'
  );

  select * into strict replay
  from public.control_review_onboarding_case(
    current_setting('avenix_test.control_case_id')::uuid,
    2,
    'approve',
    'verified_facts_approved',
    '61000000-0000-4000-8000-000000000121'
  );

  if reviewed.case_state <> 'approved'
    or reviewed.case_version <> 3
    or replay.case_id <> reviewed.case_id
    or replay.case_version <> reviewed.case_version then
    raise exception 'Independent shell review or exact replay failed';
  end if;
end;
$review_shell$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_other_requester_id'),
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

do $unassigned_read_denial$
declare
  listed_count integer;
  detail_denied boolean := false;
begin
  select count(*) into strict listed_count
  from public.control_list_onboarding_cases(
    '61000000-0000-4000-8000-000000000122', null, 50
  );

  begin
    perform public.control_get_onboarding_case(
      current_setting('avenix_test.control_case_id')::uuid,
      '61000000-0000-4000-8000-000000000123'
    );
  exception when insufficient_privilege then
    detail_denied := true;
  end;

  if listed_count <> 0 or not detail_denied then
    raise exception 'Unassigned operator observed another operator queue';
  end if;
end;
$unassigned_read_denial$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_tenant_user_id'),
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

do $tenant_plane_denial$
declare
  context_denied boolean := false;
  list_denied boolean := false;
begin
  begin
    perform public.control_operator_context();
  exception when insufficient_privilege then
    context_denied := true;
  end;

  begin
    perform public.control_list_onboarding_cases(
      '61000000-0000-4000-8000-000000000124', null, 50
    );
  exception when insufficient_privilege then
    list_denied := true;
  end;

  if not context_denied or not list_denied then
    raise exception 'Tenant identity crossed into the platform control plane';
  end if;
end;
$tenant_plane_denial$;

reset role;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', current_setting('avenix_test.control_executor_id'),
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

do $execute_shell$
declare
  executed record;
  replay record;
  private_read_denied boolean := false;
  private_write_denied boolean := false;
  membership_denied boolean := false;
  kind_change_denied boolean := false;
  owner_role_id uuid;
begin
  select * into strict executed
  from public.control_execute_tenant_shell(
    current_setting('avenix_test.control_case_id')::uuid,
    3,
    'approved_shell_execution',
    '61000000-0000-4000-8000-000000000130'
  );

  select * into strict replay
  from public.control_execute_tenant_shell(
    current_setting('avenix_test.control_case_id')::uuid,
    3,
    'approved_shell_execution',
    '61000000-0000-4000-8000-000000000130'
  );

  if executed.case_state <> 'shell_created'
    or executed.case_version <> 4
    or replay.organization_id <> executed.organization_id
    or replay.property_id <> executed.property_id then
    raise exception 'Tenant shell execution or response-stable replay failed';
  end if;

  perform set_config('avenix_test.control_org_id', executed.organization_id::text, true);
  perform set_config('avenix_test.control_property_id', executed.property_id::text, true);

  begin
    perform 1 from app_private.control_onboarding_cases limit 1;
  exception when insufficient_privilege then
    private_read_denied := true;
  end;

  begin
    insert into app_private.control_audit_events (
      actor_user_id, action, outcome, request_id, reason_code
    ) values (
      current_setting('avenix_test.control_executor_id')::uuid,
      'control.invalid.direct', 'succeeded',
      '61000000-0000-4000-8000-000000000131', 'invalid_direct_write'
    );
  exception when insufficient_privilege then
    private_write_denied := true;
  end;

  owner_role_id := executed.organization_id;

  begin
    insert into public.organization_memberships (
      organization_id, user_id, role_id, membership_status
    ) values (
      executed.organization_id,
      current_setting('avenix_test.control_executor_id')::uuid,
      owner_role_id,
      'active'
    );
  exception when insufficient_privilege or check_violation then
    membership_denied := true;
  end;

  begin
    update public.organizations
    set tenant_kind = 'synthetic_demo'
    where id = executed.organization_id;
  exception when insufficient_privilege or check_violation then
    kind_change_denied := true;
  end;

  if not private_read_denied or not private_write_denied
    or not membership_denied or not kind_change_denied then
    raise exception 'Direct table access, cross-plane membership, or tenant-kind mutation was not denied';
  end if;
end;
$execute_shell$;

reset role;

do $postgres_evidence_assertions$
declare
  target_organization_id uuid := current_setting('avenix_test.control_org_id')::uuid;
  target_property_id uuid := current_setting('avenix_test.control_property_id')::uuid;
  target_owner_role_id uuid;
  tenant_kind_immutable boolean := false;
  receipt_immutable boolean := false;
  maintenance_receipt_immutable boolean := false;
  system_event_immutable boolean := false;
  operator_membership_denied boolean := false;
begin
  if (select count(*) from public.organizations as organization
      where organization.id = target_organization_id
        and organization.tenant_kind = 'customer'
        and organization.lifecycle_status = 'onboarding') <> 1
    or (select count(*) from public.properties as property
        where property.id = target_property_id
          and property.organization_id = target_organization_id
          and property.declared_unit_count = 3) <> 1
    or (select count(*) from public.unit_categories as category
        where category.organization_id = target_organization_id
          and category.property_id = target_property_id) <> 2
    or (select coalesce(sum(category.declared_unit_count), 0)
        from public.unit_categories as category
        where category.organization_id = target_organization_id
          and category.property_id = target_property_id) <> 3
    or (select count(*) from public.organization_roles as role
        where role.organization_id = target_organization_id) <> 2
    or (select count(*) from public.organization_role_permissions as permission
        where permission.organization_id = target_organization_id) <> 10 then
    raise exception 'Generic shell does not satisfy the reviewed one-property role contract';
  end if;

  if (select count(*)
      from app_private.control_owner_authorization_requests as owner_auth
      where owner_auth.id = current_setting('avenix_test.control_owner_authorization_id')::uuid
        and owner_auth.authorization_status = 'executed'
        and owner_auth.recipient_email is null
        and owner_auth.recipient_email_fingerprint is null
        and owner_auth.recipient_verifier is null
        and owner_auth.invitation_id is not null) <> 1
    or (select count(*)
        from app_private.control_owner_authorization_requests as expired_auth
        where expired_auth.id = current_setting('avenix_test.control_expired_owner_authorization_id')::uuid
          and expired_auth.authorization_status = 'expired'
          and expired_auth.recipient_email is null
          and expired_auth.recipient_email_fingerprint is null
          and expired_auth.recipient_verifier is null
          and expired_auth.invitation_id is null) <> 1
    or (select count(*)
        from app_private.control_owner_authorization_requests as expired_auth
        where expired_auth.id = current_setting('avenix_test.control_swept_review_owner_authorization_id')::uuid
          and expired_auth.authorization_status = 'expired'
          and expired_auth.recipient_email is null
          and expired_auth.recipient_email_fingerprint is null
          and expired_auth.recipient_verifier is null
          and expired_auth.invitation_id is null) <> 1
    or (select count(*)
        from app_private.control_owner_authorization_requests as expired_auth
        where expired_auth.id = current_setting('avenix_test.control_swept_owner_authorization_id')::uuid
          and expired_auth.authorization_status = 'expired'
          and expired_auth.recipient_email is null
          and expired_auth.recipient_email_fingerprint is null
          and expired_auth.recipient_verifier is null
          and expired_auth.invitation_id is null) <> 1
    or (select count(*)
        from app_private.control_owner_authorization_requests as recovery_auth
        where recovery_auth.id = current_setting('avenix_test.control_recovery_owner_authorization_id')::uuid
          and recovery_auth.authorization_status = 'review_pending'
          and recovery_auth.recipient_email is not null
          and recovery_auth.recipient_email_fingerprint is not null
          and recovery_auth.recipient_verifier is not null
          and recovery_auth.invitation_id is null) <> 1
    or (select count(*)
        from app_private.access_invitations as invitation
        where invitation.organization_id = target_organization_id
          and invitation.property_id = target_property_id
          and invitation.invitation_kind = 'initial_owner'
          and invitation.invitation_status = 'expired'
          and invitation.delivery_status = 'terminal'
          and invitation.recipient_email is null
          and invitation.recipient_email_fingerprint is null) <> 1
    or (select count(*)
        from app_private.initial_owner_capabilities as capability
        where capability.organization_id = target_organization_id
          and capability.property_id = target_property_id
          and capability.capability_status = 'dormant'
          and capability.invitation_id is null) <> 1
    or (select count(*)
        from app_private.control_onboarding_cases as onboarding_case
        where onboarding_case.id = current_setting('avenix_test.control_case_id')::uuid
          and onboarding_case.case_state = 'owner_authorization_review_pending'
          and onboarding_case.version = 16) <> 1 then
    raise exception 'Owner authorization expiry/terminal recovery did not minimize data or reopen one bounded request';
  end if;

  if (select count(*)
      from app_private.control_maintenance_receipts as receipt
      where receipt.request_id = '61000000-0000-4000-8000-000000000170'::uuid
        and receipt.command_name = 'control.initial_owner.expiry.sweep'
        and receipt.response = jsonb_build_object(
          'request_id', '61000000-0000-4000-8000-000000000170'::uuid,
          'request_status', 'received'
        )) <> 1
    or (select count(*)
        from app_private.control_system_events as event
        where event.case_id = current_setting('avenix_test.control_case_id')::uuid
          and event.action = 'control.initial_owner.authorization.expired'
          and event.reason_code = 'initial_owner.review_expired'
          and event.request_id = '61000000-0000-4000-8000-000000000170'::uuid) <> 1
    or (select count(*)
      from app_private.control_maintenance_receipts as receipt
      where receipt.request_id = '61000000-0000-4000-8000-000000000153'::uuid
        and receipt.command_name = 'control.initial_owner.expiry.sweep'
        and receipt.response = jsonb_build_object(
          'request_id', '61000000-0000-4000-8000-000000000153'::uuid,
          'request_status', 'received'
        )) <> 1
    or (select count(*)
        from app_private.control_system_events as event
        where event.case_id = current_setting('avenix_test.control_case_id')::uuid
          and event.action = 'control.initial_owner.authorization.expired'
          and event.reason_code = 'initial_owner.approval_expired'
          and event.request_id = '61000000-0000-4000-8000-000000000153'::uuid) <> 1
    or (select count(*)
        from app_private.control_system_events as event
        where event.case_id = current_setting('avenix_test.control_case_id')::uuid
          and event.action = 'control.initial_owner.invitation.terminal'
          and event.reason_code = 'initial_owner.invitation_expired') <> 1 then
    raise exception 'Scheduled/triggered recovery lacks stable PII-free system evidence';
  end if;

  if exists (
      select 1
      from app_private.control_command_receipts as receipt
      where receipt.response::text ~* '(initial-owner-610|example\.invalid|organization_name|property_name)'
    )
    or exists (
      select 1
      from app_private.control_command_receipts as receipt
      where receipt.command_name in (
          'control.initial_owner.request',
          'control.initial_owner.review'
        )
        and (
          receipt.recipient_verifier is null
          or receipt.recipient_verifier !~ '^\$2[aby]\$'
        )
    ) then
    raise exception 'Control receipts retained raw recipient or business-name data';
  end if;

  if (select count(*)
      from app_private.control_audit_events as audit
      where audit.action = 'control.operator.assignment_options.list'
        and audit.request_id in (
          '61000000-0000-4000-8000-000000000107'::uuid,
          '61000000-0000-4000-8000-000000000108'::uuid,
          '61000000-0000-4000-8000-000000000109'::uuid
        )) <> 3
    or (select count(*)
        from app_private.control_audit_events as audit
        where audit.action = 'control.onboarding.detail'
          and audit.request_id in (
            '61000000-0000-4000-8000-000000000113'::uuid,
            '61000000-0000-4000-8000-000000000149'::uuid
          )) <> 2 then
    raise exception 'Repeated control-plane sensitive reads were not independently audited';
  end if;

  if (select count(*)
      from app_private.control_command_receipts as receipt
      where receipt.request_id = '61000000-0000-4000-8000-000000000164'::uuid
        and receipt.command_name = 'control.demo_generation.rotate'
        and receipt.outcome = 'denied'
        and receipt.response = jsonb_build_object(
          'request_id', '61000000-0000-4000-8000-000000000164'::uuid,
          'reset_status', 'blocked',
          'blocker_code', 'demo_reset_not_implemented'
        )) <> 1
    or (select count(*)
        from app_private.control_audit_events as audit
        where audit.request_id = '61000000-0000-4000-8000-000000000164'::uuid
          and audit.action = 'control.demo_generation.rotate'
          and audit.outcome = 'denied'
          and audit.reason_code = 'demo_reset_not_implemented') <> 1 then
    raise exception 'Blocked demo-reset no-op lacks one stable receipt and one denial event';
  end if;

  begin
    update public.organizations
    set tenant_kind = 'synthetic_demo'
    where id = target_organization_id;
  exception when object_not_in_prerequisite_state then
    tenant_kind_immutable := true;
  end;

  begin
    update app_private.control_command_receipts
    set outcome = 'denied'
    where request_id = '61000000-0000-4000-8000-000000000110'::uuid;
  exception when object_not_in_prerequisite_state then
    receipt_immutable := true;
  end;

  begin
    update app_private.control_maintenance_receipts
    set outcome = 'succeeded'
    where request_id = '61000000-0000-4000-8000-000000000153'::uuid;
  exception when object_not_in_prerequisite_state then
    maintenance_receipt_immutable := true;
  end;

  begin
    update app_private.control_system_events
    set outcome = 'succeeded'
    where request_id = '61000000-0000-4000-8000-000000000153'::uuid;
  exception when object_not_in_prerequisite_state then
    system_event_immutable := true;
  end;

  select role.id into strict target_owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner';

  begin
    insert into public.organization_memberships (
      organization_id, user_id, role_id, membership_status
    ) values (
      target_organization_id,
      current_setting('avenix_test.control_executor_id')::uuid,
      target_owner_role_id,
      'active'
    );
  exception when check_violation then
    operator_membership_denied := true;
  end;

  if not tenant_kind_immutable
    or not receipt_immutable
    or not maintenance_receipt_immutable
    or not system_event_immutable
    or not operator_membership_denied then
    raise exception 'Tenant kind, evidence, or principal-plane separation was mutable';
  end if;
end;
$postgres_evidence_assertions$;

rollback;

select 'PASS 018_control_plane.write-test' as result;
