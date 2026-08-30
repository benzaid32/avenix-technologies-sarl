-- Rollback-only PostgreSQL 17 verification for proposal-006 initial-owner
-- issuance quotas. Reserved synthetic inputs only; never external delivery.

begin;
set local statement_timeout = '20s';
set local lock_timeout = '2s';
set local search_path = '';

do $quota_cycles$
declare
  target_organization_id uuid;
  target_property_id uuid;
  target_owner_role_id uuid;
  invitation_id uuid;
  candidate_email text;
  candidate_request_id uuid;
  daily_denied boolean := false;
  lifetime_denied boolean := false;
  attempt integer;
begin
  select organization.id into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt';

  select property.id into strict target_property_id
  from public.properties as property
  where property.organization_id = target_organization_id
    and property.external_key = 'riad-tifawt-ouarzazate';

  select role.id into strict target_owner_role_id
  from public.organization_roles as role
  where role.organization_id = target_organization_id
    and role.external_key = 'owner';

  if (select count(*)
      from app_private.control_initial_owner_issuance_counters as counter
      where counter.organization_id = target_organization_id
        and counter.property_id = target_property_id
        and counter.lifetime_issued_count = 0
        and counter.daily_issued_count = 0) <> 1
    or exists (
      select 1
      from app_private.access_invitations as invitation
      where invitation.organization_id = target_organization_id
        and invitation.property_id = target_property_id
        and invitation.invitation_kind = 'initial_owner'
    ) then
    raise exception 'Sequential quota fixture is not clean';
  end if;

  for attempt in 1..3 loop
    candidate_email := format('quota-sequential-%s@example.invalid', attempt);
    candidate_request_id := (
      '6a000000-0000-4000-8000-' || lpad(attempt::text, 12, '0')
    )::uuid;

    insert into app_private.access_invitations (
      organization_id,
      property_id,
      role_id,
      invitation_kind,
      recipient_email,
      recipient_email_fingerprint,
      created_by_kind,
      created_request_id,
      expires_at
    ) values (
      target_organization_id,
      target_property_id,
      target_owner_role_id,
      'initial_owner',
      candidate_email,
      app_private.access_email_fingerprint(candidate_email),
      'bootstrap',
      candidate_request_id,
      statement_timestamp() + interval '30 minutes'
    ) returning id into strict invitation_id;

    update app_private.access_invitations
    set invitation_status = 'expired',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        expired_at = statement_timestamp()
    where id = invitation_id;
  end loop;

  begin
    candidate_email := 'quota-sequential-daily-denied@example.invalid';
    insert into app_private.access_invitations (
      organization_id, property_id, role_id, invitation_kind,
      recipient_email, recipient_email_fingerprint, created_by_kind,
      created_request_id, expires_at
    ) values (
      target_organization_id, target_property_id, target_owner_role_id,
      'initial_owner', candidate_email,
      app_private.access_email_fingerprint(candidate_email), 'bootstrap',
      '6a000000-0000-4000-8000-000000000004',
      statement_timestamp() + interval '30 minutes'
    );
  exception when sqlstate 'P7501' then
    daily_denied := true;
  end;

  if not daily_denied then
    raise exception 'Fourth issuance survived the fixed 24-hour quota';
  end if;

  update app_private.control_initial_owner_issuance_counters
  set daily_window_started_at = statement_timestamp() - interval '25 hours'
  where organization_id = target_organization_id
    and property_id = target_property_id;

  for attempt in 4..5 loop
    candidate_email := format('quota-sequential-%s@example.invalid', attempt);
    candidate_request_id := (
      '6a000000-0000-4000-8000-' || lpad((attempt + 1)::text, 12, '0')
    )::uuid;

    insert into app_private.access_invitations (
      organization_id,
      property_id,
      role_id,
      invitation_kind,
      recipient_email,
      recipient_email_fingerprint,
      created_by_kind,
      created_request_id,
      expires_at
    ) values (
      target_organization_id,
      target_property_id,
      target_owner_role_id,
      'initial_owner',
      candidate_email,
      app_private.access_email_fingerprint(candidate_email),
      'bootstrap',
      candidate_request_id,
      statement_timestamp() + interval '30 minutes'
    ) returning id into strict invitation_id;

    update app_private.access_invitations
    set invitation_status = 'expired',
        delivery_status = 'terminal',
        recipient_email = null,
        recipient_email_fingerprint = null,
        expired_at = statement_timestamp()
    where id = invitation_id;
  end loop;

  begin
    candidate_email := 'quota-sequential-lifetime-denied@example.invalid';
    insert into app_private.access_invitations (
      organization_id, property_id, role_id, invitation_kind,
      recipient_email, recipient_email_fingerprint, created_by_kind,
      created_request_id, expires_at
    ) values (
      target_organization_id, target_property_id, target_owner_role_id,
      'initial_owner', candidate_email,
      app_private.access_email_fingerprint(candidate_email), 'bootstrap',
      '6a000000-0000-4000-8000-000000000007',
      statement_timestamp() + interval '30 minutes'
    );
  exception when sqlstate 'P7501' then
    lifetime_denied := true;
  end;

  if not lifetime_denied
    or (select count(*)
        from app_private.access_invitations as invitation
        where invitation.organization_id = target_organization_id
          and invitation.property_id = target_property_id
          and invitation.invitation_kind = 'initial_owner'
          and invitation.created_request_id between
            '6a000000-0000-4000-8000-000000000001'::uuid and
            '6a000000-0000-4000-8000-000000000006'::uuid) <> 5
    or (select count(*)
        from app_private.control_initial_owner_issuance_counters as counter
        where counter.organization_id = target_organization_id
          and counter.property_id = target_property_id
          and counter.lifetime_issued_count = 5
          and counter.daily_issued_count = 2) <> 1
    or (select count(*)
        from app_private.initial_owner_capabilities as capability
        where capability.organization_id = target_organization_id
          and capability.property_id = target_property_id
          and capability.capability_status = 'dormant') <> 1 then
    raise exception 'Terminal cycles bypassed daily/lifetime issuance accounting';
  end if;
end;
$quota_cycles$;

rollback;

select 'PASS 030_control_initial_owner_quota.write-test' as result;
