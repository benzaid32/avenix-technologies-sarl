-- Quota-race winner. Start before session 033 on the disposable database.
\set ON_ERROR_STOP on
set application_name = 'avenix-owner-quota-race-a';
set statement_timeout = '45s';
set lock_timeout = '20s';

select pg_catalog.pg_advisory_lock(640001);
begin;

select organization_id, property_id, owner_role_id
from public.avenix_control_owner_quota_race_evidence
where fixture_id
\gset

update public.avenix_control_owner_quota_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid()
where fixture_id;

insert into app_private.access_invitations (
  organization_id, property_id, role_id, invitation_kind,
  recipient_email, recipient_email_fingerprint, created_by_kind,
  created_request_id, expires_at
) values (
  :'organization_id'::uuid, :'property_id'::uuid, :'owner_role_id'::uuid,
  'initial_owner', 'quota-race-winner@example.invalid',
  app_private.access_email_fingerprint('quota-race-winner@example.invalid'),
  'bootstrap', '6b000000-0000-4000-8000-000000000003',
  statement_timestamp() + interval '30 minutes'
) returning id as winner_invitation_id
\gset

update public.avenix_control_owner_quota_race_evidence
set winner_invitation_id = :'winner_invitation_id'::uuid
where fixture_id;

select pg_catalog.pg_advisory_unlock(640001);
select app_private.control_wait_for_owner_quota_race();

update public.avenix_control_owner_quota_race_evidence
set row_wait_observed = true
where fixture_id;

select pg_catalog.pg_sleep(2);
commit;

