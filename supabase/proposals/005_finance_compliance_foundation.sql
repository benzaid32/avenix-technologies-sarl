-- LOCAL PROPOSAL ONLY. Do not apply directly to any Supabase project.
-- Depends on ordered migrations 20260820000001_initial_tenancy.sql and
-- 20260820000002_access_control.sql plus reviewed proposal 004_core_pms.sql.
--
-- This is a fail-closed financial/compliance foundation. It seeds no tax
-- rates, charge types, payment methods, numbering series, export templates,
-- permissions, folios, financial documents, or operational records. It does
-- not store or process card data, initiate transfers, submit to a government
-- portal, or assert that a generated artifact is legally compliant.
--
-- All money is Moroccan dirham represented as exact NUMERIC(...,2). A later
-- accountant/counsel-approved configuration is required before a charge,
-- recorded non-card payment, invoice, credit note, or export job can exist.
--
-- Rollback: this proposal is one transaction. After financial records exist,
-- reversal requires a separately reviewed forward migration and evidence-
-- preserving export; never delete or rewrite financial/compliance history.
--
-- Canonical financial lock order (mandatory for every folio mutation):
-- 1. the command's actor/request advisory key;
-- 2. the owning finance_folios row;
-- 3. immutable source rows (charge, recorded-payment, or document-line rows)
--    in ascending UUID order when more than one can be selected;
-- 4. mutable finance_documents rows in ascending UUID order;
-- 5. the selected finance_number_series row.
-- A function may omit levels it does not use, but may never acquire them in a
-- different order. In particular, invoice issue and charge void both lock the
-- folio and source charge before checking either side of their invariant.

begin;

do $preflight$
declare
  p_required_relation text;
  p_required_function text;
  p_migration_role_bypasses_rls boolean;
begin
  if current_user <> 'postgres' then
    raise exception 'Finance/compliance proposal must run as the Supabase postgres migration owner';
  end if;

  select p_role.rolbypassrls
    into strict p_migration_role_bypasses_rls
  from pg_catalog.pg_roles as p_role
  where p_role.rolname = current_user;

  if not p_migration_role_bypasses_rls then
    raise exception 'The migration owner must retain BYPASSRLS for forced-RLS command functions';
  end if;

  foreach p_required_relation in array array[
    'public.organizations',
    'public.properties',
    'public.organization_roles',
    'public.organization_role_permissions',
    'public.organization_memberships',
    'public.property_assignments',
    'app_private.audit_events',
    'app_private.room_allocations',
    'app_private.pms_business_events'
  ] loop
    if to_regclass(p_required_relation) is null then
      raise exception 'Required relation % is missing; review and apply prerequisites first', p_required_relation;
    end if;
  end loop;

  foreach p_required_function in array array[
    'app_private.set_updated_at()',
    'app_private.prevent_audit_mutation()',
    'app_private.prevent_identity_reparenting()'
  ] loop
    if to_regprocedure(p_required_function) is null then
      raise exception 'Required function % is missing; review and apply prerequisites first', p_required_function;
    end if;
  end loop;

  if exists (
    select 1
    from pg_catalog.pg_class as p_relation
    join pg_catalog.pg_namespace as p_namespace
      on p_namespace.oid = p_relation.relnamespace
    where p_namespace.nspname = 'app_private'
      and p_relation.relname ~ '^(finance_|compliance_export_)'
  ) or exists (
    select 1
    from pg_catalog.pg_proc as p_procedure
    join pg_catalog.pg_namespace as p_namespace
      on p_namespace.oid = p_procedure.pronamespace
    where p_namespace.nspname = 'public'
      and (
        p_procedure.proname like 'finance_%'
        or p_procedure.proname like 'compliance_%'
      )
  ) then
    raise exception 'A finance/compliance object already exists; stop and reconcile migration history';
  end if;
end;
$preflight$;

set local search_path = '';

-- An approved configuration is immutable and becomes effective on one
-- property business date. The most recent effective_from not after a charge
-- service date is selected. Existing charge snapshots never change when a
-- later configuration is approved.
create table app_private.finance_tax_configurations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  version bigint not null,
  effective_from date not null,
  authority_reference_code text not null,
  approved_by_user_id uuid not null,
  approved_at timestamptz not null default statement_timestamp(),

  constraint finance_tax_configurations_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint finance_tax_configurations_actor_fk
    foreign key (organization_id, approved_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_tax_configurations_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_tax_configurations_version_uq
    unique (organization_id, property_id, version),
  constraint finance_tax_configurations_effective_from_uq
    unique (organization_id, property_id, effective_from),
  constraint finance_tax_configurations_version_ck
    check (version > 0),
  constraint finance_tax_configurations_authority_code_ck
    check (
      char_length(authority_reference_code) between 3 and 120
      and authority_reference_code ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]*$'
    )
);

comment on table app_private.finance_tax_configurations is
  'Immutable, property-effective tax-matrix approval header. A row is configuration evidence, not a legal or tax conclusion.';

create table app_private.finance_tax_charge_types (
  organization_id uuid not null,
  property_id uuid not null,
  tax_configuration_id uuid not null,
  charge_key text not null,
  display_label text not null,
  sort_order integer not null default 0,

  constraint finance_tax_charge_types_pk
    primary key (organization_id, property_id, tax_configuration_id, charge_key),
  constraint finance_tax_charge_types_configuration_fk
    foreign key (organization_id, property_id, tax_configuration_id)
    references app_private.finance_tax_configurations (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_tax_charge_types_charge_key_ck
    check (charge_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  constraint finance_tax_charge_types_display_label_ck
    check (
      char_length(btrim(display_label)) between 1 and 120
      and display_label !~ '[[:cntrl:]]'
    ),
  constraint finance_tax_charge_types_sort_order_ck
    check (sort_order between 0 and 10000)
);

comment on table app_private.finance_tax_charge_types is
  'Version-contained charge vocabulary. Labels are snapshotted onto charge lines; do not put guest or payment data in labels.';

create table app_private.finance_tax_rules (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  tax_configuration_id uuid not null,
  charge_key text not null,
  rule_key text not null,
  display_label text not null,
  calculation_kind text not null,
  rate_percent numeric(9,6),
  fixed_amount_mad numeric(19,2),
  sort_order integer not null default 0,

  constraint finance_tax_rules_charge_type_fk
    foreign key (
      organization_id,
      property_id,
      tax_configuration_id,
      charge_key
    ) references app_private.finance_tax_charge_types (
      organization_id,
      property_id,
      tax_configuration_id,
      charge_key
    ) on update restrict on delete restrict,
  constraint finance_tax_rules_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_tax_rules_rule_key_uq
    unique (organization_id, property_id, tax_configuration_id, charge_key, rule_key),
  constraint finance_tax_rules_rule_key_ck
    check (rule_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  constraint finance_tax_rules_display_label_ck
    check (
      char_length(btrim(display_label)) between 1 and 120
      and display_label !~ '[[:cntrl:]]'
    ),
  constraint finance_tax_rules_calculation_shape_ck
    check (
      (
        calculation_kind = 'percentage_of_line_net'
        and rate_percent > 0::numeric
        and rate_percent <= 100::numeric
        and fixed_amount_mad is null
      )
      or (
        calculation_kind = 'fixed_per_unit'
        and rate_percent is null
        and fixed_amount_mad > 0::numeric
        and fixed_amount_mad <= 999999999999999.99::numeric
      )
    ),
  constraint finance_tax_rules_sort_order_ck
    check (sort_order between 0 and 10000)
);

comment on table app_private.finance_tax_rules is
  'Exact numeric rule inputs inside an authority-approved version. No rule or rate is seeded by Avenix.';

-- Only outcomes observed outside Avenix can be recorded. The supported method
-- kinds deliberately exclude cards, tokens, PSP authorization, refunds, and
-- transfer initiation. Nothing is enabled until an approved version exists.
create table app_private.finance_payment_method_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  method_kind text not null,
  effective_from date not null,
  is_enabled boolean not null,
  authority_reference_code text not null,
  approved_by_user_id uuid not null,
  approved_at timestamptz not null default statement_timestamp(),

  constraint finance_payment_method_versions_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint finance_payment_method_versions_actor_fk
    foreign key (organization_id, approved_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_payment_method_versions_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_payment_method_versions_effective_uq
    unique (organization_id, property_id, method_kind, effective_from),
  constraint finance_payment_method_versions_kind_ck
    check (method_kind in (
      'cash_recorded',
      'bank_transfer_recorded',
      'external_non_card_recorded'
    )),
  constraint finance_payment_method_versions_authority_code_ck
    check (
      char_length(authority_reference_code) between 3 and 120
      and authority_reference_code ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]*$'
    )
);

comment on table app_private.finance_payment_method_versions is
  'Immutable effective-dated permission to record an already-observed non-card outcome. It is not payment processing.';

create table app_private.finance_number_series (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  document_kind text not null,
  series_key text not null,
  effective_from date not null,
  next_sequence bigint not null,
  authority_reference_code text not null,
  approved_by_user_id uuid not null,
  approved_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),

  constraint finance_number_series_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint finance_number_series_actor_fk
    foreign key (organization_id, approved_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_number_series_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_number_series_kind_identity_uq
    unique (organization_id, property_id, id, document_kind),
  constraint finance_number_series_key_uq
    unique (organization_id, property_id, series_key),
  constraint finance_number_series_effective_uq
    unique (organization_id, property_id, document_kind, effective_from),
  constraint finance_number_series_document_kind_ck
    check (document_kind in ('invoice', 'credit_note')),
  constraint finance_number_series_series_key_ck
    check (series_key ~ '^[a-z][a-z0-9_-]{1,63}$'),
  constraint finance_number_series_next_sequence_ck
    check (next_sequence between 1 and 9223372036854775806),
  constraint finance_number_series_authority_code_ck
    check (
      char_length(authority_reference_code) between 3 and 120
      and authority_reference_code ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]*$'
    )
);

comment on table app_private.finance_number_series is
  'Controlled monotonic number reservation state. Formatting and legal sufficiency belong to a separately approved template.';

create table app_private.finance_folios (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  reservation_id uuid not null,
  folio_status text not null default 'open',
  opened_by_user_id uuid not null,
  opened_at timestamptz not null default statement_timestamp(),
  closed_by_user_id uuid,
  closed_at timestamptz,
  version bigint not null default 1,

  constraint finance_folios_reservation_fk
    foreign key (organization_id, property_id, reservation_id)
    references app_private.room_allocations (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_folios_open_actor_fk
    foreign key (organization_id, opened_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_folios_close_actor_fk
    foreign key (organization_id, closed_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_folios_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_folios_reservation_uq
    unique (organization_id, property_id, reservation_id),
  constraint finance_folios_status_ck
    check (folio_status in ('open', 'closed')),
  constraint finance_folios_close_shape_ck
    check (
      (folio_status = 'open' and closed_by_user_id is null and closed_at is null)
      or
      (folio_status = 'closed' and closed_by_user_id is not null and closed_at is not null)
    ),
  constraint finance_folios_version_ck
    check (version > 0)
);

comment on table app_private.finance_folios is
  'One tenant-scoped operational folio per reservation. It contains no guest identity, contact, card, or legal-document data.';

create table app_private.finance_charge_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  folio_id uuid not null,
  tax_configuration_id uuid not null,
  service_date date not null,
  charge_key text not null,
  charge_label_snapshot text not null,
  quantity integer not null,
  unit_amount_mad numeric(19,2) not null,
  net_amount_mad numeric(19,2) generated always as (
    quantity::numeric * unit_amount_mad
  ) stored,
  created_by_user_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),

  constraint finance_charge_lines_folio_fk
    foreign key (organization_id, property_id, folio_id)
    references app_private.finance_folios (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_charge_lines_charge_type_fk
    foreign key (
      organization_id,
      property_id,
      tax_configuration_id,
      charge_key
    ) references app_private.finance_tax_charge_types (
      organization_id,
      property_id,
      tax_configuration_id,
      charge_key
    ) on update restrict on delete restrict,
  constraint finance_charge_lines_actor_fk
    foreign key (organization_id, created_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_charge_lines_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_charge_lines_label_ck
    check (
      char_length(btrim(charge_label_snapshot)) between 1 and 120
      and charge_label_snapshot !~ '[[:cntrl:]]'
    ),
  constraint finance_charge_lines_quantity_ck
    check (quantity between 1 and 10000),
  constraint finance_charge_lines_unit_amount_ck
    check (
      unit_amount_mad > 0::numeric
      and unit_amount_mad <= 99999999999.99::numeric
    ),
  constraint finance_charge_lines_net_amount_ck
    check (
      net_amount_mad > 0::numeric
      and net_amount_mad <= 999999999999999.99::numeric
    )
);

comment on table app_private.finance_charge_lines is
  'Immutable exact-MAD charge snapshot. Corrections use a separate void record; the source row is never edited or deleted.';

create table app_private.finance_charge_tax_lines (
  organization_id uuid not null,
  property_id uuid not null,
  charge_line_id uuid not null,
  tax_rule_id uuid not null,
  rule_key_snapshot text not null,
  rule_label_snapshot text not null,
  calculation_kind_snapshot text not null,
  rate_percent_snapshot numeric(9,6),
  fixed_amount_mad_snapshot numeric(19,2),
  taxable_base_mad numeric(19,2) not null,
  tax_amount_mad numeric(19,2) not null,

  constraint finance_charge_tax_lines_pk
    primary key (organization_id, property_id, charge_line_id, tax_rule_id),
  constraint finance_charge_tax_lines_charge_fk
    foreign key (organization_id, property_id, charge_line_id)
    references app_private.finance_charge_lines (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_charge_tax_lines_rule_fk
    foreign key (organization_id, property_id, tax_rule_id)
    references app_private.finance_tax_rules (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_charge_tax_lines_shape_ck
    check (
      taxable_base_mad > 0::numeric
      and taxable_base_mad <= 999999999999999.99::numeric
      and tax_amount_mad >= 0::numeric
      and tax_amount_mad <= 999999999999999.99::numeric
      and (
        (
          calculation_kind_snapshot = 'percentage_of_line_net'
          and rate_percent_snapshot > 0::numeric
          and rate_percent_snapshot <= 100::numeric
          and fixed_amount_mad_snapshot is null
        )
        or (
          calculation_kind_snapshot = 'fixed_per_unit'
          and rate_percent_snapshot is null
          and fixed_amount_mad_snapshot > 0::numeric
        )
      )
    )
);

comment on table app_private.finance_charge_tax_lines is
  'Immutable per-charge calculation snapshot. Values are copied from the effective approved configuration and never recomputed historically.';

create table app_private.finance_charge_voids (
  organization_id uuid not null,
  property_id uuid not null,
  charge_line_id uuid not null,
  reason_code text not null,
  voided_by_user_id uuid not null,
  request_id uuid not null,
  voided_at timestamptz not null default statement_timestamp(),

  constraint finance_charge_voids_pk
    primary key (organization_id, property_id, charge_line_id),
  constraint finance_charge_voids_charge_fk
    foreign key (organization_id, property_id, charge_line_id)
    references app_private.finance_charge_lines (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_charge_voids_actor_fk
    foreign key (organization_id, voided_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_charge_voids_request_uq
    unique (voided_by_user_id, request_id),
  constraint finance_charge_voids_reason_ck
    check (
      char_length(reason_code) between 1 and 120
      and reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    )
);

create table app_private.finance_recorded_payments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  folio_id uuid not null,
  payment_method_version_id uuid not null,
  business_date date not null,
  amount_mad numeric(19,2) not null,
  recorded_by_user_id uuid not null,
  recorded_at timestamptz not null default statement_timestamp(),

  constraint finance_recorded_payments_folio_fk
    foreign key (organization_id, property_id, folio_id)
    references app_private.finance_folios (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_recorded_payments_method_fk
    foreign key (organization_id, property_id, payment_method_version_id)
    references app_private.finance_payment_method_versions (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_recorded_payments_actor_fk
    foreign key (organization_id, recorded_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_recorded_payments_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_recorded_payments_amount_ck
    check (
      amount_mad > 0::numeric
      and amount_mad <= 999999999999999.99::numeric
    )
);

comment on table app_private.finance_recorded_payments is
  'Immutable record of an already-observed non-card payment outcome. No PAN, CVV, card token, account credential, PSP secret, transfer initiation, refund, or arbitrary external reference is stored.';

create table app_private.finance_recorded_payment_voids (
  organization_id uuid not null,
  property_id uuid not null,
  payment_id uuid not null,
  reason_code text not null,
  voided_by_user_id uuid not null,
  request_id uuid not null,
  voided_at timestamptz not null default statement_timestamp(),

  constraint finance_recorded_payment_voids_pk
    primary key (organization_id, property_id, payment_id),
  constraint finance_recorded_payment_voids_payment_fk
    foreign key (organization_id, property_id, payment_id)
    references app_private.finance_recorded_payments (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_recorded_payment_voids_actor_fk
    foreign key (organization_id, voided_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_recorded_payment_voids_request_uq
    unique (voided_by_user_id, request_id),
  constraint finance_recorded_payment_voids_reason_ck
    check (
      char_length(reason_code) between 1 and 120
      and reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
    )
);

comment on table app_private.finance_recorded_payment_voids is
  'Correction of an erroneous local record only. It does not initiate, represent, or authorize a refund.';

create table app_private.finance_documents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  folio_id uuid not null,
  document_kind text not null,
  number_series_id uuid not null,
  template_id uuid not null,
  sequence_number bigint not null,
  business_date date not null,
  original_invoice_id uuid,
  document_status text not null default 'number_reserved',
  net_total_mad numeric(19,2),
  tax_total_mad numeric(19,2),
  gross_total_mad numeric(19,2),
  reserved_by_user_id uuid not null,
  reserved_at timestamptz not null default statement_timestamp(),
  issued_by_user_id uuid,
  issued_at timestamptz,
  abandoned_by_user_id uuid,
  abandoned_at timestamptz,
  abandonment_reason_code text,
  version bigint not null default 1,

  constraint finance_documents_folio_fk
    foreign key (organization_id, property_id, folio_id)
    references app_private.finance_folios (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_documents_series_fk
    foreign key (organization_id, property_id, number_series_id, document_kind)
    references app_private.finance_number_series (
      organization_id,
      property_id,
      id,
      document_kind
    ) on update restrict on delete restrict,
  constraint finance_documents_reserver_fk
    foreign key (organization_id, reserved_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_documents_issuer_fk
    foreign key (organization_id, issued_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_documents_abandoner_fk
    foreign key (organization_id, abandoned_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_documents_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_documents_tenant_kind_identity_uq
    unique (organization_id, property_id, id, document_kind),
  constraint finance_documents_number_uq
    unique (organization_id, property_id, number_series_id, sequence_number),
  constraint finance_documents_document_kind_ck
    check (document_kind in ('invoice', 'credit_note')),
  constraint finance_documents_original_shape_ck
    check (
      (document_kind = 'invoice' and original_invoice_id is null)
      or
      (document_kind = 'credit_note' and original_invoice_id is not null)
    ),
  constraint finance_documents_status_ck
    check (document_status in ('number_reserved', 'issued', 'abandoned')),
  constraint finance_documents_sequence_ck
    check (sequence_number > 0),
  constraint finance_documents_lifecycle_shape_ck
    check (
      (
        document_status = 'number_reserved'
        and net_total_mad is null
        and tax_total_mad is null
        and gross_total_mad is null
        and issued_by_user_id is null
        and issued_at is null
        and abandoned_by_user_id is null
        and abandoned_at is null
        and abandonment_reason_code is null
      )
      or (
        document_status = 'issued'
        and net_total_mad > 0::numeric
        and tax_total_mad >= 0::numeric
        and gross_total_mad = net_total_mad + tax_total_mad
        and gross_total_mad <= 999999999999999.99::numeric
        and issued_by_user_id is not null
        and issued_at is not null
        and abandoned_by_user_id is null
        and abandoned_at is null
        and abandonment_reason_code is null
      )
      or (
        document_status = 'abandoned'
        and net_total_mad is null
        and tax_total_mad is null
        and gross_total_mad is null
        and issued_by_user_id is null
        and issued_at is null
        and abandoned_by_user_id is not null
        and abandoned_at is not null
        and char_length(abandonment_reason_code) between 1 and 120
        and abandonment_reason_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
      )
    ),
  constraint finance_documents_version_ck
    check (version > 0)
);

alter table app_private.finance_documents
  add constraint finance_documents_original_invoice_fk
  foreign key (organization_id, property_id, original_invoice_id)
  references app_private.finance_documents (
    organization_id,
    property_id,
    id
  ) on update restrict on delete restrict;

-- The self-FK carries tenant identity. A trigger below additionally enforces
-- that original_invoice_id is an issued invoice in the same folio.

comment on table app_private.finance_documents is
  'Number reservation plus immutable invoice/credit-note issuance lifecycle. A row is not proof of legal sufficiency without an approved template and human authority.';

-- One immutable disposition row is the transactional arbiter between charge
-- void and invoice issue. The composite primary key makes those outcomes
-- mutually exclusive even when one statement began before the competing
-- transaction committed and therefore still holds an older MVCC snapshot.
create table app_private.finance_charge_dispositions (
  organization_id uuid not null,
  property_id uuid not null,
  charge_line_id uuid not null,
  disposition_kind text not null,
  document_id uuid,
  claimed_by_user_id uuid not null,
  request_id uuid not null,
  claimed_at timestamptz not null default statement_timestamp(),

  constraint finance_charge_dispositions_pk
    primary key (organization_id, property_id, charge_line_id),
  constraint finance_charge_dispositions_charge_fk
    foreign key (organization_id, property_id, charge_line_id)
    references app_private.finance_charge_lines (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_charge_dispositions_document_fk
    foreign key (organization_id, property_id, document_id)
    references app_private.finance_documents (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_charge_dispositions_actor_fk
    foreign key (organization_id, claimed_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_charge_dispositions_shape_ck
    check (
      (disposition_kind = 'voided' and document_id is null)
      or (disposition_kind = 'invoiced' and document_id is not null)
    )
);

comment on table app_private.finance_charge_dispositions is
  'Immutable, tenant-scoped unique claim that makes charge void and invoice inclusion mutually exclusive under concurrency.';

create table app_private.finance_document_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  document_id uuid not null,
  line_number integer not null,
  source_charge_line_id uuid,
  credited_source_line_id uuid,
  charge_key_snapshot text not null,
  charge_label_snapshot text not null,
  quantity integer not null,
  unit_amount_mad numeric(19,2) not null,
  net_amount_mad numeric(19,2) not null,
  tax_amount_mad numeric(19,2) not null,
  gross_amount_mad numeric(19,2) not null,

  constraint finance_document_lines_document_fk
    foreign key (organization_id, property_id, document_id)
    references app_private.finance_documents (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_document_lines_source_charge_fk
    foreign key (organization_id, property_id, source_charge_line_id)
    references app_private.finance_charge_lines (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_document_lines_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint finance_document_lines_number_uq
    unique (organization_id, property_id, document_id, line_number),
  constraint finance_document_lines_source_charge_uq
    unique (organization_id, property_id, source_charge_line_id),
  constraint finance_document_lines_credited_source_uq
    unique (organization_id, property_id, credited_source_line_id),
  constraint finance_document_lines_source_shape_ck
    check (num_nonnulls(source_charge_line_id, credited_source_line_id) = 1),
  constraint finance_document_lines_key_ck
    check (charge_key_snapshot ~ '^[a-z][a-z0-9_]{1,63}$'),
  constraint finance_document_lines_label_ck
    check (
      char_length(btrim(charge_label_snapshot)) between 1 and 120
      and charge_label_snapshot !~ '[[:cntrl:]]'
    ),
  constraint finance_document_lines_amount_shape_ck
    check (
      line_number > 0
      and quantity between 1 and 10000
      and unit_amount_mad > 0::numeric
      and net_amount_mad = quantity::numeric * unit_amount_mad
      and tax_amount_mad >= 0::numeric
      and gross_amount_mad = net_amount_mad + tax_amount_mad
      and gross_amount_mad <= 999999999999999.99::numeric
    )
);

alter table app_private.finance_document_lines
  add constraint finance_document_lines_credited_source_fk
  foreign key (organization_id, property_id, credited_source_line_id)
  references app_private.finance_document_lines (organization_id, property_id, id)
  on update restrict
  on delete restrict;

comment on table app_private.finance_document_lines is
  'Immutable issued-line snapshot. Invoice lines point to one charge; credit-note lines fully reverse one invoice line, at most once.';

create table app_private.finance_document_line_taxes (
  organization_id uuid not null,
  property_id uuid not null,
  document_line_id uuid not null,
  rule_key_snapshot text not null,
  rule_label_snapshot text not null,
  calculation_kind_snapshot text not null,
  rate_percent_snapshot numeric(9,6),
  fixed_amount_mad_snapshot numeric(19,2),
  taxable_base_mad numeric(19,2) not null,
  tax_amount_mad numeric(19,2) not null,

  constraint finance_document_line_taxes_pk
    primary key (organization_id, property_id, document_line_id, rule_key_snapshot),
  constraint finance_document_line_taxes_line_fk
    foreign key (organization_id, property_id, document_line_id)
    references app_private.finance_document_lines (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint finance_document_line_taxes_rule_key_ck
    check (rule_key_snapshot ~ '^[a-z][a-z0-9_]{1,63}$'),
  constraint finance_document_line_taxes_shape_ck
    check (
      taxable_base_mad > 0::numeric
      and tax_amount_mad >= 0::numeric
      and (
        (
          calculation_kind_snapshot = 'percentage_of_line_net'
          and rate_percent_snapshot > 0::numeric
          and rate_percent_snapshot <= 100::numeric
          and fixed_amount_mad_snapshot is null
        )
        or (
          calculation_kind_snapshot = 'fixed_per_unit'
          and rate_percent_snapshot is null
          and fixed_amount_mad_snapshot > 0::numeric
        )
      )
    )
);

create table app_private.finance_command_receipts (
  organization_id uuid not null,
  property_id uuid not null,
  actor_user_id uuid not null,
  request_id uuid not null,
  command_name text not null,
  result_entity_kind text not null,
  result_entity_id uuid not null,
  completed_at timestamptz not null default statement_timestamp(),

  constraint finance_command_receipts_pk
    primary key (organization_id, actor_user_id, request_id),
  constraint finance_command_receipts_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint finance_command_receipts_actor_fk
    foreign key (organization_id, actor_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_command_receipts_actor_request_uq
    unique (actor_user_id, request_id),
  constraint finance_command_receipts_command_ck
    check (command_name ~ '^(finance|compliance)\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint finance_command_receipts_entity_kind_ck
    check (result_entity_kind in (
      'tax_configuration',
      'payment_method_version',
      'number_series',
      'folio',
      'charge',
      'charge_void',
      'recorded_payment',
      'recorded_payment_void',
      'document',
      'export_template',
      'export_job'
    ))
);

comment on table app_private.finance_command_receipts is
  'Immutable PII- and amount-free idempotency receipt. It stores only structural command identity and a result UUID; never request values, derived digests, or response bodies.';

-- A completed request UUID is authoritative for that actor/property/command.
-- Replays return only the original entity UUID. Payload equality is not
-- persisted or compared because hashing low-entropy money, labels, or export
-- inputs would create a dictionary-testable derived sensitive record. Clients
-- must use a fresh UUID for every new intent and re-read the entity separately.

create table app_private.finance_business_events (
  id bigint generated always as identity primary key,
  organization_id uuid not null,
  property_id uuid not null,
  actor_user_id uuid not null,
  event_type text not null,
  entity_kind text not null,
  entity_id uuid not null,
  related_entity_kind text,
  related_entity_id uuid,
  from_state text,
  to_state text,
  request_id uuid not null,
  occurred_at timestamptz not null default statement_timestamp(),

  constraint finance_business_events_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint finance_business_events_actor_fk
    foreign key (organization_id, actor_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint finance_business_events_event_type_ck
    check (event_type ~ '^(finance|compliance)\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint finance_business_events_entity_kind_ck
    check (entity_kind ~ '^[a-z][a-z0-9_]*$'),
  constraint finance_business_events_related_shape_ck
    check (
      (related_entity_kind is null and related_entity_id is null)
      or (
        related_entity_kind ~ '^[a-z][a-z0-9_]*$'
        and related_entity_id is not null
      )
    ),
  constraint finance_business_events_state_ck
    check (
      (from_state is null or from_state ~ '^[a-z][a-z0-9_]*$')
      and (to_state is null or to_state ~ '^[a-z][a-z0-9_]*$')
    )
);

comment on table app_private.finance_business_events is
  'Append-only, PII- and amount-minimized financial/compliance state evidence. Details live on restricted source rows, not in this event stream.';

create table app_private.compliance_export_templates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  template_key text not null,
  template_purpose text not null,
  version bigint not null,
  effective_from date not null,
  renderer_key text not null,
  definition_sha256 bytea not null,
  max_generation_attempts smallint not null,
  authority_reference_code text not null,
  approved_by_user_id uuid not null,
  approved_at timestamptz not null default statement_timestamp(),

  constraint compliance_export_templates_property_fk
    foreign key (organization_id, property_id)
    references public.properties (organization_id, id)
    on update restrict
    on delete restrict,
  constraint compliance_export_templates_actor_fk
    foreign key (organization_id, approved_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint compliance_export_templates_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint compliance_export_templates_tenant_purpose_identity_uq
    unique (organization_id, property_id, id, template_purpose),
  constraint compliance_export_templates_key_version_uq
    unique (organization_id, property_id, template_key, version),
  constraint compliance_export_templates_purpose_effective_uq
    unique (organization_id, property_id, template_purpose, effective_from),
  constraint compliance_export_templates_key_ck
    check (template_key ~ '^[a-z][a-z0-9_-]{1,63}$'),
  constraint compliance_export_templates_purpose_ck
    check (template_purpose in (
      'invoice',
      'credit_note',
      'compliance_export',
      'operational_export'
    )),
  constraint compliance_export_templates_version_ck
    check (version > 0),
  constraint compliance_export_templates_renderer_key_ck
    check (renderer_key ~ '^[a-z][a-z0-9_.:-]{2,127}$'),
  constraint compliance_export_templates_hash_ck
    check (octet_length(definition_sha256) = 32),
  constraint compliance_export_templates_attempts_ck
    check (max_generation_attempts between 1 and 20),
  constraint compliance_export_templates_authority_code_ck
    check (
      char_length(authority_reference_code) between 3 and 120
      and authority_reference_code ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]*$'
    )
);

comment on table app_private.compliance_export_templates is
  'Immutable approval metadata and digest for a separately reviewed renderer definition. No STDN, tax, legal, or government format is seeded.';

alter table app_private.finance_documents
  add constraint finance_documents_template_fk
  foreign key (organization_id, property_id, template_id, document_kind)
  references app_private.compliance_export_templates (
    organization_id,
    property_id,
    id,
    template_purpose
  ) on update restrict on delete restrict;

create table app_private.compliance_export_jobs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  template_id uuid not null,
  template_purpose text not null,
  business_date date not null,
  snapshot_object_key text not null,
  snapshot_hmac_sha256 bytea not null,
  snapshot_hmac_key_version smallint not null,
  snapshot_record_count integer not null,
  job_status text not null default 'pending_review',
  created_by_user_id uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  reviewed_by_user_id uuid,
  reviewed_at timestamptz,
  attempt_count smallint not null default 0,
  leased_by_worker_id uuid,
  lease_expires_at timestamptz,
  generated_object_key text,
  generated_hmac_sha256 bytea,
  generated_hmac_key_version smallint,
  generated_size_bytes bigint,
  generated_at timestamptz,
  version bigint not null default 1,

  constraint compliance_export_jobs_template_fk
    foreign key (organization_id, property_id, template_id)
    references app_private.compliance_export_templates (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint compliance_export_jobs_creator_fk
    foreign key (organization_id, created_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint compliance_export_jobs_reviewer_fk
    foreign key (organization_id, reviewed_by_user_id)
    references public.organization_memberships (organization_id, user_id)
    on update restrict
    on delete restrict,
  constraint compliance_export_jobs_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint compliance_export_jobs_purpose_ck
    check (template_purpose in ('compliance_export', 'operational_export')),
  constraint compliance_export_jobs_snapshot_commitment_ck
    check (
      char_length(snapshot_object_key) between 3 and 512
      and octet_length(snapshot_object_key) between 3 and 512
      and snapshot_object_key ~ '^[A-Za-z0-9][A-Za-z0-9._/-]*$'
      and snapshot_object_key !~ '[[:space:]]'
      and snapshot_object_key !~ '(^|/)\.\.?(/|$)'
      and snapshot_object_key !~ '//'
      and octet_length(snapshot_hmac_sha256) = 32
      and snapshot_hmac_key_version > 0
    ),
  constraint compliance_export_jobs_record_count_ck
    check (snapshot_record_count between 0 and 1000000),
  constraint compliance_export_jobs_status_ck
    check (job_status in (
      'pending_review',
      'queued',
      'processing',
      'generated',
      'dead_letter',
      'superseded'
    )),
  constraint compliance_export_jobs_attempt_count_ck
    check (attempt_count between 0 and 20),
  constraint compliance_export_jobs_version_ck
    check (version > 0),
  constraint compliance_export_jobs_state_shape_ck
    check (
      (
        job_status = 'pending_review'
        and reviewed_by_user_id is null
        and reviewed_at is null
        and attempt_count = 0
        and leased_by_worker_id is null
        and lease_expires_at is null
        and generated_object_key is null
        and generated_hmac_sha256 is null
        and generated_hmac_key_version is null
        and generated_size_bytes is null
        and generated_at is null
      )
      or (
        job_status in ('queued', 'dead_letter', 'superseded')
        and reviewed_by_user_id is not null
        and reviewed_at is not null
        and leased_by_worker_id is null
        and lease_expires_at is null
        and generated_object_key is null
        and generated_hmac_sha256 is null
        and generated_hmac_key_version is null
        and generated_size_bytes is null
        and generated_at is null
      )
      or (
        job_status = 'processing'
        and reviewed_by_user_id is not null
        and reviewed_at is not null
        and attempt_count > 0
        and leased_by_worker_id is not null
        and lease_expires_at is not null
        and generated_object_key is null
        and generated_hmac_sha256 is null
        and generated_hmac_key_version is null
        and generated_size_bytes is null
        and generated_at is null
      )
      or (
        job_status = 'generated'
        and reviewed_by_user_id is not null
        and reviewed_at is not null
        and attempt_count > 0
        and leased_by_worker_id is null
        and lease_expires_at is null
        and char_length(generated_object_key) between 3 and 512
        and octet_length(generated_object_key) between 3 and 512
        and generated_object_key ~ '^[A-Za-z0-9][A-Za-z0-9._/-]*$'
        and generated_object_key !~ '(^|/)\.\.?(/|$)'
        and generated_object_key !~ '//'
        and octet_length(generated_hmac_sha256) = 32
        and generated_hmac_key_version > 0
        and generated_size_bytes > 0
        and generated_at is not null
      )
    )
);

comment on table app_private.compliance_export_jobs is
  'Frozen-snapshot opaque object key plus service-attested keyed commitment, human review, and generation state. PostgreSQL does not verify the HMAC; key custody, worker verification, payload storage controls, and official submission remain external release gates.';

create table app_private.compliance_export_generation_attempts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  property_id uuid not null,
  export_job_id uuid not null,
  attempt_number smallint not null,
  worker_id uuid not null,
  request_id uuid not null,
  started_at timestamptz not null default statement_timestamp(),
  lease_expires_at timestamptz not null,

  constraint compliance_export_attempts_job_fk
    foreign key (organization_id, property_id, export_job_id)
    references app_private.compliance_export_jobs (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint compliance_export_attempts_tenant_identity_uq
    unique (organization_id, property_id, id),
  constraint compliance_export_attempts_number_uq
    unique (organization_id, property_id, export_job_id, attempt_number),
  constraint compliance_export_attempts_request_uq
    unique (worker_id, request_id),
  constraint compliance_export_attempts_number_ck
    check (attempt_number between 1 and 20),
  constraint compliance_export_attempts_lease_ck
    check (lease_expires_at > started_at)
);

create table app_private.compliance_export_generation_outcomes (
  attempt_id uuid primary key,
  organization_id uuid not null,
  property_id uuid not null,
  export_job_id uuid not null,
  worker_id uuid not null,
  request_id uuid not null,
  outcome text not null,
  error_code text,
  artifact_object_key text,
  artifact_hmac_sha256 bytea,
  artifact_hmac_key_version smallint,
  artifact_size_bytes bigint,
  completed_at timestamptz not null default statement_timestamp(),

  constraint compliance_export_outcomes_attempt_fk
    foreign key (organization_id, property_id, attempt_id)
    references app_private.compliance_export_generation_attempts (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint compliance_export_outcomes_job_fk
    foreign key (organization_id, property_id, export_job_id)
    references app_private.compliance_export_jobs (organization_id, property_id, id)
    on update restrict
    on delete restrict,
  constraint compliance_export_outcomes_request_uq
    unique (worker_id, request_id),
  constraint compliance_export_outcomes_kind_ck
    check (outcome in ('succeeded', 'retryable_failure', 'permanent_failure', 'lease_expired')),
  constraint compliance_export_outcomes_shape_ck
    check (
      (
        outcome = 'succeeded'
        and error_code is null
        and char_length(artifact_object_key) between 3 and 512
        and octet_length(artifact_object_key) between 3 and 512
        and artifact_object_key ~ '^[A-Za-z0-9][A-Za-z0-9._/-]*$'
        and octet_length(artifact_hmac_sha256) = 32
        and artifact_hmac_key_version > 0
        and artifact_size_bytes > 0
      )
      or (
        outcome in ('retryable_failure', 'permanent_failure', 'lease_expired')
        and char_length(error_code) between 1 and 120
        and error_code ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$'
        and artifact_object_key is null
        and artifact_hmac_sha256 is null
        and artifact_hmac_key_version is null
        and artifact_size_bytes is null
      )
    )
);

comment on table app_private.compliance_export_generation_outcomes is
  'Append-only bounded-worker outcome metadata. It records no artifact payload, guest data, free-text error, portal credential, or submission claim.';

create index finance_tax_configurations_effective_idx
  on app_private.finance_tax_configurations (
    organization_id, property_id, effective_from desc, version desc
  );

create index finance_payment_methods_effective_idx
  on app_private.finance_payment_method_versions (
    organization_id, property_id, method_kind, effective_from desc
  );

create index finance_number_series_effective_idx
  on app_private.finance_number_series (
    organization_id, property_id, document_kind, effective_from desc
  );

create index finance_charge_lines_folio_idx
  on app_private.finance_charge_lines (
    organization_id, property_id, folio_id, service_date, created_at, id
  );

create index finance_recorded_payments_folio_idx
  on app_private.finance_recorded_payments (
    organization_id, property_id, folio_id, business_date, recorded_at, id
  );

create index finance_documents_folio_idx
  on app_private.finance_documents (
    organization_id, property_id, folio_id, business_date, reserved_at, id
  );

create index finance_business_events_property_time_idx
  on app_private.finance_business_events (
    organization_id, property_id, occurred_at desc, id desc
  );

create index finance_business_events_entity_idx
  on app_private.finance_business_events (
    organization_id, property_id, entity_kind, entity_id, id
  );

create index compliance_export_jobs_queue_idx
  on app_private.compliance_export_jobs (
    job_status, created_at, organization_id, property_id, id
  ) where job_status in ('queued', 'processing');

create or replace function app_private.assert_finance_folio_reservation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if not exists (
    select 1
    from app_private.room_allocations as p_allocation
    where p_allocation.organization_id = new.organization_id
      and p_allocation.property_id = new.property_id
      and p_allocation.id = new.reservation_id
      and p_allocation.allocation_kind = 'reservation'
  ) then
    raise exception using
      errcode = '23514',
      message = 'A folio must belong to a same-tenant reservation allocation';
  end if;

  return new;
end;
$$;

alter function app_private.assert_finance_folio_reservation() owner to postgres;
revoke all on function app_private.assert_finance_folio_reservation()
  from public, anon, authenticated, service_role;

create trigger finance_folios_assert_reservation
before insert or update of organization_id, property_id, reservation_id
on app_private.finance_folios
for each row execute function app_private.assert_finance_folio_reservation();

create or replace function app_private.guard_finance_number_series_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if tg_op = 'DELETE' then
    raise exception using
      errcode = '55000',
      message = 'Financial numbering series cannot be deleted';
  end if;

  if to_jsonb(new) - array['next_sequence', 'updated_at']::text[]
      is distinct from
      to_jsonb(old) - array['next_sequence', 'updated_at']::text[]
    or new.next_sequence <> old.next_sequence + 1
    or new.updated_at < old.updated_at then
    raise exception using
      errcode = '55000',
      message = 'Only one-at-a-time monotonic number reservation is allowed';
  end if;

  return new;
end;
$$;

alter function app_private.guard_finance_number_series_mutation() owner to postgres;
revoke all on function app_private.guard_finance_number_series_mutation()
  from public, anon, authenticated, service_role;

create trigger finance_number_series_guard_mutation
before update or delete on app_private.finance_number_series
for each row execute function app_private.guard_finance_number_series_mutation();

create or replace function app_private.guard_finance_folio_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if tg_op = 'DELETE' then
    raise exception using errcode = '55000', message = 'Financial folios cannot be deleted';
  end if;

  if old.folio_status <> 'open'
    or new.folio_status <> 'closed'
    or new.version <> old.version + 1
    or to_jsonb(new) - array[
      'folio_status', 'closed_by_user_id', 'closed_at', 'version'
    ]::text[] is distinct from to_jsonb(old) - array[
      'folio_status', 'closed_by_user_id', 'closed_at', 'version'
    ]::text[] then
    raise exception using
      errcode = '55000',
      message = 'A folio supports only the audited open-to-closed transition';
  end if;

  return new;
end;
$$;

alter function app_private.guard_finance_folio_mutation() owner to postgres;
revoke all on function app_private.guard_finance_folio_mutation()
  from public, anon, authenticated, service_role;

create trigger finance_folios_guard_mutation
before update or delete on app_private.finance_folios
for each row execute function app_private.guard_finance_folio_mutation();

create or replace function app_private.assert_finance_document_original()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if new.document_kind = 'invoice' then
    return new;
  end if;

  if not exists (
    select 1
    from app_private.finance_documents as p_invoice
    where p_invoice.organization_id = new.organization_id
      and p_invoice.property_id = new.property_id
      and p_invoice.id = new.original_invoice_id
      and p_invoice.folio_id = new.folio_id
      and p_invoice.document_kind = 'invoice'
      and p_invoice.document_status = 'issued'
  ) then
    raise exception using
      errcode = '23514',
      message = 'A credit note must reference an issued invoice in the same folio and tenant';
  end if;

  return new;
end;
$$;

alter function app_private.assert_finance_document_original() owner to postgres;
revoke all on function app_private.assert_finance_document_original()
  from public, anon, authenticated, service_role;

create trigger finance_documents_assert_original
before insert or update of organization_id, property_id, folio_id, document_kind, original_invoice_id
on app_private.finance_documents
for each row execute function app_private.assert_finance_document_original();

create or replace function app_private.guard_finance_document_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if tg_op = 'DELETE' then
    raise exception using errcode = '55000', message = 'Financial documents cannot be deleted';
  end if;

  if old.document_status <> 'number_reserved'
    or new.document_status not in ('issued', 'abandoned')
    or new.version <> old.version + 1
    or to_jsonb(new) - array[
      'document_status',
      'net_total_mad',
      'tax_total_mad',
      'gross_total_mad',
      'issued_by_user_id',
      'issued_at',
      'abandoned_by_user_id',
      'abandoned_at',
      'abandonment_reason_code',
      'version'
    ]::text[] is distinct from to_jsonb(old) - array[
      'document_status',
      'net_total_mad',
      'tax_total_mad',
      'gross_total_mad',
      'issued_by_user_id',
      'issued_at',
      'abandoned_by_user_id',
      'abandoned_at',
      'abandonment_reason_code',
      'version'
    ]::text[] then
    raise exception using
      errcode = '55000',
      message = 'A reserved financial document can be issued or abandoned exactly once';
  end if;

  return new;
end;
$$;

alter function app_private.guard_finance_document_mutation() owner to postgres;
revoke all on function app_private.guard_finance_document_mutation()
  from public, anon, authenticated, service_role;

create trigger finance_documents_guard_mutation
before update or delete on app_private.finance_documents
for each row execute function app_private.guard_finance_document_mutation();

create or replace function app_private.assert_finance_charge_disposition()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if new.disposition_kind = 'invoiced' and not exists (
    select 1
    from app_private.finance_charge_lines as p_charge
    join app_private.finance_documents as p_document
      on p_document.organization_id = p_charge.organization_id
     and p_document.property_id = p_charge.property_id
     and p_document.folio_id = p_charge.folio_id
    where p_charge.organization_id = new.organization_id
      and p_charge.property_id = new.property_id
      and p_charge.id = new.charge_line_id
      and p_document.id = new.document_id
      and p_document.document_kind = 'invoice'
      and p_document.document_status = 'number_reserved'
  ) then
    raise exception using
      errcode = '23514',
      message = 'An invoice disposition must bind a charge to a reserved invoice in the same folio and tenant';
  end if;

  return new;
end;
$$;

alter function app_private.assert_finance_charge_disposition() owner to postgres;
revoke all on function app_private.assert_finance_charge_disposition()
  from public, anon, authenticated, service_role;

create trigger finance_charge_dispositions_assert_source
before insert on app_private.finance_charge_dispositions
for each row execute function app_private.assert_finance_charge_disposition();

create or replace function app_private.assert_finance_document_line_source()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
declare
  p_document_kind text;
  p_document_status text;
  p_folio_id uuid;
  p_original_invoice_id uuid;
begin
  select
    p_document.document_kind,
    p_document.document_status,
    p_document.folio_id,
    p_document.original_invoice_id
    into strict
      p_document_kind,
      p_document_status,
      p_folio_id,
      p_original_invoice_id
  from app_private.finance_documents as p_document
  where p_document.organization_id = new.organization_id
    and p_document.property_id = new.property_id
    and p_document.id = new.document_id;

  if p_document_status <> 'number_reserved' then
    raise exception using
      errcode = '55000',
      message = 'Lines can be appended only while a document number is reserved';
  end if;

  if p_document_kind = 'invoice' then
    if new.source_charge_line_id is null
      or new.credited_source_line_id is not null
      or not exists (
        select 1
        from app_private.finance_charge_lines as p_charge
        where p_charge.organization_id = new.organization_id
          and p_charge.property_id = new.property_id
          and p_charge.id = new.source_charge_line_id
          and p_charge.folio_id = p_folio_id
          and not exists (
            select 1
            from app_private.finance_charge_voids as p_void
            where p_void.organization_id = p_charge.organization_id
              and p_void.property_id = p_charge.property_id
              and p_void.charge_line_id = p_charge.id
          )
      )
      or not exists (
        select 1
        from app_private.finance_charge_dispositions as p_disposition
        where p_disposition.organization_id = new.organization_id
          and p_disposition.property_id = new.property_id
          and p_disposition.charge_line_id = new.source_charge_line_id
          and p_disposition.disposition_kind = 'invoiced'
          and p_disposition.document_id = new.document_id
      ) then
      raise exception using
        errcode = '23514',
        message = 'An invoice line must reference one active charge in the same folio and tenant';
    end if;
  elsif new.credited_source_line_id is null
    or new.source_charge_line_id is not null
    or not exists (
      select 1
      from app_private.finance_document_lines as p_source_line
      where p_source_line.organization_id = new.organization_id
        and p_source_line.property_id = new.property_id
        and p_source_line.id = new.credited_source_line_id
        and p_source_line.document_id = p_original_invoice_id
    ) then
    raise exception using
      errcode = '23514',
      message = 'A credit-note line must fully reference one line of its original invoice';
  end if;

  return new;
end;
$$;

alter function app_private.assert_finance_document_line_source() owner to postgres;
revoke all on function app_private.assert_finance_document_line_source()
  from public, anon, authenticated, service_role;

create trigger finance_document_lines_assert_source
before insert on app_private.finance_document_lines
for each row execute function app_private.assert_finance_document_line_source();

create or replace function app_private.assert_finance_charge_void_allowed()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if not exists (
    select 1
    from app_private.finance_charge_dispositions as p_disposition
    where p_disposition.organization_id = new.organization_id
      and p_disposition.property_id = new.property_id
      and p_disposition.charge_line_id = new.charge_line_id
      and p_disposition.disposition_kind = 'voided'
      and p_disposition.document_id is null
  ) then
    raise exception using
      errcode = '23514',
      message = 'A charge void requires its matching immutable void disposition';
  end if;

  if exists (
    select 1
    from app_private.finance_document_lines as p_line
    where p_line.organization_id = new.organization_id
      and p_line.property_id = new.property_id
      and p_line.source_charge_line_id = new.charge_line_id
  ) then
    raise exception using
      errcode = '55000',
      message = 'An invoiced charge cannot be voided; use the credit-note lifecycle';
  end if;

  if not exists (
    select 1
    from app_private.finance_charge_lines as p_charge
    join app_private.finance_folios as p_folio
      on p_folio.organization_id = p_charge.organization_id
     and p_folio.property_id = p_charge.property_id
     and p_folio.id = p_charge.folio_id
    where p_charge.organization_id = new.organization_id
      and p_charge.property_id = new.property_id
      and p_charge.id = new.charge_line_id
      and p_folio.folio_status = 'open'
  ) then
    raise exception using
      errcode = '55000',
      message = 'Only a charge on an open folio can be voided';
  end if;

  return new;
end;
$$;

alter function app_private.assert_finance_charge_void_allowed() owner to postgres;
revoke all on function app_private.assert_finance_charge_void_allowed()
  from public, anon, authenticated, service_role;

create trigger finance_charge_voids_assert_allowed
before insert on app_private.finance_charge_voids
for each row execute function app_private.assert_finance_charge_void_allowed();

create or replace function app_private.assert_compliance_export_job_template()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if not exists (
    select 1
    from app_private.compliance_export_templates as p_template
    where p_template.organization_id = new.organization_id
      and p_template.property_id = new.property_id
      and p_template.id = new.template_id
      and p_template.template_purpose = new.template_purpose
      and p_template.template_purpose in ('compliance_export', 'operational_export')
      and p_template.effective_from <= new.business_date
  ) then
    raise exception using
      errcode = '23514',
      message = 'The export job requires an effective approved template in the same tenant';
  end if;

  return new;
end;
$$;

alter function app_private.assert_compliance_export_job_template() owner to postgres;
revoke all on function app_private.assert_compliance_export_job_template()
  from public, anon, authenticated, service_role;

create trigger compliance_export_jobs_assert_template
before insert on app_private.compliance_export_jobs
for each row execute function app_private.assert_compliance_export_job_template();

create or replace function app_private.guard_compliance_export_job_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
#variable_conflict error
begin
  if tg_op = 'DELETE' then
    raise exception using errcode = '55000', message = 'Compliance export jobs cannot be deleted';
  end if;

  if new.version <> old.version + 1
    or to_jsonb(new) - array[
      'job_status',
      'reviewed_by_user_id',
      'reviewed_at',
      'attempt_count',
      'leased_by_worker_id',
      'lease_expires_at',
      'generated_object_key',
      'generated_hmac_sha256',
      'generated_hmac_key_version',
      'generated_size_bytes',
      'generated_at',
      'version'
    ]::text[] is distinct from to_jsonb(old) - array[
      'job_status',
      'reviewed_by_user_id',
      'reviewed_at',
      'attempt_count',
      'leased_by_worker_id',
      'lease_expires_at',
      'generated_object_key',
      'generated_hmac_sha256',
      'generated_hmac_key_version',
      'generated_size_bytes',
      'generated_at',
      'version'
    ]::text[]
    or not (
      (old.job_status = 'pending_review' and new.job_status in ('queued', 'superseded'))
      or (old.job_status = 'queued' and new.job_status = 'processing')
      or (old.job_status = 'processing' and new.job_status in ('queued', 'generated', 'dead_letter'))
    ) then
    raise exception using
      errcode = '55000',
      message = 'The compliance export job transition is not allowed';
  end if;

  return new;
end;
$$;

alter function app_private.guard_compliance_export_job_mutation() owner to postgres;
revoke all on function app_private.guard_compliance_export_job_mutation()
  from public, anon, authenticated, service_role;

create trigger compliance_export_jobs_guard_mutation
before update or delete on app_private.compliance_export_jobs
for each row execute function app_private.guard_compliance_export_job_mutation();

-- Immutable records reject UPDATE/DELETE/TRUNCATE even for application-owned
-- definer code. Mutable lifecycle headers above have narrow transition guards.
do $immutable_triggers$
declare
  p_relation regclass;
  p_relation_name text;
begin
  foreach p_relation_name in array array[
    'app_private.finance_tax_configurations',
    'app_private.finance_tax_charge_types',
    'app_private.finance_tax_rules',
    'app_private.finance_payment_method_versions',
    'app_private.finance_charge_lines',
    'app_private.finance_charge_tax_lines',
    'app_private.finance_charge_dispositions',
    'app_private.finance_charge_voids',
    'app_private.finance_recorded_payments',
    'app_private.finance_recorded_payment_voids',
    'app_private.finance_document_lines',
    'app_private.finance_document_line_taxes',
    'app_private.finance_command_receipts',
    'app_private.finance_business_events',
    'app_private.compliance_export_templates',
    'app_private.compliance_export_generation_attempts',
    'app_private.compliance_export_generation_outcomes'
  ] loop
    p_relation := p_relation_name::regclass;
    execute format(
      'create trigger %I before update or delete on %s for each row execute function app_private.prevent_audit_mutation()',
      replace(split_part(p_relation_name, '.', 2), '.', '_') || '_prevent_update_delete',
      p_relation
    );
    execute format(
      'create trigger %I before truncate on %s for each statement execute function app_private.prevent_audit_mutation()',
      replace(split_part(p_relation_name, '.', 2), '.', '_') || '_prevent_truncate',
      p_relation
    );
  end loop;
end;
$immutable_triggers$;

create trigger finance_number_series_prevent_truncate
before truncate on app_private.finance_number_series
for each statement execute function app_private.prevent_audit_mutation();

create trigger finance_folios_prevent_truncate
before truncate on app_private.finance_folios
for each statement execute function app_private.prevent_audit_mutation();

create trigger finance_documents_prevent_truncate
before truncate on app_private.finance_documents
for each statement execute function app_private.prevent_audit_mutation();

create trigger compliance_export_jobs_prevent_truncate
before truncate on app_private.compliance_export_jobs
for each statement execute function app_private.prevent_audit_mutation();

create or replace function app_private.finance_folio_balance_mad(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_target_folio_id uuid
)
returns numeric(19,2)
language sql
stable
security definer
set search_path = ''
as $$
  select (
    coalesce((
      select sum(
        p_charge.net_amount_mad
        + coalesce((
          select sum(p_tax.tax_amount_mad)
          from app_private.finance_charge_tax_lines as p_tax
          where p_tax.organization_id = p_charge.organization_id
            and p_tax.property_id = p_charge.property_id
            and p_tax.charge_line_id = p_charge.id
        ), 0::numeric)
      )
      from app_private.finance_charge_lines as p_charge
      where p_charge.organization_id = p_target_organization_id
        and p_charge.property_id = p_target_property_id
        and p_charge.folio_id = p_target_folio_id
        and not exists (
          select 1
          from app_private.finance_charge_voids as p_void
          where p_void.organization_id = p_charge.organization_id
            and p_void.property_id = p_charge.property_id
            and p_void.charge_line_id = p_charge.id
        )
    ), 0::numeric)
    - coalesce((
      select sum(p_credit.gross_total_mad)
      from app_private.finance_documents as p_credit
      where p_credit.organization_id = p_target_organization_id
        and p_credit.property_id = p_target_property_id
        and p_credit.folio_id = p_target_folio_id
        and p_credit.document_kind = 'credit_note'
        and p_credit.document_status = 'issued'
    ), 0::numeric)
    - coalesce((
      select sum(p_payment.amount_mad)
      from app_private.finance_recorded_payments as p_payment
      where p_payment.organization_id = p_target_organization_id
        and p_payment.property_id = p_target_property_id
        and p_payment.folio_id = p_target_folio_id
        and not exists (
          select 1
          from app_private.finance_recorded_payment_voids as p_void
          where p_void.organization_id = p_payment.organization_id
            and p_void.property_id = p_payment.property_id
            and p_void.payment_id = p_payment.id
        )
    ), 0::numeric)
  )::numeric(19,2);
$$;

alter function app_private.finance_folio_balance_mad(uuid, uuid, uuid) owner to postgres;
revoke all on function app_private.finance_folio_balance_mad(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.assert_nonnegative_finance_folio_balance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_folio_id uuid;
  p_observed_balance numeric(19,2);
begin
  if tg_table_name = 'finance_recorded_payments' then
    p_folio_id := new.folio_id;
  elsif tg_table_name = 'finance_charge_voids' then
    select p_charge.folio_id
      into strict p_folio_id
    from app_private.finance_charge_lines as p_charge
    where p_charge.organization_id = new.organization_id
      and p_charge.property_id = new.property_id
      and p_charge.id = new.charge_line_id;
  else
    raise exception 'Unexpected balance trigger relation: %', tg_table_name;
  end if;

  p_observed_balance := app_private.finance_folio_balance_mad(
    new.organization_id,
    new.property_id,
    p_folio_id
  );

  if p_observed_balance < 0::numeric then
    raise exception using
      errcode = '23514',
      message = 'Recorded non-card payments cannot exceed active folio charges';
  end if;

  return null;
end;
$$;

alter function app_private.assert_nonnegative_finance_folio_balance() owner to postgres;
revoke all on function app_private.assert_nonnegative_finance_folio_balance()
  from public, anon, authenticated, service_role;

create constraint trigger finance_recorded_payments_nonnegative_balance
after insert on app_private.finance_recorded_payments
deferrable initially deferred
for each row execute function app_private.assert_nonnegative_finance_folio_balance();

create constraint trigger finance_charge_voids_nonnegative_balance
after insert on app_private.finance_charge_voids
deferrable initially deferred
for each row execute function app_private.assert_nonnegative_finance_folio_balance();

create or replace function app_private.require_finance_property_permission(
  p_target_property_id uuid,
  p_required_permission text
)
returns table (
  actor_user_id uuid,
  actor_organization_id uuid,
  actor_property_id uuid,
  property_lifecycle_status text,
  property_timezone_name text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_actor_user_id uuid := (select auth.uid());
begin
  if p_actor_user_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using
      errcode = '42501',
      message = 'Authenticated AAL2 access is required';
  end if;

  if p_target_property_id is null
    or p_required_permission !~ '^(finance|compliance)\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$' then
    raise exception using
      errcode = '22023',
      message = 'A property and valid financial/compliance permission are required';
  end if;

  return query
  select
    p_actor_user_id,
    p_property.organization_id,
    p_property.id,
    p_property.lifecycle_status,
    p_property.timezone_name
  from public.properties as p_property
  join public.organizations as p_organization
    on p_organization.id = p_property.organization_id
  join public.property_assignments as p_assignment
    on p_assignment.organization_id = p_property.organization_id
   and p_assignment.property_id = p_property.id
   and p_assignment.user_id = p_actor_user_id
  join public.organization_memberships as p_membership
    on p_membership.organization_id = p_assignment.organization_id
   and p_membership.user_id = p_assignment.user_id
   and p_membership.membership_status = 'active'
  join public.organization_roles as p_role
    on p_role.organization_id = p_membership.organization_id
   and p_role.id = p_membership.role_id
   and p_role.lifecycle_status = 'active'
  join public.organization_role_permissions as p_permission
    on p_permission.organization_id = p_role.organization_id
   and p_permission.role_id = p_role.id
   and p_permission.permission_key = p_required_permission
  where p_property.id = p_target_property_id
    and p_organization.lifecycle_status in ('onboarding', 'active')
    and p_property.lifecycle_status in ('onboarding', 'active');

  if not found then
    raise exception using
      errcode = '42501',
      message = 'Property access is not authorized';
  end if;
end;
$$;

alter function app_private.require_finance_property_permission(uuid, text) owner to postgres;
revoke all on function app_private.require_finance_property_permission(uuid, text)
  from public, anon, authenticated, service_role;

create or replace function app_private.resolve_authorized_finance_entity(
  p_target_entity_kind text,
  p_target_entity_id uuid,
  p_required_permission text
)
returns table (
  actor_user_id uuid,
  actor_organization_id uuid,
  actor_property_id uuid
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_actor_user_id uuid := (select auth.uid());
begin
  if p_actor_user_id is null
    or coalesce((select auth.jwt() ->> 'aal'), '') <> 'aal2' then
    raise exception using
      errcode = '42501',
      message = 'Authenticated AAL2 access is required';
  end if;

  if p_target_entity_id is null
    or p_target_entity_kind not in (
      'reservation',
      'folio',
      'charge',
      'recorded_payment',
      'document',
      'export_template',
      'export_job'
    )
    or p_required_permission !~ '^(finance|compliance)\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$' then
    raise exception using
      errcode = '22023',
      message = 'A valid entity and permission are required';
  end if;

  return query
  with p_entity as (
    select p_allocation.organization_id, p_allocation.property_id
    from app_private.room_allocations as p_allocation
    where p_target_entity_kind = 'reservation'
      and p_allocation.id = p_target_entity_id
      and p_allocation.allocation_kind = 'reservation'
    union all
    select p_folio.organization_id, p_folio.property_id
    from app_private.finance_folios as p_folio
    where p_target_entity_kind = 'folio'
      and p_folio.id = p_target_entity_id
    union all
    select p_charge.organization_id, p_charge.property_id
    from app_private.finance_charge_lines as p_charge
    where p_target_entity_kind = 'charge'
      and p_charge.id = p_target_entity_id
    union all
    select p_payment.organization_id, p_payment.property_id
    from app_private.finance_recorded_payments as p_payment
    where p_target_entity_kind = 'recorded_payment'
      and p_payment.id = p_target_entity_id
    union all
    select p_document.organization_id, p_document.property_id
    from app_private.finance_documents as p_document
    where p_target_entity_kind = 'document'
      and p_document.id = p_target_entity_id
    union all
    select p_template.organization_id, p_template.property_id
    from app_private.compliance_export_templates as p_template
    where p_target_entity_kind = 'export_template'
      and p_template.id = p_target_entity_id
    union all
    select p_job.organization_id, p_job.property_id
    from app_private.compliance_export_jobs as p_job
    where p_target_entity_kind = 'export_job'
      and p_job.id = p_target_entity_id
  )
  select
    p_actor_user_id,
    p_entity.organization_id,
    p_entity.property_id
  from p_entity
  join public.properties as p_property
    on p_property.organization_id = p_entity.organization_id
   and p_property.id = p_entity.property_id
  join public.organizations as p_organization
    on p_organization.id = p_property.organization_id
   and p_organization.lifecycle_status in ('onboarding', 'active')
  join public.property_assignments as p_assignment
    on p_assignment.organization_id = p_entity.organization_id
   and p_assignment.property_id = p_entity.property_id
   and p_assignment.user_id = p_actor_user_id
  join public.organization_memberships as p_membership
    on p_membership.organization_id = p_assignment.organization_id
   and p_membership.user_id = p_assignment.user_id
   and p_membership.membership_status = 'active'
  join public.organization_roles as p_role
    on p_role.organization_id = p_membership.organization_id
   and p_role.id = p_membership.role_id
   and p_role.lifecycle_status = 'active'
  join public.organization_role_permissions as p_permission
    on p_permission.organization_id = p_role.organization_id
   and p_permission.role_id = p_role.id
   and p_permission.permission_key = p_required_permission
  where p_property.lifecycle_status in ('onboarding', 'active');

  if not found then
    raise exception using
      errcode = '42501',
      message = 'Entity access is not authorized';
  end if;
end;
$$;

alter function app_private.resolve_authorized_finance_entity(text, uuid, text) owner to postgres;
revoke all on function app_private.resolve_authorized_finance_entity(text, uuid, text)
  from public, anon, authenticated, service_role;

create or replace function app_private.begin_finance_command(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_actor_user_id uuid,
  p_request_identifier uuid,
  p_requested_command_name text
)
returns table (
  is_replay boolean,
  replay_entity_kind text,
  replay_entity_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_existing app_private.finance_command_receipts%rowtype;
begin
  if p_target_organization_id is null
    or p_target_property_id is null
    or p_actor_user_id is null
    or p_request_identifier is null
    or p_requested_command_name !~ '^(finance|compliance)\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'
    or not (
      (
        p_actor_user_id = (select auth.uid())
        and coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
      )
      or coalesce((select auth.role()), '') = 'service_role'
    ) then
    raise exception using
      errcode = '42501',
      message = 'A complete authenticated AAL2 or trusted-service command identity is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      p_actor_user_id::text || ':' || p_request_identifier::text,
      0
    )
  );

  select p_receipt.*
    into p_existing
  from app_private.finance_command_receipts as p_receipt
  where p_receipt.actor_user_id = p_actor_user_id
    and p_receipt.request_id = p_request_identifier;

  if found then
    if p_existing.organization_id <> p_target_organization_id
      or p_existing.property_id <> p_target_property_id
      or p_existing.command_name <> p_requested_command_name then
      raise exception using
        errcode = '22023',
        message = 'The request identifier is already bound to a different command';
    end if;

    return query select true, p_existing.result_entity_kind, p_existing.result_entity_id;
    return;
  end if;

  return query select false, null::text, null::uuid;
end;
$$;

alter function app_private.begin_finance_command(uuid, uuid, uuid, uuid, text) owner to postgres;
revoke all on function app_private.begin_finance_command(uuid, uuid, uuid, uuid, text)
  from public, anon, authenticated, service_role;

create or replace function app_private.complete_finance_command(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_actor_user_id uuid,
  p_request_identifier uuid,
  p_completed_command_name text,
  p_result_entity_kind text,
  p_result_entity_id uuid
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into app_private.finance_command_receipts (
    organization_id,
    property_id,
    actor_user_id,
    request_id,
    command_name,
    result_entity_kind,
    result_entity_id
  ) values (
    p_target_organization_id,
    p_target_property_id,
    p_actor_user_id,
    p_request_identifier,
    p_completed_command_name,
    p_result_entity_kind,
    p_result_entity_id
  );
$$;

alter function app_private.complete_finance_command(uuid, uuid, uuid, uuid, text, text, uuid) owner to postgres;
revoke all on function app_private.complete_finance_command(uuid, uuid, uuid, uuid, text, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function app_private.record_finance_business_event(
  p_target_organization_id uuid,
  p_target_property_id uuid,
  p_actor_user_id uuid,
  p_event_type text,
  p_entity_kind text,
  p_entity_id uuid,
  p_related_entity_kind text,
  p_related_entity_id uuid,
  p_from_state text,
  p_to_state text,
  p_request_identifier uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
begin
  insert into app_private.finance_business_events (
    organization_id,
    property_id,
    actor_user_id,
    event_type,
    entity_kind,
    entity_id,
    related_entity_kind,
    related_entity_id,
    from_state,
    to_state,
    request_id
  ) values (
    p_target_organization_id,
    p_target_property_id,
    p_actor_user_id,
    p_event_type,
    p_entity_kind,
    p_entity_id,
    p_related_entity_kind,
    p_related_entity_id,
    p_from_state,
    p_to_state,
    p_request_identifier
  );

  insert into app_private.audit_events (
    organization_id,
    property_id,
    actor_user_id,
    actor_kind,
    action,
    outcome,
    target_type,
    target_id,
    request_id
  ) values (
    p_target_organization_id,
    p_target_property_id,
    p_actor_user_id,
    'user',
    p_event_type,
    'succeeded',
    p_entity_kind,
    p_entity_id,
    p_request_identifier
  );
end;
$$;

alter function app_private.record_finance_business_event(uuid, uuid, uuid, text, text, uuid, text, uuid, text, text, uuid) owner to postgres;
revoke all on function app_private.record_finance_business_event(uuid, uuid, uuid, text, text, uuid, text, uuid, text, text, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.finance_register_tax_configuration(
  p_target_property_id uuid,
  p_effective_from date,
  p_authority_reference_code text,
  p_charge_matrix jsonb,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_configuration_id uuid := gen_random_uuid();
  p_configuration_version bigint;
  p_charge jsonb;
  p_rule jsonb;
  p_calculation_kind text;
begin
  select * into strict p_access
  from app_private.require_finance_property_permission(
    p_target_property_id,
    'finance.tax.configure'
  );

  if p_effective_from is null
    or p_authority_reference_code is null
    or p_charge_matrix is null
    or jsonb_typeof(p_charge_matrix) <> 'array'
    or jsonb_array_length(p_charge_matrix) not between 1 and 100 then
    raise exception using
      errcode = '22023',
      message = 'An effective date, authority code, and 1-100 charge definitions are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.tax_configuration.register'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'finance:tax:' || p_access.actor_organization_id::text || ':' || p_target_property_id::text,
      0
    )
  );

  select coalesce(max(p_configuration.version), 0) + 1
    into p_configuration_version
  from app_private.finance_tax_configurations as p_configuration
  where p_configuration.organization_id = p_access.actor_organization_id
    and p_configuration.property_id = p_target_property_id;

  insert into app_private.finance_tax_configurations (
    id,
    organization_id,
    property_id,
    version,
    effective_from,
    authority_reference_code,
    approved_by_user_id
  ) values (
    p_configuration_id,
    p_access.actor_organization_id,
    p_target_property_id,
    p_configuration_version,
    p_effective_from,
    p_authority_reference_code,
    p_access.actor_user_id
  );

  for p_charge in select value from jsonb_array_elements(p_charge_matrix) loop
    if jsonb_typeof(p_charge) <> 'object'
      or not (p_charge ?& array['charge_key', 'display_label', 'rules'])
      or exists (
        select 1
        from jsonb_object_keys(p_charge) as p_key
        where p_key not in ('charge_key', 'display_label', 'sort_order', 'rules')
      )
      or jsonb_typeof(p_charge -> 'charge_key') <> 'string'
      or jsonb_typeof(p_charge -> 'display_label') <> 'string'
      or jsonb_typeof(p_charge -> 'rules') <> 'array'
      or jsonb_array_length(p_charge -> 'rules') > 20 then
      raise exception using
        errcode = '22023',
        message = 'Each charge definition must use the reviewed charge matrix shape';
    end if;

    insert into app_private.finance_tax_charge_types (
      organization_id,
      property_id,
      tax_configuration_id,
      charge_key,
      display_label,
      sort_order
    ) values (
      p_access.actor_organization_id,
      p_target_property_id,
      p_configuration_id,
      p_charge ->> 'charge_key',
      btrim(p_charge ->> 'display_label'),
      coalesce((p_charge ->> 'sort_order')::integer, 0)
    );

    for p_rule in select value from jsonb_array_elements(p_charge -> 'rules') loop
      if jsonb_typeof(p_rule) <> 'object'
        or not (p_rule ?& array['rule_key', 'display_label', 'calculation_kind'])
        or exists (
          select 1
          from jsonb_object_keys(p_rule) as p_key
          where p_key not in (
            'rule_key',
            'display_label',
            'calculation_kind',
            'rate_percent',
            'fixed_amount_mad',
            'sort_order'
          )
        )
        or jsonb_typeof(p_rule -> 'rule_key') <> 'string'
        or jsonb_typeof(p_rule -> 'display_label') <> 'string'
        or jsonb_typeof(p_rule -> 'calculation_kind') <> 'string' then
        raise exception using
          errcode = '22023',
          message = 'Each tax rule must use the reviewed normalized shape';
      end if;

      p_calculation_kind := p_rule ->> 'calculation_kind';
      if (
        p_calculation_kind = 'percentage_of_line_net'
        and (
          jsonb_typeof(p_rule -> 'rate_percent') <> 'number'
          or scale((p_rule ->> 'rate_percent')::numeric) > 6
          or p_rule ? 'fixed_amount_mad'
        )
      ) or (
        p_calculation_kind = 'fixed_per_unit'
        and (
          jsonb_typeof(p_rule -> 'fixed_amount_mad') <> 'number'
          or scale((p_rule ->> 'fixed_amount_mad')::numeric) > 2
          or p_rule ? 'rate_percent'
        )
      ) or p_calculation_kind not in ('percentage_of_line_net', 'fixed_per_unit') then
        raise exception using
          errcode = '22023',
          message = 'A rule must carry exactly the numeric input for its calculation kind';
      end if;

      insert into app_private.finance_tax_rules (
        organization_id,
        property_id,
        tax_configuration_id,
        charge_key,
        rule_key,
        display_label,
        calculation_kind,
        rate_percent,
        fixed_amount_mad,
        sort_order
      ) values (
        p_access.actor_organization_id,
        p_target_property_id,
        p_configuration_id,
        p_charge ->> 'charge_key',
        p_rule ->> 'rule_key',
        btrim(p_rule ->> 'display_label'),
        p_calculation_kind,
        case when p_calculation_kind = 'percentage_of_line_net'
          then (p_rule ->> 'rate_percent')::numeric
          else null
        end,
        case when p_calculation_kind = 'fixed_per_unit'
          then (p_rule ->> 'fixed_amount_mad')::numeric
          else null
        end,
        coalesce((p_rule ->> 'sort_order')::integer, 0)
      );
    end loop;
  end loop;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.tax_configuration.register',
    'tax_configuration',
    p_configuration_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    'finance.tax_configuration.registered',
    'tax_configuration',
    p_configuration_id,
    null,
    null,
    null,
    'approved',
    p_request_identifier
  );

  return p_configuration_id;
end;
$$;

alter function public.finance_register_tax_configuration(uuid, date, text, jsonb, uuid) owner to postgres;
revoke all on function public.finance_register_tax_configuration(uuid, date, text, jsonb, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_register_tax_configuration(uuid, date, text, jsonb, uuid)
  to authenticated;

create or replace function public.finance_register_payment_method_version(
  p_target_property_id uuid,
  p_method_kind text,
  p_effective_from date,
  p_is_enabled boolean,
  p_authority_reference_code text,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_version_id uuid := gen_random_uuid();
begin
  select * into strict p_access
  from app_private.require_finance_property_permission(
    p_target_property_id,
    'finance.payment.configure'
  );

  if p_method_kind not in (
      'cash_recorded',
      'bank_transfer_recorded',
      'external_non_card_recorded'
    )
    or p_effective_from is null
    or p_is_enabled is null
    or p_authority_reference_code is null then
    raise exception using
      errcode = '22023',
      message = 'A supported non-card method, effective date, enabled state, and authority code are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.payment_method.register'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  insert into app_private.finance_payment_method_versions (
    id,
    organization_id,
    property_id,
    method_kind,
    effective_from,
    is_enabled,
    authority_reference_code,
    approved_by_user_id
  ) values (
    p_version_id,
    p_access.actor_organization_id,
    p_target_property_id,
    p_method_kind,
    p_effective_from,
    p_is_enabled,
    p_authority_reference_code,
    p_access.actor_user_id
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.payment_method.register',
    'payment_method_version',
    p_version_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    'finance.payment_method.registered',
    'payment_method_version',
    p_version_id,
    null,
    null,
    null,
    case when p_is_enabled then 'enabled' else 'disabled' end,
    p_request_identifier
  );

  return p_version_id;
end;
$$;

alter function public.finance_register_payment_method_version(uuid, text, date, boolean, text, uuid) owner to postgres;
revoke all on function public.finance_register_payment_method_version(uuid, text, date, boolean, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_register_payment_method_version(uuid, text, date, boolean, text, uuid)
  to authenticated;

create or replace function public.finance_register_number_series(
  p_target_property_id uuid,
  p_document_kind text,
  p_series_key text,
  p_effective_from date,
  p_first_sequence bigint,
  p_authority_reference_code text,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_series_id uuid := gen_random_uuid();
begin
  select * into strict p_access
  from app_private.require_finance_property_permission(
    p_target_property_id,
    'finance.numbering.configure'
  );

  if p_document_kind not in ('invoice', 'credit_note')
    or p_series_key is null
    or p_effective_from is null
    or p_first_sequence is null
    or p_authority_reference_code is null then
    raise exception using
      errcode = '22023',
      message = 'A document kind, series key, effective date, first sequence, and authority code are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.number_series.register'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  insert into app_private.finance_number_series (
    id,
    organization_id,
    property_id,
    document_kind,
    series_key,
    effective_from,
    next_sequence,
    authority_reference_code,
    approved_by_user_id
  ) values (
    p_series_id,
    p_access.actor_organization_id,
    p_target_property_id,
    p_document_kind,
    p_series_key,
    p_effective_from,
    p_first_sequence,
    p_authority_reference_code,
    p_access.actor_user_id
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.number_series.register',
    'number_series',
    p_series_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    'finance.number_series.registered',
    'number_series',
    p_series_id,
    null,
    null,
    null,
    'approved',
    p_request_identifier
  );

  return p_series_id;
end;
$$;

alter function public.finance_register_number_series(uuid, text, text, date, bigint, text, uuid) owner to postgres;
revoke all on function public.finance_register_number_series(uuid, text, text, date, bigint, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_register_number_series(uuid, text, text, date, bigint, text, uuid)
  to authenticated;

create or replace function public.compliance_register_export_template(
  p_target_property_id uuid,
  p_template_key text,
  p_template_purpose text,
  p_effective_from date,
  p_renderer_key text,
  p_definition_sha256 bytea,
  p_max_generation_attempts smallint,
  p_authority_reference_code text,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_template_id uuid := gen_random_uuid();
  p_template_version bigint;
begin
  select * into strict p_access
  from app_private.require_finance_property_permission(
    p_target_property_id,
    'compliance.template.configure'
  );

  if p_template_key is null
    or p_template_purpose not in (
      'invoice', 'credit_note', 'compliance_export', 'operational_export'
    )
    or p_effective_from is null
    or p_renderer_key is null
    or octet_length(p_definition_sha256) <> 32
    or p_max_generation_attempts not between 1 and 20
    or p_authority_reference_code is null then
    raise exception using
      errcode = '22023',
      message = 'A complete reviewed template approval is required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'compliance.template.register'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'compliance:template:' || p_access.actor_organization_id::text || ':'
      || p_target_property_id::text || ':' || p_template_key,
      0
    )
  );

  select coalesce(max(p_template.version), 0) + 1
    into p_template_version
  from app_private.compliance_export_templates as p_template
  where p_template.organization_id = p_access.actor_organization_id
    and p_template.property_id = p_target_property_id
    and p_template.template_key = p_template_key;

  insert into app_private.compliance_export_templates (
    id,
    organization_id,
    property_id,
    template_key,
    template_purpose,
    version,
    effective_from,
    renderer_key,
    definition_sha256,
    max_generation_attempts,
    authority_reference_code,
    approved_by_user_id
  ) values (
    p_template_id,
    p_access.actor_organization_id,
    p_target_property_id,
    p_template_key,
    p_template_purpose,
    p_template_version,
    p_effective_from,
    p_renderer_key,
    p_definition_sha256,
    p_max_generation_attempts,
    p_authority_reference_code,
    p_access.actor_user_id
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'compliance.template.register',
    'export_template',
    p_template_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_target_property_id,
    p_access.actor_user_id,
    'compliance.template.registered',
    'export_template',
    p_template_id,
    null,
    null,
    null,
    'approved',
    p_request_identifier
  );

  return p_template_id;
end;
$$;

alter function public.compliance_register_export_template(uuid, text, text, date, text, bytea, smallint, text, uuid) owner to postgres;
revoke all on function public.compliance_register_export_template(uuid, text, text, date, text, bytea, smallint, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.compliance_register_export_template(uuid, text, text, date, text, bytea, smallint, text, uuid)
  to authenticated;

create or replace function public.finance_open_folio(
  p_reservation_id uuid,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_folio_id uuid := gen_random_uuid();
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'reservation',
    p_reservation_id,
    'finance.folio.manage'
  );

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.folio.open'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  perform 1
  from app_private.room_allocations as p_reservation
  where p_reservation.organization_id = p_access.actor_organization_id
    and p_reservation.property_id = p_access.actor_property_id
    and p_reservation.id = p_reservation_id
    and p_reservation.allocation_kind = 'reservation'
  for update;

  insert into app_private.finance_folios (
    id,
    organization_id,
    property_id,
    reservation_id,
    opened_by_user_id
  ) values (
    p_folio_id,
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_reservation_id,
    p_access.actor_user_id
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.folio.open',
    'folio',
    p_folio_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.folio.opened',
    'folio',
    p_folio_id,
    'reservation',
    p_reservation_id,
    null,
    'open',
    p_request_identifier
  );

  return p_folio_id;
end;
$$;

alter function public.finance_open_folio(uuid, uuid) owner to postgres;
revoke all on function public.finance_open_folio(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_open_folio(uuid, uuid) to authenticated;

create or replace function public.finance_add_charge(
  p_folio_id uuid,
  p_service_date date,
  p_charge_key text,
  p_quantity integer,
  p_unit_amount_mad numeric,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_configuration_id uuid;
  p_charge_label text;
  p_charge_line_id uuid := gen_random_uuid();
  p_net_amount numeric(19,2);
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'folio',
    p_folio_id,
    'finance.folio.manage'
  );

  if p_service_date is null
    or p_charge_key is null
    or p_quantity is null
    or p_unit_amount_mad is null
    or scale(p_unit_amount_mad) > 2 then
    raise exception using
      errcode = '22023',
      message = 'A service date, configured charge key, integer quantity, and exact two-decimal MAD amount are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.charge.add'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'Charges can be added only to an open authorized folio';
  end if;

  select
    p_configuration.id,
    p_charge_type.display_label
    into p_configuration_id, p_charge_label
  from app_private.finance_tax_configurations as p_configuration
  join app_private.finance_tax_charge_types as p_charge_type
    on p_charge_type.organization_id = p_configuration.organization_id
   and p_charge_type.property_id = p_configuration.property_id
   and p_charge_type.tax_configuration_id = p_configuration.id
   and p_charge_type.charge_key = p_charge_key
  where p_configuration.organization_id = p_access.actor_organization_id
    and p_configuration.property_id = p_access.actor_property_id
    and p_configuration.effective_from <= p_service_date
  order by p_configuration.effective_from desc, p_configuration.version desc
  limit 1;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'No authority-approved tax/charge configuration is effective for this charge';
  end if;

  p_net_amount := (p_quantity::numeric * p_unit_amount_mad)::numeric(19,2);

  insert into app_private.finance_charge_lines (
    id,
    organization_id,
    property_id,
    folio_id,
    tax_configuration_id,
    service_date,
    charge_key,
    charge_label_snapshot,
    quantity,
    unit_amount_mad,
    created_by_user_id
  ) values (
    p_charge_line_id,
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_folio_id,
    p_configuration_id,
    p_service_date,
    p_charge_key,
    p_charge_label,
    p_quantity,
    p_unit_amount_mad,
    p_access.actor_user_id
  );

  insert into app_private.finance_charge_tax_lines (
    organization_id,
    property_id,
    charge_line_id,
    tax_rule_id,
    rule_key_snapshot,
    rule_label_snapshot,
    calculation_kind_snapshot,
    rate_percent_snapshot,
    fixed_amount_mad_snapshot,
    taxable_base_mad,
    tax_amount_mad
  )
  select
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_charge_line_id,
    p_rule.id,
    p_rule.rule_key,
    p_rule.display_label,
    p_rule.calculation_kind,
    p_rule.rate_percent,
    p_rule.fixed_amount_mad,
    p_net_amount,
    case p_rule.calculation_kind
      when 'percentage_of_line_net'
        then round(p_net_amount * p_rule.rate_percent / 100::numeric, 2)
      when 'fixed_per_unit'
        then (p_quantity::numeric * p_rule.fixed_amount_mad)::numeric(19,2)
    end
  from app_private.finance_tax_rules as p_rule
  where p_rule.organization_id = p_access.actor_organization_id
    and p_rule.property_id = p_access.actor_property_id
    and p_rule.tax_configuration_id = p_configuration_id
    and p_rule.charge_key = p_charge_key;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.charge.add',
    'charge',
    p_charge_line_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.charge.added',
    'charge',
    p_charge_line_id,
    'folio',
    p_folio_id,
    null,
    'active',
    p_request_identifier
  );

  return p_charge_line_id;
end;
$$;

alter function public.finance_add_charge(uuid, date, text, integer, numeric, uuid) owner to postgres;
revoke all on function public.finance_add_charge(uuid, date, text, integer, numeric, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_add_charge(uuid, date, text, integer, numeric, uuid)
  to authenticated;

create or replace function public.finance_void_charge(
  p_charge_line_id uuid,
  p_reason_code text,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_folio_id uuid;
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'charge',
    p_charge_line_id,
    'finance.folio.manage'
  );

  if p_reason_code is null then
    raise exception using errcode = '22023', message = 'A structured reason code is required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.charge.void'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  select p_charge.folio_id into strict p_folio_id
  from app_private.finance_charge_lines as p_charge
  where p_charge.organization_id = p_access.actor_organization_id
    and p_charge.property_id = p_access.actor_property_id
    and p_charge.id = p_charge_line_id;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'Only a charge on an open folio can be voided';
  end if;

  -- Shared source-row lock with invoice issue closes the void/invoice race.
  perform 1
  from app_private.finance_charge_lines as p_charge
  where p_charge.organization_id = p_access.actor_organization_id
    and p_charge.property_id = p_access.actor_property_id
    and p_charge.folio_id = p_folio_id
    and p_charge.id = p_charge_line_id
  for update;

  begin
    insert into app_private.finance_charge_dispositions (
      organization_id,
      property_id,
      charge_line_id,
      disposition_kind,
      document_id,
      claimed_by_user_id,
      request_id
    ) values (
      p_access.actor_organization_id,
      p_access.actor_property_id,
      p_charge_line_id,
      'voided',
      null,
      p_access.actor_user_id,
      p_request_identifier
    );
  exception when unique_violation then
    raise exception using
      errcode = '55000',
      message = 'An invoiced or already-voided charge cannot be voided';
  end;

  insert into app_private.finance_charge_voids (
    organization_id,
    property_id,
    charge_line_id,
    reason_code,
    voided_by_user_id,
    request_id
  ) values (
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_charge_line_id,
    p_reason_code,
    p_access.actor_user_id,
    p_request_identifier
  );

  if app_private.finance_folio_balance_mad(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_folio_id
  ) < 0::numeric then
    raise exception using
      errcode = '23514',
      message = 'A charge void cannot make recorded payments exceed active folio value';
  end if;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.charge.void',
    'charge_void',
    p_charge_line_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.charge.voided',
    'charge',
    p_charge_line_id,
    'folio',
    p_folio_id,
    'active',
    'voided',
    p_request_identifier
  );

  return p_charge_line_id;
end;
$$;

alter function public.finance_void_charge(uuid, text, uuid) owner to postgres;
revoke all on function public.finance_void_charge(uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_void_charge(uuid, text, uuid) to authenticated;

create or replace function public.finance_record_non_card_payment(
  p_folio_id uuid,
  p_business_date date,
  p_method_kind text,
  p_amount_mad numeric,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_method_version app_private.finance_payment_method_versions%rowtype;
  p_payment_id uuid := gen_random_uuid();
  p_balance numeric(19,2);
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'folio',
    p_folio_id,
    'finance.payment.record'
  );

  if p_business_date is null
    or p_method_kind not in (
      'cash_recorded',
      'bank_transfer_recorded',
      'external_non_card_recorded'
    )
    or p_amount_mad is null
    or scale(p_amount_mad) > 2 then
    raise exception using
      errcode = '22023',
      message = 'A business date, approved non-card method, and exact two-decimal MAD amount are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.payment.record'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using errcode = '55000', message = 'Payments can be recorded only on an open folio';
  end if;

  select p_method.*
    into p_method_version
  from app_private.finance_payment_method_versions as p_method
  where p_method.organization_id = p_access.actor_organization_id
    and p_method.property_id = p_access.actor_property_id
    and p_method.method_kind = p_method_kind
    and p_method.effective_from <= p_business_date
  order by p_method.effective_from desc, p_method.approved_at desc, p_method.id desc
  limit 1;

  if not found or not p_method_version.is_enabled then
    raise exception using
      errcode = '55000',
      message = 'The non-card recording method is not authority-approved for this business date';
  end if;

  p_balance := app_private.finance_folio_balance_mad(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_folio_id
  );

  if p_amount_mad <= 0::numeric or p_amount_mad > p_balance then
    raise exception using
      errcode = '23514',
      message = 'A recorded payment must be positive and cannot exceed the active folio balance';
  end if;

  insert into app_private.finance_recorded_payments (
    id,
    organization_id,
    property_id,
    folio_id,
    payment_method_version_id,
    business_date,
    amount_mad,
    recorded_by_user_id
  ) values (
    p_payment_id,
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_folio_id,
    p_method_version.id,
    p_business_date,
    p_amount_mad,
    p_access.actor_user_id
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.payment.record',
    'recorded_payment',
    p_payment_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.payment.recorded',
    'recorded_payment',
    p_payment_id,
    'folio',
    p_folio_id,
    null,
    'recorded',
    p_request_identifier
  );

  return p_payment_id;
end;
$$;

alter function public.finance_record_non_card_payment(uuid, date, text, numeric, uuid) owner to postgres;
revoke all on function public.finance_record_non_card_payment(uuid, date, text, numeric, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_record_non_card_payment(uuid, date, text, numeric, uuid)
  to authenticated;

create or replace function public.finance_void_recorded_payment(
  p_payment_id uuid,
  p_reason_code text,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_folio_id uuid;
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'recorded_payment',
    p_payment_id,
    'finance.payment.record'
  );

  if p_reason_code is null then
    raise exception using errcode = '22023', message = 'A structured reason code is required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.payment_record.void'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  select p_payment.folio_id into strict p_folio_id
  from app_private.finance_recorded_payments as p_payment
  where p_payment.organization_id = p_access.actor_organization_id
    and p_payment.property_id = p_access.actor_property_id
    and p_payment.id = p_payment_id;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'Only a recorded payment on an open folio can be voided';
  end if;

  perform 1
  from app_private.finance_recorded_payments as p_payment
  where p_payment.organization_id = p_access.actor_organization_id
    and p_payment.property_id = p_access.actor_property_id
    and p_payment.folio_id = p_folio_id
    and p_payment.id = p_payment_id
  for update;

  insert into app_private.finance_recorded_payment_voids (
    organization_id,
    property_id,
    payment_id,
    reason_code,
    voided_by_user_id,
    request_id
  ) values (
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_payment_id,
    p_reason_code,
    p_access.actor_user_id,
    p_request_identifier
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.payment_record.void',
    'recorded_payment_void',
    p_payment_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.payment_record.voided',
    'recorded_payment',
    p_payment_id,
    'folio',
    p_folio_id,
    'recorded',
    'voided',
    p_request_identifier
  );

  return p_payment_id;
end;
$$;

alter function public.finance_void_recorded_payment(uuid, text, uuid) owner to postgres;
revoke all on function public.finance_void_recorded_payment(uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_void_recorded_payment(uuid, text, uuid)
  to authenticated;

create or replace function public.finance_reserve_document_number(
  p_folio_id uuid,
  p_document_kind text,
  p_business_date date,
  p_original_invoice_id uuid,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_series app_private.finance_number_series%rowtype;
  p_document_template_id uuid;
  p_document_id uuid := gen_random_uuid();
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'folio',
    p_folio_id,
    'finance.document.reserve'
  );

  if p_document_kind not in ('invoice', 'credit_note')
    or p_business_date is null
    or (
      (p_document_kind = 'invoice' and p_original_invoice_id is not null)
      or (p_document_kind = 'credit_note' and p_original_invoice_id is null)
    ) then
    raise exception using
      errcode = '22023',
      message = 'A valid document kind, business date, and credit-note source are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.document_number.reserve'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using errcode = '55000', message = 'A document number requires an open folio';
  end if;

  if p_document_kind = 'credit_note' then
    perform 1
    from app_private.finance_documents as p_invoice
    where p_invoice.organization_id = p_access.actor_organization_id
      and p_invoice.property_id = p_access.actor_property_id
      and p_invoice.id = p_original_invoice_id
      and p_invoice.folio_id = p_folio_id
      and p_invoice.document_kind = 'invoice'
      and p_invoice.document_status = 'issued'
    for update;

    if not found then
      raise exception using
        errcode = '55000',
        message = 'The credit note requires an issued invoice in the same folio';
    end if;
  end if;

  select p_template.id
    into p_document_template_id
  from app_private.compliance_export_templates as p_template
    where p_template.organization_id = p_access.actor_organization_id
      and p_template.property_id = p_access.actor_property_id
      and p_template.template_purpose = p_document_kind
      and p_template.effective_from <= p_business_date
  order by p_template.effective_from desc, p_template.version desc, p_template.id desc
  limit 1;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'No authority-approved document template is effective for this business date';
  end if;

  select p_candidate.*
    into p_series
  from app_private.finance_number_series as p_candidate
  where p_candidate.organization_id = p_access.actor_organization_id
    and p_candidate.property_id = p_access.actor_property_id
    and p_candidate.document_kind = p_document_kind
    and p_candidate.effective_from <= p_business_date
  order by p_candidate.effective_from desc, p_candidate.approved_at desc, p_candidate.id desc
  limit 1
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'No authority-approved numbering series is effective for this business date';
  end if;

  insert into app_private.finance_documents (
    id,
    organization_id,
    property_id,
    folio_id,
    document_kind,
    number_series_id,
    template_id,
    sequence_number,
    business_date,
    original_invoice_id,
    reserved_by_user_id
  ) values (
    p_document_id,
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_folio_id,
    p_document_kind,
    p_series.id,
    p_document_template_id,
    p_series.next_sequence,
    p_business_date,
    p_original_invoice_id,
    p_access.actor_user_id
  );

  update app_private.finance_number_series as p_target
  set
    next_sequence = p_target.next_sequence + 1,
    updated_at = statement_timestamp()
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_series.id;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.document_number.reserve',
    'document',
    p_document_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.document_number.reserved',
    'document',
    p_document_id,
    'folio',
    p_folio_id,
    null,
    'number_reserved',
    p_request_identifier
  );

  return p_document_id;
end;
$$;

alter function public.finance_reserve_document_number(uuid, text, date, uuid, uuid) owner to postgres;
revoke all on function public.finance_reserve_document_number(uuid, text, date, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_reserve_document_number(uuid, text, date, uuid, uuid)
  to authenticated;

create or replace function public.finance_issue_invoice(
  p_document_id uuid,
  p_charge_line_ids uuid[],
  p_expected_version bigint,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_document app_private.finance_documents%rowtype;
  p_folio_id uuid;
  p_source_charge_id uuid;
  p_input_count integer;
  p_matching_count integer;
  p_net_total numeric(19,2);
  p_tax_total numeric(19,2);
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'document',
    p_document_id,
    'finance.document.issue'
  );

  p_input_count := cardinality(p_charge_line_ids);
  if p_input_count is null
    or p_input_count not between 1 and 200
    or exists (select 1 from unnest(p_charge_line_ids) as p_id where p_id is null)
    or (select count(distinct p_id) from unnest(p_charge_line_ids) as p_id) <> p_input_count
    or p_expected_version is null then
    raise exception using
      errcode = '22023',
      message = 'One to 200 distinct charge IDs and an expected document version are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.invoice.issue'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  -- folio_id is immutable after document reservation, so it is safe to use
  -- this unlocked lookup only to locate the first canonical row lock.
  select p_target.folio_id into strict p_folio_id
  from app_private.finance_documents as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'An invoice can be issued only on an open folio';
  end if;

  -- Lock only same-folio source rows, one UUID at a time in a deterministic
  -- order. Missing/cross-folio inputs remain unlocked and fail the count check.
  for p_source_charge_id in
    select p_input.p_id
    from unnest(p_charge_line_ids) as p_input(p_id)
    order by p_input.p_id
  loop
    perform 1
    from app_private.finance_charge_lines as p_charge
    where p_charge.organization_id = p_access.actor_organization_id
      and p_charge.property_id = p_access.actor_property_id
      and p_charge.folio_id = p_folio_id
      and p_charge.id = p_source_charge_id
    for update;
  end loop;

  select p_target.*
    into strict p_document
  from app_private.finance_documents as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id
  for update;

  if p_document.document_kind <> 'invoice'
    or p_document.folio_id <> p_folio_id
    or p_document.document_status <> 'number_reserved'
    or p_document.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The reserved invoice version is stale or not issuable';
  end if;

  select count(*)
    into p_matching_count
  from app_private.finance_charge_lines as p_charge
  where p_charge.organization_id = p_access.actor_organization_id
    and p_charge.property_id = p_access.actor_property_id
    and p_charge.folio_id = p_document.folio_id
    and p_charge.id = any(p_charge_line_ids)
    and not exists (
      select 1
      from app_private.finance_charge_voids as p_void
      where p_void.organization_id = p_charge.organization_id
        and p_void.property_id = p_charge.property_id
        and p_void.charge_line_id = p_charge.id
    )
    and not exists (
      select 1
      from app_private.finance_document_lines as p_existing_line
      where p_existing_line.organization_id = p_charge.organization_id
        and p_existing_line.property_id = p_charge.property_id
        and p_existing_line.source_charge_line_id = p_charge.id
    );

  if p_matching_count <> p_input_count then
    raise exception using
      errcode = '55000',
      message = 'Every invoice source must be an active, uninvoiced charge in the same folio';
  end if;

  begin
    insert into app_private.finance_charge_dispositions (
      organization_id,
      property_id,
      charge_line_id,
      disposition_kind,
      document_id,
      claimed_by_user_id,
      request_id
    )
    select
      p_access.actor_organization_id,
      p_access.actor_property_id,
      p_input.p_id,
      'invoiced',
      p_document_id,
      p_access.actor_user_id,
      p_request_identifier
    from unnest(p_charge_line_ids) as p_input(p_id)
    order by p_input.p_id;
  exception when unique_violation then
    raise exception using
      errcode = '55000',
      message = 'Every invoice source must remain unclaimed by a void or another invoice';
  end;

  insert into app_private.finance_document_lines (
    organization_id,
    property_id,
    document_id,
    line_number,
    source_charge_line_id,
    charge_key_snapshot,
    charge_label_snapshot,
    quantity,
    unit_amount_mad,
    net_amount_mad,
    tax_amount_mad,
    gross_amount_mad
  )
  select
    p_charge.organization_id,
    p_charge.property_id,
    p_document_id,
    (row_number() over (order by p_charge.service_date, p_charge.created_at, p_charge.id))::integer,
    p_charge.id,
    p_charge.charge_key,
    p_charge.charge_label_snapshot,
    p_charge.quantity,
    p_charge.unit_amount_mad,
    p_charge.net_amount_mad,
    coalesce(sum(p_tax.tax_amount_mad), 0::numeric)::numeric(19,2),
    (p_charge.net_amount_mad + coalesce(sum(p_tax.tax_amount_mad), 0::numeric))::numeric(19,2)
  from app_private.finance_charge_lines as p_charge
  left join app_private.finance_charge_tax_lines as p_tax
    on p_tax.organization_id = p_charge.organization_id
   and p_tax.property_id = p_charge.property_id
   and p_tax.charge_line_id = p_charge.id
  where p_charge.organization_id = p_access.actor_organization_id
    and p_charge.property_id = p_access.actor_property_id
    and p_charge.folio_id = p_document.folio_id
    and p_charge.id = any(p_charge_line_ids)
  group by p_charge.id;

  insert into app_private.finance_document_line_taxes (
    organization_id,
    property_id,
    document_line_id,
    rule_key_snapshot,
    rule_label_snapshot,
    calculation_kind_snapshot,
    rate_percent_snapshot,
    fixed_amount_mad_snapshot,
    taxable_base_mad,
    tax_amount_mad
  )
  select
    p_line.organization_id,
    p_line.property_id,
    p_line.id,
    p_tax.rule_key_snapshot,
    p_tax.rule_label_snapshot,
    p_tax.calculation_kind_snapshot,
    p_tax.rate_percent_snapshot,
    p_tax.fixed_amount_mad_snapshot,
    p_tax.taxable_base_mad,
    p_tax.tax_amount_mad
  from app_private.finance_document_lines as p_line
  join app_private.finance_charge_tax_lines as p_tax
    on p_tax.organization_id = p_line.organization_id
   and p_tax.property_id = p_line.property_id
   and p_tax.charge_line_id = p_line.source_charge_line_id
  where p_line.organization_id = p_access.actor_organization_id
    and p_line.property_id = p_access.actor_property_id
    and p_line.document_id = p_document_id;

  select sum(p_line.net_amount_mad), sum(p_line.tax_amount_mad)
    into strict p_net_total, p_tax_total
  from app_private.finance_document_lines as p_line
  where p_line.organization_id = p_access.actor_organization_id
    and p_line.property_id = p_access.actor_property_id
    and p_line.document_id = p_document_id;

  update app_private.finance_documents as p_target
  set
    document_status = 'issued',
    net_total_mad = p_net_total,
    tax_total_mad = p_tax_total,
    gross_total_mad = p_net_total + p_tax_total,
    issued_by_user_id = p_access.actor_user_id,
    issued_at = statement_timestamp(),
    version = p_target.version + 1
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.invoice.issue',
    'document',
    p_document_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.invoice.issued',
    'document',
    p_document_id,
    'folio',
    p_document.folio_id,
    'number_reserved',
    'issued',
    p_request_identifier
  );

  return p_document_id;
end;
$$;

alter function public.finance_issue_invoice(uuid, uuid[], bigint, uuid) owner to postgres;
revoke all on function public.finance_issue_invoice(uuid, uuid[], bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_issue_invoice(uuid, uuid[], bigint, uuid)
  to authenticated;

create or replace function public.finance_issue_credit_note(
  p_document_id uuid,
  p_source_invoice_line_ids uuid[],
  p_expected_version bigint,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_document app_private.finance_documents%rowtype;
  p_folio_id uuid;
  p_original_invoice_id uuid;
  p_source_line_id uuid;
  p_lock_document_id uuid;
  p_input_count integer;
  p_matching_count integer;
  p_net_total numeric(19,2);
  p_tax_total numeric(19,2);
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'document',
    p_document_id,
    'finance.credit_note.issue'
  );

  p_input_count := cardinality(p_source_invoice_line_ids);
  if p_input_count is null
    or p_input_count not between 1 and 200
    or exists (select 1 from unnest(p_source_invoice_line_ids) as p_id where p_id is null)
    or (select count(distinct p_id) from unnest(p_source_invoice_line_ids) as p_id) <> p_input_count
    or p_expected_version is null then
    raise exception using
      errcode = '22023',
      message = 'One to 200 distinct invoice-line IDs and an expected document version are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.credit_note.issue'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  select p_target.folio_id, p_target.original_invoice_id
    into strict p_folio_id, p_original_invoice_id
  from app_private.finance_documents as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'A credit note can be issued only on an open folio';
  end if;

  for p_source_line_id in
    select p_input.p_id
    from unnest(p_source_invoice_line_ids) as p_input(p_id)
    order by p_input.p_id
  loop
    perform 1
    from app_private.finance_document_lines as p_source
    where p_source.organization_id = p_access.actor_organization_id
      and p_source.property_id = p_access.actor_property_id
      and p_source.document_id = p_original_invoice_id
      and p_source.id = p_source_line_id
    for update;
  end loop;

  for p_lock_document_id in
    select p_input.p_id
    from unnest(array[p_document_id, p_original_invoice_id]) as p_input(p_id)
    where p_input.p_id is not null
    order by p_input.p_id
  loop
    perform 1
    from app_private.finance_documents as p_target
    where p_target.organization_id = p_access.actor_organization_id
      and p_target.property_id = p_access.actor_property_id
      and p_target.folio_id = p_folio_id
      and p_target.id = p_lock_document_id
    for update;
  end loop;

  select p_target.* into strict p_document
  from app_private.finance_documents as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  if p_document.document_kind <> 'credit_note'
    or p_document.folio_id <> p_folio_id
    or p_document.original_invoice_id <> p_original_invoice_id
    or p_document.document_status <> 'number_reserved'
    or p_document.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The reserved credit-note version is stale or not issuable';
  end if;

  select count(*)
    into p_matching_count
  from app_private.finance_document_lines as p_source
  where p_source.organization_id = p_access.actor_organization_id
    and p_source.property_id = p_access.actor_property_id
    and p_source.document_id = p_document.original_invoice_id
    and p_source.id = any(p_source_invoice_line_ids)
    and not exists (
      select 1
      from app_private.finance_document_lines as p_existing_credit
      where p_existing_credit.organization_id = p_source.organization_id
        and p_existing_credit.property_id = p_source.property_id
        and p_existing_credit.credited_source_line_id = p_source.id
    );

  if p_matching_count <> p_input_count then
    raise exception using
      errcode = '55000',
      message = 'Every credit source must be an uncredited line of the original issued invoice';
  end if;

  insert into app_private.finance_document_lines (
    organization_id,
    property_id,
    document_id,
    line_number,
    credited_source_line_id,
    charge_key_snapshot,
    charge_label_snapshot,
    quantity,
    unit_amount_mad,
    net_amount_mad,
    tax_amount_mad,
    gross_amount_mad
  )
  select
    p_source.organization_id,
    p_source.property_id,
    p_document_id,
    (row_number() over (order by p_source.line_number, p_source.id))::integer,
    p_source.id,
    p_source.charge_key_snapshot,
    p_source.charge_label_snapshot,
    p_source.quantity,
    p_source.unit_amount_mad,
    p_source.net_amount_mad,
    p_source.tax_amount_mad,
    p_source.gross_amount_mad
  from app_private.finance_document_lines as p_source
  where p_source.organization_id = p_access.actor_organization_id
    and p_source.property_id = p_access.actor_property_id
    and p_source.document_id = p_document.original_invoice_id
    and p_source.id = any(p_source_invoice_line_ids);

  insert into app_private.finance_document_line_taxes (
    organization_id,
    property_id,
    document_line_id,
    rule_key_snapshot,
    rule_label_snapshot,
    calculation_kind_snapshot,
    rate_percent_snapshot,
    fixed_amount_mad_snapshot,
    taxable_base_mad,
    tax_amount_mad
  )
  select
    p_credit_line.organization_id,
    p_credit_line.property_id,
    p_credit_line.id,
    p_tax.rule_key_snapshot,
    p_tax.rule_label_snapshot,
    p_tax.calculation_kind_snapshot,
    p_tax.rate_percent_snapshot,
    p_tax.fixed_amount_mad_snapshot,
    p_tax.taxable_base_mad,
    p_tax.tax_amount_mad
  from app_private.finance_document_lines as p_credit_line
  join app_private.finance_document_line_taxes as p_tax
    on p_tax.organization_id = p_credit_line.organization_id
   and p_tax.property_id = p_credit_line.property_id
   and p_tax.document_line_id = p_credit_line.credited_source_line_id
  where p_credit_line.organization_id = p_access.actor_organization_id
    and p_credit_line.property_id = p_access.actor_property_id
    and p_credit_line.document_id = p_document_id;

  select sum(p_line.net_amount_mad), sum(p_line.tax_amount_mad)
    into strict p_net_total, p_tax_total
  from app_private.finance_document_lines as p_line
  where p_line.organization_id = p_access.actor_organization_id
    and p_line.property_id = p_access.actor_property_id
    and p_line.document_id = p_document_id;

  update app_private.finance_documents as p_target
  set
    document_status = 'issued',
    net_total_mad = p_net_total,
    tax_total_mad = p_tax_total,
    gross_total_mad = p_net_total + p_tax_total,
    issued_by_user_id = p_access.actor_user_id,
    issued_at = statement_timestamp(),
    version = p_target.version + 1
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.credit_note.issue',
    'document',
    p_document_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.credit_note.issued',
    'document',
    p_document_id,
    'document',
    p_document.original_invoice_id,
    'number_reserved',
    'issued',
    p_request_identifier
  );

  return p_document_id;
end;
$$;

alter function public.finance_issue_credit_note(uuid, uuid[], bigint, uuid) owner to postgres;
revoke all on function public.finance_issue_credit_note(uuid, uuid[], bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_issue_credit_note(uuid, uuid[], bigint, uuid)
  to authenticated;

create or replace function public.finance_abandon_document_number(
  p_document_id uuid,
  p_expected_version bigint,
  p_reason_code text,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_document app_private.finance_documents%rowtype;
  p_folio_id uuid;
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'document',
    p_document_id,
    'finance.document.reserve'
  );

  if p_expected_version is null or p_reason_code is null then
    raise exception using errcode = '22023', message = 'An expected version and structured reason code are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.document_number.abandon'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  select p_target.folio_id into strict p_folio_id
  from app_private.finance_documents as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  perform 1
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id
    and p_folio.folio_status = 'open'
  for update;

  if not found then
    raise exception using
      errcode = '55000',
      message = 'A document number can be abandoned only on an open folio';
  end if;

  select p_target.*
    into strict p_document
  from app_private.finance_documents as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id
  for update;

  if p_document.document_status <> 'number_reserved'
    or p_document.folio_id <> p_folio_id
    or p_document.version <> p_expected_version then
    raise exception using
      errcode = '40001',
      message = 'The reserved document version is stale or cannot be abandoned';
  end if;

  update app_private.finance_documents as p_target
  set
    document_status = 'abandoned',
    abandoned_by_user_id = p_access.actor_user_id,
    abandoned_at = statement_timestamp(),
    abandonment_reason_code = p_reason_code,
    version = p_target.version + 1
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_document_id;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.document_number.abandon',
    'document',
    p_document_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.document_number.abandoned',
    'document',
    p_document_id,
    'folio',
    p_document.folio_id,
    'number_reserved',
    'abandoned',
    p_request_identifier
  );

  return p_document_id;
end;
$$;

alter function public.finance_abandon_document_number(uuid, bigint, text, uuid) owner to postgres;
revoke all on function public.finance_abandon_document_number(uuid, bigint, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_abandon_document_number(uuid, bigint, text, uuid)
  to authenticated;

create or replace function public.finance_close_folio(
  p_folio_id uuid,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_folio app_private.finance_folios%rowtype;
  p_active_charge_count integer;
  p_uninvoiced_count integer;
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'folio',
    p_folio_id,
    'finance.folio.close'
  );

  if p_expected_version is null then
    raise exception using errcode = '22023', message = 'An expected folio version is required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.folio.close'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  select p_target.* into strict p_folio
  from app_private.finance_folios as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_folio_id
  for update;

  if p_folio.folio_status <> 'open' or p_folio.version <> p_expected_version then
    raise exception using errcode = '40001', message = 'The open folio version is stale';
  end if;

  if app_private.finance_folio_balance_mad(
      p_access.actor_organization_id,
      p_access.actor_property_id,
      p_folio_id
    ) <> 0::numeric then
    raise exception using errcode = '55000', message = 'A folio can close only with a zero exact-MAD balance';
  end if;

  select count(*)
    into p_active_charge_count
  from app_private.finance_charge_lines as p_charge
  where p_charge.organization_id = p_access.actor_organization_id
    and p_charge.property_id = p_access.actor_property_id
    and p_charge.folio_id = p_folio_id
    and not exists (
      select 1 from app_private.finance_charge_voids as p_void
      where p_void.organization_id = p_charge.organization_id
        and p_void.property_id = p_charge.property_id
        and p_void.charge_line_id = p_charge.id
    );

  if p_active_charge_count = 0 then
    raise exception using errcode = '55000', message = 'An empty folio cannot be closed as a financial record';
  end if;

  select count(*)
    into p_uninvoiced_count
  from app_private.finance_charge_lines as p_charge
  where p_charge.organization_id = p_access.actor_organization_id
    and p_charge.property_id = p_access.actor_property_id
    and p_charge.folio_id = p_folio_id
    and not exists (
      select 1 from app_private.finance_charge_voids as p_void
      where p_void.organization_id = p_charge.organization_id
        and p_void.property_id = p_charge.property_id
        and p_void.charge_line_id = p_charge.id
    )
    and not exists (
      select 1
      from app_private.finance_document_lines as p_line
      join app_private.finance_documents as p_document
        on p_document.organization_id = p_line.organization_id
       and p_document.property_id = p_line.property_id
       and p_document.id = p_line.document_id
      where p_line.organization_id = p_charge.organization_id
        and p_line.property_id = p_charge.property_id
        and p_line.source_charge_line_id = p_charge.id
        and p_document.document_kind = 'invoice'
        and p_document.document_status = 'issued'
    );

  if p_uninvoiced_count <> 0 then
    raise exception using errcode = '55000', message = 'Every active charge must belong to an issued invoice before folio close';
  end if;

  update app_private.finance_folios as p_target
  set
    folio_status = 'closed',
    closed_by_user_id = p_access.actor_user_id,
    closed_at = statement_timestamp(),
    version = p_target.version + 1
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_folio_id;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'finance.folio.close',
    'folio',
    p_folio_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'finance.folio.closed',
    'folio',
    p_folio_id,
    'reservation',
    p_folio.reservation_id,
    'open',
    'closed',
    p_request_identifier
  );

  return p_folio_id;
end;
$$;

alter function public.finance_close_folio(uuid, bigint, uuid) owner to postgres;
revoke all on function public.finance_close_folio(uuid, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_close_folio(uuid, bigint, uuid) to authenticated;

create or replace function public.finance_get_folio(
  p_folio_id uuid,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_response jsonb;
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'folio',
    p_folio_id,
    'finance.workspace.read'
  );

  if p_request_identifier is null then
    raise exception using errcode = '22023', message = 'A read-audit request identifier is required';
  end if;

  select jsonb_build_object(
    'currency', 'MAD',
    'folio', jsonb_build_object(
      'id', p_folio.id,
      'reservation_id', p_folio.reservation_id,
      'status', p_folio.folio_status,
      'version', p_folio.version,
      'balance_mad', app_private.finance_folio_balance_mad(
        p_folio.organization_id, p_folio.property_id, p_folio.id
      )
    ),
    'charges', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p_charge.id,
        'service_date', p_charge.service_date,
        'charge_key', p_charge.charge_key,
        'label', p_charge.charge_label_snapshot,
        'quantity', p_charge.quantity,
        'unit_amount_mad', p_charge.unit_amount_mad,
        'net_amount_mad', p_charge.net_amount_mad,
        'tax_amount_mad', coalesce((
          select sum(p_tax.tax_amount_mad)
          from app_private.finance_charge_tax_lines as p_tax
          where p_tax.organization_id = p_charge.organization_id
            and p_tax.property_id = p_charge.property_id
            and p_tax.charge_line_id = p_charge.id
        ), 0::numeric),
        'is_voided', exists (
          select 1 from app_private.finance_charge_voids as p_void
          where p_void.organization_id = p_charge.organization_id
            and p_void.property_id = p_charge.property_id
            and p_void.charge_line_id = p_charge.id
        )
      ) order by p_charge.service_date, p_charge.created_at, p_charge.id)
      from app_private.finance_charge_lines as p_charge
      where p_charge.organization_id = p_folio.organization_id
        and p_charge.property_id = p_folio.property_id
        and p_charge.folio_id = p_folio.id
    ), '[]'::jsonb),
    'recorded_payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p_payment.id,
        'business_date', p_payment.business_date,
        'method_kind', p_method.method_kind,
        'amount_mad', p_payment.amount_mad,
        'is_voided', exists (
          select 1 from app_private.finance_recorded_payment_voids as p_void
          where p_void.organization_id = p_payment.organization_id
            and p_void.property_id = p_payment.property_id
            and p_void.payment_id = p_payment.id
        )
      ) order by p_payment.business_date, p_payment.recorded_at, p_payment.id)
      from app_private.finance_recorded_payments as p_payment
      join app_private.finance_payment_method_versions as p_method
        on p_method.organization_id = p_payment.organization_id
       and p_method.property_id = p_payment.property_id
       and p_method.id = p_payment.payment_method_version_id
      where p_payment.organization_id = p_folio.organization_id
        and p_payment.property_id = p_folio.property_id
        and p_payment.folio_id = p_folio.id
    ), '[]'::jsonb),
    'documents', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p_document.id,
        'kind', p_document.document_kind,
        'series_key', p_series.series_key,
        'sequence_number', p_document.sequence_number,
        'template_id', p_template.id,
        'template_key', p_template.template_key,
        'template_version', p_template.version,
        'business_date', p_document.business_date,
        'status', p_document.document_status,
        'original_invoice_id', p_document.original_invoice_id,
        'net_total_mad', p_document.net_total_mad,
        'tax_total_mad', p_document.tax_total_mad,
        'gross_total_mad', p_document.gross_total_mad,
        'version', p_document.version,
        'lines', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', p_line.id,
            'line_number', p_line.line_number,
            'charge_key', p_line.charge_key_snapshot,
            'label', p_line.charge_label_snapshot,
            'quantity', p_line.quantity,
            'unit_amount_mad', p_line.unit_amount_mad,
            'net_amount_mad', p_line.net_amount_mad,
            'tax_amount_mad', p_line.tax_amount_mad,
            'gross_amount_mad', p_line.gross_amount_mad
          ) order by p_line.line_number, p_line.id)
          from app_private.finance_document_lines as p_line
          where p_line.organization_id = p_document.organization_id
            and p_line.property_id = p_document.property_id
            and p_line.document_id = p_document.id
        ), '[]'::jsonb)
      ) order by p_document.business_date, p_document.reserved_at, p_document.id)
      from app_private.finance_documents as p_document
      join app_private.finance_number_series as p_series
        on p_series.organization_id = p_document.organization_id
       and p_series.property_id = p_document.property_id
       and p_series.id = p_document.number_series_id
      join app_private.compliance_export_templates as p_template
        on p_template.organization_id = p_document.organization_id
       and p_template.property_id = p_document.property_id
       and p_template.id = p_document.template_id
      where p_document.organization_id = p_folio.organization_id
        and p_document.property_id = p_folio.property_id
        and p_document.folio_id = p_folio.id
    ), '[]'::jsonb),
    'unavailable', jsonb_build_object(
      'card_storage_or_processing', 'not_supported',
      'refunds', 'not_supported',
      'government_submission', 'not_supported',
      'legal_compliance_claim', 'requires_external_authority'
    )
  ) into p_response
  from app_private.finance_folios as p_folio
  where p_folio.organization_id = p_access.actor_organization_id
    and p_folio.property_id = p_access.actor_property_id
    and p_folio.id = p_folio_id;

  insert into app_private.audit_events (
    organization_id, property_id, actor_user_id, actor_kind,
    action, outcome, target_type, target_id, request_id
  ) values (
    p_access.actor_organization_id, p_access.actor_property_id,
    p_access.actor_user_id, 'user', 'finance.folio.read', 'succeeded',
    'folio', p_folio_id, p_request_identifier
  );

  return p_response;
end;
$$;

alter function public.finance_get_folio(uuid, uuid) owner to postgres;
revoke all on function public.finance_get_folio(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_get_folio(uuid, uuid) to authenticated;

create or replace function public.finance_get_operational_report(
  p_target_property_id uuid,
  p_range_start date,
  p_range_end date,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_response jsonb;
begin
  select * into strict p_access
  from app_private.require_finance_property_permission(
    p_target_property_id,
    'finance.report.read'
  );

  if p_range_start is null
    or p_range_end is null
    or p_range_end <= p_range_start
    or p_range_end - p_range_start > 366
    or p_request_identifier is null then
    raise exception using
      errcode = '22023',
      message = 'A positive half-open reporting range of at most 366 days and request ID are required';
  end if;

  select jsonb_build_object(
    'currency', 'MAD',
    'range_start', p_range_start,
    'range_end', p_range_end,
    'daily', coalesce(jsonb_agg(jsonb_build_object(
      'business_date', p_day.business_date,
      'active_charge_gross_mad', coalesce((
        select sum(p_charge.net_amount_mad + coalesce((
          select sum(p_tax.tax_amount_mad)
          from app_private.finance_charge_tax_lines as p_tax
          where p_tax.organization_id = p_charge.organization_id
            and p_tax.property_id = p_charge.property_id
            and p_tax.charge_line_id = p_charge.id
        ), 0::numeric))
        from app_private.finance_charge_lines as p_charge
        where p_charge.organization_id = p_access.actor_organization_id
          and p_charge.property_id = p_target_property_id
          and p_charge.service_date = p_day.business_date
          and not exists (
            select 1 from app_private.finance_charge_voids as p_void
            where p_void.organization_id = p_charge.organization_id
              and p_void.property_id = p_charge.property_id
              and p_void.charge_line_id = p_charge.id
          )
      ), 0::numeric),
      'recorded_payment_mad', coalesce((
        select sum(p_payment.amount_mad)
        from app_private.finance_recorded_payments as p_payment
        where p_payment.organization_id = p_access.actor_organization_id
          and p_payment.property_id = p_target_property_id
          and p_payment.business_date = p_day.business_date
          and not exists (
            select 1 from app_private.finance_recorded_payment_voids as p_void
            where p_void.organization_id = p_payment.organization_id
              and p_void.property_id = p_payment.property_id
              and p_void.payment_id = p_payment.id
          )
      ), 0::numeric),
      'issued_invoice_mad', coalesce((
        select sum(p_document.gross_total_mad)
        from app_private.finance_documents as p_document
        where p_document.organization_id = p_access.actor_organization_id
          and p_document.property_id = p_target_property_id
          and p_document.business_date = p_day.business_date
          and p_document.document_kind = 'invoice'
          and p_document.document_status = 'issued'
      ), 0::numeric),
      'issued_credit_note_mad', coalesce((
        select sum(p_document.gross_total_mad)
        from app_private.finance_documents as p_document
        where p_document.organization_id = p_access.actor_organization_id
          and p_document.property_id = p_target_property_id
          and p_document.business_date = p_day.business_date
          and p_document.document_kind = 'credit_note'
          and p_document.document_status = 'issued'
      ), 0::numeric),
      'export_jobs', coalesce((
        select jsonb_object_agg(p_status.job_status, p_status.job_count)
        from (
          select p_job.job_status, count(*) as job_count
          from app_private.compliance_export_jobs as p_job
          where p_job.organization_id = p_access.actor_organization_id
            and p_job.property_id = p_target_property_id
            and p_job.business_date = p_day.business_date
          group by p_job.job_status
        ) as p_status
      ), '{}'::jsonb)
    ) order by p_day.business_date), '[]'::jsonb)
  ) into p_response
  from (
    select (p_range_start + p_series.p_offset)::date as business_date
    from generate_series(
      0,
      (p_range_end - p_range_start) - 1
    ) as p_series(p_offset)
  ) as p_day;

  insert into app_private.audit_events (
    organization_id, property_id, actor_user_id, actor_kind,
    action, outcome, target_type, target_id, request_id
  ) values (
    p_access.actor_organization_id, p_target_property_id,
    p_access.actor_user_id, 'user', 'finance.report.read', 'succeeded',
    'property', p_target_property_id, p_request_identifier
  );

  return p_response;
end;
$$;

alter function public.finance_get_operational_report(uuid, date, date, uuid) owner to postgres;
revoke all on function public.finance_get_operational_report(uuid, date, date, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.finance_get_operational_report(uuid, date, date, uuid)
  to authenticated;

create or replace function public.compliance_create_export_job(
  p_template_id uuid,
  p_business_date date,
  p_snapshot_object_key text,
  p_snapshot_hmac_sha256 bytea,
  p_snapshot_hmac_key_version smallint,
  p_snapshot_record_count integer,
  p_actor_user_id uuid,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_template app_private.compliance_export_templates%rowtype;
  p_command record;
  p_job_id uuid := gen_random_uuid();
begin
  -- The database cannot recompute this HMAC because the key deliberately
  -- stays outside PostgreSQL. Therefore only the trusted snapshot service may
  -- attest the object key/HMAC pair. The service must bind p_actor_user_id to
  -- the upstream AAL2 session; database membership/assignment/permission is
  -- independently rechecked here and the human reviewer remains separate.
  if coalesce((select auth.role()), '') <> 'service_role' then
    raise exception using
      errcode = '42501',
      message = 'A trusted snapshot service is required';
  end if;

  if p_template_id is null or p_actor_user_id is null then
    raise exception using
      errcode = '22023',
      message = 'A template and bound requesting actor are required';
  end if;

  select
    p_actor_user_id as actor_user_id,
    p_source_template.organization_id as actor_organization_id,
    p_source_template.property_id as actor_property_id
    into p_access
  from app_private.compliance_export_templates as p_source_template
  join public.properties as p_property
    on p_property.organization_id = p_source_template.organization_id
   and p_property.id = p_source_template.property_id
   and p_property.lifecycle_status in ('onboarding', 'active')
  join public.organizations as p_organization
    on p_organization.id = p_property.organization_id
   and p_organization.lifecycle_status in ('onboarding', 'active')
  join public.property_assignments as p_assignment
    on p_assignment.organization_id = p_source_template.organization_id
   and p_assignment.property_id = p_source_template.property_id
   and p_assignment.user_id = p_actor_user_id
  join public.organization_memberships as p_membership
    on p_membership.organization_id = p_assignment.organization_id
   and p_membership.user_id = p_assignment.user_id
   and p_membership.membership_status = 'active'
  join public.organization_roles as p_role
    on p_role.organization_id = p_membership.organization_id
   and p_role.id = p_membership.role_id
   and p_role.lifecycle_status = 'active'
  join public.organization_role_permissions as p_permission
    on p_permission.organization_id = p_role.organization_id
   and p_permission.role_id = p_role.id
   and p_permission.permission_key = 'compliance.export.prepare'
  where p_source_template.id = p_template_id;

  if not found then
    raise exception using
      errcode = '42501',
      message = 'The bound actor is not authorized to prepare this export';
  end if;

  if p_business_date is null
    or p_snapshot_object_key is null
    or char_length(p_snapshot_object_key) not between 3 and 512
    or octet_length(p_snapshot_object_key) not between 3 and 512
    or p_snapshot_object_key !~ '^[A-Za-z0-9][A-Za-z0-9._/-]*$'
    or p_snapshot_object_key ~ '[[:space:]]'
    or p_snapshot_object_key ~ '(^|/)\.\.?(/|$)'
    or p_snapshot_object_key ~ '//'
    or octet_length(p_snapshot_hmac_sha256) <> 32
    or p_snapshot_hmac_key_version is null
    or p_snapshot_hmac_key_version <= 0
    or p_snapshot_record_count is null
    or p_snapshot_record_count not between 0 and 1000000 then
    raise exception using
      errcode = '22023',
      message = 'A business date, opaque snapshot object key, versioned HMAC-SHA-256 commitment, and bounded record count are required';
  end if;

  select p_target.* into strict p_template
  from app_private.compliance_export_templates as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_template_id;

  if p_template.template_purpose not in ('compliance_export', 'operational_export')
    or p_template.effective_from > p_business_date then
    raise exception using
      errcode = '55000',
      message = 'The selected template is not an effective export template for this business date';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'compliance.export_job.create'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  insert into app_private.compliance_export_jobs (
    id,
    organization_id,
    property_id,
    template_id,
    template_purpose,
    business_date,
    snapshot_object_key,
    snapshot_hmac_sha256,
    snapshot_hmac_key_version,
    snapshot_record_count,
    created_by_user_id
  ) values (
    p_job_id,
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_template_id,
    p_template.template_purpose,
    p_business_date,
    p_snapshot_object_key,
    p_snapshot_hmac_sha256,
    p_snapshot_hmac_key_version,
    p_snapshot_record_count,
    p_access.actor_user_id
  );

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'compliance.export_job.create',
    'export_job',
    p_job_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'compliance.export_job.created',
    'export_job',
    p_job_id,
    'export_template',
    p_template_id,
    null,
    'pending_review',
    p_request_identifier
  );

  return p_job_id;
end;
$$;

alter function public.compliance_create_export_job(uuid, date, text, bytea, smallint, integer, uuid, uuid) owner to postgres;
revoke all on function public.compliance_create_export_job(uuid, date, text, bytea, smallint, integer, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.compliance_create_export_job(uuid, date, text, bytea, smallint, integer, uuid, uuid)
  to service_role;

create or replace function public.compliance_review_export_job(
  p_export_job_id uuid,
  p_review_decision text,
  p_expected_version bigint,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_access record;
  p_command record;
  p_job app_private.compliance_export_jobs%rowtype;
  p_to_state text;
begin
  select * into strict p_access
  from app_private.resolve_authorized_finance_entity(
    'export_job',
    p_export_job_id,
    'compliance.export.review'
  );

  if p_review_decision not in ('approve', 'supersede')
    or p_expected_version is null then
    raise exception using
      errcode = '22023',
      message = 'A review decision and expected version are required';
  end if;

  select * into strict p_command
  from app_private.begin_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'compliance.export_job.review'
  );

  if p_command.is_replay then
    return p_command.replay_entity_id;
  end if;

  select p_target.* into strict p_job
  from app_private.compliance_export_jobs as p_target
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_export_job_id
  for update;

  if p_job.job_status <> 'pending_review' or p_job.version <> p_expected_version then
    raise exception using errcode = '40001', message = 'The pending export review version is stale';
  end if;

  p_to_state := case when p_review_decision = 'approve' then 'queued' else 'superseded' end;

  update app_private.compliance_export_jobs as p_target
  set
    job_status = p_to_state,
    reviewed_by_user_id = p_access.actor_user_id,
    reviewed_at = statement_timestamp(),
    version = p_target.version + 1
  where p_target.organization_id = p_access.actor_organization_id
    and p_target.property_id = p_access.actor_property_id
    and p_target.id = p_export_job_id;

  perform app_private.complete_finance_command(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    p_request_identifier,
    'compliance.export_job.review',
    'export_job',
    p_export_job_id
  );

  perform app_private.record_finance_business_event(
    p_access.actor_organization_id,
    p_access.actor_property_id,
    p_access.actor_user_id,
    'compliance.export_job.reviewed',
    'export_job',
    p_export_job_id,
    'export_template',
    p_job.template_id,
    'pending_review',
    p_to_state,
    p_request_identifier
  );

  return p_export_job_id;
end;
$$;

alter function public.compliance_review_export_job(uuid, text, bigint, uuid) owner to postgres;
revoke all on function public.compliance_review_export_job(uuid, text, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.compliance_review_export_job(uuid, text, bigint, uuid)
  to authenticated;

create or replace function public.compliance_start_export_generation(
  p_export_job_id uuid,
  p_worker_id uuid,
  p_request_identifier uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_existing_attempt app_private.compliance_export_generation_attempts%rowtype;
  p_existing_outcome app_private.compliance_export_generation_outcomes%rowtype;
  p_job app_private.compliance_export_jobs%rowtype;
  p_template app_private.compliance_export_templates%rowtype;
  p_prior_attempt app_private.compliance_export_generation_attempts%rowtype;
  p_attempt_id uuid := gen_random_uuid();
  p_lease_expires_at timestamptz := statement_timestamp() + interval '5 minutes';
begin
  if coalesce((select auth.role()), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'A trusted export worker is required';
  end if;

  if p_export_job_id is null or p_worker_id is null or p_request_identifier is null then
    raise exception using errcode = '22023', message = 'A job, worker, and request identifier are required';
  end if;

  select p_attempt.* into p_existing_attempt
  from app_private.compliance_export_generation_attempts as p_attempt
  where p_attempt.worker_id = p_worker_id
    and p_attempt.request_id = p_request_identifier;

  if found then
    if p_existing_attempt.export_job_id <> p_export_job_id then
      raise exception using errcode = '22023', message = 'The worker request ID is bound to another generation attempt';
    end if;

    select p_target.* into strict p_job
    from app_private.compliance_export_jobs as p_target
    where p_target.organization_id = p_existing_attempt.organization_id
      and p_target.property_id = p_existing_attempt.property_id
      and p_target.id = p_existing_attempt.export_job_id
    for update;

    select p_result.* into p_existing_outcome
    from app_private.compliance_export_generation_outcomes as p_result
    where p_result.attempt_id = p_existing_attempt.id;

    if found then
      return jsonb_build_object(
        'job_id', p_job.id,
        'attempt_id', p_existing_attempt.id,
        'job_status', p_job.job_status,
        'attempt_outcome', p_existing_outcome.outcome
      );
    end if;

    if p_job.job_status <> 'processing'
      or p_job.leased_by_worker_id <> p_worker_id
      or p_job.attempt_count <> p_existing_attempt.attempt_number
      or p_job.lease_expires_at is null
      or p_job.lease_expires_at <= statement_timestamp()
      or p_existing_attempt.lease_expires_at <> p_job.lease_expires_at then
      raise exception using
        errcode = '55000',
        message = 'The replayed generation attempt no longer owns an active lease';
    end if;

    select p_target.* into strict p_template
    from app_private.compliance_export_templates as p_target
    where p_target.organization_id = p_job.organization_id
      and p_target.property_id = p_job.property_id
      and p_target.id = p_job.template_id;

    return jsonb_build_object(
      'job_id', p_job.id,
      'attempt_id', p_existing_attempt.id,
      'organization_id', p_job.organization_id,
      'property_id', p_job.property_id,
      'business_date', p_job.business_date,
      'template_id', p_template.id,
      'renderer_key', p_template.renderer_key,
      'definition_sha256', encode(p_template.definition_sha256, 'hex'),
      'snapshot_object_key', p_job.snapshot_object_key,
      'snapshot_hmac_sha256', encode(p_job.snapshot_hmac_sha256, 'hex'),
      'snapshot_hmac_key_version', p_job.snapshot_hmac_key_version,
      'snapshot_record_count', p_job.snapshot_record_count,
      'lease_expires_at', p_existing_attempt.lease_expires_at
    );
  end if;

  select p_target.* into strict p_job
  from app_private.compliance_export_jobs as p_target
  where p_target.id = p_export_job_id
  for update;

  select p_target.* into strict p_template
  from app_private.compliance_export_templates as p_target
  where p_target.organization_id = p_job.organization_id
    and p_target.property_id = p_job.property_id
    and p_target.id = p_job.template_id;

  if p_job.job_status = 'processing' and p_job.lease_expires_at <= statement_timestamp() then
    select p_attempt.* into strict p_prior_attempt
    from app_private.compliance_export_generation_attempts as p_attempt
    where p_attempt.organization_id = p_job.organization_id
      and p_attempt.property_id = p_job.property_id
      and p_attempt.export_job_id = p_job.id
      and p_attempt.attempt_number = p_job.attempt_count;

    insert into app_private.compliance_export_generation_outcomes (
      attempt_id, organization_id, property_id, export_job_id,
      worker_id, request_id, outcome, error_code
    ) values (
      p_prior_attempt.id, p_prior_attempt.organization_id, p_prior_attempt.property_id,
      p_prior_attempt.export_job_id, p_prior_attempt.worker_id, p_prior_attempt.request_id,
      'lease_expired', 'worker.lease_expired'
    ) on conflict (attempt_id) do nothing;

    update app_private.compliance_export_jobs as p_target
    set
      job_status = case
        when p_target.attempt_count >= p_template.max_generation_attempts then 'dead_letter'
        else 'queued'
      end,
      leased_by_worker_id = null,
      lease_expires_at = null,
      version = p_target.version + 1
    where p_target.organization_id = p_job.organization_id
      and p_target.property_id = p_job.property_id
      and p_target.id = p_job.id
    returning * into p_job;
  end if;

  if p_job.job_status = 'dead_letter' then
    return jsonb_build_object('job_id', p_job.id, 'job_status', 'dead_letter');
  end if;

  if p_job.job_status <> 'queued'
    or p_job.attempt_count >= p_template.max_generation_attempts then
    raise exception using errcode = '55000', message = 'The export job is not available for generation';
  end if;

  insert into app_private.compliance_export_generation_attempts (
    id, organization_id, property_id, export_job_id, attempt_number,
    worker_id, request_id, lease_expires_at
  ) values (
    p_attempt_id, p_job.organization_id, p_job.property_id, p_job.id,
    p_job.attempt_count + 1, p_worker_id, p_request_identifier,
    p_lease_expires_at
  );

  update app_private.compliance_export_jobs as p_target
  set
    job_status = 'processing',
    attempt_count = p_target.attempt_count + 1,
    leased_by_worker_id = p_worker_id,
    lease_expires_at = p_lease_expires_at,
    version = p_target.version + 1
  where p_target.organization_id = p_job.organization_id
    and p_target.property_id = p_job.property_id
    and p_target.id = p_job.id;

  insert into app_private.audit_events (
    organization_id, property_id, actor_kind, action, outcome,
    target_type, target_id, request_id
  ) values (
    p_job.organization_id, p_job.property_id, 'service',
    'compliance.export_generation.started', 'succeeded',
    'export_job', p_job.id, p_request_identifier
  );

  return jsonb_build_object(
    'job_id', p_job.id,
    'attempt_id', p_attempt_id,
    'organization_id', p_job.organization_id,
    'property_id', p_job.property_id,
    'business_date', p_job.business_date,
    'template_id', p_template.id,
    'renderer_key', p_template.renderer_key,
    'definition_sha256', encode(p_template.definition_sha256, 'hex'),
    'snapshot_object_key', p_job.snapshot_object_key,
    'snapshot_hmac_sha256', encode(p_job.snapshot_hmac_sha256, 'hex'),
    'snapshot_hmac_key_version', p_job.snapshot_hmac_key_version,
    'snapshot_record_count', p_job.snapshot_record_count,
    'lease_expires_at', p_lease_expires_at
  );
end;
$$;

alter function public.compliance_start_export_generation(uuid, uuid, uuid) owner to postgres;
revoke all on function public.compliance_start_export_generation(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.compliance_start_export_generation(uuid, uuid, uuid)
  to service_role;

create or replace function public.compliance_complete_export_generation(
  p_attempt_id uuid,
  p_worker_id uuid,
  p_outcome text,
  p_error_code text,
  p_artifact_object_key text,
  p_artifact_hmac_sha256 bytea,
  p_artifact_hmac_key_version smallint,
  p_artifact_size_bytes bigint,
  p_request_identifier uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict error
declare
  p_existing_outcome app_private.compliance_export_generation_outcomes%rowtype;
  p_attempt app_private.compliance_export_generation_attempts%rowtype;
  p_job app_private.compliance_export_jobs%rowtype;
  p_template app_private.compliance_export_templates%rowtype;
  p_next_status text;
begin
  if coalesce((select auth.role()), '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'A trusted export worker is required';
  end if;

  if p_attempt_id is null
    or p_worker_id is null
    or p_outcome not in ('succeeded', 'retryable_failure', 'permanent_failure')
    or p_request_identifier is null
    or (
      p_outcome = 'succeeded'
      and (
        p_error_code is not null
        or p_artifact_object_key is null
        or char_length(p_artifact_object_key) not between 3 and 512
        or octet_length(p_artifact_object_key) not between 3 and 512
        or p_artifact_object_key !~ '^[A-Za-z0-9][A-Za-z0-9._/-]*$'
        or p_artifact_object_key ~ '[[:space:]]'
        or p_artifact_object_key ~ '(^|/)\.\.?(/|$)'
        or p_artifact_object_key ~ '//'
        or octet_length(p_artifact_hmac_sha256) <> 32
        or p_artifact_hmac_key_version is null
        or p_artifact_hmac_key_version <= 0
        or p_artifact_size_bytes is null
        or p_artifact_size_bytes <= 0
      )
    )
    or (
      p_outcome <> 'succeeded'
      and (
        p_error_code is null
        or p_artifact_object_key is not null
        or p_artifact_hmac_sha256 is not null
        or p_artifact_hmac_key_version is not null
        or p_artifact_size_bytes is not null
      )
    ) then
    raise exception using errcode = '22023', message = 'The generation outcome shape is invalid';
  end if;

  select p_result.* into p_existing_outcome
  from app_private.compliance_export_generation_outcomes as p_result
  where p_result.worker_id = p_worker_id
    and p_result.request_id = p_request_identifier;

  if found then
    if p_existing_outcome.attempt_id <> p_attempt_id then
      raise exception using errcode = '22023', message = 'The completion request ID is bound to another outcome';
    end if;
    return p_existing_outcome.export_job_id;
  end if;

  select p_target.* into strict p_attempt
  from app_private.compliance_export_generation_attempts as p_target
  where p_target.id = p_attempt_id;

  select p_target.* into strict p_job
  from app_private.compliance_export_jobs as p_target
  where p_target.organization_id = p_attempt.organization_id
    and p_target.property_id = p_attempt.property_id
    and p_target.id = p_attempt.export_job_id
  for update;

  select p_target.* into strict p_template
  from app_private.compliance_export_templates as p_target
  where p_target.organization_id = p_job.organization_id
    and p_target.property_id = p_job.property_id
    and p_target.id = p_job.template_id;

  if p_attempt.worker_id <> p_worker_id
    or p_job.job_status <> 'processing'
    or p_job.leased_by_worker_id <> p_worker_id
    or p_job.attempt_count <> p_attempt.attempt_number
    or p_job.lease_expires_at is null
    or p_job.lease_expires_at <= statement_timestamp()
    or p_attempt.lease_expires_at <> p_job.lease_expires_at then
    raise exception using errcode = '55000', message = 'The worker does not own the active generation lease';
  end if;

  insert into app_private.compliance_export_generation_outcomes (
    attempt_id, organization_id, property_id, export_job_id,
    worker_id, request_id, outcome, error_code,
    artifact_object_key, artifact_hmac_sha256,
    artifact_hmac_key_version, artifact_size_bytes
  ) values (
    p_attempt.id, p_attempt.organization_id, p_attempt.property_id,
    p_attempt.export_job_id, p_worker_id, p_request_identifier,
    p_outcome, p_error_code, p_artifact_object_key, p_artifact_hmac_sha256,
    p_artifact_hmac_key_version, p_artifact_size_bytes
  );

  p_next_status := case
    when p_outcome = 'succeeded' then 'generated'
    when p_outcome = 'permanent_failure' then 'dead_letter'
    when p_job.attempt_count >= p_template.max_generation_attempts then 'dead_letter'
    else 'queued'
  end;

  update app_private.compliance_export_jobs as p_target
  set
    job_status = p_next_status,
    leased_by_worker_id = null,
    lease_expires_at = null,
    generated_object_key = case when p_outcome = 'succeeded' then p_artifact_object_key else null end,
    generated_hmac_sha256 = case when p_outcome = 'succeeded' then p_artifact_hmac_sha256 else null end,
    generated_hmac_key_version = case when p_outcome = 'succeeded' then p_artifact_hmac_key_version else null end,
    generated_size_bytes = case when p_outcome = 'succeeded' then p_artifact_size_bytes else null end,
    generated_at = case when p_outcome = 'succeeded' then statement_timestamp() else null end,
    version = p_target.version + 1
  where p_target.organization_id = p_job.organization_id
    and p_target.property_id = p_job.property_id
    and p_target.id = p_job.id;

  insert into app_private.audit_events (
    organization_id, property_id, actor_kind, action, outcome,
    target_type, target_id, request_id, reason_code
  ) values (
    p_job.organization_id, p_job.property_id, 'service',
    'compliance.export_generation.completed',
    case when p_outcome = 'succeeded' then 'succeeded' else 'failed' end,
    'export_job', p_job.id, p_request_identifier, p_error_code
  );

  return p_job.id;
end;
$$;

alter function public.compliance_complete_export_generation(uuid, uuid, text, text, text, bytea, smallint, bigint, uuid) owner to postgres;
revoke all on function public.compliance_complete_export_generation(uuid, uuid, text, text, text, bytea, smallint, bigint, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.compliance_complete_export_generation(uuid, uuid, text, text, text, bytea, smallint, bigint, uuid)
  to service_role;

do $secure_finance_relations$
declare
  p_relation_name text;
  p_relation regclass;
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
    p_relation := p_relation_name::regclass;
    execute format('alter table %s enable row level security', p_relation);
    execute format('alter table %s force row level security', p_relation);
    execute format(
      'revoke all privileges on table %s from public, anon, authenticated, service_role',
      p_relation
    );
  end loop;
end;
$secure_finance_relations$;

-- Deliberately no table policies or direct application-role grants exist.
-- Every human read/write crosses an AAL2, membership, property-assignment, and
-- explicit-permission RPC boundary. Export workers receive only two narrowly
-- scoped service-role RPCs and never direct table access.

commit;
