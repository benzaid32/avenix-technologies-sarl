-- Session A for proposal-006 identity-plane exclusion races.

\set ON_ERROR_STOP on
set statement_timeout = '20s';
set lock_timeout = '15s';
set search_path = '';

select pg_catalog.pg_advisory_lock(
  pg_catalog.hashtextextended('control-identity-race-gate-1', 2026082403)
);

begin;
insert into app_private.control_operator_principals (
  user_id, operator_role, principal_status, authority_reference, expires_at
)
values (
  '65000000-0000-4000-8000-000000000001',
  'requester',
  'active',
  'test:identity-race:principal-first',
  statement_timestamp() + interval '1 day'
);

select pg_catalog.pg_advisory_unlock(
  pg_catalog.hashtextextended('control-identity-race-gate-1', 2026082403)
);
select app_private.control_wait_for_identity_lock(
  '65000000-0000-4000-8000-000000000001'
);
select pg_catalog.pg_sleep(1.0);
commit;

select pg_catalog.pg_advisory_lock(
  pg_catalog.hashtextextended('control-identity-race-gate-2', 2026082403)
);

begin;
insert into public.organization_memberships (
  organization_id, user_id, role_id, membership_status
)
values (
  '65000000-0000-4000-8000-000000000010',
  '65000000-0000-4000-8000-000000000002',
  '65000000-0000-4000-8000-000000000011',
  'active'
);

select pg_catalog.pg_advisory_unlock(
  pg_catalog.hashtextextended('control-identity-race-gate-2', 2026082403)
);
select app_private.control_wait_for_identity_lock(
  '65000000-0000-4000-8000-000000000002'
);
select pg_catalog.pg_sleep(1.0);
commit;

select 'PASS 026_control_identity_plane_race.session-a' as result;
