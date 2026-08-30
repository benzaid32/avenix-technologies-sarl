-- Read-only catalog verification for proposals/004_core_pms.sql.
-- Safe to run against a linked final-state database. It changes no data.

begin transaction read only;
set local statement_timeout = '15s';
set local lock_timeout = '2s';

do $verify$
declare
  relation_name text;
  function_signature text;
  foreign_key_expectation record;
  policy_expectation record;
  observed_count integer;
  observed_definition text;
  observed_source_columns text[];
  observed_target_columns text[];
  observed_target_relation oid;
  observed_owner_permissions text[];
  observed_receptionist_permissions text[];
  expected_input_field text;
begin
  foreach relation_name in array array[
    'app_private.room_allocations',
    'app_private.reservation_occupants',
    'app_private.unit_operational_statuses',
    'app_private.pms_command_ledger',
    'app_private.pms_business_events'
  ] loop
    if to_regclass(relation_name) is null then
      raise exception 'Missing core PMS relation: %', relation_name;
    end if;

    if not (
      select relation.relrowsecurity and relation.relforcerowsecurity
      from pg_catalog.pg_class as relation
      where relation.oid = to_regclass(relation_name)
    ) then
      raise exception 'Core PMS relation does not force RLS: %', relation_name;
    end if;

    if (
      select pg_catalog.pg_get_userbyid(relation.relowner)
      from pg_catalog.pg_class as relation
      where relation.oid = to_regclass(relation_name)
    ) <> 'postgres' then
      raise exception 'Core PMS relation is not owned by postgres: %', relation_name;
    end if;
  end loop;

  foreach function_signature in array array[
    'public.pms_get_workspace(uuid,date,date)',
    'public.pms_configure_property_units(uuid,jsonb,uuid)',
    'public.pms_activate_property(uuid,text,text,uuid)',
    'public.pms_get_reservation_detail(uuid,uuid)',
    'public.pms_create_reservation(uuid,uuid,date,date,text,uuid)',
    'public.pms_update_reservation(uuid,uuid,date,date,bigint,uuid)',
    'public.pms_transition_reservation(uuid,text,bigint,uuid)',
    'public.pms_set_unit_status(uuid,text,bigint,uuid)',
    'public.pms_create_unit_block(uuid,date,date,text,uuid)',
    'public.pms_release_unit_block(uuid,bigint,uuid)',
    'public.pms_add_occupant(uuid,text,text,boolean,uuid)',
    'public.pms_update_occupant(uuid,text,text,boolean,bigint,uuid)',
    'public.pms_remove_occupant(uuid,bigint,uuid)'
  ] loop
    if to_regprocedure(function_signature) is null then
      raise exception 'Missing public PMS RPC: %', function_signature;
    end if;

    if not (
      select procedure.prosecdef
        and pg_catalog.pg_get_userbyid(procedure.proowner) = 'postgres'
        and procedure.prorettype = 'jsonb'::regtype
        and exists (
          select 1
          from unnest(coalesce(procedure.proconfig, array[]::text[])) as setting(value)
          where setting.value in ('search_path=', 'search_path=""')
        )
      from pg_catalog.pg_proc as procedure
      where procedure.oid = to_regprocedure(function_signature)
    ) then
      raise exception 'RPC must be postgres-owned SECURITY DEFINER with empty search_path: %', function_signature;
    end if;

    -- anon includes privileges inherited from PostgreSQL PUBLIC.
    if has_function_privilege('anon', function_signature, 'EXECUTE') then
      raise exception 'Anonymous/public EXECUTE leaked on %', function_signature;
    end if;

    if not has_function_privilege('authenticated', function_signature, 'EXECUTE') then
      raise exception 'Authenticated RPC EXECUTE grant missing on %', function_signature;
    end if;

    if has_function_privilege('service_role', function_signature, 'EXECUTE') then
      raise exception 'Service-role EXECUTE leaked on authenticated PMS RPC %', function_signature;
    end if;

    if (
      select procedure.prosrc not like '%#variable_conflict error%'
      from pg_catalog.pg_proc as procedure
      where procedure.oid = to_regprocedure(function_signature)
    ) then
      raise exception 'RPC is missing #variable_conflict error: %', function_signature;
    end if;
  end loop;

  select count(*)
    into observed_count
  from pg_catalog.pg_proc as procedure
  join pg_catalog.pg_namespace as namespace
    on namespace.oid = procedure.pronamespace
  where namespace.nspname = 'public'
    and procedure.proname like 'pms\_%' escape '\'
    and procedure.prokind = 'f';

  if observed_count <> 13 then
    raise exception 'Expected exactly 13 public core PMS RPCs, found %', observed_count;
  end if;

  if to_regprocedure('app_private.pms_active_command_hmac_key_version()') is null
    or to_regprocedure('app_private.pms_command_hmac_key(smallint)') is null
    or to_regprocedure('app_private.pms_request_hmac(jsonb,smallint)') is null
    or to_regprocedure('app_private.begin_pms_command(uuid,uuid,uuid,uuid,text,jsonb)') is null
    or to_regprocedure('app_private.find_pms_command_replay(uuid,uuid,text,jsonb)') is null
    or to_regprocedure('app_private.complete_pms_command(uuid,uuid,uuid,uuid,text,smallint,bytea,jsonb)') is null
    or to_regprocedure('app_private.pms_request_hash(jsonb)') is not null then
    raise exception 'The exact versioned HMAC command-integrity helper set is missing or legacy plain hashing remains';
  end if;

  foreach function_signature in array array[
    'app_private.pms_active_command_hmac_key_version()',
    'app_private.pms_command_hmac_key(smallint)',
    'app_private.pms_request_hmac(jsonb,smallint)',
    'app_private.begin_pms_command(uuid,uuid,uuid,uuid,text,jsonb)',
    'app_private.find_pms_command_replay(uuid,uuid,text,jsonb)',
    'app_private.complete_pms_command(uuid,uuid,uuid,uuid,text,smallint,bytea,jsonb)'
  ] loop
    if has_function_privilege('anon', function_signature, 'EXECUTE')
      or has_function_privilege('authenticated', function_signature, 'EXECUTE')
      or has_function_privilege('service_role', function_signature, 'EXECUTE') then
      raise exception 'Private command-integrity helper leaked EXECUTE to an application role: %',
        function_signature;
    end if;
  end loop;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'app_private.pms_command_hmac_key(smallint)'::regprocedure;

  if observed_definition not like '%vault.decrypted_secrets%'
    or observed_definition not like '%decrypted_secret::text%'
    or observed_definition not like '%avenix-pms-command-hmac-v%'
    or observed_definition not like '%decode(encoded_secret, ''base64'')%'
    or observed_definition like '%current_setting%'
    or observed_definition like '%set_config%' then
    raise exception 'PMS command key resolver is not bound exclusively to the named versioned Vault secret';
  end if;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'app_private.pms_request_hmac(jsonb,smallint)'::regprocedure;

  if observed_definition not like '%extensions.hmac%'
    or observed_definition not like '%pms_command_hmac_key%'
    or observed_definition not like '%p_normalized_request::text%'
    or observed_definition not like '%sha256%' then
    raise exception 'PMS request comparison is not server-keyed HMAC-SHA-256 over canonical jsonb text';
  end if;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'app_private.begin_pms_command(uuid,uuid,uuid,uuid,text,jsonb)'::regprocedure;

  if observed_definition not like '%existing_hmac_key_version%'
    or observed_definition not like '%pms_active_command_hmac_key_version%'
    or observed_definition not like '%pms_request_hmac%'
    or observed_definition like '%insert into app_private.pms_command_ledger%' then
    raise exception 'Command begin does not verify old receipts by their stored key version and new requests by the active version';
  end if;

  for policy_expectation in
    select *
    from (values
      ('public.pms_configure_property_units(uuid,jsonb,uuid)', array['property_id','exact_units']::text[]),
      ('public.pms_activate_property(uuid,text,text,uuid)', array['property_id','timezone_name','confirmation_reference']::text[]),
      ('public.pms_create_reservation(uuid,uuid,date,date,text,uuid)', array['property_id','unit_id','arrival_date','departure_date','booking_kind']::text[]),
      ('public.pms_update_reservation(uuid,uuid,date,date,bigint,uuid)', array['reservation_id','unit_id','arrival_date','departure_date','expected_version']::text[]),
      ('public.pms_transition_reservation(uuid,text,bigint,uuid)', array['reservation_id','transition','expected_version']::text[]),
      ('public.pms_set_unit_status(uuid,text,bigint,uuid)', array['unit_id','operational_status','expected_version']::text[]),
      ('public.pms_create_unit_block(uuid,date,date,text,uuid)', array['unit_id','start_date','end_date','reason_code']::text[]),
      ('public.pms_release_unit_block(uuid,bigint,uuid)', array['block_id','expected_version']::text[]),
      ('public.pms_add_occupant(uuid,text,text,boolean,uuid)', array['reservation_id','given_names','family_name','is_primary']::text[]),
      ('public.pms_update_occupant(uuid,text,text,boolean,bigint,uuid)', array['occupant_id','given_names','family_name','is_primary','expected_version']::text[]),
      ('public.pms_remove_occupant(uuid,bigint,uuid)', array['occupant_id','expected_version']::text[])
    ) as expectation(function_signature, input_fields)
  loop
    select procedure.prosrc
      into strict observed_definition
    from pg_catalog.pg_proc as procedure
    where procedure.oid = to_regprocedure(policy_expectation.function_signature);

    if observed_definition not like '%normalized_request := jsonb_build_object%'
      or observed_definition not like '%''schema_version'', 1%'
      or observed_definition not like '%''command''%'
      or observed_definition not like '%begin_pms_command%'
      or observed_definition like '%pms_request_hash%' then
      raise exception 'Mutation does not build a versioned complete normalized HMAC input: %',
        policy_expectation.function_signature;
    end if;

    foreach expected_input_field in array policy_expectation.input_fields loop
      if strpos(observed_definition, quote_literal(expected_input_field)) = 0 then
        raise exception 'Normalized input for % omits %',
          policy_expectation.function_signature,
          expected_input_field;
      end if;
    end loop;
  end loop;

  if exists (
    select 1
    from information_schema.columns as column_record
    where column_record.table_schema = 'app_private'
      and column_record.table_name = 'pms_command_ledger'
      and column_record.column_name in ('request_hash', 'request_body', 'normalized_request')
  ) or not exists (
    select 1
    from information_schema.columns as column_record
    where column_record.table_schema = 'app_private'
      and column_record.table_name = 'pms_command_ledger'
      and column_record.column_name = 'request_hmac_key_version'
      and column_record.data_type = 'smallint'
  ) or not exists (
    select 1
    from information_schema.columns as column_record
    where column_record.table_schema = 'app_private'
      and column_record.table_name = 'pms_command_ledger'
      and column_record.column_name = 'request_hmac_sha256'
      and column_record.data_type = 'bytea'
  ) then
    raise exception 'Command ledger does not retain only the versioned HMAC comparison material';
  end if;

  if to_regclass('vault.decrypted_secrets') is not null
    and (
      has_table_privilege('anon', 'vault.decrypted_secrets', 'SELECT')
      or has_table_privilege('authenticated', 'vault.decrypted_secrets', 'SELECT')
      or has_table_privilege('service_role', 'vault.decrypted_secrets', 'SELECT')
    ) then
    raise exception 'An application role can read Supabase Vault decrypted secrets';
  end if;

  foreach relation_name in array array[
    'public.organizations',
    'public.organization_onboardings',
    'public.properties',
    'public.unit_categories',
    'public.units'
  ] loop
    if has_table_privilege('service_role', relation_name, 'INSERT')
      or has_table_privilege('service_role', relation_name, 'UPDATE')
      or has_table_privilege('service_role', relation_name, 'DELETE')
      or has_table_privilege('service_role', relation_name, 'TRUNCATE') then
      raise exception 'Service role retains direct tenant/inventory configuration DML on %', relation_name;
    end if;
  end loop;

  select count(*)
    into observed_count
  from pg_catalog.pg_constraint as constraint_record
  where constraint_record.conrelid = 'app_private.room_allocations'::regclass
    and constraint_record.contype = 'x'
    and constraint_record.conname = 'room_allocations_no_active_overlap_excl'
    and constraint_record.condeferrable
    and pg_catalog.pg_get_constraintdef(constraint_record.oid) like '%occupied_dates WITH &&%'
    and pg_catalog.pg_get_constraintdef(constraint_record.oid) like '%confirmed%'
    and pg_catalog.pg_get_constraintdef(constraint_record.oid) like '%checked_in%'
    and pg_catalog.pg_get_constraintdef(constraint_record.oid) like '%blocked%';

  if observed_count <> 1 then
    raise exception 'The unified active allocation exclusion constraint is missing or malformed';
  end if;

  select pg_catalog.pg_get_expr(attribute.adbin, attribute.adrelid)
    into observed_definition
  from pg_catalog.pg_attrdef as attribute
  join pg_catalog.pg_attribute as column_record
    on column_record.attrelid = attribute.adrelid
   and column_record.attnum = attribute.adnum
  where attribute.adrelid = 'app_private.room_allocations'::regclass
    and column_record.attname = 'occupied_dates';

  if observed_definition is null
    or observed_definition not like '%daterange(starts_on, ends_on, ''[)''%'
  then
    raise exception 'Allocation dates are not generated with half-open [start,end) semantics';
  end if;

  if exists (
    select 1
    from information_schema.columns as column_record
    where column_record.table_schema = 'app_private'
      and column_record.table_name = 'room_allocations'
      and column_record.column_name = 'block_reason'
  ) or not exists (
    select 1
    from information_schema.columns as column_record
    where column_record.table_schema = 'app_private'
      and column_record.table_name = 'room_allocations'
      and column_record.column_name = 'block_reason_code'
      and column_record.data_type = 'text'
  ) then
    raise exception 'Room blocks must use a controlled reason code and no free-text reason column';
  end if;

  select pg_catalog.pg_get_constraintdef(constraint_record.oid)
    into strict observed_definition
  from pg_catalog.pg_constraint as constraint_record
  where constraint_record.conrelid = 'app_private.room_allocations'::regclass
    and constraint_record.conname = 'room_allocations_shape_ck';

  if observed_definition not like '%maintenance%'
    or observed_definition not like '%deep_cleaning%'
    or observed_definition not like '%safety_inspection%'
    or observed_definition not like '%owner_use%'
    or observed_definition not like '%operational_hold%' then
    raise exception 'Room block reason-code allowlist is missing or incomplete';
  end if;

  -- Prove each tenant-composite relationship and actor invariant by its exact
  -- source columns, target relation, and target columns. Counts alone can pass
  -- while one table remains unprotected.
  for foreign_key_expectation in
    select *
    from (values
      ('app_private.room_allocations', 'room_allocations_unit_fk',
       array['organization_id','property_id','unit_id']::text[],
       'public.units', array['organization_id','property_id','id']::text[]),
      ('app_private.room_allocations', 'room_allocations_created_actor_fk',
       array['organization_id','created_by_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[]),
      ('app_private.room_allocations', 'room_allocations_updated_actor_fk',
       array['organization_id','updated_by_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[]),
      ('app_private.reservation_occupants', 'reservation_occupants_reservation_fk',
       array['organization_id','property_id','reservation_id']::text[],
       'app_private.room_allocations', array['organization_id','property_id','id']::text[]),
      ('app_private.reservation_occupants', 'reservation_occupants_created_actor_fk',
       array['organization_id','created_by_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[]),
      ('app_private.reservation_occupants', 'reservation_occupants_updated_actor_fk',
       array['organization_id','updated_by_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[]),
      ('app_private.unit_operational_statuses', 'unit_operational_statuses_unit_fk',
       array['organization_id','property_id','unit_id']::text[],
       'public.units', array['organization_id','property_id','id']::text[]),
      ('app_private.unit_operational_statuses', 'unit_operational_statuses_actor_fk',
       array['organization_id','changed_by_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[]),
      ('app_private.pms_command_ledger', 'pms_command_ledger_property_fk',
       array['organization_id','property_id']::text[],
       'public.properties', array['organization_id','id']::text[]),
      ('app_private.pms_command_ledger', 'pms_command_ledger_actor_fk',
       array['organization_id','actor_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[]),
      ('app_private.pms_business_events', 'pms_business_events_property_fk',
       array['organization_id','property_id']::text[],
       'public.properties', array['organization_id','id']::text[]),
      ('app_private.pms_business_events', 'pms_business_events_actor_fk',
       array['organization_id','actor_user_id']::text[],
       'public.organization_memberships', array['organization_id','user_id']::text[])
    ) as expectation(
      source_relation, constraint_name, source_columns,
      target_relation, target_columns
    )
  loop
    observed_source_columns := null;
    observed_target_columns := null;
    observed_target_relation := null;

    select
      constraint_record.confrelid,
      (
        select array_agg(column_record.attname order by key_column.ordinality)
        from unnest(constraint_record.conkey)
          with ordinality as key_column(attnum, ordinality)
        join pg_catalog.pg_attribute as column_record
          on column_record.attrelid = constraint_record.conrelid
         and column_record.attnum = key_column.attnum
      ),
      (
        select array_agg(column_record.attname order by key_column.ordinality)
        from unnest(constraint_record.confkey)
          with ordinality as key_column(attnum, ordinality)
        join pg_catalog.pg_attribute as column_record
          on column_record.attrelid = constraint_record.confrelid
         and column_record.attnum = key_column.attnum
      )
      into observed_target_relation,
           observed_source_columns,
           observed_target_columns
    from pg_catalog.pg_constraint as constraint_record
    where constraint_record.conrelid = to_regclass(foreign_key_expectation.source_relation)
      and constraint_record.conname = foreign_key_expectation.constraint_name
      and constraint_record.contype = 'f';

    if not found
      or observed_target_relation <> to_regclass(foreign_key_expectation.target_relation)
      or observed_source_columns is distinct from foreign_key_expectation.source_columns
      or observed_target_columns is distinct from foreign_key_expectation.target_columns then
      raise exception 'Missing or malformed tenant-composite FK %.%',
        foreign_key_expectation.source_relation,
        foreign_key_expectation.constraint_name;
    end if;
  end loop;

  select count(*)
    into observed_count
  from information_schema.columns as column_record
  where column_record.table_schema = 'app_private'
    and column_record.table_name in (
      'room_allocations',
      'reservation_occupants',
      'unit_operational_statuses',
      'pms_command_ledger',
      'pms_business_events'
    )
    and column_record.column_name ~ '(passport|cin|document|image|photo|nationality|birth|stdn|tax|invoice|payment|email|phone|contact)';

  if observed_count <> 0 then
    raise exception 'Unapproved identity/compliance/finance field exists in the core PMS schema';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_trigger as trigger_record
    where trigger_record.tgrelid = 'app_private.pms_command_ledger'::regclass
      and trigger_record.tgname = 'pms_command_ledger_prevent_update_delete'
      and trigger_record.tgfoid = 'app_private.prevent_audit_mutation()'::regprocedure
      and (trigger_record.tgtype & 2) = 2
      and (trigger_record.tgtype & 16) = 16
      and (trigger_record.tgtype & 8) = 8
      and (trigger_record.tgtype & 1) = 1
      and trigger_record.tgenabled <> 'D'
      and not trigger_record.tgisinternal
  ) or not exists (
    select 1
    from pg_catalog.pg_trigger as trigger_record
    where trigger_record.tgrelid = 'app_private.pms_command_ledger'::regclass
      and trigger_record.tgname = 'pms_command_ledger_prevent_truncate'
      and trigger_record.tgfoid = 'app_private.prevent_audit_mutation()'::regprocedure
      and (trigger_record.tgtype & 2) = 2
      and (trigger_record.tgtype & 32) = 32
      and (trigger_record.tgtype & 1) = 0
      and trigger_record.tgenabled <> 'D'
      and not trigger_record.tgisinternal
  ) or not exists (
    select 1
    from pg_catalog.pg_trigger as trigger_record
    where trigger_record.tgrelid = 'app_private.pms_business_events'::regclass
      and trigger_record.tgname = 'pms_business_events_prevent_update_delete'
      and trigger_record.tgfoid = 'app_private.prevent_audit_mutation()'::regprocedure
      and (trigger_record.tgtype & 2) = 2
      and (trigger_record.tgtype & 16) = 16
      and (trigger_record.tgtype & 8) = 8
      and (trigger_record.tgtype & 1) = 1
      and trigger_record.tgenabled <> 'D'
      and not trigger_record.tgisinternal
  ) or not exists (
    select 1
    from pg_catalog.pg_trigger as trigger_record
    where trigger_record.tgrelid = 'app_private.pms_business_events'::regclass
      and trigger_record.tgname = 'pms_business_events_prevent_truncate'
      and trigger_record.tgfoid = 'app_private.prevent_audit_mutation()'::regprocedure
      and (trigger_record.tgtype & 2) = 2
      and (trigger_record.tgtype & 32) = 32
      and (trigger_record.tgtype & 1) = 0
      and trigger_record.tgenabled <> 'D'
      and not trigger_record.tgisinternal
  ) then
    raise exception 'Immutable command/business history UPDATE, DELETE, or TRUNCATE guard is missing';
  end if;

  if has_table_privilege('authenticated', 'app_private.pms_command_ledger', 'SELECT')
    or has_table_privilege('authenticated', 'app_private.pms_command_ledger', 'INSERT')
    or has_table_privilege('authenticated', 'app_private.pms_command_ledger', 'UPDATE')
    or has_table_privilege('authenticated', 'app_private.pms_command_ledger', 'DELETE')
    or has_table_privilege('authenticated', 'app_private.pms_command_ledger', 'TRUNCATE')
    or has_table_privilege('service_role', 'app_private.pms_command_ledger', 'SELECT')
    or has_table_privilege('service_role', 'app_private.pms_command_ledger', 'INSERT')
    or has_table_privilege('service_role', 'app_private.pms_command_ledger', 'UPDATE')
    or has_table_privilege('service_role', 'app_private.pms_command_ledger', 'DELETE')
    or has_table_privilege('service_role', 'app_private.pms_command_ledger', 'TRUNCATE') then
    raise exception 'The private idempotency ledger has a direct application-role grant';
  end if;

  if has_table_privilege('authenticated', 'app_private.reservation_occupants', 'SELECT') then
    raise exception 'Broad authenticated occupant-name SELECT grant must remain absent';
  end if;

  for policy_expectation in
    select *
    from (values
      ('app_private.room_allocations', 'room_allocations_select_authorized_aal2', 'pms.workspace.read'),
      ('app_private.reservation_occupants', 'reservation_occupants_select_authorized_aal2', 'pms.occupant.read'),
      ('app_private.unit_operational_statuses', 'unit_operational_statuses_select_authorized_aal2', 'pms.workspace.read'),
      ('app_private.pms_business_events', 'pms_business_events_select_authorized_aal2', 'pms.audit.read')
    ) as expectation(relation_name, policy_name, permission_key)
  loop
    select count(*)
      into observed_count
    from pg_catalog.pg_policy as policy
    where policy.polrelid = to_regclass(policy_expectation.relation_name)
      and policy.polname = policy_expectation.policy_name
      and policy.polcmd = 'r'
      and policy.polpermissive
      and policy.polroles = array[
        (select role.oid from pg_catalog.pg_roles as role where role.rolname = 'authenticated')
      ]::oid[]
      and pg_catalog.pg_get_expr(policy.polqual, policy.polrelid) like '%aal2%'
      and pg_catalog.pg_get_expr(policy.polqual, policy.polrelid) like '%has_property_permission%'
      and pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)
        like '%' || policy_expectation.permission_key || '%';

    if observed_count <> 1 then
      raise exception 'Missing exact AAL2 permission policy %.%',
        policy_expectation.relation_name,
        policy_expectation.policy_name;
    end if;
  end loop;

  select count(*)
    into observed_count
  from pg_catalog.pg_policy as policy
  where policy.polrelid in (
    'app_private.room_allocations'::regclass,
    'app_private.reservation_occupants'::regclass,
    'app_private.unit_operational_statuses'::regclass,
    'app_private.pms_command_ledger'::regclass,
    'app_private.pms_business_events'::regclass
  );

  if observed_count <> 4 then
    raise exception 'Core PMS tables must have exactly the four reviewed read policies, found %', observed_count;
  end if;

  if exists (
    select 1
    from pg_catalog.pg_policy as policy
    where policy.polrelid = 'app_private.pms_command_ledger'::regclass
  ) then
    raise exception 'Command ledger must not expose any RLS policy to application roles';
  end if;

  select array_agg(permission.permission_key order by permission.permission_key)
    into strict observed_owner_permissions
  from public.organizations as organization
  join public.organization_roles as role
    on role.organization_id = organization.id
   and role.external_key = 'owner'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
  where organization.external_key = 'riad-tifawt';

  if observed_owner_permissions is distinct from array[
    'inventory.read',
    'membership.read',
    'membership.reception.manage',
    'organization.onboarding.read',
    'organization.read',
    'pms.audit.read',
    'pms.inventory.configure',
    'pms.occupant.manage',
    'pms.occupant.read',
    'pms.reservation.manage',
    'pms.stay.transition',
    'pms.unit_block.manage',
    'pms.unit_status.manage',
    'pms.workspace.read',
    'property.read'
  ]::text[] then
    raise exception 'Owner role permissions differ from the exact reviewed set';
  end if;

  select array_agg(permission.permission_key order by permission.permission_key)
    into strict observed_receptionist_permissions
  from public.organizations as organization
  join public.organization_roles as role
    on role.organization_id = organization.id
   and role.external_key = 'receptionist'
  join public.organization_role_permissions as permission
    on permission.organization_id = role.organization_id
   and permission.role_id = role.id
  where organization.external_key = 'riad-tifawt';

  if observed_receptionist_permissions is distinct from array[
    'inventory.read',
    'organization.onboarding.read',
    'organization.read',
    'pms.occupant.manage',
    'pms.occupant.read',
    'pms.reservation.manage',
    'pms.stay.transition',
    'pms.unit_block.manage',
    'pms.unit_status.manage',
    'pms.workspace.read',
    'property.read'
  ]::text[] then
    raise exception 'Receptionist role permissions differ from the exact reviewed set';
  end if;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'public.pms_get_workspace(uuid,date,date)'::regprocedure;

  if observed_definition ~ '(reservation_occupants|given_names|family_name)'
    or observed_definition like '%''occupants''%'
    or observed_definition like '%''block_reason''%'
    or observed_definition not like '%''block_reason_code''%' then
    raise exception 'Broad workspace RPC exposes occupant names or an occupant collection';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_proc as procedure
    where procedure.oid = 'public.pms_create_unit_block(uuid,date,date,text,uuid)'::regprocedure
      and 'p_reason_code' = any(procedure.proargnames)
      and not ('p_reason' = any(procedure.proargnames))
  ) then
    raise exception 'Room-block RPC does not expose the controlled p_reason_code argument';
  end if;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'public.pms_get_reservation_detail(uuid,uuid)'::regprocedure;

  if observed_definition not like '%given_names%'
    or observed_definition not like '%family_name%'
    or observed_definition not like '%pms.reservation.detail_read%'
    or observed_definition not like '%record_pms_business_event%'
    or observed_definition like '%complete_pms_command%'
    or observed_definition like '%begin_pms_command%' then
    raise exception 'Reservation detail RPC is not narrowly scoped and auditable';
  end if;

  select pg_catalog.pg_get_constraintdef(constraint_record.oid)
    into strict observed_definition
  from pg_catalog.pg_constraint as constraint_record
  where constraint_record.conrelid = 'app_private.pms_command_ledger'::regclass
    and constraint_record.conname = 'pms_command_ledger_response_ck';

  if observed_definition like '%given_names%'
    or observed_definition like '%family_name%'
    or observed_definition like '%block_reason%'
    or observed_definition like '%occupants%' then
    raise exception 'Command receipt constraint permits sensitive or free-text fields';
  end if;

  if observed_definition not like '%pms.inventory.configure%'
    or observed_definition not like '%configured_unit_count%'
    or observed_definition like '%display_label%'
    or observed_definition like '%external_key%'
    or observed_definition like '%units%' then
    raise exception 'Inventory configuration receipt is not the minimal immutable replay shape';
  end if;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'public.pms_update_reservation(uuid,uuid,date,date,bigint,uuid)'::regprocedure;

  if observed_definition not like '%previous_unit_id%'
    or observed_definition not like '%new_unit_id%'
    or observed_definition not like '%previous_start_date%'
    or observed_definition not like '%previous_end_date%'
    or observed_definition not like '%new_start_date%'
    or observed_definition not like '%new_end_date%' then
    raise exception 'Reservation update audit does not preserve before/after unit and dates';
  end if;

  select procedure.prosrc
    into strict observed_definition
  from pg_catalog.pg_proc as procedure
  where procedure.oid = 'public.pms_remove_occupant(uuid,bigint,uuid)'::regprocedure;

  if strpos(observed_definition, 'find_pms_command_replay') = 0
    or strpos(observed_definition, 'resolve_authorized_pms_occupant') = 0
    or strpos(observed_definition, 'find_pms_command_replay')
      > strpos(observed_definition, 'resolve_authorized_pms_occupant') then
    raise exception 'Occupant removal does not resolve exact replay before the deleted live row';
  end if;
end;
$verify$;

rollback;
