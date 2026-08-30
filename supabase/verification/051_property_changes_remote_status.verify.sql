-- Read-only hosted status check for the property-change release boundary.
-- Returns catalog/ledger state only; it reads no client, identity, or operational records.

begin read only;
set local statement_timeout = '15s';
set local lock_timeout = '2s';
set local search_path = '';

select
  (select count(*)
   from supabase_migrations.schema_migrations) as migration_count,
  exists (
    select 1
    from supabase_migrations.schema_migrations
    where version = '20260828000006'
      and name = 'property_profile_and_capacity_changes'
  ) as migration_006_recorded,
  to_regprocedure(
    'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)'
  ) is not null as control_property_update_available,
  to_regprocedure(
    'public.property_expand_inventory(uuid,jsonb,uuid)'
  ) is not null as property_capacity_expansion_available,
  to_regclass('app_private.control_property_profile_change_receipts') is not null
    as control_change_receipts_available,
  to_regclass('app_private.property_capacity_change_receipts') is not null
    as capacity_change_receipts_available;

rollback;
