-- Rollback-only behavioral verification for ordered access migration 002.
-- Access verification sequence: access_002.
-- Run only after the read-only final-state verifier. All identities use the
-- reserved .invalid domain and the transaction always ends in ROLLBACK.

begin;
set local statement_timeout = '30s';
set local lock_timeout = '2s';
set local search_path = '';

do $setup$
declare
  target_organization_id uuid;
  target_property_id uuid;
  target_onboarding_id uuid;
  other_organization_id constant uuid := '20000000-0000-4000-8000-000000000010';
  other_onboarding_id constant uuid := '20000000-0000-4000-8000-000000000011';
  other_property_id constant uuid := '20000000-0000-4000-8000-000000000012';
  other_role_id constant uuid := '20000000-0000-4000-8000-000000000013';
  second_target_property_id constant uuid := '20000000-0000-4000-8000-000000000014';
  owner_user_id constant uuid := '20000000-0000-4000-8000-000000000001';
  receptionist_user_id constant uuid := '20000000-0000-4000-8000-000000000002';
  wrong_user_id constant uuid := '20000000-0000-4000-8000-000000000003';
  unconfirmed_user_id constant uuid := '20000000-0000-4000-8000-000000000004';
  history_user_id constant uuid := '20000000-0000-4000-8000-000000000005';
begin
  if exists (
    select 1
    from auth.users
    where id in (
      owner_user_id,
      receptionist_user_id,
      wrong_user_id,
      unconfirmed_user_id,
      history_user_id
    )
  ) then
    raise exception 'Reserved access-control verification Auth UUID already exists';
  end if;

  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt';

  select property.id
    into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate';

  select onboarding.id
    into strict target_onboarding_id
  from public.organization_onboardings as onboarding
  where onboarding.organization_id = target_organization_id
    and onboarding.external_key = 'project-lead-instruction-2026-08-13';

  perform set_config('avenix_test.organization_id', target_organization_id::text, true);
  perform set_config('avenix_test.property_id', target_property_id::text, true);
  perform set_config('avenix_test.other_organization_id', other_organization_id::text, true);
  perform set_config('avenix_test.other_property_id', other_property_id::text, true);
  perform set_config('avenix_test.second_target_property_id', second_target_property_id::text, true);
  perform set_config('avenix_test.history_user_id', history_user_id::text, true);
  perform set_config('avenix_test.unconfirmed_user_id', unconfirmed_user_id::text, true);

  insert into public.organizations (
    id,
    external_key,
    display_name,
    lifecycle_status
  ) values (
    other_organization_id,
    'verification-other-tenant',
    'Rollback-only verification tenant',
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
    other_onboarding_id,
    other_organization_id,
    'rollback-only-access-test',
    'project_lead_instruction',
    'Rollback-only tenant-isolation verification fixture',
    current_date,
    'pending_customer_confirmation'
  );

  insert into public.properties (
    id,
    organization_id,
    onboarding_id,
    external_key,
    display_name,
    city,
    country_code,
    declared_unit_count,
    lifecycle_status
  ) values (
    other_property_id,
    other_organization_id,
    other_onboarding_id,
    'verification-other-property',
    'Rollback-only verification property',
    'Synthetic test city',
    'MA',
    1,
    'onboarding'
  );

  insert into public.unit_categories (
    organization_id,
    property_id,
    onboarding_id,
    external_key,
    display_name,
    declared_unit_count,
    lifecycle_status
  ) values (
    other_organization_id,
    other_property_id,
    other_onboarding_id,
    'synthetic-unit',
    'Rollback-only unit',
    1,
    'active'
  );

  insert into public.organization_roles (
    id,
    organization_id,
    external_key,
    display_name,
    is_privileged,
    lifecycle_status
  ) values (
    other_role_id,
    other_organization_id,
    'verification-role',
    'Rollback-only verification role',
    false,
    'active'
  );

  insert into public.properties (
    id,
    organization_id,
    onboarding_id,
    external_key,
    display_name,
    city,
    country_code,
    declared_unit_count,
    lifecycle_status
  ) values (
    second_target_property_id,
    target_organization_id,
    target_onboarding_id,
    'verification-second-property',
    'Rollback-only second property',
    'Synthetic test city',
    'MA',
    1,
    'onboarding'
  );

  insert into public.unit_categories (
    organization_id,
    property_id,
    onboarding_id,
    external_key,
    display_name,
    declared_unit_count,
    lifecycle_status
  ) values (
    target_organization_id,
    second_target_property_id,
    target_onboarding_id,
    'synthetic-second-unit',
    'Rollback-only second unit',
    1,
    'active'
  );

  insert into auth.users (
    id,
    aud,
    role,
    email,
    email_confirmed_at,
    raw_app_meta_data,
    raw_user_meta_data,
    created_at,
    updated_at
  ) values
    (
      owner_user_id,
      'authenticated',
      'authenticated',
      'owner-access-test@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    ),
    (
      receptionist_user_id,
      'authenticated',
      'authenticated',
      'reception-access-test@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    ),
    (
      wrong_user_id,
      'authenticated',
      'authenticated',
      'wrong-access-test@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    ),
    (
      unconfirmed_user_id,
      'authenticated',
      'authenticated',
      'unconfirmed-access-test@example.invalid',
      null,
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    ),
    (
      history_user_id,
      'authenticated',
      'authenticated',
      'history-access-test@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    );

  insert into public.organization_memberships (
    organization_id,
    user_id,
    role_id,
    membership_status
  ) values (
    other_organization_id,
    history_user_id,
    other_role_id,
    'revoked'
  );
end;
$setup$;

-- One-time initial-owner authorization is postgres-only and pre-bound to the
-- exact email fingerprint, tenant, property, and owner role.
do $authorize_owner$
declare
  result record;
  reset_candidate record;
  hook_result jsonb;
begin
  select *
    into strict reset_candidate
  from app_private.authorize_initial_owner(
    'owner-recovery-test@example.invalid',
    '20000000-0000-4000-8000-000000000099'
  );

  if app_private.reset_initial_owner_authorization(
      'operator_recovery',
      '20000000-0000-4000-8000-000000000100'
    ) <> 'dormant' then
    raise exception 'Initial-owner recovery did not return the dormant state';
  end if;

  if exists (
      select 1
      from app_private.access_invitations as invitation
      where invitation.id = reset_candidate.invitation_id
        and (
          invitation.invitation_status <> 'revoked'
          or invitation.delivery_status <> 'terminal'
          or invitation.recipient_email is not null
          or invitation.recipient_email_fingerprint is not null
        )
    )
    or not exists (
      select 1
      from app_private.initial_owner_capabilities as capability
      where capability.capability_status = 'dormant'
        and capability.authorized_at is null
        and capability.authorization_expires_at is null
        and capability.authorized_email_fingerprint is null
        and capability.invitation_id is null
    ) then
    raise exception 'Initial-owner recovery retained terminal recipient authorization material';
  end if;

  select *
    into strict result
  from app_private.authorize_initial_owner(
    'owner-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000101'
  );

  if result.invitation_status <> 'pending'
    or result.invitation_expires_at > statement_timestamp() + interval '31 minutes'
    or result.invitation_expires_at <= statement_timestamp() then
    raise exception 'Initial-owner invitation was not created in a short-lived window';
  end if;

  perform set_config('avenix_test.owner_invitation_id', result.invitation_id::text, true);

  select app_private.before_user_created_access_invitation(
    '{"user":{"email":"owner-access-test@example.invalid"}}'::jsonb
  ) into strict hook_result;

  if hook_result <> '{}'::jsonb then
    raise exception 'Invited owner was rejected by the Before User Created hook';
  end if;

  select app_private.before_user_created_access_invitation(
    '{"user":{"email":"not-invited@example.invalid"}}'::jsonb
  ) into strict hook_result;

  if hook_result -> 'error' ->> 'http_code' <> '403' then
    raise exception 'Uninvited identity was not rejected generically by the Auth hook';
  end if;
end;
$authorize_owner$;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;

do $deliver_owner$
declare
  attempt record;
  completion record;
begin
  select *
    into strict attempt
  from public.start_access_invitation_delivery(
    current_setting('avenix_test.owner_invitation_id')::uuid,
    '20000000-0000-4000-8000-000000000201',
    '20000000-0000-4000-8000-000000000202'
  );

  if attempt.delivery_email <> 'owner-access-test@example.invalid'
    or attempt.already_completed then
    raise exception 'Initial-owner delivery claim did not return the private pending recipient';
  end if;

  perform set_config('avenix_test.owner_attempt_id', attempt.attempt_id::text, true);

  select *
    into strict completion
  from public.reconcile_existing_access_identity(
    attempt.attempt_id,
    '20000000-0000-4000-8000-000000000203'
  );

  if completion.resolution <> 'reconciled_existing'
    or completion.delivery_status <> 'bound' then
    raise exception 'Initial-owner delivery did not bind the approved Auth user';
  end if;

  -- Exact retry is stable and cannot create a second outcome.
  select *
    into strict completion
  from public.reconcile_existing_access_identity(
    attempt.attempt_id,
    '20000000-0000-4000-8000-000000000203'
  );

  select *
    into strict attempt
  from public.start_access_invitation_delivery(
    current_setting('avenix_test.owner_invitation_id')::uuid,
    '20000000-0000-4000-8000-000000000204',
    '20000000-0000-4000-8000-000000000205'
  );

  if not attempt.already_completed
    or attempt.delivery_email is not null
    or attempt.completion_outcome <> 'reconciled_existing' then
    raise exception 'Completed owner delivery replay was not redacted and truthful';
  end if;
end;
$deliver_owner$;

reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"20000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}',
  true
);
set local role authenticated;

do $aal1_owner_denial$
declare
  observed_integer integer;
  expected_denial_seen boolean := false;
  reconcile_denial_seen boolean := false;
begin
  select count(*) into observed_integer
  from public.organizations
  where id = current_setting('avenix_test.organization_id')::uuid;

  if observed_integer <> 0 then
    raise exception 'AAL1 read unexpectedly crossed the tenant authorization boundary';
  end if;

  begin
    perform public.accept_pending_access_invitation(
      '20000000-0000-4000-8000-000000000301'
    );
  exception
    when insufficient_privilege then
      expected_denial_seen := true;
  end;

  if not expected_denial_seen then
    raise exception 'AAL1 initial-owner acceptance was not denied';
  end if;

  begin
    perform public.reconcile_existing_access_identity(
      current_setting('avenix_test.owner_attempt_id')::uuid,
      '20000000-0000-4000-8000-000000000304'
    );
  exception
    when insufficient_privilege then
      reconcile_denial_seen := true;
  end;

  if not reconcile_denial_seen then
    raise exception 'Authenticated actor invoked service-only identity reconciliation';
  end if;
end;
$aal1_owner_denial$;

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '20000000-0000-4000-8000-000000000001',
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

do $accept_owner_and_invite_reception$
declare
  acceptance record;
  invitation record;
  retry record;
  recipient_mismatch_seen boolean := false;
  long_prefix_mismatch_seen boolean := false;
  stale_step_up_seen boolean := false;
begin
  select *
    into strict acceptance
  from public.accept_pending_access_invitation(
    '20000000-0000-4000-8000-000000000302'
  );

  if not acceptance.accepted or acceptance.role_key <> 'owner' then
    raise exception 'AAL2 initial-owner acceptance failed';
  end if;

  -- A new request after successful acceptance is resumable and returns the
  -- existing active access rather than requiring a cookie or URL claim.
  select *
    into strict acceptance
  from public.accept_pending_access_invitation(
    '20000000-0000-4000-8000-000000000303'
  );

  if not acceptance.accepted or acceptance.role_key <> 'owner' then
    raise exception 'Accepted owner access was not resumable';
  end if;

  perform set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', '20000000-0000-4000-8000-000000000001',
      'role', 'authenticated',
      'aal', 'aal2',
      'amr', jsonb_build_array(jsonb_build_object(
        'method', 'totp',
        'timestamp', extract(epoch from statement_timestamp() - interval '11 minutes')
      ))
    )::text,
    true
  );

  begin
    perform public.create_reception_invitation(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      'stale-step-up@example.invalid',
      '20000000-0000-4000-8000-000000000399'
    );
  exception
    when insufficient_privilege then
      stale_step_up_seen := true;
  end;

  if not stale_step_up_seen then
    raise exception 'A stale AAL2 TOTP assertion authorized an owner team mutation';
  end if;

  perform set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', '20000000-0000-4000-8000-000000000001',
      'role', 'authenticated',
      'aal', 'aal2',
      'amr', jsonb_build_array(jsonb_build_object(
        'method', 'totp',
        'timestamp', extract(epoch from statement_timestamp())
      ))
    )::text,
    true
  );

  select *
    into strict invitation
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'reception-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000401'
  );

  if invitation.request_status <> 'received'
    or invitation.request_id <> '20000000-0000-4000-8000-000000000401'::uuid then
    raise exception 'Reception invitation create result is not generic';
  end if;

  select *
    into strict retry
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'reception-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000401'
  );

  if retry.request_status <> 'received' or retry.request_id <> invitation.request_id then
    raise exception 'Invitation creation idempotency did not return the generic request receipt';
  end if;

  select *
    into strict retry
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'reception-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000405'
  );

  if retry.request_status <> 'received'
    or retry.request_id <> '20000000-0000-4000-8000-000000000405'::uuid then
    raise exception 'A fresh retry did not return a generic request receipt';
  end if;

  begin
    perform public.create_reception_invitation(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      'different-access-test@example.invalid',
      '20000000-0000-4000-8000-000000000401'
    );
  exception
    when data_exception then
      recipient_mismatch_seen := true;
  end;

  if not recipient_mismatch_seen then
    raise exception 'A request identifier was not bound to the original recipient';
  end if;

  select *
    into strict retry
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'history-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000406'
  );

  if retry.request_status <> 'received' then
    raise exception 'A history conflict did not receive the generic owner-facing result';
  end if;

  perform public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    repeat('a', 80) || 'x@example.invalid',
    '20000000-0000-4000-8000-000000000407'
  );

  begin
    perform public.create_reception_invitation(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      repeat('a', 80) || 'y@example.invalid',
      '20000000-0000-4000-8000-000000000407'
    );
  exception
    when data_exception then
      long_prefix_mismatch_seen := true;
  end;

  if not long_prefix_mismatch_seen then
    raise exception 'Recipient verifier accepted distinct emails sharing more than 72 leading bytes';
  end if;
end;
$accept_owner_and_invite_reception$;

-- An otherwise valid owner cannot mutate another tenant/property.
do $tenant_command_denial$
declare
  expected_denial_seen boolean := false;
begin
  begin
    perform public.create_reception_invitation(
      current_setting('avenix_test.other_organization_id')::uuid,
      current_setting('avenix_test.other_property_id')::uuid,
      'cross-tenant-test@example.invalid',
      '20000000-0000-4000-8000-000000000402'
    );
  exception
    when insufficient_privilege then
      expected_denial_seen := true;
  end;

  if not expected_denial_seen then
    raise exception 'Owner command crossed into an unassigned tenant/property';
  end if;
end;
$tenant_command_denial$;

reset role;

do $resolve_private_reception_invitation$
declare
  invitation_id uuid;
begin
  select invitation.id
    into strict invitation_id
  from app_private.access_invitations as invitation
  where invitation.created_request_id = '20000000-0000-4000-8000-000000000401';

  perform set_config('avenix_test.reception_invitation_id', invitation_id::text, true);

  if (
      select receipt.outcome
      from app_private.access_command_receipts as receipt
      where receipt.request_id = '20000000-0000-4000-8000-000000000406'
    ) <> 'denied'
    or exists (
      select 1
      from app_private.access_invitations as invitation
      where invitation.created_request_id = '20000000-0000-4000-8000-000000000406'
    ) then
    raise exception 'Cross-tenant access history was not denied behind a generic receipt';
  end if;
end;
$resolve_private_reception_invitation$;

do $release_one_scope_constraints$
declare
  membership_uniqueness_seen boolean := false;
  assignment_uniqueness_seen boolean := false;
begin
  if exists (
      select 1
      from app_private.access_invitations
      where id = current_setting('avenix_test.owner_invitation_id')::uuid
        and recipient_email_fingerprint is not null
    )
    or exists (
      select 1
      from app_private.initial_owner_capabilities
      where activated_user_id = '20000000-0000-4000-8000-000000000001'
        and authorized_email_fingerprint is not null
    ) then
    raise exception 'Accepted owner authorization retained an email fingerprint';
  end if;

  begin
    insert into public.organization_memberships (
      organization_id,
      user_id,
      role_id,
      membership_status
    ) values (
      current_setting('avenix_test.other_organization_id')::uuid,
      '20000000-0000-4000-8000-000000000001',
      '20000000-0000-4000-8000-000000000013',
      'active'
    );
  exception
    when unique_violation then
      membership_uniqueness_seen := true;
  end;

  begin
    insert into public.property_assignments (
      organization_id,
      property_id,
      user_id
    ) values (
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.second_target_property_id')::uuid,
      '20000000-0000-4000-8000-000000000001'
    );
  exception
    when unique_violation then
      assignment_uniqueness_seen := true;
  end;

  if not membership_uniqueness_seen or not assignment_uniqueness_seen then
    raise exception 'Release-1 single-organization/property constraints did not reject a second scope';
  end if;
end;
$release_one_scope_constraints$;

select set_config(
  'request.jwt.claims',
  '{"sub":"20000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}',
  true
);
set local role authenticated;

do $aal1_active_owner_denial$
declare
  observed_integer integer;
  expected_denial_seen boolean := false;
begin
  select count(*) into observed_integer
  from public.properties
  where organization_id = current_setting('avenix_test.organization_id')::uuid;

  if observed_integer <> 0 then
    raise exception 'An active owner retained tenant read access at AAL1';
  end if;

  begin
    perform public.list_reception_invitations(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      '20000000-0000-4000-8000-000000000403'
    );
  exception
    when insufficient_privilege then
      expected_denial_seen := true;
  end;

  if not expected_denial_seen then
    raise exception 'Active owner invoked a privileged team read at AAL1';
  end if;
end;
$aal1_active_owner_denial$;

reset role;

do $reception_hook$
declare
  hook_result jsonb;
begin
  select app_private.before_user_created_access_invitation(
    '{"user":{"email":"reception-access-test@example.invalid"}}'::jsonb
  ) into strict hook_result;

  if hook_result <> '{}'::jsonb then
    raise exception 'Invited receptionist was rejected by the Auth hook';
  end if;
end;
$reception_hook$;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;

do $deliver_reception$
declare
  attempt record;
  completion record;
begin
  select *
    into strict attempt
  from public.start_access_invitation_delivery_by_request(
    '20000000-0000-4000-8000-000000000401',
    '20000000-0000-4000-8000-000000000501',
    '20000000-0000-4000-8000-000000000502'
  );

  if attempt.delivery_email <> 'reception-access-test@example.invalid' then
    raise exception 'Reception delivery claim returned the wrong recipient';
  end if;

  perform set_config('avenix_test.reception_attempt_id', attempt.attempt_id::text, true);

  select *
    into strict completion
  from public.reconcile_existing_access_identity(
    attempt.attempt_id,
    '20000000-0000-4000-8000-000000000503'
  );

  if completion.resolution <> 'reconciled_existing'
    or completion.delivery_status <> 'bound' then
    raise exception 'Reception invitation did not bind to the approved Auth user';
  end if;
end;
$deliver_reception$;

reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"20000000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $wrong_identity_denial$
declare
  result record;
begin
  select *
    into strict result
  from public.accept_pending_access_invitation(
    '20000000-0000-4000-8000-000000000601'
  );

  if result.accepted then
    raise exception 'Unbound Auth user accepted another identity''s invitation';
  end if;
end;
$wrong_identity_denial$;

reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"20000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $accept_reception_and_check_scope$
declare
  result record;
  observed_integer integer;
begin
  select *
    into strict result
  from public.accept_pending_access_invitation(
    '20000000-0000-4000-8000-000000000602'
  );

  if not result.accepted or result.role_key <> 'receptionist' then
    raise exception 'Bound AAL2 receptionist failed to accept the invitation';
  end if;

  select count(*) into observed_integer
  from public.properties
  where organization_id = current_setting('avenix_test.organization_id')::uuid
    and id = current_setting('avenix_test.property_id')::uuid;

  if observed_integer <> 1 then
    raise exception 'Active AAL2 receptionist cannot read the assigned property';
  end if;

  select count(*) into observed_integer
  from public.properties
  where organization_id = current_setting('avenix_test.other_organization_id')::uuid;

  if observed_integer <> 0 then
    raise exception 'Receptionist read crossed the tenant boundary';
  end if;
end;
$accept_reception_and_check_scope$;

reset role;

do $accepted_reception_privacy$
begin
  if exists (
    select 1
    from app_private.access_invitations
    where id = current_setting('avenix_test.reception_invitation_id')::uuid
      and (
        invitation_status <> 'accepted'
        or recipient_email is not null
        or recipient_email_fingerprint is not null
      )
  ) then
    raise exception 'Accepted receptionist invitation retained recipient-derived data';
  end if;
end;
$accepted_reception_privacy$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '20000000-0000-4000-8000-000000000001',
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

do $owner_lifecycle$
declare
  observed_status text;
  observed_integer integer;
  unconfirmed_invitation record;
  retry_invitation record;
begin
  select *
    into strict unconfirmed_invitation
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'unconfirmed-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000705'
  );

  select *
    into strict retry_invitation
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'lease-retry-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000706'
  );

  if unconfirmed_invitation.request_status <> 'received'
    or retry_invitation.request_status <> 'received' then
    raise exception 'Owner lifecycle delivery setup did not return generic request receipts';
  end if;

  select public.manage_receptionist_access(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '20000000-0000-4000-8000-000000000002',
    'suspend',
    'owner_temporary_suspension',
    '20000000-0000-4000-8000-000000000701'
  ) into strict observed_status;

  if observed_status <> 'suspended' then
    raise exception 'Owner suspend transition failed';
  end if;

  select count(*) into observed_integer
  from public.list_reception_team(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '20000000-0000-4000-8000-000000000702'
  ) as member
  where member.member_user_id = '20000000-0000-4000-8000-000000000002'
    and member.membership_status = 'suspended'
    and member.member_email_hint <> 'reception-access-test@example.invalid';

  if observed_integer <> 1 then
    raise exception 'Owner team listing did not return the suspended member with a masked email';
  end if;

  select public.manage_receptionist_access(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '20000000-0000-4000-8000-000000000002',
    'reactivate',
    'owner_reactivation',
    '20000000-0000-4000-8000-000000000703'
  ) into strict observed_status;

  if observed_status <> 'active' then
    raise exception 'Owner reactivate transition failed';
  end if;

  select public.manage_receptionist_access(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '20000000-0000-4000-8000-000000000002',
    'revoke',
    'owner_access_revocation',
    '20000000-0000-4000-8000-000000000704'
  ) into strict observed_status;

  if observed_status <> 'revoked' then
    raise exception 'Owner revoke transition failed';
  end if;
end;
$owner_lifecycle$;

reset role;

do $resolve_lifecycle_delivery_invitations$
declare
  unconfirmed_invitation_id uuid;
  retry_invitation_id uuid;
begin
  select invitation.id
    into strict unconfirmed_invitation_id
  from app_private.access_invitations as invitation
  where invitation.created_request_id = '20000000-0000-4000-8000-000000000705';

  select invitation.id
    into strict retry_invitation_id
  from app_private.access_invitations as invitation
  where invitation.created_request_id = '20000000-0000-4000-8000-000000000706';

  perform set_config(
    'avenix_test.unconfirmed_invitation_id',
    unconfirmed_invitation_id::text,
    true
  );
  perform set_config(
    'avenix_test.retry_invitation_id',
    retry_invitation_id::text,
    true
  );
end;
$resolve_lifecycle_delivery_invitations$;

do $prepare_adversarial_delivery$
declare
  receptionist_role_id uuid;
begin
  select role.id
    into strict receptionist_role_id
  from public.organization_roles as role
  where role.organization_id = current_setting('avenix_test.organization_id')::uuid
    and role.external_key = 'receptionist';

  insert into app_private.access_invitations (
    id,
    organization_id,
    property_id,
    role_id,
    invitation_kind,
    recipient_email,
    recipient_email_fingerprint,
    created_by_kind,
    created_by_user_id,
    created_request_id,
    expires_at
  ) values (
    '20000000-0000-4000-8000-000000000840',
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    receptionist_role_id,
    'receptionist',
    'history-access-test@example.invalid',
    app_private.access_email_fingerprint('history-access-test@example.invalid'),
    'owner',
    '20000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000841',
    statement_timestamp() + interval '24 hours'
  );

  insert into app_private.access_delivery_attempts (
    id,
    invitation_id,
    attempt_number,
    worker_id,
    request_id,
    claimed_at,
    lease_expires_at
  ) values (
    '20000000-0000-4000-8000-000000000801',
    current_setting('avenix_test.retry_invitation_id')::uuid,
    1,
    '20000000-0000-4000-8000-000000000802',
    '20000000-0000-4000-8000-000000000803',
    statement_timestamp() - interval '6 minutes',
    statement_timestamp() - interval '1 minute'
  );
end;
$prepare_adversarial_delivery$;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;

do $service_delivery_adversarial$
declare
  unconfirmed_attempt record;
  reconciliation record;
  retry_attempt record;
  failure_result record;
  history_attempt record;
  history_resolution record;
  unsupported_reconcile_seen boolean := false;
  stale_lease_seen boolean := false;
  stale_completion_seen boolean := false;
begin
  select *
    into strict unconfirmed_attempt
  from public.start_access_invitation_delivery(
    current_setting('avenix_test.unconfirmed_invitation_id')::uuid,
    '20000000-0000-4000-8000-000000000811',
    '20000000-0000-4000-8000-000000000812'
  );

  select *
    into strict reconciliation
  from public.reconcile_existing_access_identity(
    unconfirmed_attempt.attempt_id,
    '20000000-0000-4000-8000-000000000813'
  );

  if reconciliation.resolution <> 'unconfirmed'
    or reconciliation.delivery_status <> 'awaiting_delivery' then
    raise exception 'Unconfirmed existing Auth identity was bound or terminally closed';
  end if;

  begin
    perform public.complete_access_invitation_delivery(
      unconfirmed_attempt.attempt_id,
      'reconciled_existing',
      current_setting('avenix_test.unconfirmed_user_id')::uuid,
      null,
      '20000000-0000-4000-8000-000000000814'
    );
  exception
    when invalid_parameter_value then
      unsupported_reconcile_seen := true;
  end;

  if not unsupported_reconcile_seen then
    raise exception 'Generic completion accepted reconciled_existing';
  end if;

  begin
    perform public.reconcile_existing_access_identity(
      '20000000-0000-4000-8000-000000000801',
      '20000000-0000-4000-8000-000000000815'
    );
  exception
    when object_not_in_prerequisite_state then
      stale_lease_seen := true;
  end;

  if not stale_lease_seen then
    raise exception 'Existing-identity reconciliation ignored an expired worker lease';
  end if;

  begin
    perform public.complete_access_invitation_delivery(
      '20000000-0000-4000-8000-000000000801',
      'failed_retryable',
      null,
      'delivery.synthetic_stale_worker',
      '20000000-0000-4000-8000-000000000819'
    );
  exception
    when object_not_in_prerequisite_state then
      stale_completion_seen := true;
  end;

  if not stale_completion_seen then
    raise exception 'Generic completion ignored an expired worker lease';
  end if;

  select *
    into strict history_attempt
  from public.start_access_invitation_delivery(
    '20000000-0000-4000-8000-000000000840',
    '20000000-0000-4000-8000-000000000842',
    '20000000-0000-4000-8000-000000000843'
  );

  select *
    into strict history_resolution
  from public.reconcile_existing_access_identity(
    history_attempt.attempt_id,
    '20000000-0000-4000-8000-000000000844'
  );

  if history_resolution.resolution <> 'unavailable'
    or history_resolution.delivery_status <> 'terminal'
    or history_resolution.invitation_status <> 'revoked' then
    raise exception 'Global organization history did not terminally reject reconciliation';
  end if;

  select *
    into strict retry_attempt
  from public.start_access_invitation_delivery(
    current_setting('avenix_test.retry_invitation_id')::uuid,
    '20000000-0000-4000-8000-000000000816',
    '20000000-0000-4000-8000-000000000817'
  );

  if retry_attempt.already_completed or retry_attempt.delivery_email is null then
    raise exception 'A fresh worker did not recover an invitation after a stale lease';
  end if;

  select *
    into strict failure_result
  from public.complete_access_invitation_delivery(
    retry_attempt.attempt_id,
    'failed_retryable',
    null,
    'delivery.synthetic_retryable_failure',
    '20000000-0000-4000-8000-000000000818'
  );

  if failure_result.delivery_status <> 'awaiting_delivery'
    or failure_result.invitation_status <> 'pending' then
    raise exception 'Retryable delivery failure closed the pending approval';
  end if;

  perform set_config(
    'avenix_test.unconfirmed_attempt_id',
    unconfirmed_attempt.attempt_id::text,
    true
  );
end;
$service_delivery_adversarial$;

reset role;

update auth.users
set invited_at = statement_timestamp(),
    updated_at = statement_timestamp()
where id in (
  current_setting('avenix_test.unconfirmed_user_id')::uuid,
  '20000000-0000-4000-8000-000000000003'::uuid
);

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;

do $sent_binding_adversarial$
declare
  completion record;
  wrong_identity_seen boolean := false;
begin
  begin
    perform public.complete_access_invitation_delivery(
      current_setting('avenix_test.unconfirmed_attempt_id')::uuid,
      'sent',
      '20000000-0000-4000-8000-000000000003',
      null,
      '20000000-0000-4000-8000-000000000821'
    );
  exception
    when insufficient_privilege then
      wrong_identity_seen := true;
  end;

  if not wrong_identity_seen then
    raise exception 'Fresh native-send evidence bound the wrong email identity';
  end if;

  select *
    into strict completion
  from public.reconcile_existing_access_identity(
    current_setting('avenix_test.unconfirmed_attempt_id')::uuid,
    '20000000-0000-4000-8000-000000000822'
  );

  if completion.delivery_status <> 'bound'
    or completion.resolution <> 'reconciled_invited' then
    raise exception 'A crashed worker could not recover the approved unconfirmed invited identity';
  end if;
end;
$sent_binding_adversarial$;

reset role;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '20000000-0000-4000-8000-000000000001',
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

do $retry_pending_recovery$
declare
  recovered record;
begin
  select *
    into strict recovered
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'lease-retry-access-test@example.invalid',
    '20000000-0000-4000-8000-000000000831'
  );

  if recovered.request_status <> 'received'
    or recovered.request_id <> '20000000-0000-4000-8000-000000000831'::uuid then
    raise exception 'Retryable failure recovery did not return a generic request receipt';
  end if;
end;
$retry_pending_recovery$;

reset role;

do $verify_retry_pending_recovery$
begin
  if (
      select (receipt.response ->> 'delivery_invitation_id')::uuid
      from app_private.access_command_receipts as receipt
      where receipt.request_id = '20000000-0000-4000-8000-000000000831'
    ) <> current_setting('avenix_test.retry_invitation_id')::uuid then
    raise exception 'Retryable failure could not recover its original pending approval';
  end if;
end;
$verify_retry_pending_recovery$;

update app_private.access_invitations
set created_at = statement_timestamp() - interval '24 hours',
    expires_at = statement_timestamp() - interval '1 minute'
where id = current_setting('avenix_test.retry_invitation_id')::uuid;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;

do $expiry_privacy_sweep$
declare
  expired_count integer;
begin
  select public.sweep_expired_access_invitations(
    '20000000-0000-4000-8000-000000000832'
  ) into strict expired_count;

  if expired_count < 1 then
    raise exception 'Expiry sweep did not close the synthetic pending invitation';
  end if;
end;
$expiry_privacy_sweep$;

reset role;

do $terminal_recipient_erasure$
begin
  if exists (
    select 1
    from app_private.access_invitations
    where id = current_setting('avenix_test.retry_invitation_id')::uuid
      and (
        invitation_status <> 'expired'
        or recipient_email is not null
        or recipient_email_fingerprint is not null
      )
  ) then
    raise exception 'Expired invitation retained recipient-derived data';
  end if;

  if not exists (
    select 1
    from app_private.access_delivery_outcomes
    where attempt_id = '20000000-0000-4000-8000-000000000801'
      and outcome = 'lease_expired'
  ) then
    raise exception 'Stale delivery lease closure evidence is missing';
  end if;

  if exists (
    select 1
    from app_private.access_invitations
    where id = '20000000-0000-4000-8000-000000000840'
      and (
        invitation_status <> 'revoked'
        or recipient_email is not null
        or recipient_email_fingerprint is not null
      )
  ) then
    raise exception 'Global-history terminal rejection retained recipient-derived data';
  end if;
end;
$terminal_recipient_erasure$;

select set_config(
  'request.jwt.claims',
  '{"sub":"20000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $revoked_read_denial$
declare
  observed_integer integer;
begin
  select count(*) into observed_integer
  from public.properties
  where organization_id = current_setting('avenix_test.organization_id')::uuid;

  if observed_integer <> 0 then
    raise exception 'Revoked receptionist retained property read access';
  end if;
end;
$revoked_read_denial$;

reset role;

do $append_only_evidence$
declare
  expected_denial_seen boolean := false;
begin
  begin
    update app_private.access_delivery_attempts
    set worker_id = gen_random_uuid()
    where id = current_setting('avenix_test.reception_attempt_id')::uuid;
  exception
    when object_not_in_prerequisite_state then
      expected_denial_seen := true;
  end;

  if not expected_denial_seen then
    raise exception 'Delivery attempt evidence was mutable';
  end if;

  if (select count(*) from app_private.access_delivery_outcomes
      where invitation_id = current_setting('avenix_test.reception_invitation_id')::uuid) <> 1 then
    raise exception 'Reception delivery must have exactly one immutable outcome';
  end if;
end;
$append_only_evidence$;

update app_private.access_rate_limit_windows
set window_started_at = statement_timestamp(),
    accepted_count = 10,
    denied_count = 0,
    updated_at = statement_timestamp()
where organization_id = current_setting('avenix_test.organization_id')::uuid
  and property_id = current_setting('avenix_test.property_id')::uuid
  and scope_key = '20000000-0000-4000-8000-000000000001'
  and quota_key = 'membership.invitation.create.hourly';

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '20000000-0000-4000-8000-000000000001',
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

do $hourly_quota_generic_denial$
declare
  result record;
begin
  select * into strict result
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'hourly-quota-test@example.invalid',
    '20000000-0000-4000-8000-000000000901'
  );

  if result.request_status <> 'received' then
    raise exception 'Hourly quota response exposed whether delivery was authorized';
  end if;
end;
$hourly_quota_generic_denial$;

reset role;

do $hourly_quota_evidence$
begin
  if exists (
      select 1
      from app_private.access_invitations
      where created_request_id = '20000000-0000-4000-8000-000000000901'
    )
    or not exists (
      select 1
      from app_private.access_command_receipts
      where request_id = '20000000-0000-4000-8000-000000000901'
        and outcome = 'denied'
        and recipient_verifier is not null
    )
    or not exists (
      select 1
      from app_private.audit_events
      where request_id = '20000000-0000-4000-8000-000000000901'
        and outcome = 'denied'
        and reason_code = 'access.quota.owner_invitation_hourly'
    ) then
    raise exception 'Hourly invitation quota lacks durable PII-safe denial evidence';
  end if;
end;
$hourly_quota_evidence$;

update app_private.access_rate_limit_windows
set window_started_at = statement_timestamp(),
    accepted_count = 0,
    denied_count = 0,
    updated_at = statement_timestamp()
where organization_id = current_setting('avenix_test.organization_id')::uuid
  and property_id = current_setting('avenix_test.property_id')::uuid
  and scope_key = '20000000-0000-4000-8000-000000000001'
  and quota_key = 'membership.invitation.create.hourly';

do $fill_pending_invitation_quota$
declare
  receptionist_role_id uuid;
  counter integer;
  candidate_email text;
begin
  select role.id into strict receptionist_role_id
  from public.organization_roles as role
  where role.organization_id = current_setting('avenix_test.organization_id')::uuid
    and role.external_key = 'receptionist';

  for counter in 1..10 loop
    candidate_email := 'pending-quota-' || counter::text || '@example.invalid';
    insert into app_private.access_invitations (
      id,
      organization_id,
      property_id,
      role_id,
      invitation_kind,
      recipient_email,
      recipient_email_fingerprint,
      created_by_kind,
      created_by_user_id,
      created_request_id,
      expires_at
    ) values (
      ('30000000-0000-4000-8000-' || lpad(counter::text, 12, '0'))::uuid,
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      receptionist_role_id,
      'receptionist',
      candidate_email,
      app_private.access_email_fingerprint(candidate_email),
      'owner',
      '20000000-0000-4000-8000-000000000001',
      ('30000001-0000-4000-8000-' || lpad(counter::text, 12, '0'))::uuid,
      statement_timestamp() + interval '1 hour'
    );
  end loop;
end;
$fill_pending_invitation_quota$;

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '20000000-0000-4000-8000-000000000001',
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

do $pending_quota_generic_denial$
declare
  result record;
begin
  select * into strict result
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    'pending-quota-overflow@example.invalid',
    '20000000-0000-4000-8000-000000000902'
  );

  if result.request_status <> 'received' then
    raise exception 'Pending invitation quota exposed whether delivery was authorized';
  end if;
end;
$pending_quota_generic_denial$;

reset role;

do $pending_quota_evidence$
begin
  if exists (
      select 1
      from app_private.access_invitations
      where created_request_id = '20000000-0000-4000-8000-000000000902'
    )
    or not exists (
      select 1
      from app_private.access_command_receipts
      where request_id = '20000000-0000-4000-8000-000000000902'
        and outcome = 'denied'
    )
    or not exists (
      select 1
      from app_private.audit_events
      where request_id = '20000000-0000-4000-8000-000000000902'
        and outcome = 'denied'
        and reason_code = 'access.quota.property_pending_invitations'
    ) then
    raise exception 'Pending invitation quota lacks durable generic denial evidence';
  end if;
end;
$pending_quota_evidence$;

rollback;
