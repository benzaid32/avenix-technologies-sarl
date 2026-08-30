-- Read-only catalog verification for proposals/005_finance_compliance_foundation.sql.
-- Run immediately after applying the proposal to a disposable PG17/Supabase
-- environment and before assigning any finance/compliance permissions.

begin transaction read only;
set local statement_timeout = '20s';
set local lock_timeout = '2s';
set local search_path = public, extensions, pg_catalog;

do $verify$
declare
  p_relation_name text;
  p_function_signature text;
  p_observed_count integer;
begin
  foreach p_relation_name in array array[
    'app_private.finance_tax_configurations',
    'app_private.finance_tax_charge_types',
    'app_private.finance_tax_rules',
    'app_private.finance_payment_method_versions',
    'app_private.finance_number_series',
    'app_private.finance_folios',
    'app_private.finance_charge_lines',
    'app_private.finance_charge_tax_lines',
    'app_private.finance_charge_dispositions',
    'app_private.finance_charge_voids',
    'app_private.finance_recorded_payments',
    'app_private.finance_recorded_payment_voids',
    'app_private.finance_documents',
    'app_private.finance_document_lines',
    'app_private.finance_document_line_taxes',
    'app_private.finance_command_receipts',
    'app_private.finance_business_events',
    'app_private.compliance_export_templates',
    'app_private.compliance_export_jobs',
    'app_private.compliance_export_generation_attempts',
    'app_private.compliance_export_generation_outcomes'
  ] loop
    if to_regclass(p_relation_name) is null then
      raise exception 'Missing finance/compliance relation: %', p_relation_name;
    end if;

    if not (
      select p_relation.relrowsecurity and p_relation.relforcerowsecurity
      from pg_catalog.pg_class as p_relation
      where p_relation.oid = to_regclass(p_relation_name)
    ) then
      raise exception 'Relation does not enable and force RLS: %', p_relation_name;
    end if;

    if (
      select pg_catalog.pg_get_userbyid(p_relation.relowner)
      from pg_catalog.pg_class as p_relation
      where p_relation.oid = to_regclass(p_relation_name)
    ) <> 'postgres' then
      raise exception 'Relation is not postgres-owned: %', p_relation_name;
    end if;

    if has_table_privilege('anon', p_relation_name, 'SELECT')
      or has_table_privilege('authenticated', p_relation_name, 'SELECT')
      or has_table_privilege('service_role', p_relation_name, 'SELECT')
      or has_table_privilege('anon', p_relation_name, 'INSERT')
      or has_table_privilege('authenticated', p_relation_name, 'INSERT')
      or has_table_privilege('service_role', p_relation_name, 'INSERT') then
      raise exception 'Direct application-role table privilege leaked on %', p_relation_name;
    end if;
  end loop;

  select count(*) into p_observed_count
  from pg_catalog.pg_policy as p_policy
  where p_policy.polrelid in (
    select p_relation.oid
    from pg_catalog.pg_class as p_relation
    join pg_catalog.pg_namespace as p_namespace
      on p_namespace.oid = p_relation.relnamespace
    where p_namespace.nspname = 'app_private'
      and p_relation.relname ~ '^(finance_|compliance_export_)'
  );

  if p_observed_count <> 0 then
    raise exception 'Private finance/compliance tables must remain policy-free and RPC-only';
  end if;

  foreach p_function_signature in array array[
    'public.finance_register_tax_configuration(uuid,date,text,jsonb,uuid)',
    'public.finance_register_payment_method_version(uuid,text,date,boolean,text,uuid)',
    'public.finance_register_number_series(uuid,text,text,date,bigint,text,uuid)',
    'public.compliance_register_export_template(uuid,text,text,date,text,bytea,smallint,text,uuid)',
    'public.finance_open_folio(uuid,uuid)',
    'public.finance_add_charge(uuid,date,text,integer,numeric,uuid)',
    'public.finance_void_charge(uuid,text,uuid)',
    'public.finance_record_non_card_payment(uuid,date,text,numeric,uuid)',
    'public.finance_void_recorded_payment(uuid,text,uuid)',
    'public.finance_reserve_document_number(uuid,text,date,uuid,uuid)',
    'public.finance_issue_invoice(uuid,uuid[],bigint,uuid)',
    'public.finance_issue_credit_note(uuid,uuid[],bigint,uuid)',
    'public.finance_abandon_document_number(uuid,bigint,text,uuid)',
    'public.finance_close_folio(uuid,bigint,uuid)',
    'public.finance_get_folio(uuid,uuid)',
    'public.finance_get_operational_report(uuid,date,date,uuid)',
    'public.compliance_create_export_job(uuid,date,text,bytea,smallint,integer,uuid,uuid)',
    'public.compliance_review_export_job(uuid,text,bigint,uuid)',
    'public.compliance_start_export_generation(uuid,uuid,uuid)',
    'public.compliance_complete_export_generation(uuid,uuid,text,text,text,bytea,smallint,bigint,uuid)'
  ] loop
    if to_regprocedure(p_function_signature) is null then
      raise exception 'Missing public finance/compliance RPC: %', p_function_signature;
    end if;

    if not (
      select p_procedure.prosecdef
        and pg_catalog.pg_get_userbyid(p_procedure.proowner) = 'postgres'
        and pg_catalog.array_position(
          p_procedure.proconfig,
          'search_path=""'
        ) is not null
      from pg_catalog.pg_proc as p_procedure
      where p_procedure.oid = to_regprocedure(p_function_signature)
    ) then
      raise exception 'RPC must be postgres-owned SECURITY DEFINER with empty search_path: %', p_function_signature;
    end if;

    if has_function_privilege('anon', p_function_signature, 'EXECUTE') then
      raise exception 'Anonymous/PUBLIC EXECUTE leaked on %', p_function_signature;
    end if;
  end loop;

  foreach p_function_signature in array array[
    'public.compliance_create_export_job(uuid,date,text,bytea,smallint,integer,uuid,uuid)',
    'public.compliance_start_export_generation(uuid,uuid,uuid)',
    'public.compliance_complete_export_generation(uuid,uuid,text,text,text,bytea,smallint,bigint,uuid)'
  ] loop
    if has_function_privilege('authenticated', p_function_signature, 'EXECUTE')
      or not has_function_privilege('service_role', p_function_signature, 'EXECUTE') then
      raise exception 'Snapshot/export worker RPC grant is not service-role-only: %', p_function_signature;
    end if;
  end loop;

  select count(*) into p_observed_count
  from pg_catalog.pg_proc as p_procedure
  join pg_catalog.pg_namespace as p_namespace
    on p_namespace.oid = p_procedure.pronamespace
  where p_namespace.nspname = 'public'
    and (p_procedure.proname like 'finance_%' or p_procedure.proname like 'compliance_%')
    and exists (
      select 1
      from generate_subscripts(p_procedure.proargnames, 1) as p_index
      where p_index <= p_procedure.pronargs
        and p_procedure.proargnames[p_index] !~ '^p_'
    );

  if p_observed_count <> 0 then
    raise exception 'Every public finance/compliance RPC input argument must use the p_ prefix';
  end if;

  select count(*) into p_observed_count
  from information_schema.columns as p_column
  where p_column.table_schema = 'app_private'
    and p_column.table_name in (
      'finance_charge_lines',
      'finance_charge_tax_lines',
      'finance_recorded_payments',
      'finance_documents',
      'finance_document_lines',
      'finance_document_line_taxes'
    )
    and p_column.column_name like '%\_mad' escape '\'
    and (
      p_column.data_type <> 'numeric'
      or p_column.numeric_scale <> 2
    );

  if p_observed_count <> 0 then
    raise exception 'Every stored MAD amount must be exact NUMERIC with scale 2';
  end if;

  select count(*) into p_observed_count
  from information_schema.columns as p_column
  where p_column.table_schema = 'app_private'
    and p_column.table_name in (
      'finance_recorded_payments',
      'finance_recorded_payment_voids',
      'finance_command_receipts',
      'compliance_export_generation_outcomes'
    )
    and p_column.column_name ~ '(pan|card|cvv|cvc|token|secret|account|email|phone|guest|passport|cin|refund|payload|response_body|free_text)';

  if p_observed_count <> 0 then
    raise exception 'A prohibited sensitive/payment-command field exists';
  end if;

  if exists (
    select 1
    from information_schema.columns as p_column
    where p_column.table_schema = 'app_private'
      and p_column.table_name = 'finance_command_receipts'
      and (
        p_column.data_type in ('json', 'jsonb', 'numeric')
        or p_column.column_name ~ '(hash|amount|label|description|payer|guest|invoice_text)'
      )
  ) then
    raise exception 'Finance idempotency receipts must not persist sensitive values, responses, or derived input digests';
  end if;

  select count(*) into p_observed_count
  from public.organization_role_permissions as p_permission
  where p_permission.permission_key like 'finance.%'
    or p_permission.permission_key like 'compliance.%';

  if p_observed_count <> 0 then
    raise exception 'Proposal 005 must seed no finance/compliance role permissions';
  end if;

  if exists (
    select 1
    from app_private.finance_tax_configurations
    union all select 1 from app_private.finance_payment_method_versions
    union all select 1 from app_private.finance_number_series
    union all select 1 from app_private.compliance_export_templates
  ) then
    raise exception 'Proposal 005 must seed no tax, payment, numbering, or export configuration';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_trigger as p_trigger
    where p_trigger.tgrelid = 'app_private.finance_command_receipts'::regclass
      and p_trigger.tgname = 'finance_command_receipts_prevent_update_delete'
      and not p_trigger.tgisinternal
  ) or not exists (
    select 1
    from pg_catalog.pg_trigger as p_trigger
    where p_trigger.tgrelid = 'app_private.finance_business_events'::regclass
      and p_trigger.tgname = 'finance_business_events_prevent_update_delete'
      and not p_trigger.tgisinternal
  ) then
    raise exception 'Append-only finance receipt/event guards are missing';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_trigger as p_trigger
    where p_trigger.tgrelid = 'app_private.finance_charge_dispositions'::regclass
      and p_trigger.tgname = 'finance_charge_dispositions_assert_source'
      and not p_trigger.tgisinternal
  ) or not exists (
    select 1
    from pg_catalog.pg_trigger as p_trigger
    where p_trigger.tgrelid = 'app_private.finance_charge_dispositions'::regclass
      and p_trigger.tgname = 'finance_charge_dispositions_prevent_update_delete'
      and not p_trigger.tgisinternal
  ) then
    raise exception 'The immutable charge disposition concurrency arbiter is incomplete';
  end if;

  if pg_catalog.strpos(
    pg_catalog.pg_get_functiondef(
      'public.compliance_complete_export_generation(uuid,uuid,text,text,text,bytea,smallint,bigint,uuid)'::regprocedure
    ),
    'p_job.lease_expires_at <= statement_timestamp()'
  ) = 0 then
    raise exception 'Export completion does not fail closed after lease expiry';
  end if;
end;
$verify$;

rollback;
