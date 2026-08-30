-- Approved production hardening: remove browser/API execution paths from the
-- platform RLS event-trigger function. This migration does not change the
-- event trigger itself or any table policy.

begin;

set local search_path = '';

do $preflight$
declare
  target_function record;
begin
  -- Supabase CLI may authenticate with an ephemeral session role and then
  -- SET ROLE postgres for migrations. Match the established 001/002 owner
  -- gate: authorization follows current_user, not the transport login name.
  if current_user <> 'postgres' then
    raise exception 'Migration must run as postgres';
  end if;

  select
    procedure.prosecdef as security_definer,
    procedure.prorettype = 'event_trigger'::regtype as returns_event_trigger,
    procedure.proowner = 'postgres'::regrole as owned_by_postgres
  into strict target_function
  from pg_catalog.pg_proc as procedure
  join pg_catalog.pg_namespace as namespace
    on namespace.oid = procedure.pronamespace
  where namespace.nspname = 'public'
    and procedure.proname = 'rls_auto_enable'
    and pg_catalog.pg_get_function_identity_arguments(procedure.oid) = '';

  if not target_function.security_definer
    or not target_function.returns_event_trigger
    or not target_function.owned_by_postgres then
    raise exception 'Unexpected public.rls_auto_enable() contract';
  end if;
end;
$preflight$;

revoke execute on function public.rls_auto_enable()
  from public, anon, authenticated, service_role;

do $postcondition$
begin
  -- PUBLIC is a pseudo-role rather than a pg_roles row. Checking each API
  -- role after its explicit grant is revoked also detects any inherited
  -- PUBLIC EXECUTE privilege.
  if pg_catalog.has_function_privilege('anon', 'public.rls_auto_enable()', 'EXECUTE')
    or pg_catalog.has_function_privilege('authenticated', 'public.rls_auto_enable()', 'EXECUTE')
    or pg_catalog.has_function_privilege('service_role', 'public.rls_auto_enable()', 'EXECUTE') then
    raise exception 'Untrusted execution privilege remains on public.rls_auto_enable()';
  end if;

  if not pg_catalog.has_function_privilege(
    'postgres',
    'public.rls_auto_enable()',
    'EXECUTE'
  ) then
    raise exception 'Postgres lost required event-trigger function execution';
  end if;
end;
$postcondition$;

commit;
