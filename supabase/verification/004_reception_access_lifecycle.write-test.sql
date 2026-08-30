-- Rollback-only behavioral tests for proposal 002.
-- Run only on a disposable development branch after read-only verification.
-- All Auth identities and email addresses below are reserved synthetic fixtures;
-- no password, real person, real contact, or durable membership is created.

begin;
set local statement_timeout = '20s';
set local lock_timeout = '2s';

do $setup$
declare
  target_organization_id uuid;
  target_property_id uuid;
  other_organization_id uuid := gen_random_uuid();
  other_onboarding_id uuid := gen_random_uuid();
  other_property_id uuid := gen_random_uuid();
  owner_role_id uuid := gen_random_uuid();
  receptionist_role_id uuid := gen_random_uuid();
  owner_user_id constant uuid := '10000000-0000-4000-8000-000000000001';
  receptionist_a_user_id constant uuid := '10000000-0000-4000-8000-000000000002';
  receptionist_b_user_id constant uuid := '10000000-0000-4000-8000-000000000003';
begin
  if exists (
    select 1
    from auth.users
    where id in (owner_user_id, receptionist_a_user_id, receptionist_b_user_id)
  ) then
    raise exception 'Reserved verification Auth UUID already exists';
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

  perform set_config(
    'avenix_test.organization_id',
    target_organization_id::text,
    true
  );
  perform set_config(
    'avenix_test.property_id',
    target_property_id::text,
    true
  );
  perform set_config(
    'avenix_test.other_organization_id',
    other_organization_id::text,
    true
  );
  perform set_config(
    'avenix_test.other_property_id',
    other_property_id::text,
    true
  );

  -- A genuinely separate synthetic tenant/property makes the negative test
  -- below evidence tenant isolation rather than merely rejecting random UUIDs.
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
    'rollback-only-security-test',
    'project_lead_instruction',
    'Rollback-only synthetic tenant-isolation fixture',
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
    'test-unit',
    'Rollback-only test unit',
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
      'owner@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    ),
    (
      receptionist_a_user_id,
      'authenticated',
      'authenticated',
      'reception-a@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    ),
    (
      receptionist_b_user_id,
      'authenticated',
      'authenticated',
      'reception-b@example.invalid',
      statement_timestamp(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      statement_timestamp(),
      statement_timestamp()
    );

  insert into public.organization_roles (
    id,
    organization_id,
    external_key,
    display_name,
    is_privileged,
    lifecycle_status
  ) values
    (
      owner_role_id,
      target_organization_id,
      'owner',
      'Verification owner',
      true,
      'active'
    ),
    (
      receptionist_role_id,
      target_organization_id,
      'receptionist',
      'Verification receptionist',
      false,
      'active'
    );

  insert into public.organization_role_permissions (
    organization_id,
    role_id,
    permission_key
  ) values
    (target_organization_id, owner_role_id, 'membership.read'),
    (target_organization_id, owner_role_id, 'membership.reception.manage'),
    (target_organization_id, owner_role_id, 'organization.read'),
    (target_organization_id, owner_role_id, 'property.read');

  insert into public.organization_memberships (
    organization_id,
    user_id,
    role_id,
    membership_status
  ) values (
    target_organization_id,
    owner_user_id,
    owner_role_id,
    'active'
  );

  insert into public.property_assignments (
    organization_id,
    property_id,
    user_id
  ) values (
    target_organization_id,
    target_property_id,
    owner_user_id
  );
end;
$setup$;

-- AAL1 must neither read pilot data nor invoke an access-management command.
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal1"}',
  true
);
set local role authenticated;

do $aal1_denial$
declare
  observed_integer integer;
  expected_denial_seen boolean := false;
begin
  select count(*) into observed_integer
  from public.organizations
  where id = current_setting('avenix_test.organization_id')::uuid;

  if observed_integer <> 0 then
    raise exception 'AAL1 must not read an otherwise authorized organization';
  end if;

  begin
    perform public.create_reception_invitation(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      extensions.digest(
        pg_catalog.convert_to('reception-a@example.invalid', 'UTF8'),
        'sha256'
      ),
      extensions.digest(
        pg_catalog.convert_to(repeat('A', 43), 'UTF8'),
        'sha256'
      ),
      '20000000-0000-4000-8000-000000000001'
    );
  exception
    when insufficient_privilege then
      expected_denial_seen := true;
  end;

  if not expected_denial_seen then
    raise exception 'AAL1 invitation creation must be denied';
  end if;
end;
$aal1_denial$;

-- An AAL2 owner with the narrow permission may issue a 24-hour-bounded invite.
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}',
  true
);

do $cross_tenant_denial$
declare
  observed_integer integer;
  expected_list_denial_seen boolean := false;
  expected_create_denial_seen boolean := false;
begin
  select count(*) into observed_integer
  from public.organizations
  where id = current_setting('avenix_test.other_organization_id')::uuid;

  if observed_integer <> 0 then
    raise exception 'Owner read crossed into the independent synthetic tenant';
  end if;

  begin
    perform public.list_reception_invitations(
      current_setting('avenix_test.other_organization_id')::uuid,
      current_setting('avenix_test.other_property_id')::uuid,
      '20000000-0000-4000-8000-000000000017'
    );
  exception
    when insufficient_privilege then
      expected_list_denial_seen := true;
  end;

  begin
    perform public.create_reception_invitation(
      current_setting('avenix_test.other_organization_id')::uuid,
      current_setting('avenix_test.other_property_id')::uuid,
      extensions.digest(
        pg_catalog.convert_to('cross-tenant@example.invalid', 'UTF8'),
        'sha256'
      ),
      extensions.digest(
        pg_catalog.convert_to(repeat('C', 43), 'UTF8'),
        'sha256'
      ),
      '20000000-0000-4000-8000-000000000018'
    );
  exception
    when insufficient_privilege then
      expected_create_denial_seen := true;
  end;

  if not expected_list_denial_seen or not expected_create_denial_seen then
    raise exception 'Owner invitation authority crossed tenant/property scope';
  end if;
end;
$cross_tenant_denial$;

do $create_invitation$
declare
  result record;
  listed_invitation record;
  observed_integer integer;
begin
  select * into strict result
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    extensions.digest(
      pg_catalog.convert_to('reception-a@example.invalid', 'UTF8'),
      'sha256'
    ),
    extensions.digest(
      pg_catalog.convert_to(repeat('A', 43), 'UTF8'),
      'sha256'
    ),
    '20000000-0000-4000-8000-000000000002'
  );

  if result.invitation_status <> 'pending'
    or result.invitation_expires_at <> statement_timestamp() + interval '24 hours' then
    raise exception 'Expected one pending receptionist invitation with an exact 24-hour lifetime';
  end if;

  perform set_config('avenix_test.invitation_id', result.invitation_id::text, true);

  select * into strict listed_invitation
  from public.list_reception_invitations(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '20000000-0000-4000-8000-000000000016'
  ) as invitation
  where invitation.invitation_id = result.invitation_id;

  if listed_invitation.invitation_status <> 'pending'
    or listed_invitation.invitation_expires_at <> result.invitation_expires_at then
    raise exception 'Owner invitation list did not return the PII-free pending invitation';
  end if;

  select count(*) into observed_integer
  from public.organization_memberships
  where organization_id = current_setting('avenix_test.organization_id')::uuid
    and user_id = '10000000-0000-4000-8000-000000000002';

  if observed_integer <> 0 then
    raise exception 'Invitation creation must not create membership';
  end if;

  -- Idempotent replay with the same request and input returns the same row.
  if (
    select invitation_id
    from public.create_reception_invitation(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      extensions.digest(
        pg_catalog.convert_to('reception-a@example.invalid', 'UTF8'),
        'sha256'
      ),
      extensions.digest(
        pg_catalog.convert_to(repeat('A', 43), 'UTF8'),
        'sha256'
      ),
      '20000000-0000-4000-8000-000000000002'
    )
  ) <> result.invitation_id then
    raise exception 'Idempotent invitation replay returned a different row';
  end if;

end;
$create_invitation$;

reset role;

-- The Auth hook allows only an unexpired pending invitation email. Its result
-- is generic and contains no tenant, role, or invitation identifier.
do $auth_hook$
declare
  allowed_result jsonb;
  denied_result jsonb;
begin
  allowed_result := app_private.before_user_created_reception_invitation(
    jsonb_build_object(
      'user',
      jsonb_build_object('email', 'reception-a@example.invalid')
    )
  );
  denied_result := app_private.before_user_created_reception_invitation(
    jsonb_build_object(
      'user',
      jsonb_build_object('email', 'unknown@example.invalid')
    )
  );

  if allowed_result <> '{}'::jsonb
    or denied_result -> 'error' ->> 'http_code' <> '403' then
    raise exception 'Before-user-created hook did not enforce pending invitation state';
  end if;
end;
$auth_hook$;

-- A different confirmed AAL2 identity cannot consume the bearer token.
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $identity_mismatch$
declare
  result record;
begin
  select * into strict result
  from public.accept_reception_invitation(
    repeat('A', 43),
    '20000000-0000-4000-8000-000000000004'
  );

  if result.accepted then
    raise exception 'A mismatched Auth email consumed an invitation';
  end if;
end;
$identity_mismatch$;

reset role;

do $denied_acceptance_atomicity$
begin
  if exists (
    select 1
    from public.organization_memberships
    where organization_id = current_setting('avenix_test.organization_id')::uuid
      and user_id in (
        '10000000-0000-4000-8000-000000000002',
        '10000000-0000-4000-8000-000000000003'
      )
  ) then
    raise exception 'A denied acceptance must not create membership';
  end if;
end;
$denied_acceptance_atomicity$;

-- The matching confirmed AAL2 identity atomically receives only the fixed
-- receptionist membership and one property assignment.
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $accept_and_replay$
declare
  first_result record;
  replay_result record;
  observed_integer integer;
begin
  select * into strict first_result
  from public.accept_reception_invitation(
    repeat('A', 43),
    '20000000-0000-4000-8000-000000000005'
  );

  if not first_result.accepted
    or first_result.accepted_organization_id
      <> current_setting('avenix_test.organization_id')::uuid
    or first_result.accepted_property_id
      <> current_setting('avenix_test.property_id')::uuid then
    raise exception 'Matching AAL2 invitation acceptance failed';
  end if;

  select count(*) into observed_integer
  from public.organization_memberships as membership
  join public.organization_roles as role
    on role.organization_id = membership.organization_id
   and role.id = membership.role_id
  where membership.organization_id = current_setting('avenix_test.organization_id')::uuid
    and membership.user_id = '10000000-0000-4000-8000-000000000002'
    and membership.membership_status = 'active'
    and role.external_key = 'receptionist'
    and not role.is_privileged;

  if observed_integer <> 1 then
    raise exception 'Acceptance did not create exactly one non-privileged receptionist membership';
  end if;

  select * into strict replay_result
  from public.accept_reception_invitation(
    repeat('A', 43),
    '20000000-0000-4000-8000-000000000006'
  );

  if replay_result.accepted then
    raise exception 'Single-use invitation replay succeeded';
  end if;
end;
$accept_and_replay$;

do $receptionist_management_denial$
declare
  expected_list_denial_seen boolean := false;
  expected_manage_denial_seen boolean := false;
begin
  begin
    perform public.list_reception_team(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      '20000000-0000-4000-8000-000000000019'
    );
  exception
    when insufficient_privilege then
      expected_list_denial_seen := true;
  end;

  begin
    perform public.manage_receptionist_access(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      '10000000-0000-4000-8000-000000000002',
      'suspend',
      'verification.receptionist_self_manage_denied',
      '20000000-0000-4000-8000-000000000020'
    );
  exception
    when insufficient_privilege then
      expected_manage_denial_seen := true;
  end;

  if not expected_list_denial_seen or not expected_manage_denial_seen then
    raise exception 'Receptionist could read or manage the team';
  end if;
end;
$receptionist_management_denial$;

reset role;

-- Owner can read a minimized account hint and perform only lifecycle changes
-- against the fixed receptionist role.
select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $owner_lifecycle$
declare
  team_row record;
  observed_status text;
  expected_terminal_denial_seen boolean := false;
  expected_escalation_denial_seen boolean := false;
begin
  select * into strict team_row
  from public.list_reception_team(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '20000000-0000-4000-8000-000000000007'
  );

  if team_row.member_user_id <> '10000000-0000-4000-8000-000000000002'
    or team_row.member_email_hint <> 'r***@example.invalid'
    or team_row.member_email_hint = 'reception-a@example.invalid'
    or team_row.membership_status <> 'active' then
    raise exception 'Owner team list is missing the minimized receptionist row';
  end if;

  observed_status := public.manage_receptionist_access(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '10000000-0000-4000-8000-000000000002',
    'suspend',
    'verification.suspend',
    '20000000-0000-4000-8000-000000000008'
  );
  if observed_status <> 'suspended' then
    raise exception 'Owner could not suspend an active receptionist';
  end if;

  observed_status := public.manage_receptionist_access(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '10000000-0000-4000-8000-000000000002',
    'reactivate',
    'verification.reactivate',
    '20000000-0000-4000-8000-000000000009'
  );
  if observed_status <> 'active' then
    raise exception 'Owner could not reactivate a suspended receptionist';
  end if;

  observed_status := public.manage_receptionist_access(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    '10000000-0000-4000-8000-000000000002',
    'revoke',
    'verification.revoke',
    '20000000-0000-4000-8000-000000000010'
  );
  if observed_status <> 'revoked' then
    raise exception 'Owner could not revoke receptionist access';
  end if;

  begin
    perform public.manage_receptionist_access(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      '10000000-0000-4000-8000-000000000002',
      'reactivate',
      'verification.invalid_reactivation',
      '20000000-0000-4000-8000-000000000011'
    );
  exception
    when object_not_in_prerequisite_state then
      expected_terminal_denial_seen := true;
  end;

  begin
    perform public.manage_receptionist_access(
      current_setting('avenix_test.organization_id')::uuid,
      current_setting('avenix_test.property_id')::uuid,
      '10000000-0000-4000-8000-000000000001',
      'suspend',
      'verification.owner_escalation_denied',
      '20000000-0000-4000-8000-000000000012'
    );
  exception
    when no_data_found then
      expected_escalation_denial_seen := true;
  end;

  if not expected_terminal_denial_seen
    or not expected_escalation_denial_seen then
    raise exception 'Terminal revocation or owner-target denial failed';
  end if;
end;
$owner_lifecycle$;

-- Create then revoke an unused invitation and prove it cannot be accepted.
do $revoke_invitation$
declare
  created record;
  observed_status text;
begin
  select * into strict created
  from public.create_reception_invitation(
    current_setting('avenix_test.organization_id')::uuid,
    current_setting('avenix_test.property_id')::uuid,
    extensions.digest(
      pg_catalog.convert_to('reception-b@example.invalid', 'UTF8'),
      'sha256'
    ),
    extensions.digest(
      pg_catalog.convert_to(repeat('B', 43), 'UTF8'),
      'sha256'
    ),
    '20000000-0000-4000-8000-000000000013'
  );

  observed_status := public.revoke_reception_invitation(
    created.invitation_id,
    'owner.invitation_cancelled',
    '20000000-0000-4000-8000-000000000014'
  );

  if observed_status <> 'revoked' then
    raise exception 'Pending invitation revocation failed';
  end if;
end;
$revoke_invitation$;

reset role;

select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

do $revoked_acceptance$
declare
  result record;
begin
  select * into strict result
  from public.accept_reception_invitation(
    repeat('B', 43),
    '20000000-0000-4000-8000-000000000015'
  );

  if result.accepted then
    raise exception 'Revoked invitation was accepted';
  end if;
end;
$revoked_acceptance$;

reset role;

-- History is preserved: membership identity/role, assignment, and invitation
-- rows cannot be hard-deleted even by a direct migration-owner test.
do $history_preservation$
declare
  expected_membership_delete_denial boolean := false;
  expected_assignment_delete_denial boolean := false;
  expected_invitation_delete_denial boolean := false;
  expected_role_change_denial boolean := false;
begin
  begin
    delete from public.organization_memberships
    where organization_id = current_setting('avenix_test.organization_id')::uuid
      and user_id = '10000000-0000-4000-8000-000000000002';
  exception
    when object_not_in_prerequisite_state then
      expected_membership_delete_denial := true;
  end;

  begin
    delete from public.property_assignments
    where organization_id = current_setting('avenix_test.organization_id')::uuid
      and property_id = current_setting('avenix_test.property_id')::uuid
      and user_id = '10000000-0000-4000-8000-000000000002';
  exception
    when object_not_in_prerequisite_state then
      expected_assignment_delete_denial := true;
  end;

  begin
    delete from app_private.reception_invitations
    where id = current_setting('avenix_test.invitation_id')::uuid;
  exception
    when object_not_in_prerequisite_state then
      expected_invitation_delete_denial := true;
  end;

  begin
    update public.organization_memberships
    set role_id = (
      select role.id
      from public.organization_roles as role
      where role.organization_id = current_setting('avenix_test.organization_id')::uuid
        and role.external_key = 'owner'
    )
    where organization_id = current_setting('avenix_test.organization_id')::uuid
      and user_id = '10000000-0000-4000-8000-000000000002';
  exception
    when object_not_in_prerequisite_state then
      expected_role_change_denial := true;
  end;

  if not expected_membership_delete_denial
    or not expected_assignment_delete_denial
    or not expected_invitation_delete_denial
    or not expected_role_change_denial then
    raise exception 'Access history deletion or role escalation was not blocked';
  end if;
end;
$history_preservation$;

rollback;
