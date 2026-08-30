-- Run only after sessions 014 and 015 finish. This proves the loser waited on
-- a database lock and that exactly one valid state survived, then removes only
-- the reserved synthetic fixture. Never run this against production.
\set ON_ERROR_STOP on

begin;
set local statement_timeout = '30s';
set local lock_timeout = '5s';

do $assert$
declare
  p_charge_id uuid;
  p_document_id uuid;
begin
  if not exists (
    select 1 from public.organizations
    where id = '53000000-0000-4000-8000-000000000001'
      and external_key = 'concurrency-only-finance-tenant'
  ) then
    raise exception 'Reserved finance concurrency target identity does not match';
  end if;

  if not exists (
    select 1 from public.avenix_finance_concurrency_evidence
    where fixture_id
      and lock_wait_observed
      and invoice_rejected
  ) then
    raise exception 'The race did not prove both a database lock wait and a rejected invoice loser';
  end if;

  select p_receipt.result_entity_id into strict p_charge_id
  from app_private.finance_command_receipts as p_receipt
  where p_receipt.actor_user_id = '53000000-0000-4000-8000-000000000007'
    and p_receipt.request_id = '53100000-0000-4000-8000-000000000005';

  select p_receipt.result_entity_id into strict p_document_id
  from app_private.finance_command_receipts as p_receipt
  where p_receipt.actor_user_id = '53000000-0000-4000-8000-000000000007'
    and p_receipt.request_id = '53100000-0000-4000-8000-000000000006';

  if (
    select count(*)
    from app_private.finance_charge_voids as p_void
    where p_void.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_void.charge_line_id = p_charge_id
  ) <> 1 or exists (
    select 1
    from app_private.finance_document_lines as p_line
    where p_line.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_line.source_charge_line_id = p_charge_id
  ) or not exists (
    select 1
    from app_private.finance_documents as p_document
    where p_document.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_document.id = p_document_id
      and p_document.document_status = 'number_reserved'
      and p_document.version = 1
  ) then
    raise exception 'The serialized race did not preserve void-only financial state';
  end if;

  if (
    select count(*)
    from app_private.finance_command_receipts as p_receipt
    where p_receipt.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_receipt.request_id = '53100000-0000-4000-8000-000000000007'
      and p_receipt.command_name = 'finance.charge.void'
  ) <> 1 or exists (
    select 1
    from app_private.finance_command_receipts as p_receipt
    where p_receipt.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_receipt.request_id = '53100000-0000-4000-8000-000000000008'
  ) or (
    select count(*)
    from app_private.finance_business_events as p_event
    where p_event.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_event.request_id = '53100000-0000-4000-8000-000000000007'
      and p_event.event_type = 'finance.charge.voided'
  ) <> 1 or exists (
    select 1
    from app_private.finance_business_events as p_event
    where p_event.organization_id = '53000000-0000-4000-8000-000000000001'
      and p_event.request_id = '53100000-0000-4000-8000-000000000008'
  ) then
    raise exception 'The race emitted a duplicate or false command receipt/business event';
  end if;
end;
$assert$;

-- Exact transactional teardown. USER triggers are disabled only on the listed
-- fixture-bearing relations, and are re-enabled before any parent-row delete.
do $disable_cleanup_guards$
declare
  p_relation_name text;
begin
  foreach p_relation_name in array array[
    'app_private.audit_events',
    'app_private.finance_business_events',
    'app_private.finance_command_receipts',
    'app_private.finance_document_line_taxes',
    'app_private.finance_document_lines',
    'app_private.finance_charge_dispositions',
    'app_private.finance_documents',
    'app_private.finance_recorded_payment_voids',
    'app_private.finance_recorded_payments',
    'app_private.finance_charge_voids',
    'app_private.finance_charge_tax_lines',
    'app_private.finance_charge_lines',
    'app_private.finance_folios',
    'app_private.finance_number_series',
    'app_private.compliance_export_templates',
    'app_private.finance_tax_rules',
    'app_private.finance_tax_charge_types',
    'app_private.finance_tax_configurations'
  ] loop
    execute format('alter table %s disable trigger user', p_relation_name::regclass);
  end loop;
end;
$disable_cleanup_guards$;

delete from app_private.audit_events
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_business_events
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_command_receipts
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_document_line_taxes
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_document_lines
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_charge_dispositions
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_documents
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_recorded_payment_voids
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_recorded_payments
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_charge_voids
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_charge_tax_lines
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_charge_lines
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_folios
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_number_series
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.compliance_export_templates
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_tax_rules
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_tax_charge_types
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from app_private.finance_tax_configurations
where organization_id = '53000000-0000-4000-8000-000000000001';

do $enable_cleanup_guards$
declare
  p_relation_name text;
begin
  foreach p_relation_name in array array[
    'app_private.audit_events',
    'app_private.finance_business_events',
    'app_private.finance_command_receipts',
    'app_private.finance_document_line_taxes',
    'app_private.finance_document_lines',
    'app_private.finance_charge_dispositions',
    'app_private.finance_documents',
    'app_private.finance_recorded_payment_voids',
    'app_private.finance_recorded_payments',
    'app_private.finance_charge_voids',
    'app_private.finance_charge_tax_lines',
    'app_private.finance_charge_lines',
    'app_private.finance_folios',
    'app_private.finance_number_series',
    'app_private.compliance_export_templates',
    'app_private.finance_tax_rules',
    'app_private.finance_tax_charge_types',
    'app_private.finance_tax_configurations'
  ] loop
    execute format('alter table %s enable trigger user', p_relation_name::regclass);
  end loop;
end;
$enable_cleanup_guards$;

delete from app_private.room_allocations
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.property_assignments
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.units
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.unit_categories
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.properties
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.organization_onboardings
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.organization_role_permissions
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.organization_memberships
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.organization_roles
where organization_id = '53000000-0000-4000-8000-000000000001';
delete from public.organizations
where id = '53000000-0000-4000-8000-000000000001'
  and external_key = 'concurrency-only-finance-tenant';
delete from auth.users
where id = '53000000-0000-4000-8000-000000000007';

drop table public.avenix_finance_concurrency_evidence;

do $post_cleanup$
begin
  if exists (
    select 1 from public.organizations
    where id = '53000000-0000-4000-8000-000000000001'
  ) or exists (
    select 1 from auth.users
    where id = '53000000-0000-4000-8000-000000000007'
  ) or to_regclass('public.avenix_finance_concurrency_evidence') is not null or exists (
    select 1
    from pg_catalog.pg_trigger as p_trigger
    join pg_catalog.pg_class as p_relation on p_relation.oid = p_trigger.tgrelid
    join pg_catalog.pg_namespace as p_namespace on p_namespace.oid = p_relation.relnamespace
    where p_namespace.nspname = 'app_private'
      and p_relation.relname ~ '^(finance_|compliance_export_|audit_events)'
      and not p_trigger.tgisinternal
      and p_trigger.tgenabled = 'D'
  ) then
    raise exception 'Finance concurrency cleanup was incomplete or left a guard disabled';
  end if;
end;
$post_cleanup$;

commit;
