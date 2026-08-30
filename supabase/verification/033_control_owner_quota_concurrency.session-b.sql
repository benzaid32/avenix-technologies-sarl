-- Quota-race loser. It must wait for 032, then fail with SQLSTATE P7501.
\set ON_ERROR_STOP on
set application_name = 'avenix-owner-quota-race-b';
set statement_timeout = '45s';
set lock_timeout = '20s';

select pg_catalog.pg_advisory_lock(640001);
select pg_catalog.pg_advisory_unlock(640001);

begin;
select organization_id, property_id, owner_role_id
from public.avenix_control_owner_quota_race_evidence
where fixture_id
\gset

do $quota_loser$
declare
  started_at timestamptz := clock_timestamp();
  rejected boolean := false;
begin
  begin
    insert into app_private.access_invitations (
      organization_id, property_id, role_id, invitation_kind,
      recipient_email, recipient_email_fingerprint, created_by_kind,
      created_request_id, expires_at
    ) values (
      :'organization_id'::uuid, :'property_id'::uuid, :'owner_role_id'::uuid,
      'initial_owner', 'quota-race-loser@example.invalid',
      app_private.access_email_fingerprint('quota-race-loser@example.invalid'),
      'bootstrap', '6b000000-0000-4000-8000-000000000004',
      statement_timestamp() + interval '30 minutes'
    );
  exception when sqlstate 'P7501' then
    rejected := true;
    perform set_config('avenix_test.owner_quota_sqlstate', sqlstate, true);
  end;

  if not rejected then
    raise exception 'Concurrent fourth initial-owner issuance was not rejected';
  end if;

  perform set_config(
    'avenix_test.owner_quota_wait_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$quota_loser$;

update public.avenix_control_owner_quota_race_evidence
set loser_wait_ms = current_setting('avenix_test.owner_quota_wait_ms')::numeric,
    loser_rejected = true,
    loser_sqlstate = current_setting('avenix_test.owner_quota_sqlstate')
where fixture_id;
commit;

