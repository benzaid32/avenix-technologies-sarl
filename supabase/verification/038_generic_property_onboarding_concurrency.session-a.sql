-- Two-session winner/lock-holder. Start with 039 on the same disposable DB.

\set ON_ERROR_STOP on
\set owner_id '68000000-0000-4000-8000-000000000001'

set application_name = 'avenix-property-race-a';
set statement_timeout = '60s';
set lock_timeout = '20s';

select pg_catalog.pg_advisory_lock(gate_id)
from unnest(array[680101,680102,680103,680104,680105,680106]::bigint[])
  as gate(gate_id);

update public.avenix_generic_property_race_evidence
set session_a_ready = true,
    session_a_pid = pg_catalog.pg_backend_pid();

-- Phase 1: same normalized property, different request identifiers.
begin;
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', :'owner_id',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object(
      'method', 'totp',
      'timestamp', extract(epoch from statement_timestamp())
    ))
  )::text,
  true
);
set local role authenticated;

select *
from public.control_create_property_shell(
  'Concurrency Operator Alpha',
  'Concurrency Property Alpha',
  'Ouarzazate',
  'Africa/Casablanca',
  'operator-intake:68000000-0000-4000-8000-000000000101',
  (statement_timestamp() at time zone 'Africa/Casablanca')::date,
  '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
  '68000000-0000-4000-8000-000000000101'
)
\gset p1_

reset role;
update public.avenix_generic_property_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid(),
    a_request_id = :'p1_request_id'::uuid,
    a_status = :'p1_result_status',
    a_organization_id = :'p1_organization_id'::uuid,
    a_property_id = :'p1_property_id'::uuid
where phase_key = 'normalized_duplicate';

select pg_catalog.pg_advisory_unlock(680101);
select app_private.wait_for_generic_property_race_lock(
  pg_catalog.pg_backend_pid(),
  'avenix-property-race-b-p1'
);
update public.avenix_generic_property_race_evidence
set b_wait_observed = true
where phase_key = 'normalized_duplicate';
select pg_catalog.pg_sleep(2);
commit;
select app_private.wait_for_generic_property_race_phase('normalized_duplicate');

-- Phase 2: same request and same input must return the committed result.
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

select *
from public.control_create_property_shell(
  'Concurrency Operator Beta',
  'Concurrency Property Beta',
  'Ouarzazate',
  'Africa/Casablanca',
  'operator-intake:68000000-0000-4000-8000-000000000201',
  (statement_timestamp() at time zone 'Africa/Casablanca')::date,
  '[{"external_key":"category-001","display_name":"Room","declared_unit_count":2}]'::jsonb,
  '68000000-0000-4000-8000-000000000201'
)
\gset p2_

reset role;
update public.avenix_generic_property_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid(),
    a_request_id = :'p2_request_id'::uuid,
    a_status = :'p2_result_status',
    a_organization_id = :'p2_organization_id'::uuid,
    a_property_id = :'p2_property_id'::uuid
where phase_key = 'same_request_replay';

select pg_catalog.pg_advisory_unlock(680102);
select app_private.wait_for_generic_property_race_lock(
  pg_catalog.pg_backend_pid(),
  'avenix-property-race-b-p2'
);
update public.avenix_generic_property_race_evidence
set b_wait_observed = true
where phase_key = 'same_request_replay';
select pg_catalog.pg_sleep(2);
commit;
select app_private.wait_for_generic_property_race_phase('same_request_replay');

-- Phase 3: same request with conflicting input must fail after serialization.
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

select *
from public.control_create_property_shell(
  'Concurrency Operator Gamma',
  'Concurrency Property Gamma',
  'Ouarzazate',
  'Africa/Casablanca',
  'operator-intake:68000000-0000-4000-8000-000000000301',
  (statement_timestamp() at time zone 'Africa/Casablanca')::date,
  '[{"external_key":"category-001","display_name":"Suite","declared_unit_count":1}]'::jsonb,
  '68000000-0000-4000-8000-000000000301'
)
\gset p3_

reset role;
update public.avenix_generic_property_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid(),
    a_request_id = :'p3_request_id'::uuid,
    a_status = :'p3_result_status',
    a_organization_id = :'p3_organization_id'::uuid,
    a_property_id = :'p3_property_id'::uuid
where phase_key = 'same_request_conflict';

select pg_catalog.pg_advisory_unlock(680103);
select app_private.wait_for_generic_property_race_lock(
  pg_catalog.pg_backend_pid(),
  'avenix-property-race-b-p3'
);
update public.avenix_generic_property_race_evidence
set b_wait_observed = true
where phase_key = 'same_request_conflict';
select pg_catalog.pg_sleep(2);
commit;
select app_private.wait_for_generic_property_race_phase('same_request_conflict');

-- Phase 4: different emails competing for the same property's owner slot.
select a_property_id as target_property_id,
       a_organization_id as target_organization_id
from public.avenix_generic_property_race_evidence
where phase_key = 'same_request_replay'
\gset p4_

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

select *
from public.control_prepare_initial_owner_access(
  :'p4_target_property_id'::uuid,
  'owner-a-680@example.invalid',
  '68000000-0000-4000-8000-000000000401'
)
\gset p4_

reset role;
update public.avenix_generic_property_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid(),
    a_request_id = :'p4_request_id'::uuid,
    a_status = :'p4_request_status',
    a_organization_id = :'p4_target_organization_id'::uuid,
    a_property_id = :'p4_target_property_id'::uuid
where phase_key = 'owner_different_email';

select pg_catalog.pg_advisory_unlock(680104);
select app_private.wait_for_generic_property_race_lock(
  pg_catalog.pg_backend_pid(),
  'avenix-property-race-b-p4'
);
update public.avenix_generic_property_race_evidence
set b_wait_observed = true
where phase_key = 'owner_different_email';
select pg_catalog.pg_sleep(2);
commit;
select app_private.wait_for_generic_property_race_phase('owner_different_email');

-- Phase 5: same email, different request IDs must never leak raw 23505.
select a_property_id as target_property_id,
       a_organization_id as target_organization_id
from public.avenix_generic_property_race_evidence
where phase_key = 'same_request_conflict'
\gset p5_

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

select *
from public.control_prepare_initial_owner_access(
  :'p5_target_property_id'::uuid,
  'owner-same-680@example.invalid',
  '68000000-0000-4000-8000-000000000501'
)
\gset p5_

reset role;
update public.avenix_generic_property_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid(),
    a_request_id = :'p5_request_id'::uuid,
    a_status = :'p5_request_status',
    a_organization_id = :'p5_target_organization_id'::uuid,
    a_property_id = :'p5_target_property_id'::uuid
where phase_key = 'owner_same_email';

select pg_catalog.pg_advisory_unlock(680105);
select app_private.wait_for_generic_property_race_lock(
  pg_catalog.pg_backend_pid(),
  'avenix-property-race-b-p5'
);
update public.avenix_generic_property_race_evidence
set b_wait_observed = true
where phase_key = 'owner_same_email';
select pg_catalog.pg_sleep(2);
commit;
select app_private.wait_for_generic_property_race_phase('owner_same_email');

-- Phase 6: commit 24 receipts, then race the 25th against the 26th.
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

do $seed_to_twenty_four$
declare
  property_number integer;
begin
  for property_number in 4..24 loop
    perform public.control_create_property_shell(
      'Concurrency Operator 680 ' || property_number::text,
      'Concurrency Property 680 ' || property_number::text,
      'Ouarzazate',
      'Africa/Casablanca',
      'operator-intake:68000000-0000-4001-8000-' ||
        lpad(property_number::text, 12, '0'),
      (statement_timestamp() at time zone 'Africa/Casablanca')::date,
      '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
      (
        '68000000-0000-4001-8000-' ||
        lpad(property_number::text, 12, '0')
      )::uuid
    );
  end loop;
end;
$seed_to_twenty_four$;

reset role;
commit;

do $assert_twenty_four$
begin
  if (select count(*)
      from app_private.control_property_create_receipts
      where actor_user_id = '68000000-0000-4000-8000-000000000001'::uuid
        and occurred_at >= statement_timestamp() - interval '24 hours') <> 24 then
    raise exception 'Quota race did not reach the required twenty-four-receipt boundary';
  end if;
end;
$assert_twenty_four$;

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

select *
from public.control_create_property_shell(
  'Concurrency Operator 680 25',
  'Concurrency Property 680 25',
  'Ouarzazate',
  'Africa/Casablanca',
  'operator-intake:68000000-0000-4001-8000-000000000025',
  (statement_timestamp() at time zone 'Africa/Casablanca')::date,
  '[{"external_key":"category-001","display_name":"Room","declared_unit_count":1}]'::jsonb,
  '68000000-0000-4001-8000-000000000025'
)
\gset p6_

reset role;
update public.avenix_generic_property_race_evidence
set session_a_pid = pg_catalog.pg_backend_pid(),
    a_request_id = :'p6_request_id'::uuid,
    a_status = :'p6_result_status',
    a_organization_id = :'p6_organization_id'::uuid,
    a_property_id = :'p6_property_id'::uuid
where phase_key = 'quota_boundary';

select pg_catalog.pg_advisory_unlock(680106);
select app_private.wait_for_generic_property_race_lock(
  pg_catalog.pg_backend_pid(),
  'avenix-property-race-b-p6'
);
update public.avenix_generic_property_race_evidence
set b_wait_observed = true
where phase_key = 'quota_boundary';
select pg_catalog.pg_sleep(2);
commit;
select app_private.wait_for_generic_property_race_phase('quota_boundary');

select 'PASS 038_generic_property_onboarding_concurrency.session-a' as result;
