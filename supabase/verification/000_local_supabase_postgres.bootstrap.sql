-- DISPOSABLE LOCAL POSTGRES ONLY.
-- Minimal Supabase database primitives required to execute this repository's
-- migrations without a hosted project or Docker. This is verification
-- infrastructure, not an application migration.

\set ON_ERROR_STOP on

do $roles$
begin
  if current_user <> 'postgres' then
    raise exception 'Local verification bootstrap must run as postgres';
  end if;

  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'supabase_auth_admin') then
    create role supabase_auth_admin nologin noinherit bypassrls;
  end if;
end;
$roles$;

create schema auth authorization postgres;
create schema extensions authorization postgres;
create schema supabase_migrations authorization postgres;

create extension pgcrypto with schema extensions;

create table auth.users (
  id uuid primary key,
  email text,
  email_confirmed_at timestamptz,
  invited_at timestamptz,
  banned_until timestamptz,
  deleted_at timestamptz,
  is_anonymous boolean not null default false,
  aud text not null default 'authenticated',
  role text not null default 'authenticated'
);

create table auth.mfa_factors (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  factor_type text not null,
  status text not null
);

create function auth.jwt()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(
    nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb,
    '{}'::jsonb
  );
$$;

create function auth.uid()
returns uuid
language sql
stable
security invoker
set search_path = ''
as $$
  select nullif(auth.jwt() ->> 'sub', '')::uuid;
$$;

create function auth.role()
returns text
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(auth.jwt() ->> 'role', current_user);
$$;

grant usage on schema auth to anon, authenticated, service_role, supabase_auth_admin;
grant execute on function auth.jwt(), auth.uid(), auth.role()
  to anon, authenticated, service_role, supabase_auth_admin;

-- Supabase-managed projects include this event-trigger function. Migration
-- 003 only hardens its grants, so the local harness provides the same catalog
-- contract without installing an event trigger.
create function public.rls_auto_enable()
returns event_trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  null;
end;
$$;

alter function public.rls_auto_enable() owner to postgres;

create table supabase_migrations.schema_migrations (
  version text primary key,
  name text not null,
  statements text[] not null default '{}'
);

revoke all on schema extensions, supabase_migrations from public;
revoke all on all tables in schema auth, supabase_migrations from public;

select 'PASS 000_local_supabase_postgres.bootstrap' as result;
