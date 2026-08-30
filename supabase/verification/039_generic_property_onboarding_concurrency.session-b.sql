-- Two-session competitor. Start with 038 on the same disposable database.

\set ON_ERROR_STOP on
\set owner_id '68000000-0000-4000-8000-000000000001'

set statement_timeout = '60s';
set lock_timeout = '20s';

do $wait_for_session_a$
declare
  deadline_at timestamptz := clock_timestamp() + interval '20 seconds';
begin
  loop
    if (select count(*)
        from public.avenix_generic_property_race_evidence
        where session_a_ready) = 6 then
      return;
    end if;

    if clock_timestamp() >= deadline_at then
      raise exception 'Session A did not acquire every race gate';
    end if;

    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$wait_for_session_a$;

-- Phase 1: normalized duplicate.
set application_name = 'avenix-property-race-b-p1';
select pg_catalog.pg_advisory_lock(680101);
select pg_catalog.pg_advisory_unlock(680101);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id', 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $phase_1$
declare
  started_at timestamptz := clock_timestamp();
  outcome record;
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  perform set_config('avenix_test.b_organization_id', '', true);
  perform set_config('avenix_test.b_property_id', '', true);

  begin
    select * into strict outcome
    from public.control_create_property_shell(
      '  concurrency   operator alpha  ',
      'CONCURRENCY PROPERTY ALPHA',
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:68000000-0000-4000-8000-000000000102',
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
      '68000000-0000-4000-8000-000000000102'
    );
    perform set_config('avenix_test.b_status', outcome.result_status, true);
    perform set_config('avenix_test.b_organization_id', outcome.organization_id::text, true);
    perform set_config('avenix_test.b_property_id', outcome.property_id::text, true);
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
update public.avenix_generic_property_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), ''),
    b_organization_id = nullif(current_setting('avenix_test.b_organization_id'), '')::uuid,
    b_property_id = nullif(current_setting('avenix_test.b_property_id'), '')::uuid
where phase_key = 'normalized_duplicate';
commit;

-- Phase 2: exact request replay.
set application_name = 'avenix-property-race-b-p2';
select pg_catalog.pg_advisory_lock(680102);
select pg_catalog.pg_advisory_unlock(680102);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id', 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $phase_2$
declare
  started_at timestamptz := clock_timestamp();
  outcome record;
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  perform set_config('avenix_test.b_organization_id', '', true);
  perform set_config('avenix_test.b_property_id', '', true);

  begin
    select * into strict outcome
    from public.control_create_property_shell(
      'Concurrency Operator Beta',
      'Concurrency Property Beta',
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:68000000-0000-4000-8000-000000000201',
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Room","declared_unit_count":2}]'::jsonb,
      '68000000-0000-4000-8000-000000000201'
    );
    perform set_config('avenix_test.b_status', outcome.result_status, true);
    perform set_config('avenix_test.b_organization_id', outcome.organization_id::text, true);
    perform set_config('avenix_test.b_property_id', outcome.property_id::text, true);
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
update public.avenix_generic_property_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), ''),
    b_organization_id = nullif(current_setting('avenix_test.b_organization_id'), '')::uuid,
    b_property_id = nullif(current_setting('avenix_test.b_property_id'), '')::uuid
where phase_key = 'same_request_replay';
commit;

-- Phase 3: conflicting input under the same request identifier.
set application_name = 'avenix-property-race-b-p3';
select pg_catalog.pg_advisory_lock(680103);
select pg_catalog.pg_advisory_unlock(680103);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id', 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $phase_3$
declare
  started_at timestamptz := clock_timestamp();
  outcome record;
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  perform set_config('avenix_test.b_organization_id', '', true);
  perform set_config('avenix_test.b_property_id', '', true);

  begin
    select * into strict outcome
    from public.control_create_property_shell(
      'Changed Concurrency Operator Gamma',
      'Concurrency Property Gamma',
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:68000000-0000-4000-8000-000000000301',
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Suite","declared_unit_count":1}]'::jsonb,
      '68000000-0000-4000-8000-000000000301'
    );
    perform set_config('avenix_test.b_status', outcome.result_status, true);
    perform set_config('avenix_test.b_organization_id', outcome.organization_id::text, true);
    perform set_config('avenix_test.b_property_id', outcome.property_id::text, true);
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
update public.avenix_generic_property_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), ''),
    b_organization_id = nullif(current_setting('avenix_test.b_organization_id'), '')::uuid,
    b_property_id = nullif(current_setting('avenix_test.b_property_id'), '')::uuid
where phase_key = 'same_request_conflict';
commit;

-- Phase 4: different email, same property owner slot.
set application_name = 'avenix-property-race-b-p4';
select pg_catalog.pg_advisory_lock(680104);
select pg_catalog.pg_advisory_unlock(680104);
select a_property_id as target_property_id
from public.avenix_generic_property_race_evidence
where phase_key = 'same_request_replay'
\gset p4_
select set_config(
  'avenix_test.p4_target_property_id',
  :'p4_target_property_id',
  false
);

begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id', 'role', 'authenticated', 'aal', 'aal2',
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
  outcome record;
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);

  begin
    select * into strict outcome
    from public.control_prepare_initial_owner_access(
      current_setting('avenix_test.p4_target_property_id')::uuid,
      'owner-b-680@example.invalid',
      '68000000-0000-4000-8000-000000000402'
    );
    perform set_config('avenix_test.b_status', outcome.request_status, true);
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
update public.avenix_generic_property_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), '')
where phase_key = 'owner_different_email';
commit;

-- Phase 5: same email, different request IDs.
set application_name = 'avenix-property-race-b-p5';
select pg_catalog.pg_advisory_lock(680105);
select pg_catalog.pg_advisory_unlock(680105);
select a_property_id as target_property_id
from public.avenix_generic_property_race_evidence
where phase_key = 'same_request_conflict'
\gset p5_
select set_config(
  'avenix_test.p5_target_property_id',
  :'p5_target_property_id',
  false
);

begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id', 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $phase_5$
declare
  started_at timestamptz := clock_timestamp();
  outcome record;
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);

  begin
    select * into strict outcome
    from public.control_prepare_initial_owner_access(
      current_setting('avenix_test.p5_target_property_id')::uuid,
      'owner-same-680@example.invalid',
      '68000000-0000-4000-8000-000000000502'
    );
    perform set_config('avenix_test.b_status', outcome.request_status, true);
  exception when others then
    perform set_config('avenix_test.b_sqlstate', sqlstate, true);
  end;

  perform set_config(
    'avenix_test.b_elapsed_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$phase_5$;

reset role;
update public.avenix_generic_property_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), '')
where phase_key = 'owner_same_email';
commit;

-- Phase 6: attempt the 26th rolling-window property.
set application_name = 'avenix-property-race-b-p6';
select pg_catalog.pg_advisory_lock(680106);
select pg_catalog.pg_advisory_unlock(680106);
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id', 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp', 'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

do $phase_6$
declare
  started_at timestamptz := clock_timestamp();
  outcome record;
begin
  perform set_config('avenix_test.b_status', '', true);
  perform set_config('avenix_test.b_sqlstate', '', true);
  perform set_config('avenix_test.b_organization_id', '', true);
  perform set_config('avenix_test.b_property_id', '', true);

  begin
    select * into strict outcome
    from public.control_create_property_shell(
      'Concurrency Operator 680 26',
      'Concurrency Property 680 26',
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:68000000-0000-4001-8000-000000000026',
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
      '68000000-0000-4001-8000-000000000026'
    );
    perform set_config('avenix_test.b_status', outcome.result_status, true);
    perform set_config('avenix_test.b_organization_id', outcome.organization_id::text, true);
    perform set_config('avenix_test.b_property_id', outcome.property_id::text, true);
  exception when others then
    perform set_config('avenix_test.b_sqlstate', sqlstate, true);
  end;

  perform set_config(
    'avenix_test.b_elapsed_ms',
    (extract(epoch from (clock_timestamp() - started_at)) * 1000)::text,
    true
  );
end;
$phase_6$;

reset role;
update public.avenix_generic_property_race_evidence
set b_done = true,
    b_elapsed_ms = current_setting('avenix_test.b_elapsed_ms')::numeric,
    b_status = nullif(current_setting('avenix_test.b_status'), ''),
    b_sqlstate = nullif(current_setting('avenix_test.b_sqlstate'), ''),
    b_organization_id = nullif(current_setting('avenix_test.b_organization_id'), '')::uuid,
    b_property_id = nullif(current_setting('avenix_test.b_property_id'), '')::uuid
where phase_key = 'quota_boundary';
commit;

select 'PASS 039_generic_property_onboarding_concurrency.session-b' as result;
