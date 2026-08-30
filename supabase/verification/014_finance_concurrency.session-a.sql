-- Session A: void the charge, keep the transaction open, prove session B is
-- blocked on a database lock, then commit. Start this before session 015.
\set ON_ERROR_STOP on

set application_name = 'avenix-finance-race-a';

select p_receipt.result_entity_id as charge_id
from app_private.finance_command_receipts as p_receipt
where p_receipt.actor_user_id = '53000000-0000-4000-8000-000000000007'
  and p_receipt.request_id = '53100000-0000-4000-8000-000000000005'
\gset

select pg_catalog.pg_advisory_lock(530001);

begin;
set local statement_timeout = '60s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"53000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

select public.finance_void_charge(
  :'charge_id'::uuid,
  'synthetic.concurrent_void_wins',
  '53100000-0000-4000-8000-000000000007'
);

reset role;
select pg_catalog.pg_advisory_unlock(530001);

do $wait_for_session_b$
declare
  p_deadline timestamptz := clock_timestamp() + interval '50 seconds';
begin
  loop
    perform pg_catalog.pg_stat_clear_snapshot();

    if exists (
      select 1
      from pg_catalog.pg_stat_activity as p_activity
      where p_activity.datname = current_database()
        and p_activity.application_name = 'avenix-finance-race-b'
        and p_activity.state = 'active'
        and p_activity.wait_event_type = 'Lock'
    ) then
      update public.avenix_finance_concurrency_evidence
      set lock_wait_observed = true
      where fixture_id;
      exit;
    end if;

    if clock_timestamp() >= p_deadline then
      raise exception 'Session B never entered a database lock wait';
    end if;

    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$wait_for_session_b$;

commit;
