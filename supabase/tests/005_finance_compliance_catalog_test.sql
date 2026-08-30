-- pgTAP-compatible read-only checks for a disposable database after reviewed
-- promotion of proposals/005_finance_compliance_foundation.sql.

begin;
set local statement_timeout = '20s';
set local lock_timeout = '2s';
set local search_path = public, extensions, pg_catalog;

select plan(19);

select has_table('app_private', 'finance_tax_configurations', 'tax configuration table exists');
select has_table('app_private', 'finance_folios', 'folio table exists');
select has_table('app_private', 'finance_charge_lines', 'charge table exists');
select has_table('app_private', 'finance_charge_dispositions', 'unique charge disposition arbiter exists');
select has_table('app_private', 'finance_recorded_payments', 'recorded non-card payment table exists');
select has_table('app_private', 'finance_documents', 'financial document table exists');
select has_table('app_private', 'finance_command_receipts', 'amount-free command receipt table exists');
select has_table('app_private', 'compliance_export_templates', 'versioned export template table exists');
select has_table('app_private', 'compliance_export_jobs', 'reviewed export job table exists');
select has_table('app_private', 'compliance_export_generation_outcomes', 'export outbox outcome table exists');

select has_function('public', 'finance_add_charge', array['uuid','date','text','integer','numeric','uuid'], 'charge RPC exists');
select has_function('public', 'finance_record_non_card_payment', array['uuid','date','text','numeric','uuid'], 'non-card outcome RPC exists');
select has_function('public', 'finance_issue_invoice', array['uuid','uuid[]','bigint','uuid'], 'invoice issue RPC exists');
select has_function('public', 'finance_issue_credit_note', array['uuid','uuid[]','bigint','uuid'], 'credit-note issue RPC exists');
select has_function('public', 'compliance_review_export_job', array['uuid','text','bigint','uuid'], 'human review RPC exists');

select is(
  (
    select count(*)::bigint
    from pg_catalog.pg_class as p_relation
    join pg_catalog.pg_namespace as p_namespace
      on p_namespace.oid = p_relation.relnamespace
    where p_namespace.nspname = 'app_private'
      and p_relation.relname ~ '^(finance_|compliance_export_)'
      and p_relation.relkind = 'r'
      and p_relation.relrowsecurity
      and p_relation.relforcerowsecurity
  ),
  21::bigint,
  'all 21 private finance/compliance tables enable and force RLS'
);

select is(
  (
    select count(*)::bigint
    from pg_catalog.pg_policy as p_policy
    where p_policy.polrelid in (
      select p_relation.oid
      from pg_catalog.pg_class as p_relation
      join pg_catalog.pg_namespace as p_namespace
        on p_namespace.oid = p_relation.relnamespace
      where p_namespace.nspname = 'app_private'
        and p_relation.relname ~ '^(finance_|compliance_export_)'
    )
  ),
  0::bigint,
  'private finance/compliance tables are deny-by-default and RPC-only'
);

select is(
  (
    select count(*)::bigint
    from information_schema.columns as p_column
    where p_column.table_schema = 'app_private'
      and p_column.table_name = 'finance_command_receipts'
      and (
        p_column.data_type in ('json','jsonb','numeric')
        or p_column.column_name ~ '(hash|amount|label|description|payer|guest|invoice_text)'
      )
  ),
  0::bigint,
  'idempotency receipts persist no sensitive value, response, or derived input digest'
);

select is(
  (
    select count(*)::bigint
    from information_schema.columns as p_column
    where p_column.table_schema = 'app_private'
      and p_column.table_name in (
        'finance_recorded_payments',
        'finance_recorded_payment_voids',
        'finance_command_receipts',
        'compliance_export_generation_outcomes'
      )
      and p_column.column_name ~ '(pan|card|cvv|cvc|token|secret|account|email|phone|guest|passport|cin|refund|payload)'
  ),
  0::bigint,
  'payment and outbox records expose no card, identity, credential, refund, or payload field'
);

select is(
  (
    select count(*)::bigint
    from public.organization_role_permissions as p_permission
    where p_permission.permission_key like 'finance.%'
      or p_permission.permission_key like 'compliance.%'
  ),
  0::bigint,
  'proposal seeds no finance/compliance authority'
);

select * from finish();
rollback;
