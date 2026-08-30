-- Session B for proposal-006 identity-plane exclusion races.

\set ON_ERROR_STOP on
set statement_timeout = '20s';
set lock_timeout = '15s';
set search_path = '';

select pg_catalog.pg_advisory_lock(
  pg_catalog.hashtextextended('control-identity-race-gate-1', 2026082403)
);
select pg_catalog.pg_advisory_unlock(
  pg_catalog.hashtextextended('control-identity-race-gate-1', 2026082403)
);

begin;
do $principal_then_membership$
declare
  started_at timestamptz := clock_timestamp();
  was_denied boolean := false;
  denial_sqlstate text;
begin
  begin
    insert into public.organization_memberships (
      organization_id, user_id, role_id, membership_status
    )
    values (
      '65000000-0000-4000-8000-000000000010',
      '65000000-0000-4000-8000-000000000001',
      '65000000-0000-4000-8000-000000000011',
      'active'
    );
  exception when check_violation then
    was_denied := true;
    get stacked diagnostics denial_sqlstate = returned_sqlstate;
  end;

  insert into app_private.control_identity_race_evidence (
    race_key, denied, observed_sqlstate, elapsed_ms
  ) values (
    'principal_then_membership',
    was_denied,
    denial_sqlstate,
    extract(epoch from clock_timestamp() - started_at) * 1000
  );
end;
$principal_then_membership$;
commit;

select pg_catalog.pg_advisory_lock(
  pg_catalog.hashtextextended('control-identity-race-gate-2', 2026082403)
);
select pg_catalog.pg_advisory_unlock(
  pg_catalog.hashtextextended('control-identity-race-gate-2', 2026082403)
);

begin;
do $membership_then_principal$
declare
  started_at timestamptz := clock_timestamp();
  was_denied boolean := false;
  denial_sqlstate text;
begin
  begin
    insert into app_private.control_operator_principals (
      user_id, operator_role, principal_status, authority_reference, expires_at
    )
    values (
      '65000000-0000-4000-8000-000000000002',
      'requester',
      'active',
      'test:identity-race:membership-first',
      statement_timestamp() + interval '1 day'
    );
  exception when check_violation then
    was_denied := true;
    get stacked diagnostics denial_sqlstate = returned_sqlstate;
  end;

  insert into app_private.control_identity_race_evidence (
    race_key, denied, observed_sqlstate, elapsed_ms
  ) values (
    'membership_then_principal',
    was_denied,
    denial_sqlstate,
    extract(epoch from clock_timestamp() - started_at) * 1000
  );
end;
$membership_then_principal$;
commit;

select 'PASS 027_control_identity_plane_race.session-b' as result;
