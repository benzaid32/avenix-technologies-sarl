-- Two-session competitor. Start with 048 on the same disposable database.

\set ON_ERROR_STOP on
\set capacity_owner_id '67000000-0000-4000-8000-000000000201'
\set near_owner_id '67000000-0000-4000-8000-000000000202'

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

do $wait_for_session_a$
declare
  deadline_at timestamptz := clock_timestamp() + interval '20 seconds';
begin
  loop
    if (select count(*)
        from public.avenix_property_change_race_evidence
        where session_a_ready) = 4 then
      return;
    end if;
    if clock_timestamp() >= deadline_at then
      raise exception 'Session A did not acquire every property-change race gate';
    end if;
    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$wait_for_session_a$;

set application_name = 'avenix-property-change-race-b-p1';
select pg_catalog.pg_advisory_lock(670101);
select pg_catalog.pg_advisory_unlock(670101);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'capacity_owner_id', 'role', 'authenticated', 'aal', 'aal2'
  )::text,
  true
);
set local role authenticated;
do $phase_1$
declare
  started_at timestamptz := clock_timestamp();
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  begin
    perform public.property_expand_inventory(
      '67000000-0000-4000-8000-000000000003',
      '[{"display_label":"Replay Race Unit","category_external_key":"rooms"}]'::jsonb,
      '67000000-0000-4000-8000-000000000301'
    );
    perform set_config('avenix_test.b_status', 'success', true);
  exception when others then
    perform set_config('avenix_test.b_sqlstate', sqlstate, true);
  end;
  perform set_config(
    'avenix_test.b_elapsed_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$phase_1$;
reset role;
update public.avenix_property_change_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), '')
where phase_key = 'same_request_replay';
commit;

set application_name = 'avenix-property-change-race-b-p2';
select pg_catalog.pg_advisory_lock(670102);
select pg_catalog.pg_advisory_unlock(670102);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'capacity_owner_id', 'role', 'authenticated', 'aal', 'aal2'
  )::text,
  true
);
set local role authenticated;
do $phase_2$
declare
  started_at timestamptz := clock_timestamp();
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  begin
    perform public.property_expand_inventory(
      '67000000-0000-4000-8000-000000000003',
      '[{"display_label":"Duplicate Race Unit","category_external_key":"rooms"}]'::jsonb,
      '67000000-0000-4000-8000-000000000303'
    );
    perform set_config('avenix_test.b_status', 'unexpected_success', true);
  exception when others then
    perform set_config('avenix_test.b_sqlstate', sqlstate, true);
  end;
  perform set_config(
    'avenix_test.b_elapsed_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$phase_2$;
reset role;
update public.avenix_property_change_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), '')
where phase_key = 'duplicate_label';
commit;

set application_name = 'avenix-property-change-race-b-p3';
select pg_catalog.pg_advisory_lock(670103);
select pg_catalog.pg_advisory_unlock(670103);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'near_owner_id', 'role', 'authenticated', 'aal', 'aal2'
  )::text,
  true
);
set local role authenticated;
do $phase_3$
declare
  started_at timestamptz := clock_timestamp();
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  begin
    perform public.property_expand_inventory(
      '67000000-0000-4000-8000-000000000005',
      '[{"display_label":"Near Unit 10001","category_external_key":"rooms"}]'::jsonb,
      '67000000-0000-4000-8000-000000000305'
    );
    perform set_config('avenix_test.b_status', 'unexpected_success', true);
  exception when others then
    perform set_config('avenix_test.b_sqlstate', sqlstate, true);
  end;
  perform set_config(
    'avenix_test.b_elapsed_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$phase_3$;
reset role;
update public.avenix_property_change_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), '')
where phase_key = 'capacity_ceiling';
commit;

set application_name = 'avenix-property-change-race-b-p4';
select pg_catalog.pg_advisory_lock(670104);
select pg_catalog.pg_advisory_unlock(670104);
begin;
select set_config(
  'avenix_test.control_expected_updated_at',
  :'control_expected_updated_at',
  true
);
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
set local role authenticated;
do $phase_4$
declare
  started_at timestamptz := clock_timestamp();
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  begin
    perform public.control_update_onboarding_property(
      '67000000-0000-4000-8000-000000000103',
      current_setting('avenix_test.control_expected_updated_at')::timestamptz,
      'Property race Control loser',
      'Property race Control loser',
      'Ouarzazate',
      'Africa/Casablanca',
      '[{"external_key":"rooms","display_name":"Rooms","declared_unit_count":4}]'::jsonb,
      '67000000-0000-4000-8000-000000000402'
    );
    perform set_config('avenix_test.b_status', 'unexpected_success', true);
  exception when others then
    perform set_config('avenix_test.b_sqlstate', sqlstate, true);
  end;
  perform set_config(
    'avenix_test.b_elapsed_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$phase_4$;
reset role;
update public.avenix_property_change_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), '')
where phase_key = 'control_stale_correction';
commit;

select 'PASS 049_property_changes_concurrency.session-b' as result;
