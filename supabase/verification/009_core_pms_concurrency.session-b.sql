-- Session B. Start after session A. Each explicit gate proves A has reached the
-- intended lock state before this session invokes the public RPC.
\set ON_ERROR_STOP on

select pg_catalog.pg_advisory_lock(420001);
select pg_catalog.pg_advisory_unlock(420001);

-- Exact concurrent actor/request/body replay: succeeds with the same ID and
-- must not create a second allocation, receipt, or business event.
select clock_timestamp() as race_1_started_at \gset
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000201","role":"authenticated","aal":"aal2"}',
  true
);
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
insert into app_private.pms_concurrency_evidence (
  race_key, waited_milliseconds, observed_outcome
) values (
  'race_1_exact_replay',
  extract(epoch from (clock_timestamp() - :'race_1_started_at'::timestamptz)) * 1000,
  'exact_replay'
);

select pg_catalog.pg_advisory_lock(420002);
select pg_catalog.pg_advisory_unlock(420002);

-- Competing primary selection is serialized by the reservation row.
select clock_timestamp() as race_2_started_at \gset
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000202","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;
select public.pms_add_occupant(
  :'reservation_id'::uuid,
  'Synthetic B', 'Concurrency', true,
  '42000000-0000-4000-8000-000000000103'
);
commit;
insert into app_private.pms_concurrency_evidence (
  race_key, waited_milliseconds, observed_outcome
) values (
  'race_2_primary',
  extract(epoch from (clock_timestamp() - :'race_2_started_at'::timestamptz)) * 1000,
  'primary_serialized'
);

select pg_catalog.pg_advisory_lock(420003);
select pg_catalog.pg_advisory_unlock(420003);

-- The loser of the concurrent version-1 update must fail closed with 40001.
select clock_timestamp() as race_3_started_at \gset
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000202","role":"authenticated","aal":"aal2"}',
  true
);
select set_config('avenix_test.reservation_id', :'reservation_id', true);
set local role authenticated;
do $stale_version$
declare
  rejected boolean := false;
begin
  begin
    perform public.pms_update_reservation(
      current_setting('avenix_test.reservation_id')::uuid,
      '42000000-0000-4000-8000-000000000005',
      date '2040-01-12', date '2040-01-17', 1,
      '42000000-0000-4000-8000-000000000105'
    );
  exception when serialization_failure then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Concurrent stale reservation version was not rejected with SQLSTATE 40001';
  end if;
end;
$stale_version$;
commit;
insert into app_private.pms_concurrency_evidence (
  race_key, waited_milliseconds, observed_outcome
) values (
  'race_3_stale_version',
  extract(epoch from (clock_timestamp() - :'race_3_started_at'::timestamptz)) * 1000,
  'serialization_failure'
);

select pg_catalog.pg_advisory_lock(420004);
select pg_catalog.pg_advisory_unlock(420004);

-- The unified reservation/block exclusion must wait for A and reject 23P01.
select clock_timestamp() as race_4_started_at \gset
begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"42000000-0000-4000-8000-000000000202","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;
do $overlap$
declare
  rejected boolean := false;
begin
  begin
    perform public.pms_create_unit_block(
      '42000000-0000-4000-8000-000000000005',
      date '2040-02-12', date '2040-02-14',
      'maintenance',
      '42000000-0000-4000-8000-000000000107'
    );
  exception when exclusion_violation then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Concurrent reservation/block overlap was not rejected with SQLSTATE 23P01';
  end if;
end;
$overlap$;
commit;
insert into app_private.pms_concurrency_evidence (
  race_key, waited_milliseconds, observed_outcome
) values (
  'race_4_exclusion',
  extract(epoch from (clock_timestamp() - :'race_4_started_at'::timestamptz)) * 1000,
  'exclusion_violation'
);
