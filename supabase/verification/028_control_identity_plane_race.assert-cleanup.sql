-- Assertion and exact cleanup for proposal-006 identity-plane races.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '20s';
set local lock_timeout = '3s';
set local search_path = '';

do $assert_races$
begin
  if (select count(*)
      from app_private.control_identity_race_evidence as evidence
      where evidence.race_key = 'principal_then_membership'
        and evidence.denied
        and evidence.observed_sqlstate = '23514'
        and evidence.elapsed_ms >= 750) <> 1
    or (select count(*)
        from app_private.control_identity_race_evidence as evidence
        where evidence.race_key = 'membership_then_principal'
          and evidence.denied
          and evidence.observed_sqlstate = '23514'
          and evidence.elapsed_ms >= 750) <> 1 then
    raise exception 'Both identity-plane losers were not denied after a measurable advisory-lock wait';
  end if;

  if (select count(*)
      from app_private.control_operator_principals as principal
      where principal.user_id = '65000000-0000-4000-8000-000000000001') <> 1
    or exists (
      select 1 from public.organization_memberships as membership
      where membership.user_id = '65000000-0000-4000-8000-000000000001'
    )
    or (select count(*)
        from public.organization_memberships as membership
        where membership.organization_id = '65000000-0000-4000-8000-000000000010'
          and membership.user_id = '65000000-0000-4000-8000-000000000002') <> 1
    or exists (
      select 1 from app_private.control_operator_principals as principal
      where principal.user_id = '65000000-0000-4000-8000-000000000002'
    ) then
    raise exception 'Concurrent identity-plane writes left an overlap or the wrong winner';
  end if;
end;
$assert_races$;

select
  evidence.race_key,
  evidence.denied,
  evidence.observed_sqlstate,
  round(evidence.elapsed_ms, 3) as measured_wait_ms
from app_private.control_identity_race_evidence as evidence
order by evidence.race_key;

delete from public.organization_memberships
where organization_id = '65000000-0000-4000-8000-000000000010'
  and user_id = '65000000-0000-4000-8000-000000000002';
delete from app_private.control_operator_principals
where user_id = '65000000-0000-4000-8000-000000000001';
delete from public.organization_roles
where id = '65000000-0000-4000-8000-000000000011';
delete from public.organizations
where id = '65000000-0000-4000-8000-000000000010';
delete from auth.users
where id in (
  '65000000-0000-4000-8000-000000000001',
  '65000000-0000-4000-8000-000000000002'
);
drop function app_private.control_wait_for_identity_lock(uuid);
drop table app_private.control_identity_race_evidence;

do $assert_cleanup$
begin
  if to_regprocedure('app_private.control_wait_for_identity_lock(uuid)') is not null
    or to_regclass('app_private.control_identity_race_evidence') is not null then
    raise exception 'Identity-plane concurrency helper cleanup failed';
  end if;
end;
$assert_cleanup$;

commit;

select 'PASS 028_control_identity_plane_race.assert-cleanup' as result;
