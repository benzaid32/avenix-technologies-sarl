-- Session A. Start this first; session B waits on explicit test-only gates.
-- Production behavior under test always enters through public PMS RPCs.
\set ON_ERROR_STOP on

-- Session-scoped test gates make all four races deterministic.
select pg_catalog.pg_advisory_lock(420001);
select pg_catalog.pg_advisory_lock(420002);
select pg_catalog.pg_advisory_lock(420003);
select pg_catalog.pg_advisory_lock(420004);

-- Race 1: hold the command's own actor/request lock, then execute the command.
-- Session B invokes the exact same request and must replay the one committed row.
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000201","role":"authenticated","aal":"aal2"}',
  true
);
select app_private.lock_pms_request(
  '42000000-0000-4000-8000-000000000201',
  '42000000-0000-4000-8000-000000000101'
);
select app_private.pms_wait_for_concurrency_gate('race_1_exact_replay', 420001);
select pg_catalog.pg_advisory_unlock(420001);
select pg_catalog.pg_sleep(4);
set local role authenticated;
select (
  public.pms_create_reservation(
    '42000000-0000-4000-8000-000000000003',
    '42000000-0000-4000-8000-000000000005',
    date '2040-01-10', date '2040-01-15', 'advance',
    '42000000-0000-4000-8000-000000000101'
  ) ->> 'id'
) as reservation_id \gset
commit;

-- Race 2: B is released only after A holds the reservation row. Both changes
-- use the public occupant RPC and must leave one primary plus a demotion event.
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000201","role":"authenticated","aal":"aal2"}',
  true
);
select 1
from app_private.room_allocations
where id = :'reservation_id'::uuid
for update;
select app_private.pms_wait_for_concurrency_gate('race_2_primary', 420002);
select pg_catalog.pg_advisory_unlock(420002);
select pg_catalog.pg_sleep(4);
set local role authenticated;
select public.pms_add_occupant(
  :'reservation_id'::uuid,
  'Synthetic A', 'Concurrency', true,
  '42000000-0000-4000-8000-000000000102'
);
commit;

-- Race 3: A wins an optimistic reservation update at version 1. Session B is
-- released only after A holds the row and must receive SQLSTATE 40001.
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000201","role":"authenticated","aal":"aal2"}',
  true
);
select 1
from app_private.room_allocations
where id = :'reservation_id'::uuid
for update;
select app_private.pms_wait_for_concurrency_gate('race_3_stale_version', 420003);
select pg_catalog.pg_advisory_unlock(420003);
select pg_catalog.pg_sleep(4);
set local role authenticated;
select public.pms_update_reservation(
  :'reservation_id'::uuid,
  '42000000-0000-4000-8000-000000000006',
  date '2040-01-11', date '2040-01-16', 1,
  '42000000-0000-4000-8000-000000000104'
);
commit;

-- Race 4: keep A's new active reservation uncommitted while B tries to create
-- an overlapping block. B must wait, then receive exclusion SQLSTATE 23P01.
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000201","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;
select public.pms_create_reservation(
  '42000000-0000-4000-8000-000000000003',
  '42000000-0000-4000-8000-000000000005',
  date '2040-02-10', date '2040-02-15', 'advance',
  '42000000-0000-4000-8000-000000000106'
);
reset role;
select app_private.pms_wait_for_concurrency_gate('race_4_exclusion', 420004);
select pg_catalog.pg_advisory_unlock(420004);
select pg_catalog.pg_sleep(4);
commit;
