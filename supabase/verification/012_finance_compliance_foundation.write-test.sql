-- Rollback-only PG17 behavioral verification for proposal 005.
-- All identities and values are reserved synthetic test fixtures. The entire
-- transaction rolls back; never replace them with a customer, guest, payment,
-- tax authority, or official export record.

begin;
set local statement_timeout = '45s';
set local lock_timeout = '3s';
set local search_path = public, extensions, pg_catalog;

select plan(1);

do $setup$
declare
  p_organization_id constant uuid := '50000000-0000-4000-8000-000000000001';
  p_onboarding_id constant uuid := '50000000-0000-4000-8000-000000000002';
  p_property_id constant uuid := '50000000-0000-4000-8000-000000000003';
  p_category_id constant uuid := '50000000-0000-4000-8000-000000000004';
  p_unit_id constant uuid := '50000000-0000-4000-8000-000000000005';
  p_role_id constant uuid := '50000000-0000-4000-8000-000000000006';
  p_user_id constant uuid := '50000000-0000-4000-8000-000000000007';
  p_reservation_id constant uuid := '50000000-0000-4000-8000-000000000008';
  p_other_organization_id constant uuid := '50000000-0000-4000-8000-000000000009';
  p_other_onboarding_id constant uuid := '50000000-0000-4000-8000-00000000000a';
  p_other_property_id constant uuid := '50000000-0000-4000-8000-00000000000b';
begin
  if exists (
    select 1 from public.organizations
    where id in (p_organization_id, p_other_organization_id)
  ) or exists (
    select 1 from auth.users where id = p_user_id
  ) then
    raise exception 'Reserved finance verification fixture already exists';
  end if;

  insert into public.organizations (id, external_key, display_name, lifecycle_status)
  values
    (p_organization_id, 'rollback-only-finance-tenant', 'Rollback-only finance tenant', 'onboarding'),
    (p_other_organization_id, 'rollback-only-finance-other', 'Rollback-only finance other tenant', 'onboarding');

  insert into public.organization_onboardings (
    id, organization_id, external_key, source_kind, source_reference,
    asserted_on, confirmation_status
  ) values
    (
      p_onboarding_id, p_organization_id, 'rollback-only-finance-source',
      'customer_confirmation', 'Rollback-only synthetic finance verification',
      current_date, 'pending_customer_confirmation'
    ),
    (
      p_other_onboarding_id, p_other_organization_id, 'rollback-only-finance-other-source',
      'customer_confirmation', 'Rollback-only synthetic isolation verification',
      current_date, 'pending_customer_confirmation'
    );

  insert into public.properties (
    id, organization_id, onboarding_id, external_key, display_name, city,
    country_code, timezone_name, declared_unit_count, lifecycle_status
  ) values
    (
      p_property_id, p_organization_id, p_onboarding_id,
      'rollback-only-finance-property', 'Rollback-only finance property',
      'Synthetic city', 'MA', 'Africa/Casablanca', 1, 'onboarding'
    ),
    (
      p_other_property_id, p_other_organization_id, p_other_onboarding_id,
      'rollback-only-finance-other-property', 'Rollback-only finance other property',
      'Synthetic city', 'MA', 'Africa/Casablanca', 1, 'onboarding'
    );

  insert into public.unit_categories (
    id, organization_id, property_id, onboarding_id, external_key,
    display_name, declared_unit_count, lifecycle_status
  ) values (
    p_category_id, p_organization_id, p_property_id, p_onboarding_id,
    'synthetic_unit', 'Synthetic unit', 1, 'active'
  );

  insert into public.units (
    id, organization_id, property_id, onboarding_id, unit_category_id,
    external_key, display_label, lifecycle_status
  ) values (
    p_unit_id, p_organization_id, p_property_id, p_onboarding_id,
    p_category_id, 'synthetic-unit-1', 'Synthetic Unit 1', 'active'
  );

  insert into auth.users (
    id, aud, role, email, email_confirmed_at, raw_app_meta_data,
    raw_user_meta_data, created_at, updated_at
  ) values (
    p_user_id, 'authenticated', 'authenticated',
    'finance-owner@example.invalid', statement_timestamp(),
    '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
    statement_timestamp(), statement_timestamp()
  );

  insert into public.organization_roles (
    id, organization_id, external_key, display_name, is_privileged, lifecycle_status
  ) values (
    p_role_id, p_organization_id, 'verification_finance_owner',
    'Verification finance owner', true, 'active'
  );

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  )
  select p_organization_id, p_role_id, p_permission.permission_key
  from (values
    ('finance.tax.configure'),
    ('finance.payment.configure'),
    ('finance.numbering.configure'),
    ('finance.folio.manage'),
    ('finance.folio.close'),
    ('finance.payment.record'),
    ('finance.document.reserve'),
    ('finance.document.issue'),
    ('finance.credit_note.issue'),
    ('finance.workspace.read'),
    ('finance.report.read'),
    ('compliance.template.configure'),
    ('compliance.export.prepare'),
    ('compliance.export.review')
  ) as p_permission(permission_key);

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values (p_organization_id, p_user_id, p_role_id, 'active');

  insert into public.property_assignments (organization_id, property_id, user_id)
  values (p_organization_id, p_property_id, p_user_id);

  insert into app_private.room_allocations (
    id, organization_id, property_id, unit_id, allocation_kind,
    allocation_status, starts_on, ends_on, booking_kind,
    created_by_user_id, updated_by_user_id
  ) values (
    p_reservation_id, p_organization_id, p_property_id, p_unit_id,
    'reservation', 'confirmed', current_date, current_date + 3,
    'advance', p_user_id, p_user_id
  );

  perform set_config('avenix_test.finance_organization_id', p_organization_id::text, true);
  perform set_config('avenix_test.finance_property_id', p_property_id::text, true);
  perform set_config('avenix_test.finance_other_property_id', p_other_property_id::text, true);
  perform set_config('avenix_test.finance_user_id', p_user_id::text, true);
  perform set_config('avenix_test.finance_reservation_id', p_reservation_id::text, true);
end;
$setup$;

select set_config(
  'request.jwt.claims',
  '{"sub":"50000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal1"}',
  true
);
set local role authenticated;

do $aal1_denial$
declare
  p_denied boolean := false;
begin
  begin
    perform public.finance_get_operational_report(
      current_setting('avenix_test.finance_property_id')::uuid,
      current_date,
      current_date + 1,
      '51000000-0000-4000-8000-000000000001'
    );
  exception when insufficient_privilege then
    p_denied := true;
  end;

  if not p_denied then
    raise exception 'AAL1 financial reporting was not denied';
  end if;
end;
$aal1_denial$;

select set_config(
  'request.jwt.claims',
  '{"sub":"50000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal2"}',
  true
);

do $human_lifecycle$
declare
  p_property_id uuid := current_setting('avenix_test.finance_property_id')::uuid;
  p_reservation_id uuid := current_setting('avenix_test.finance_reservation_id')::uuid;
  p_tax_configuration_id uuid;
  p_replay_id uuid;
  p_payment_method_id uuid;
  p_invoice_series_id uuid;
  p_credit_series_id uuid;
  p_invoice_template_id uuid;
  p_credit_template_id uuid;
  p_export_template_id uuid;
  p_folio_id uuid;
  p_voidable_charge_id uuid;
  p_first_charge_id uuid;
  p_second_charge_id uuid;
  p_first_invoice_id uuid;
  p_first_invoice_line_id uuid;
  p_credit_note_id uuid;
  p_abandoned_document_id uuid;
  p_second_invoice_id uuid;
  p_payment_id uuid;
  p_replacement_payment_id uuid;
  p_folio jsonb;
  p_report jsonb;
  p_denied boolean;
begin
  p_tax_configuration_id := public.finance_register_tax_configuration(
    p_property_id,
    current_date - 1,
    'SYNTHETIC-AUTHORITY-001',
    jsonb_build_array(jsonb_build_object(
      'charge_key', 'synthetic_charge',
      'display_label', 'Synthetic charge',
      'rules', jsonb_build_array(
        jsonb_build_object(
          'rule_key', 'synthetic_percentage',
          'display_label', 'Synthetic percentage',
          'calculation_kind', 'percentage_of_line_net',
          'rate_percent', 7.125000
        ),
        jsonb_build_object(
          'rule_key', 'synthetic_fixed',
          'display_label', 'Synthetic fixed amount',
          'calculation_kind', 'fixed_per_unit',
          'fixed_amount_mad', 1.23
        )
      )
    )),
    '51000000-0000-4000-8000-000000000002'
  );

  p_replay_id := public.finance_register_tax_configuration(
    p_property_id,
    current_date - 1,
    'SYNTHETIC-AUTHORITY-001',
    jsonb_build_array(jsonb_build_object(
      'charge_key', 'synthetic_charge',
      'display_label', 'Synthetic charge',
      'rules', jsonb_build_array(
        jsonb_build_object(
          'rule_key', 'synthetic_percentage',
          'display_label', 'Synthetic percentage',
          'calculation_kind', 'percentage_of_line_net',
          'rate_percent', 7.125000
        ),
        jsonb_build_object(
          'rule_key', 'synthetic_fixed',
          'display_label', 'Synthetic fixed amount',
          'calculation_kind', 'fixed_per_unit',
          'fixed_amount_mad', 1.23
        )
      )
    )),
    '51000000-0000-4000-8000-000000000002'
  );

  if p_replay_id <> p_tax_configuration_id then
    raise exception 'Tax configuration request replay changed the result identity';
  end if;

  p_payment_method_id := public.finance_register_payment_method_version(
    p_property_id, 'cash_recorded', current_date - 1, true,
    'SYNTHETIC-AUTHORITY-002',
    '51000000-0000-4000-8000-000000000003'
  );

  p_invoice_series_id := public.finance_register_number_series(
    p_property_id, 'invoice', 'synthetic_invoice_series', current_date - 1,
    100, 'SYNTHETIC-AUTHORITY-003',
    '51000000-0000-4000-8000-000000000004'
  );

  p_credit_series_id := public.finance_register_number_series(
    p_property_id, 'credit_note', 'synthetic_credit_series', current_date - 1,
    500, 'SYNTHETIC-AUTHORITY-004',
    '51000000-0000-4000-8000-000000000005'
  );

  p_invoice_template_id := public.compliance_register_export_template(
    p_property_id, 'synthetic_invoice', 'invoice', current_date - 1,
    'synthetic.invoice.v1', decode(repeat('11', 32), 'hex'), 3::smallint,
    'SYNTHETIC-AUTHORITY-005',
    '51000000-0000-4000-8000-000000000006'
  );

  p_credit_template_id := public.compliance_register_export_template(
    p_property_id, 'synthetic_credit', 'credit_note', current_date - 1,
    'synthetic.credit.v1', decode(repeat('22', 32), 'hex'), 3::smallint,
    'SYNTHETIC-AUTHORITY-006',
    '51000000-0000-4000-8000-000000000007'
  );

  p_export_template_id := public.compliance_register_export_template(
    p_property_id, 'synthetic_compliance', 'compliance_export', current_date - 1,
    'synthetic.compliance.v1', decode(repeat('33', 32), 'hex'), 2::smallint,
    'SYNTHETIC-AUTHORITY-007',
    '51000000-0000-4000-8000-000000000008'
  );

  p_folio_id := public.finance_open_folio(
    p_reservation_id,
    '51000000-0000-4000-8000-000000000009'
  );

  if public.finance_open_folio(
    p_reservation_id,
    '51000000-0000-4000-8000-000000000009'
  ) <> p_folio_id then
    raise exception 'Folio request replay changed the result identity';
  end if;

  p_voidable_charge_id := public.finance_add_charge(
    p_folio_id, current_date, 'synthetic_charge', 1, 10.00,
    '51000000-0000-4000-8000-00000000000a'
  );

  perform public.finance_void_charge(
    p_voidable_charge_id, 'synthetic.correction',
    '51000000-0000-4000-8000-00000000000b'
  );

  p_first_charge_id := public.finance_add_charge(
    p_folio_id, current_date, 'synthetic_charge', 2, 100.00,
    '51000000-0000-4000-8000-00000000000c'
  );

  p_replay_id := public.finance_add_charge(
    p_folio_id, current_date, 'synthetic_charge', 2, 100.00,
    '51000000-0000-4000-8000-00000000000c'
  );
  if p_replay_id <> p_first_charge_id then
    raise exception 'Charge replay changed the result identity';
  end if;

  p_first_invoice_id := public.finance_reserve_document_number(
    p_folio_id, 'invoice', current_date, null,
    '51000000-0000-4000-8000-00000000000d'
  );

  perform public.finance_issue_invoice(
    p_first_invoice_id, array[p_first_charge_id], 1,
    '51000000-0000-4000-8000-00000000000e'
  );

  p_folio := public.finance_get_folio(
    p_folio_id,
    '51000000-0000-4000-8000-000000000030'
  );

  select (p_line.value ->> 'id')::uuid into strict p_first_invoice_line_id
  from jsonb_array_elements(p_folio -> 'documents') as p_document(value)
  cross join lateral jsonb_array_elements(p_document.value -> 'lines') as p_line(value)
  where (p_document.value ->> 'id')::uuid = p_first_invoice_id;

  p_denied := false;
  begin
    perform public.finance_void_charge(
      p_first_charge_id, 'synthetic.illegal_void',
      '51000000-0000-4000-8000-00000000000f'
    );
  exception when object_not_in_prerequisite_state then
    p_denied := true;
  end;
  if not p_denied then
    raise exception 'An invoiced charge was voided instead of using a credit note';
  end if;

  p_credit_note_id := public.finance_reserve_document_number(
    p_folio_id, 'credit_note', current_date, p_first_invoice_id,
    '51000000-0000-4000-8000-000000000010'
  );

  perform public.finance_issue_credit_note(
    p_credit_note_id, array[p_first_invoice_line_id], 1,
    '51000000-0000-4000-8000-000000000011'
  );

  p_abandoned_document_id := public.finance_reserve_document_number(
    p_folio_id, 'invoice', current_date, null,
    '51000000-0000-4000-8000-000000000012'
  );
  perform public.finance_abandon_document_number(
    p_abandoned_document_id, 1, 'synthetic.not_issued',
    '51000000-0000-4000-8000-000000000013'
  );

  p_second_charge_id := public.finance_add_charge(
    p_folio_id, current_date, 'synthetic_charge', 1, 50.00,
    '51000000-0000-4000-8000-000000000014'
  );

  p_second_invoice_id := public.finance_reserve_document_number(
    p_folio_id, 'invoice', current_date, null,
    '51000000-0000-4000-8000-000000000015'
  );
  perform public.finance_issue_invoice(
    p_second_invoice_id, array[p_second_charge_id], 1,
    '51000000-0000-4000-8000-000000000016'
  );

  p_folio := public.finance_get_folio(
    p_folio_id,
    '51000000-0000-4000-8000-000000000031'
  );

  if (
    select (p_document.value ->> 'sequence_number')::bigint
    from jsonb_array_elements(p_folio -> 'documents') as p_document(value)
    where (p_document.value ->> 'id')::uuid = p_second_invoice_id
  ) <> 102 then
    raise exception 'Abandoned invoice number was reused or sequence was not monotonic';
  end if;

  p_payment_id := public.finance_record_non_card_payment(
    p_folio_id, current_date, 'cash_recorded', 54.79,
    '51000000-0000-4000-8000-000000000017'
  );
  perform public.finance_void_recorded_payment(
    p_payment_id, 'synthetic.record_correction',
    '51000000-0000-4000-8000-000000000018'
  );
  p_replacement_payment_id := public.finance_record_non_card_payment(
    p_folio_id, current_date, 'cash_recorded', 54.79,
    '51000000-0000-4000-8000-000000000019'
  );

  p_folio := public.finance_get_folio(
    p_folio_id,
    '51000000-0000-4000-8000-00000000001a'
  );
  if p_folio ->> 'currency' <> 'MAD'
    or (p_folio -> 'folio' ->> 'balance_mad')::numeric <> 0.00::numeric
    or p_folio -> 'unavailable' ->> 'refunds' <> 'not_supported' then
    raise exception 'Folio read did not preserve exact balance or fail-closed boundaries';
  end if;

  p_report := public.finance_get_operational_report(
    p_property_id, current_date, current_date + 1,
    '51000000-0000-4000-8000-00000000001b'
  );
  if p_report ->> 'currency' <> 'MAD'
    or jsonb_array_length(p_report -> 'daily') <> 1 then
    raise exception 'Operational report did not return the exact requested real-state date range';
  end if;

  p_denied := false;
  begin
    perform public.finance_get_operational_report(
      current_setting('avenix_test.finance_other_property_id')::uuid,
      current_date, current_date + 1,
      '51000000-0000-4000-8000-00000000001c'
    );
  exception when insufficient_privilege then
    p_denied := true;
  end;
  if not p_denied then
    raise exception 'Financial report crossed into an unauthorized tenant';
  end if;

  p_denied := false;
  begin
    perform public.compliance_create_export_job(
      p_export_template_id,
      current_date,
      'synthetic/export/snapshot.bin',
      decode(repeat('44', 32), 'hex'),
      1::smallint,
      0,
      current_setting('avenix_test.finance_user_id')::uuid,
      '51000000-0000-4000-8000-00000000001d'
    );
  exception when insufficient_privilege then
    p_denied := true;
  end;
  if not p_denied then
    raise exception 'An authenticated browser role supplied an untrusted snapshot HMAC';
  end if;

  perform set_config('avenix_test.finance_folio_id', p_folio_id::text, true);
  perform set_config('avenix_test.finance_export_template_id', p_export_template_id::text, true);

  perform public.finance_close_folio(
    p_folio_id, 1,
    '51000000-0000-4000-8000-00000000001e'
  );
end;
$human_lifecycle$;

reset role;
select set_config(
  'request.jwt.claims',
  '{"role":"service_role","aal":"aal2"}',
  true
);
set local role service_role;

do $trusted_snapshot_create$
declare
  p_job_id uuid;
  p_rejected boolean := false;
begin
  begin
    perform public.compliance_create_export_job(
      current_setting('avenix_test.finance_export_template_id')::uuid,
      current_date,
      repeat('a', 513),
      decode(repeat('44', 32), 'hex'),
      1::smallint,
      0,
      current_setting('avenix_test.finance_user_id')::uuid,
      '51000000-0000-4000-8000-00000000002f'
    );
  exception when invalid_parameter_value then
    p_rejected := true;
  end;

  if not p_rejected then
    raise exception 'A snapshot object key longer than 512 ASCII bytes was accepted';
  end if;

  p_job_id := public.compliance_create_export_job(
    current_setting('avenix_test.finance_export_template_id')::uuid,
    current_date,
    'synthetic/export/snapshot.bin',
    decode(repeat('44', 32), 'hex'),
    1::smallint,
    0,
    current_setting('avenix_test.finance_user_id')::uuid,
    '51000000-0000-4000-8000-00000000001f'
  );

  perform set_config('avenix_test.finance_export_job_id', p_job_id::text, true);
end;
$trusted_snapshot_create$;

reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"50000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal2"}',
  true
);
set local role authenticated;

select public.compliance_review_export_job(
  current_setting('avenix_test.finance_export_job_id')::uuid,
  'approve',
  1,
  '51000000-0000-4000-8000-000000000020'
);

reset role;
select set_config(
  'request.jwt.claims',
  '{"role":"service_role","aal":"aal2"}',
  true
);
set local role service_role;

do $worker_lifecycle$
declare
  p_job_id uuid := current_setting('avenix_test.finance_export_job_id')::uuid;
  p_worker_id constant uuid := '52000000-0000-4000-8000-000000000001';
  p_started jsonb;
begin
  p_started := public.compliance_start_export_generation(
    p_job_id,
    p_worker_id,
    '52000000-0000-4000-8000-000000000002'
  );

  if (
    public.compliance_start_export_generation(
      p_job_id,
      p_worker_id,
      '52000000-0000-4000-8000-000000000002'
    ) ->> 'attempt_id'
  ) <> (p_started ->> 'attempt_id') then
    raise exception 'Export generation start replay changed the attempt';
  end if;

  perform public.compliance_complete_export_generation(
    (p_started ->> 'attempt_id')::uuid,
    p_worker_id,
    'succeeded',
    null,
    'synthetic/export/output.bin',
    decode(repeat('55', 32), 'hex'),
    1::smallint,
    128,
    '52000000-0000-4000-8000-000000000003'
  );

  perform public.compliance_complete_export_generation(
    (p_started ->> 'attempt_id')::uuid,
    p_worker_id,
    'succeeded',
    null,
    'synthetic/export/output.bin',
    decode(repeat('55', 32), 'hex'),
    1::smallint,
    128,
    '52000000-0000-4000-8000-000000000003'
  );
end;
$worker_lifecycle$;

reset role;

do $postconditions$
declare
  p_organization_id uuid := current_setting('avenix_test.finance_organization_id')::uuid;
  p_property_id uuid := current_setting('avenix_test.finance_property_id')::uuid;
  p_job_id uuid := current_setting('avenix_test.finance_export_job_id')::uuid;
  p_denied boolean := false;
  p_observed_count integer;
begin
  select count(*) into p_observed_count
  from app_private.finance_command_receipts as p_receipt
  where p_receipt.organization_id = p_organization_id
    and p_receipt.property_id = p_property_id
    and p_receipt.request_id = '51000000-0000-4000-8000-00000000000c';

  if p_observed_count <> 1 then
    raise exception 'Idempotent charge replay created duplicate command receipts';
  end if;

  if (
    select count(*)
    from app_private.finance_charge_dispositions as p_disposition
    where p_disposition.organization_id = p_organization_id
      and p_disposition.property_id = p_property_id
  ) <> 3 or exists (
    select 1
    from app_private.finance_charge_dispositions as p_disposition
    where p_disposition.organization_id = p_organization_id
      and p_disposition.property_id = p_property_id
      and (
        (
          p_disposition.disposition_kind = 'voided'
          and not exists (
            select 1 from app_private.finance_charge_voids as p_void
            where p_void.organization_id = p_disposition.organization_id
              and p_void.property_id = p_disposition.property_id
              and p_void.charge_line_id = p_disposition.charge_line_id
          )
        )
        or (
          p_disposition.disposition_kind = 'invoiced'
          and not exists (
            select 1 from app_private.finance_document_lines as p_line
            where p_line.organization_id = p_disposition.organization_id
              and p_line.property_id = p_disposition.property_id
              and p_line.document_id = p_disposition.document_id
              and p_line.source_charge_line_id = p_disposition.charge_line_id
          )
        )
      )
  ) then
    raise exception 'Charge disposition claims do not exactly match void/invoice outcomes';
  end if;

  if (
    select p_job.job_status
    from app_private.compliance_export_jobs as p_job
    where p_job.id = p_job_id
  ) <> 'generated' then
    raise exception 'Human-reviewed export job did not reach generated state';
  end if;

  begin
    update app_private.finance_business_events
    set event_type = event_type
    where organization_id = p_organization_id
      and property_id = p_property_id;
  exception when object_not_in_prerequisite_state then
    p_denied := true;
  end;
  if not p_denied then
    raise exception 'Append-only finance events accepted an update';
  end if;

  if exists (
    select 1
    from information_schema.columns as p_column
    where p_column.table_schema = 'app_private'
      and p_column.table_name = 'finance_command_receipts'
      and (
        p_column.data_type in ('json','jsonb','numeric')
        or p_column.column_name ~ '(hash|amount|label|description|payer|guest|invoice_text)'
      )
  ) then
    raise exception 'Finance command receipt contains sensitive values or a derived input digest';
  end if;
end;
$postconditions$;

select pass('rollback-only finance, credit, non-card recording, reporting, export review/outbox, isolation, and immutability checks passed');
select * from finish();

rollback;
