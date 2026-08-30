-- Assert the quota race, then restore the exact disposable fixture baseline.
\set ON_ERROR_STOP on
begin;
set local statement_timeout = '20s';
set local lock_timeout = '5s';
set local search_path = '';

do $assert_quota_race$
declare
  evidence public.avenix_control_owner_quota_race_evidence%rowtype;
begin
  select candidate.* into strict evidence
  from public.avenix_control_owner_quota_race_evidence as candidate
  where candidate.fixture_id;

  if evidence.session_a_pid is null
    or not evidence.row_wait_observed
    or evidence.winner_invitation_id is null
    or not evidence.loser_rejected
    or evidence.loser_sqlstate <> 'P7501'
    or evidence.loser_wait_ms not between 1500 and 15000
    or (select count(*)
        from app_private.access_invitations as invitation
        where invitation.organization_id = evidence.organization_id
          and invitation.property_id = evidence.property_id
          and invitation.invitation_kind = 'initial_owner'
          and invitation.created_request_id in (
            '6b000000-0000-4000-8000-000000000001'::uuid,
            '6b000000-0000-4000-8000-000000000002'::uuid,
            '6b000000-0000-4000-8000-000000000003'::uuid
          )) <> 3
    or exists (
      select 1
      from app_private.access_invitations as invitation
      where invitation.created_request_id =
        '6b000000-0000-4000-8000-000000000004'::uuid
    )
    or (select count(*)
        from app_private.control_initial_owner_issuance_counters as counter
        where counter.organization_id = evidence.organization_id
          and counter.property_id = evidence.property_id
          and counter.lifetime_issued_count = 3
          and counter.daily_issued_count = 3) <> 1 then
    raise exception 'Serialized quota race evidence is incomplete: %', row_to_json(evidence);
  end if;
end;
$assert_quota_race$;

delete from app_private.access_invitations
where created_request_id in (
  '6b000000-0000-4000-8000-000000000001'::uuid,
  '6b000000-0000-4000-8000-000000000002'::uuid,
  '6b000000-0000-4000-8000-000000000003'::uuid,
  '6b000000-0000-4000-8000-000000000004'::uuid
);

update app_private.control_initial_owner_issuance_counters as counter
set lifetime_issued_count = 0,
    daily_window_started_at = statement_timestamp(),
    daily_issued_count = 0,
    denied_count = 0,
    updated_at = statement_timestamp()
from public.avenix_control_owner_quota_race_evidence as evidence
where evidence.fixture_id
  and counter.organization_id = evidence.organization_id
  and counter.property_id = evidence.property_id;

drop function app_private.control_wait_for_owner_quota_race();
drop table public.avenix_control_owner_quota_race_evidence;

commit;

select 'PASS 034_control_owner_quota_concurrency.assert-cleanup' as result;
