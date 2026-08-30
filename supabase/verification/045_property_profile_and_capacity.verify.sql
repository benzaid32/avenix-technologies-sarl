-- Read-only catalog verification for migration 006.
-- Safe on a reviewed target because the transaction is explicitly read only.

begin read only;
set local statement_timeout = '15s';
set local lock_timeout = '2s';

do $verify$
declare
  function_record record;
begin
  if to_regclass('app_private.control_property_profile_change_receipts') is null
    or to_regclass('app_private.property_capacity_change_receipts') is null
    or to_regprocedure('public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)') is null
    or to_regprocedure('public.property_expand_inventory(uuid,jsonb,uuid)') is null then
    raise exception 'Migration 006 objects are incomplete';
  end if;

  if not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.control_property_profile_change_receipts'::regclass
    )
    or not (
      select table_class.relrowsecurity and table_class.relforcerowsecurity
      from pg_catalog.pg_class as table_class
      where table_class.oid = 'app_private.property_capacity_change_receipts'::regclass
    ) then
    raise exception 'Migration 006 receipt tables must use forced RLS';
  end if;

  for function_record in
    select
      procedure.oid::regprocedure::text as signature,
      procedure.prosecdef,
      procedure.proconfig
    from pg_catalog.pg_proc as procedure
    where procedure.oid in (
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)'::regprocedure,
      'public.property_expand_inventory(uuid,jsonb,uuid)'::regprocedure
    )
  loop
    if not function_record.prosecdef
      or coalesce(pg_catalog.array_to_string(function_record.proconfig, ','), '')
        not in ('search_path=', 'search_path=""') then
      raise exception 'Function % must be SECURITY DEFINER with an empty search_path',
        function_record.signature;
    end if;
  end loop;

  if not has_function_privilege(
      'authenticated',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.control_update_onboarding_property(uuid,timestamptz,text,text,text,text,jsonb,uuid)',
      'EXECUTE'
    )
    or not has_function_privilege(
      'authenticated',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'anon',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    )
    or has_function_privilege(
      'service_role',
      'public.property_expand_inventory(uuid,jsonb,uuid)',
      'EXECUTE'
    ) then
    raise exception 'Migration 006 function grants are incorrect';
  end if;

  if has_table_privilege(
      'authenticated', 'app_private.control_property_profile_change_receipts', 'SELECT'
    )
    or has_table_privilege(
      'authenticated', 'app_private.property_capacity_change_receipts', 'SELECT'
    )
    or has_table_privilege(
      'service_role', 'app_private.control_property_profile_change_receipts', 'SELECT'
    )
    or has_table_privilege(
      'service_role', 'app_private.property_capacity_change_receipts', 'SELECT'
    ) then
    raise exception 'Migration 006 private receipt tables expose direct reads';
  end if;
end;
$verify$;

rollback;
