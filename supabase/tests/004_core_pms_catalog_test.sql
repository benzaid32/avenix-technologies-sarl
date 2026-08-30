-- pgTAP-compatible, read-only final-state checks for `supabase test db --linked`.
-- Run only after the reviewed core PMS migration is present.

begin;
set local statement_timeout = '20s';
set local lock_timeout = '2s';
set local search_path = public, extensions, pg_catalog;

select plan(29);

select has_table('app_private', 'room_allocations', 'private room allocation table exists');
select has_table('app_private', 'reservation_occupants', 'private occupant table exists');
select has_table('app_private', 'unit_operational_statuses', 'private unit status table exists');
select has_table('app_private', 'pms_command_ledger', 'private idempotency ledger exists');
select has_table('app_private', 'pms_business_events', 'private business event ledger exists');

select has_function('public', 'pms_get_workspace', array['uuid', 'date', 'date'], 'workspace RPC exists');
select has_function('public', 'pms_configure_property_units', array['uuid', 'jsonb', 'uuid'], 'unit configuration RPC exists');
select has_function('public', 'pms_activate_property', array['uuid', 'text', 'text', 'uuid'], 'activation RPC exists');
select has_function('public', 'pms_get_reservation_detail', array['uuid', 'uuid'], 'audited reservation detail RPC exists');
select has_function('public', 'pms_create_reservation', array['uuid', 'uuid', 'date', 'date', 'text', 'uuid'], 'reservation create RPC exists');
select has_function('public', 'pms_update_reservation', array['uuid', 'uuid', 'date', 'date', 'bigint', 'uuid'], 'reservation update RPC exists');
select has_function('public', 'pms_transition_reservation', array['uuid', 'text', 'bigint', 'uuid'], 'reservation transition RPC exists');
select has_function('public', 'pms_set_unit_status', array['uuid', 'text', 'bigint', 'uuid'], 'unit status RPC exists');
select has_function('public', 'pms_create_unit_block', array['uuid', 'date', 'date', 'text', 'uuid'], 'unit block create RPC exists');
select has_function('public', 'pms_release_unit_block', array['uuid', 'bigint', 'uuid'], 'unit block release RPC exists');
select has_function('public', 'pms_add_occupant', array['uuid', 'text', 'text', 'boolean', 'uuid'], 'occupant add RPC exists');
select has_function('public', 'pms_update_occupant', array['uuid', 'text', 'text', 'boolean', 'bigint', 'uuid'], 'occupant update RPC exists');
select has_function('public', 'pms_remove_occupant', array['uuid', 'bigint', 'uuid'], 'occupant remove RPC exists');

select has_function('app_private', 'pms_request_hmac', array['jsonb', 'smallint'], 'versioned command HMAC helper exists');
select has_column('app_private', 'pms_command_ledger', 'request_hmac_key_version', 'command receipt stores its HMAC key version');
select has_column('app_private', 'pms_command_ledger', 'request_hmac_sha256', 'command receipt stores its HMAC-SHA-256 value');
select hasnt_column('app_private', 'pms_command_ledger', 'request_hash', 'legacy unkeyed request hash is absent');
select has_column('app_private', 'room_allocations', 'block_reason_code', 'room blocks store only a controlled reason code');
select hasnt_column('app_private', 'room_allocations', 'block_reason', 'room blocks have no free-text reason column');

select ok(
  (
    select procedure.prosrc like '%vault.decrypted_secrets%'
      and procedure.prosrc like '%decrypted_secret::text%'
      and procedure.prosrc not like '%current_setting%'
    from pg_catalog.pg_proc as procedure
    where procedure.oid = 'app_private.pms_command_hmac_key(smallint)'::regprocedure
  ),
  'command HMAC key resolves only through the versioned Vault contract'
);

select ok(
  not exists (
    select 1
    from (values
      ('public.organizations'),
      ('public.organization_onboardings'),
      ('public.properties'),
      ('public.unit_categories'),
      ('public.units')
    ) as target(relation_name)
    where has_table_privilege('service_role', target.relation_name, 'INSERT')
      or has_table_privilege('service_role', target.relation_name, 'UPDATE')
      or has_table_privilege('service_role', target.relation_name, 'DELETE')
      or has_table_privilege('service_role', target.relation_name, 'TRUNCATE')
  ),
  'service role has no direct tenant or inventory configuration DML'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_constraint as constraint_record
    where constraint_record.conrelid = 'app_private.room_allocations'::regclass
      and constraint_record.contype = 'x'
      and constraint_record.conname = 'room_allocations_no_active_overlap_excl'
      and pg_catalog.pg_get_constraintdef(constraint_record.oid) like '%occupied_dates WITH &&%'
  ),
  'one exclusion constraint protects reservation and block overlap'
);

select is(
  (
    select count(*)::bigint
    from pg_catalog.pg_class as relation
    where relation.oid in (
      'app_private.room_allocations'::regclass,
      'app_private.reservation_occupants'::regclass,
      'app_private.unit_operational_statuses'::regclass,
      'app_private.pms_command_ledger'::regclass,
      'app_private.pms_business_events'::regclass
    )
      and relation.relrowsecurity
      and relation.relforcerowsecurity
  ),
  5::bigint,
  'every private PMS table enables and forces RLS'
);

select is(
  (
    select count(*)::bigint
    from information_schema.columns as column_record
    where column_record.table_schema = 'app_private'
      and column_record.table_name in (
        'room_allocations',
        'reservation_occupants',
        'unit_operational_statuses',
        'pms_command_ledger',
        'pms_business_events'
      )
      and column_record.column_name ~ '(passport|cin|document|image|photo|nationality|birth|stdn|tax|invoice|payment|email|phone|contact)'
  ),
  0::bigint,
  'core PMS has no unapproved identity, compliance, contact, or finance columns'
);

select * from finish();
rollback;
