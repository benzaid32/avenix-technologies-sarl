-- Read-only hosted postflight for migration 004 plus founder registration 006.
-- Outputs counts and states only; never outputs an identity or hotel record.

set statement_timeout = '15s';
set lock_timeout = '3s';
set search_path = '';

do $verify$
begin
  if (select count(*) from supabase_migrations.schema_migrations) <> 4
    or not exists (
      select 1
      from supabase_migrations.schema_migrations
      where version = '20260826000004'
    ) then
    raise exception 'Founder Control migration ledger is incomplete';
  end if;

  if to_regclass('app_private.control_platform_owners') is null
    or to_regclass('app_private.control_owner_access_receipts') is null
    or to_regclass('app_private.control_platform_audit_events') is null
    or to_regprocedure('public.control_operator_context()') is null
    or to_regprocedure('public.control_recovery_target_is_owner(text)') is null
    or to_regprocedure('public.control_recovery_identity_is_owner()') is null
    or to_regprocedure('public.control_recovery_identity_can_reset()') is null
    or to_regprocedure('public.control_prepare_initial_owner_access(uuid,text,uuid)') is null
    or to_regprocedure('public.control_start_initial_owner_delivery_for_property(uuid,uuid,uuid)') is null then
    raise exception 'Founder Control objects are incomplete';
  end if;

  if (select count(*) from app_private.control_platform_owners) <> 1
    or (select count(*)
          from app_private.control_platform_owners
         where principal_status = 'active'
           and active_from <= statement_timestamp()
           and expires_at > statement_timestamp()) <> 1 then
    raise exception 'Exactly one active platform owner is required';
  end if;

  if (select count(*) from auth.users) <> 1
    or (select count(*)
          from auth.mfa_factors
         where factor_type = 'totp' and status = 'verified') <> 1
    or exists (select 1 from public.organization_memberships)
    or exists (select 1 from public.property_assignments) then
    raise exception 'Founder Auth separation postcondition failed';
  end if;

  if exists (
    select 1
    from app_private.control_platform_owners as owner_principal
    join public.organization_memberships as membership
      on membership.user_id = owner_principal.user_id
  ) then
    raise exception 'A platform owner also has hotel membership';
  end if;

  if (select count(*) from app_private.control_owner_access_receipts) <> 0 then
    raise exception 'The release operation must not prepare owner access';
  end if;

  if not exists (
    select 1
    from app_private.control_platform_audit_events
    where action = 'control.platform_owner.register'
      and outcome = 'succeeded'
  ) then
    raise exception 'Platform-owner registration audit evidence is missing';
  end if;

  if has_function_privilege('anon', 'public.control_operator_context()', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.control_operator_context()', 'EXECUTE')
    or has_function_privilege('authenticated', 'public.control_recovery_target_is_owner(text)', 'EXECUTE')
    or not has_function_privilege('service_role', 'public.control_recovery_target_is_owner(text)', 'EXECUTE')
    or has_function_privilege('service_role', 'public.control_prepare_initial_owner_access(uuid,text,uuid)', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.control_prepare_initial_owner_access(uuid,text,uuid)', 'EXECUTE')
    or has_function_privilege('authenticated', 'public.control_start_initial_owner_delivery_for_property(uuid,uuid,uuid)', 'EXECUTE')
    or not has_function_privilege('service_role', 'public.control_start_initial_owner_delivery_for_property(uuid,uuid,uuid)', 'EXECUTE') then
    raise exception 'Founder Control least-privilege grants failed';
  end if;
end;
$verify$;

select
  (select count(*)::integer from supabase_migrations.schema_migrations) as applied_migration_count,
  (select count(*)::integer
     from app_private.control_platform_owners
    where principal_status = 'active'
      and expires_at > statement_timestamp()) as active_platform_owner_count,
  (select count(*)::integer from public.organization_memberships) as hotel_membership_count,
  (select count(*)::integer from public.property_assignments) as property_assignment_count,
  (select count(*)::integer from app_private.control_owner_access_receipts) as owner_access_command_count,
  'ready'::text as founder_control_postflight;
