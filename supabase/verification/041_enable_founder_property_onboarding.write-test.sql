-- DISPOSABLE-DATABASE ONLY.
-- Executes operation 007 with a synthetic founder, verifies its committed
-- release state, then restores the exact disabled baseline.

\set ON_ERROR_STOP on

begin;
set local statement_timeout = '20s';
set local lock_timeout = '5s';
set local search_path = '';

do $preflight$
begin
  if current_user <> 'postgres'
    or exists (select 1 from auth.users)
    or exists (select 1 from app_private.control_platform_owners)
    or exists (select 1 from app_private.control_property_create_receipts)
    or exists (select 1 from app_private.control_platform_audit_events)
    or (select count(*)
        from app_private.control_property_onboarding_release
        where singleton
          and not property_creation_enabled
          and authority_reference is null
          and enabled_at is null) <> 1 then
    raise exception 'Founder-enable write test requires a clean disposable database';
  end if;
end;
$preflight$;

insert into auth.users (id, email)
values (
  '69000000-0000-4000-8000-000000000001',
  'platform-owner-690@example.invalid'
);

insert into app_private.control_platform_owners (
  user_id,
  principal_status,
  authority_reference,
  expires_at
) values (
  '69000000-0000-4000-8000-000000000001',
  'active',
  'test:founder-enable-690',
  statement_timestamp() + interval '1 day'
);

commit;

\ir ../operations/007_enable_founder_property_onboarding.sql

begin;
set local statement_timeout = '20s';
set local lock_timeout = '5s';
set local search_path = '';

do $assert_enabled$
begin
  if (select count(*)
      from app_private.control_property_onboarding_release
      where singleton
        and property_creation_enabled
        and allowed_city = 'Ouarzazate'
        and daily_creation_limit = 25
        and authority_reference = 'founder-release:20260828-property-onboarding-005'
        and enabled_at is not null) <> 1
    or (select count(*)
        from app_private.control_platform_audit_events
        where actor_user_id = '69000000-0000-4000-8000-000000000001'
          and request_id = '67000000-0000-4000-8000-000000000007'
          and action = 'control.property_onboarding.enable'
          and outcome = 'succeeded'
          and reason_code = 'founder.production_release_approved') <> 1 then
    raise exception 'Operation 007 did not establish its exact release state';
  end if;
end;
$assert_enabled$;

alter table app_private.control_platform_audit_events
  disable trigger control_platform_audit_events_append_only;

delete from app_private.control_platform_audit_events
where actor_user_id = '69000000-0000-4000-8000-000000000001'
  and request_id = '67000000-0000-4000-8000-000000000007';

update app_private.control_property_onboarding_release
set property_creation_enabled = false,
    authority_reference = null,
    enabled_at = null
where singleton;

delete from app_private.control_platform_owners
where user_id = '69000000-0000-4000-8000-000000000001';

delete from auth.users
where id = '69000000-0000-4000-8000-000000000001';

alter table app_private.control_platform_audit_events
  enable trigger control_platform_audit_events_append_only;

do $cleanup_postcondition$
begin
  if exists (
      select 1 from auth.users
      where id = '69000000-0000-4000-8000-000000000001'
    )
    or exists (
      select 1 from app_private.control_platform_owners
      where user_id = '69000000-0000-4000-8000-000000000001'
    )
    or exists (
      select 1 from app_private.control_platform_audit_events
      where request_id = '67000000-0000-4000-8000-000000000007'
    )
    or (select count(*)
        from app_private.control_property_onboarding_release
        where singleton
          and not property_creation_enabled
          and authority_reference is null
          and enabled_at is null) <> 1 then
    raise exception 'Founder-enable write test cleanup was incomplete';
  end if;
end;
$cleanup_postcondition$;

commit;

select 'PASS 041_enable_founder_property_onboarding.write-test' as result;
