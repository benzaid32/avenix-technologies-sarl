-- DISPOSABLE LOCAL POSTGRESQL 17 VERIFICATION ONLY.
-- Hosted Supabase Auth owns these relations and enum types. Never run this
-- bootstrap against a hosted or production project.
\set ON_ERROR_STOP on

do $preflight$
begin
  if current_database() not like 'avn_operator_%' then
    raise exception 'Reserved avn_operator_* disposable database required';
  end if;

  if to_regclass('auth.mfa_factors') is not null
    or to_regclass('auth.mfa_challenges') is not null then
    raise exception 'Auth MFA relations already exist; do not emulate hosted Auth twice';
  end if;
end;
$preflight$;

do $types$
begin
  if to_regtype('auth.factor_type') is null then
    create type auth.factor_type as enum ('totp', 'phone', 'webauthn');
  end if;

  if to_regtype('auth.factor_status') is null then
    create type auth.factor_status as enum ('unverified', 'verified');
  end if;
end;
$types$;

create table auth.mfa_factors (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  friendly_name text,
  factor_type auth.factor_type not null,
  status auth.factor_status not null,
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  secret text
);

create table auth.mfa_challenges (
  id uuid primary key,
  factor_id uuid not null references auth.mfa_factors (id) on delete cascade,
  created_at timestamptz not null default statement_timestamp(),
  verified_at timestamptz,
  ip_address inet not null default '127.0.0.1'::inet
);

alter table auth.mfa_factors owner to supabase_auth_admin;
alter table auth.mfa_challenges owner to supabase_auth_admin;
grant select, insert, update, delete on auth.mfa_factors to postgres;
grant select, insert, update, delete on auth.mfa_challenges to postgres;
