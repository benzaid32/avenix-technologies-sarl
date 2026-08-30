-- Two-session winner/lock-holder. Start with 049 on the same disposable DB.

\set ON_ERROR_STOP on
\set capacity_owner_id '67000000-0000-4000-8000-000000000201'
\set near_owner_id '67000000-0000-4000-8000-000000000202'

set application_name = 'avenix-property-change-race-a';
set statement_timeout = '180s';
set lock_timeout = '20s';

select user_id as platform_owner_id
from app_private.control_platform_owners
where principal_status = 'active'
\gset

select updated_at as control_expected_updated_at
from public.properties
where id = '67000000-0000-4000-8000-000000000103'
\gset

select pg_catalog.pg_advisory_lock(gate_id)
from unnest(array[670101,670102,670103,670104]::bigint[]) as gate(gate_id);

update public.avenix_property_change_race_evidence
set session_a_ready = true,
    session_a_pid = pg_catalog.pg_backend_pid();

-- Race 1: same request, actor, property, and body. Session B must wait and
-- then return the one committed receipt without duplicating units or audit.
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'capacity_owner_id', 'role', 'authenticated', 'aal', 'aal2'
  )::text,
  true
);
select pg_catalog.pg_advisory_xact_lock(
  pg_catalog.hashtextextended('67000000-0000-4000-8000-000000000301', 2026082804)
);
select pg_catalog.pg_advisory_xact_lock(
  pg_catalog.hashtextextended('67000000-0000-4000-8000-000000000003', 2026082805)
);
select pg_catalog.pg_advisory_unlock(670101);
select app_private.wait_for_property_change_race_lock(
  pg_catalog.pg_backend_pid(), 'avenix-property-change-race-b-p1'
);
update public.avenix_property_change_race_evidence
set b_wait_observed = true
where phase_key = 'same_request_replay';
select pg_catalog.pg_sleep(2);
set local role authenticated;
select public.property_expand_inventory(
  '67000000-0000-4000-8000-000000000003',
  '[{"display_label":"Replay Race Unit","category_external_key":"rooms"}]'::jsonb,
  '67000000-0000-4000-8000-000000000301'
);
reset role;
update public.avenix_property_change_race_evidence
set a_status = 'success'
where phase_key = 'same_request_replay';
commit;
select app_private.wait_for_property_change_race_phase('same_request_replay');

-- Race 2: two different requests add the same normalized label. The property
-- lock must serialize them and the second command must receive 23505.
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'capacity_owner_id', 'role', 'authenticated', 'aal', 'aal2'
  )::text,
  true
);
select pg_catalog.pg_advisory_xact_lock(
  pg_catalog.hashtextextended('67000000-0000-4000-8000-000000000003', 2026082805)
);
select pg_catalog.pg_advisory_unlock(670102);
select app_private.wait_for_property_change_race_lock(
  pg_catalog.pg_backend_pid(), 'avenix-property-change-race-b-p2'
);
update public.avenix_property_change_race_evidence
set b_wait_observed = true
where phase_key = 'duplicate_label';
select pg_catalog.pg_sleep(2);
set local role authenticated;
select public.property_expand_inventory(
  '67000000-0000-4000-8000-000000000003',
  '[{"display_label":"Duplicate Race Unit","category_external_key":"rooms"}]'::jsonb,
  '67000000-0000-4000-8000-000000000302'
);
reset role;
update public.avenix_property_change_race_evidence
set a_status = 'success'
where phase_key = 'duplicate_label';
commit;
select app_private.wait_for_property_change_race_phase('duplicate_label');

-- Race 3: two different units compete at 9,999. Exactly one reaches 10,000;
-- the serialized loser must fail with the bounded-capacity SQLSTATE 22023.
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'near_owner_id', 'role', 'authenticated', 'aal', 'aal2'
  )::text,
  true
);
select pg_catalog.pg_advisory_xact_lock(
  pg_catalog.hashtextextended('67000000-0000-4000-8000-000000000005', 2026082805)
);
select pg_catalog.pg_advisory_unlock(670103);
select app_private.wait_for_property_change_race_lock(
  pg_catalog.pg_backend_pid(), 'avenix-property-change-race-b-p3'
);
update public.avenix_property_change_race_evidence
set b_wait_observed = true
where phase_key = 'capacity_ceiling';
select pg_catalog.pg_sleep(2);
set local role authenticated;
select public.property_expand_inventory(
  '67000000-0000-4000-8000-000000000005',
  '[{"display_label":"Near Unit 10000","category_external_key":"rooms"}]'::jsonb,
  '67000000-0000-4000-8000-000000000304'
);
reset role;
update public.avenix_property_change_race_evidence
set a_status = 'success'
where phase_key = 'capacity_ceiling';
commit;
select app_private.wait_for_property_change_race_phase('capacity_ceiling');

-- Race 4: two founder corrections use the same expected timestamp. The actor
-- lock serializes them; the loser must see the committed timestamp and fail 40001.
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'platform_owner_id', 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
select pg_catalog.pg_advisory_xact_lock(
  pg_catalog.hashtextextended(:'platform_owner_id', 2026082801)
);
select pg_catalog.pg_advisory_unlock(670104);
select app_private.wait_for_property_change_race_lock(
  pg_catalog.pg_backend_pid(), 'avenix-property-change-race-b-p4'
);
update public.avenix_property_change_race_evidence
set b_wait_observed = true
where phase_key = 'control_stale_correction';
select pg_catalog.pg_sleep(2);
set local role authenticated;
select *
from public.control_update_onboarding_property(
  '67000000-0000-4000-8000-000000000103',
  :'control_expected_updated_at'::timestamptz,
  'Property race Control winner',
  'Property race Control winner',
  'Ouarzazate',
  'Africa/Casablanca',
  '[{"external_key":"rooms","display_name":"Rooms","declared_unit_count":3}]'::jsonb,
  '67000000-0000-4000-8000-000000000401'
) \gset control_result_
reset role;
update public.avenix_property_change_race_evidence
set a_status = :'control_result_result_status'
where phase_key = 'control_stale_correction';
commit;
select app_private.wait_for_property_change_race_phase('control_stale_correction');

select 'PASS 048_property_changes_concurrency.session-a' as result;
