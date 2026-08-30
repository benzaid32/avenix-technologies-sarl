-- Read-only verification that hosted migration history preserves the exact
-- independently reviewed founder Control migration text.

set statement_timeout = '15s';
set lock_timeout = '3s';
set search_path = '';

do $verify$
declare
  migration_name text;
  migration_statements text[];
  migration_digest text;
begin
  if (select count(*) from supabase_migrations.schema_migrations) <> 4 then
    raise exception 'Expected exactly four applied migrations';
  end if;

  select ledger.name, ledger.statements
    into strict migration_name, migration_statements
  from supabase_migrations.schema_migrations as ledger
  where ledger.version = '20260826000004';

  if migration_name is distinct from 'founder_control_plane'
    or cardinality(migration_statements) is distinct from 1 then
    raise exception 'Founder Control migration ledger metadata is incorrect';
  end if;

  migration_digest := pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(migration_statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  );

  if migration_digest is distinct from 'e5022e774209b687dfd131e70473d14c4394cc414bd9f0224f2ef68b83e327b3' then
    raise exception 'Founder Control migration ledger digest is incorrect';
  end if;

  if to_regclass('app_private.control_platform_owners') is null
    or to_regprocedure('public.control_recovery_target_is_owner(text)') is null
    or to_regprocedure('public.control_recovery_identity_is_owner()') is null
    or to_regprocedure('public.control_recovery_identity_can_reset()') is null then
    raise exception 'Founder Control recovery objects are incomplete';
  end if;
end;
$verify$;

select
  (select count(*)::integer from supabase_migrations.schema_migrations)
    as applied_migration_count,
  ledger.version as migration_version,
  ledger.name as migration_name,
  cardinality(ledger.statements) as stored_statement_count,
  pg_catalog.encode(
    extensions.digest(
      pg_catalog.convert_to(ledger.statements[1], 'UTF8'),
      'sha256'
    ),
    'hex'
  ) as stored_migration_digest,
  'verified'::text as founder_control_migration_ledger
from supabase_migrations.schema_migrations as ledger
where ledger.version = '20260826000004';
