-- DISPOSABLE-BRANCH ONLY multi-session core PMS concurrency fixture.
-- This setup commits because sessions 008 and 009 must see the same rows.
-- It uses reserved synthetic identities only. Never run it on production.
-- Always run 010 after both sessions finish, even if an expected assertion fails.

\set ON_ERROR_STOP on
begin;
set local statement_timeout = '30s';
set local lock_timeout = '3s';

do $local_vault_bootstrap$
begin
  if to_regclass('vault.decrypted_secrets') is null then
    execute 'create schema if not exists vault authorization postgres';
    execute $ddl$
      create table vault.decrypted_secrets (
        name text not null,
        decrypted_secret text not null
      )
    $ddl$;
    execute $seed$
      insert into vault.decrypted_secrets (name, decrypted_secret)
      values (
        'avenix-pms-command-hmac-v1',
        encode(convert_to(repeat('V', 32), 'UTF8'), 'base64')
      )
    $seed$;
    comment on table vault.decrypted_secrets is
      'AVENIX DISPOSABLE CORE CONCURRENCY VAULT SHIM';
    revoke all privileges on table vault.decrypted_secrets
      from public, anon, authenticated, service_role;
    revoke all on schema vault from public, anon, authenticated, service_role;
  elsif not exists (
    select 1
    from vault.decrypted_secrets as secret
    where secret.name = 'avenix-pms-command-hmac-v1'
  ) then
    raise exception 'The versioned PMS command HMAC key is not provisioned in Vault';
  end if;
end;
$local_vault_bootstrap$;

create table app_private.pms_concurrency_evidence (
  race_key text primary key,
  waited_milliseconds numeric not null,
  observed_outcome text not null,
  recorded_at timestamptz not null default clock_timestamp(),
  constraint pms_concurrency_evidence_wait_ck
    check (waited_milliseconds >= 0),
  constraint pms_concurrency_evidence_outcome_ck
    check (observed_outcome in (
      'exact_replay',
      'primary_serialized',
      'serialization_failure',
      'exclusion_violation'
    ))
);

revoke all privileges on table app_private.pms_concurrency_evidence
  from public, anon, authenticated, service_role;

create or replace function app_private.pms_wait_for_concurrency_gate(
  p_race_key text,
  p_lock_key bigint
)
returns void
language plpgsql
volatile
security invoker
set search_path = ''
as $$
#variable_conflict error
declare
  wait_started_at timestamptz := clock_timestamp();
begin
  loop
    exit when exists (
      select 1
      from pg_catalog.pg_locks as lock_record
      where lock_record.pid <> pg_catalog.pg_backend_pid()
        and lock_record.locktype = 'advisory'
        and lock_record.classid = 0::oid
        and lock_record.objid = p_lock_key::oid
        and lock_record.objsubid = 1
        and not lock_record.granted
    );

    -- Windows process startup plus orchestration can exceed ten seconds before
    -- session B reaches psql. The gate remains deterministic because A proceeds
    -- only after pg_locks proves B is actually waiting on this exact key.
    if clock_timestamp() - wait_started_at > interval '30 seconds' then
      raise exception 'Timed out waiting for concurrency session B readiness: %', p_race_key;
    end if;

    perform pg_catalog.pg_sleep(0.05);
  end loop;
end;
$$;

alter function app_private.pms_wait_for_concurrency_gate(text, bigint) owner to postgres;
revoke all on function app_private.pms_wait_for_concurrency_gate(text, bigint)
  from public, anon, authenticated, service_role;

do $setup$
begin
  if exists (
    select 1
    from public.organizations
    where id = '42000000-0000-4000-8000-000000000001'
       or external_key = 'concurrency-only-pms-tenant'
  ) or exists (
    select 1
    from auth.users
    where id in (
      '42000000-0000-4000-8000-000000000201',
      '42000000-0000-4000-8000-000000000202',
      '42000000-0000-4000-8000-000000000203'
    )
  ) then
    raise exception 'Reserved concurrency fixture already exists; inspect before continuing';
  end if;

  insert into public.organizations (
    id, external_key, display_name, lifecycle_status
  ) values (
    '42000000-0000-4000-8000-000000000001',
    'concurrency-only-pms-tenant',
    'Concurrency-only PMS tenant',
    'onboarding'
  );

  insert into public.organization_onboardings (
    id, organization_id, external_key, source_kind, source_reference,
    asserted_on, confirmation_status
  ) values (
    '42000000-0000-4000-8000-000000000002',
    '42000000-0000-4000-8000-000000000001',
    'concurrency-only-pms-source',
    'approved_import',
    'Disposable concurrency verification fixture',
    current_date,
    'pending_customer_confirmation'
  );

  insert into public.properties (
    id, organization_id, onboarding_id, external_key, display_name, city,
    country_code, declared_unit_count, lifecycle_status
  ) values (
    '42000000-0000-4000-8000-000000000003',
    '42000000-0000-4000-8000-000000000001',
    '42000000-0000-4000-8000-000000000002',
    'concurrency-only-pms-property',
    'Concurrency-only PMS property',
    'Synthetic city',
    'MA', 2, 'onboarding'
  );

  insert into public.unit_categories (
    id, organization_id, property_id, onboarding_id, external_key,
    display_name, declared_unit_count, sort_order, lifecycle_status
  ) values (
    '42000000-0000-4000-8000-000000000004',
    '42000000-0000-4000-8000-000000000001',
    '42000000-0000-4000-8000-000000000003',
    '42000000-0000-4000-8000-000000000002',
    'synthetic-unit', 'Synthetic unit', 2, 10, 'active'
  );

  insert into public.units (
    id, organization_id, property_id, onboarding_id, unit_category_id,
    external_key, display_label, lifecycle_status
  ) values
    (
      '42000000-0000-4000-8000-000000000005',
      '42000000-0000-4000-8000-000000000001',
      '42000000-0000-4000-8000-000000000003',
      '42000000-0000-4000-8000-000000000002',
      '42000000-0000-4000-8000-000000000004',
      'synthetic-unit-a', 'Synthetic Unit A', 'active'
    ),
    (
      '42000000-0000-4000-8000-000000000006',
      '42000000-0000-4000-8000-000000000001',
      '42000000-0000-4000-8000-000000000003',
      '42000000-0000-4000-8000-000000000002',
      '42000000-0000-4000-8000-000000000004',
      'synthetic-unit-b', 'Synthetic Unit B', 'active'
    );

  insert into auth.users (
    id, aud, role, email, email_confirmed_at, raw_app_meta_data,
    raw_user_meta_data, created_at, updated_at
  ) values
    (
      '42000000-0000-4000-8000-000000000201',
      'authenticated', 'authenticated', 'concurrency-a@example.invalid',
      statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb, statement_timestamp(), statement_timestamp()
    ),
    (
      '42000000-0000-4000-8000-000000000202',
      'authenticated', 'authenticated', 'concurrency-b@example.invalid',
      statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb, statement_timestamp(), statement_timestamp()
    ),
    (
      '42000000-0000-4000-8000-000000000203',
      'authenticated', 'authenticated', 'concurrency-owner@example.invalid',
      statement_timestamp(), '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb, statement_timestamp(), statement_timestamp()
    );

  insert into public.organization_roles (
    id, organization_id, external_key, display_name, is_privileged,
    lifecycle_status
  ) values
    (
      '42000000-0000-4000-8000-000000000007',
      '42000000-0000-4000-8000-000000000001',
      'concurrency_owner', 'Concurrency owner', true, 'active'
    ),
    (
      '42000000-0000-4000-8000-000000000008',
      '42000000-0000-4000-8000-000000000001',
      'concurrency_receptionist', 'Concurrency receptionist', false, 'active'
    );

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  )
  select
    '42000000-0000-4000-8000-000000000001',
    '42000000-0000-4000-8000-000000000007',
    permission.permission_key
  from (values
    ('pms.workspace.read'), ('pms.inventory.configure'),
    ('pms.reservation.manage'), ('pms.occupant.read'),
    ('pms.occupant.manage'), ('pms.stay.transition'),
    ('pms.unit_status.manage'), ('pms.unit_block.manage'),
    ('pms.audit.read')
  ) as permission(permission_key);

  insert into public.organization_role_permissions (
    organization_id, role_id, permission_key
  )
  select
    '42000000-0000-4000-8000-000000000001',
    '42000000-0000-4000-8000-000000000008',
    permission.permission_key
  from (values
    ('pms.workspace.read'), ('pms.reservation.manage'),
    ('pms.occupant.read'), ('pms.occupant.manage'),
    ('pms.stay.transition'), ('pms.unit_status.manage'),
    ('pms.unit_block.manage')
  ) as permission(permission_key);

  insert into public.organization_memberships (
    organization_id, user_id, role_id, membership_status
  ) values
    (
      '42000000-0000-4000-8000-000000000001',
      '42000000-0000-4000-8000-000000000201',
      '42000000-0000-4000-8000-000000000008', 'active'
    ),
    (
      '42000000-0000-4000-8000-000000000001',
      '42000000-0000-4000-8000-000000000202',
      '42000000-0000-4000-8000-000000000008', 'active'
    ),
    (
      '42000000-0000-4000-8000-000000000001',
      '42000000-0000-4000-8000-000000000203',
      '42000000-0000-4000-8000-000000000007', 'active'
    );

  insert into public.property_assignments (
    organization_id, property_id, user_id
  ) values
    ('42000000-0000-4000-8000-000000000001', '42000000-0000-4000-8000-000000000003', '42000000-0000-4000-8000-000000000201'),
    ('42000000-0000-4000-8000-000000000001', '42000000-0000-4000-8000-000000000003', '42000000-0000-4000-8000-000000000202'),
    ('42000000-0000-4000-8000-000000000001', '42000000-0000-4000-8000-000000000003', '42000000-0000-4000-8000-000000000203');

  insert into app_private.unit_operational_statuses (
    organization_id, property_id, unit_id, operational_status,
    changed_by_user_id
  ) values
    ('42000000-0000-4000-8000-000000000001', '42000000-0000-4000-8000-000000000003', '42000000-0000-4000-8000-000000000005', 'ready', '42000000-0000-4000-8000-000000000203'),
    ('42000000-0000-4000-8000-000000000001', '42000000-0000-4000-8000-000000000003', '42000000-0000-4000-8000-000000000006', 'ready', '42000000-0000-4000-8000-000000000203');

  update public.organization_onboardings
  set confirmation_status = 'confirmed_by_customer',
      confirmed_at = statement_timestamp(),
      confirmed_by_user_id = '42000000-0000-4000-8000-000000000203',
      confirmation_reference = 'Disposable concurrency verification only'
  where organization_id = '42000000-0000-4000-8000-000000000001'
    and id = '42000000-0000-4000-8000-000000000002';

  update public.organizations
  set lifecycle_status = 'active'
  where id = '42000000-0000-4000-8000-000000000001';

  update public.properties
  set lifecycle_status = 'active', timezone_name = 'Africa/Casablanca'
  where organization_id = '42000000-0000-4000-8000-000000000001'
    and id = '42000000-0000-4000-8000-000000000003';

  set constraints
    public.properties_inventory_total_check,
    public.organization_onboardings_active_property_check,
    public.unit_categories_inventory_total_check,
    public.units_inventory_total_check
  immediate;
end;
$setup$;

commit;
