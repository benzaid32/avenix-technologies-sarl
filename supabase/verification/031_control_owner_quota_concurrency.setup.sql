-- DISPOSABLE-DATABASE ONLY. Commits a reserved synthetic fixture for the
-- two-session initial-owner issuance quota race in 032/033. Run 034 afterward.
\set ON_ERROR_STOP on

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

select organization.id as organization_id
from public.organizations as organization
where organization.external_key = 'riad-tifawt'
\gset

select property.id as property_id
from public.properties as property
where property.organization_id = :'organization_id'::uuid
  and property.external_key = 'riad-tifawt-ouarzazate'
\gset

select role.id as owner_role_id
from public.organization_roles as role
where role.organization_id = :'organization_id'::uuid
  and role.external_key = 'owner'
\gset

do $clean_fixture$
begin
  if to_regclass('public.avenix_control_owner_quota_race_evidence') is not null
    or exists (
      select 1
      from app_private.access_invitations as invitation
      where invitation.organization_id = :'organization_id'::uuid
        and invitation.property_id = :'property_id'::uuid
        and invitation.invitation_kind = 'initial_owner'
    )
    or (select count(*)
        from app_private.control_initial_owner_issuance_counters as counter
        where counter.organization_id = :'organization_id'::uuid
          and counter.property_id = :'property_id'::uuid
          and counter.lifetime_issued_count = 0
          and counter.daily_issued_count = 0) <> 1 then
    raise exception 'Reserved owner-quota race fixture is not clean';
  end if;
end;
$clean_fixture$;

create table public.avenix_control_owner_quota_race_evidence (
  fixture_id boolean primary key default true check (fixture_id),
  organization_id uuid not null,
  property_id uuid not null,
  owner_role_id uuid not null,
  session_a_pid integer,
  row_wait_observed boolean not null default false,
  winner_invitation_id uuid,
  loser_wait_ms numeric(12,3),
  loser_rejected boolean not null default false,
  loser_sqlstate text
);

revoke all on table public.avenix_control_owner_quota_race_evidence
  from public, anon, authenticated, service_role;

create or replace function app_private.control_wait_for_owner_quota_race()
returns void
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  deadline_at timestamptz := clock_timestamp() + interval '30 seconds';
begin
  loop
    perform pg_catalog.pg_stat_clear_snapshot();
    if exists (
      select 1
      from pg_catalog.pg_stat_activity as activity
      where activity.datname = current_database()
        and activity.application_name = 'avenix-owner-quota-race-b'
        and activity.state = 'active'
        and activity.wait_event_type = 'Lock'
        and pg_catalog.pg_backend_pid() = any(pg_catalog.pg_blocking_pids(activity.pid))
    ) then
      return;
    end if;

    if clock_timestamp() >= deadline_at then
      raise exception 'Quota loser never entered the serialized row-lock wait';
    end if;
    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;

alter function app_private.control_wait_for_owner_quota_race() owner to postgres;
revoke all on function app_private.control_wait_for_owner_quota_race()
  from public, anon, authenticated, service_role;

insert into public.avenix_control_owner_quota_race_evidence (
  organization_id, property_id, owner_role_id
) values (
  :'organization_id'::uuid, :'property_id'::uuid, :'owner_role_id'::uuid
);

insert into app_private.access_invitations (
  organization_id, property_id, role_id, invitation_kind,
  recipient_email, recipient_email_fingerprint, created_by_kind,
  created_request_id, expires_at
) values (
  :'organization_id'::uuid, :'property_id'::uuid, :'owner_role_id'::uuid,
  'initial_owner', 'quota-race-preseed-1@example.invalid',
  app_private.access_email_fingerprint('quota-race-preseed-1@example.invalid'),
  'bootstrap', '6b000000-0000-4000-8000-000000000001',
  statement_timestamp() + interval '30 minutes'
) returning id as invitation_id
\gset

update app_private.access_invitations
set invitation_status = 'expired', delivery_status = 'terminal',
    recipient_email = null, recipient_email_fingerprint = null,
    expired_at = statement_timestamp()
where id = :'invitation_id'::uuid;

insert into app_private.access_invitations (
  organization_id, property_id, role_id, invitation_kind,
  recipient_email, recipient_email_fingerprint, created_by_kind,
  created_request_id, expires_at
) values (
  :'organization_id'::uuid, :'property_id'::uuid, :'owner_role_id'::uuid,
  'initial_owner', 'quota-race-preseed-2@example.invalid',
  app_private.access_email_fingerprint('quota-race-preseed-2@example.invalid'),
  'bootstrap', '6b000000-0000-4000-8000-000000000002',
  statement_timestamp() + interval '30 minutes'
) returning id as invitation_id
\gset

update app_private.access_invitations
set invitation_status = 'expired', delivery_status = 'terminal',
    recipient_email = null, recipient_email_fingerprint = null,
    expired_at = statement_timestamp()
where id = :'invitation_id'::uuid;

commit;

