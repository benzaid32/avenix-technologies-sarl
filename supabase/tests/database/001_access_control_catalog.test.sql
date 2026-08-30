-- pgTAP catalog contract for a disposable/local database after migrations 001-002.

begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_catalog;

select plan(30);

select ok(
  to_regclass('app_private.access_invitations') is not null
    and to_regclass('app_private.initial_owner_capabilities') is not null
    and to_regclass('app_private.access_delivery_attempts') is not null
    and to_regclass('app_private.access_delivery_outcomes') is not null
    and to_regclass('app_private.access_rate_limit_windows') is not null
    and to_regclass('app_private.access_command_receipts') is not null,
  'private access-control tables exist'
);

select ok(
  to_regprocedure('public.create_reception_invitation(uuid,uuid,text,uuid)') is not null,
  'owner receptionist-invitation RPC has the auth-user-bound contract'
);

select ok(
  to_regprocedure('public.accept_pending_access_invitation(uuid)') is not null,
  'resumable acceptance RPC requires no application bearer'
);

select ok(
  to_regprocedure('public.start_access_invitation_delivery(uuid,uuid,uuid)') is not null
    and to_regprocedure('public.reconcile_existing_access_identity(uuid,uuid)') is not null
    and to_regprocedure('public.complete_access_invitation_delivery(uuid,text,uuid,text,uuid)') is not null,
  'durable service delivery RPCs exist'
);

select ok(
  to_regprocedure('public.accept_reception_invitation(text,uuid)') is null
    and to_regprocedure('public.issue_first_owner_invitation(uuid,uuid,bytea,bytea,uuid,text,text)') is null
    and to_regprocedure('app_private.invitation_token_digest(text)') is null,
  'deprecated raw-bearer and service bootstrap issuance functions are absent'
);

select ok(
  not exists (
    select 1
    from pg_catalog.pg_attribute as attribute
    join pg_catalog.pg_class as relation on relation.oid = attribute.attrelid
    join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
    where namespace.nspname = 'app_private'
      and relation.relname in ('access_invitations', 'access_delivery_attempts', 'access_delivery_outcomes')
      and attribute.attnum > 0
      and not attribute.attisdropped
      and attribute.attname ~ '(^|_)(token|bearer|claim)($|_)'
  ),
  'access storage contains no raw-bearer-shaped column'
);

select ok(
  (
    select count(*) = 6
    from pg_catalog.pg_class as relation
    join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
    where namespace.nspname = 'app_private'
      and relation.relname in (
        'access_invitations',
        'initial_owner_capabilities',
        'access_rate_limit_windows',
        'access_delivery_attempts',
        'access_delivery_outcomes',
        'access_command_receipts'
      )
      and relation.relrowsecurity
      and relation.relforcerowsecurity
  ),
  'all private access tables enable and force RLS'
);

select ok(
  not has_function_privilege('anon', 'public.accept_pending_access_invitation(uuid)', 'EXECUTE'),
  'anonymous callers cannot accept access'
);

select ok(
  has_function_privilege('authenticated', 'public.accept_pending_access_invitation(uuid)', 'EXECUTE'),
  'authenticated callers may invoke guarded acceptance'
);

select ok(
  has_function_privilege('service_role', 'public.start_access_invitation_delivery(uuid,uuid,uuid)', 'EXECUTE'),
  'service role may start a bounded delivery attempt'
);

select ok(
  has_function_privilege(
    'service_role',
    'public.start_access_invitation_delivery_by_request(uuid,uuid,uuid)',
    'EXECUTE'
  )
    and not has_function_privilege(
      'authenticated',
      'public.start_access_invitation_delivery_by_request(uuid,uuid,uuid)',
      'EXECUTE'
    ),
  'only the service role resolves a generic owner request to private delivery'
);

select ok(
  has_function_privilege('service_role', 'public.complete_access_invitation_delivery(uuid,text,uuid,text,uuid)', 'EXECUTE'),
  'service role may record a newly-sent delivery outcome'
);

select ok(
  has_function_privilege('service_role', 'public.reconcile_existing_access_identity(uuid,uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.reconcile_existing_access_identity(uuid,uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.reconcile_existing_access_identity(uuid,uuid)', 'EXECUTE'),
  'only the trusted service boundary may reconcile an existing Auth identity'
);

select ok(
  not has_function_privilege('service_role', 'app_private.authorize_initial_owner(text,uuid)', 'EXECUTE'),
  'service role cannot issue or retarget initial-owner authorization'
);

select ok(
  not has_function_privilege(
    'service_role',
    'app_private.reset_initial_owner_authorization(text,uuid)',
    'EXECUTE'
  ),
  'service role cannot reset initial-owner authorization'
);

select ok(
  not has_table_privilege('service_role', 'public.organization_memberships', 'INSERT')
    and not has_table_privilege('service_role', 'public.organization_memberships', 'UPDATE')
    and not has_table_privilege('service_role', 'public.organization_memberships', 'DELETE')
    and not has_table_privilege('service_role', 'public.organization_roles', 'INSERT')
    and not has_table_privilege('service_role', 'public.property_assignments', 'INSERT')
    and not has_table_privilege(
      'service_role',
      'public.organizations',
      'SELECT,INSERT,UPDATE,DELETE'
    )
    and not has_table_privilege(
      'service_role',
      'public.organization_onboardings',
      'SELECT,INSERT,UPDATE,DELETE'
    )
    and not has_table_privilege(
      'service_role',
      'public.properties',
      'SELECT,INSERT,UPDATE,DELETE'
    )
    and not has_table_privilege(
      'service_role',
      'public.unit_categories',
      'SELECT,INSERT,UPDATE,DELETE'
    )
    and not has_table_privilege(
      'service_role',
      'public.units',
      'SELECT,INSERT,UPDATE,DELETE'
    ),
  'service role has no direct tenancy, inventory, role, membership, or assignment path'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_constraint
    where conrelid = 'public.organization_memberships'::regclass
      and conname = 'organization_memberships_single_organization_user_uq'
      and contype = 'u'
  ),
  'Release 1 enforces one organization history row per Auth user'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_constraint
    where conrelid = 'public.property_assignments'::regclass
      and conname = 'property_assignments_single_property_per_member_uq'
      and contype = 'u'
  ),
  'Release 1 enforces one property assignment per membership'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_indexes
    where schemaname = 'app_private'
      and indexname = 'access_invitations_pending_recipient_uq'
      and indexdef ~ 'UNIQUE.*\(recipient_email_fingerprint\)'
  ),
  'a recipient fingerprint can have only one global pending invitation'
);

select ok(
  not (
    select attnotnull
    from pg_catalog.pg_attribute
    where attrelid = 'app_private.access_invitations'::regclass
      and attname = 'recipient_email_fingerprint'
  )
    and pg_catalog.pg_get_constraintdef(
      (
        select oid
        from pg_catalog.pg_constraint
        where conrelid = 'app_private.access_invitations'::regclass
          and conname = 'access_invitations_fingerprint_ck'
      )
    ) like '%recipient_email_fingerprint IS NULL%',
  'terminal and accepted invitation states can clear the email fingerprint'
);

select ok(
  pg_catalog.pg_get_functiondef('app_private.has_property_permission(uuid,uuid,text)'::regprocedure)
    like '%app_private.is_aal2()%'
    and pg_catalog.pg_get_functiondef('app_private.has_organization_permission(uuid,text)'::regprocedure)
    like '%app_private.is_aal2()%'
    and pg_catalog.pg_get_functiondef('app_private.is_active_organization_member(uuid)'::regprocedure)
    like '%app_private.is_aal2()%'
  ,
  'every shared tenant authorization helper requires AAL2'
);

select ok(
  pg_catalog.pg_get_functiondef(
    'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
  ) like '%app_private.has_recent_totp_step_up(600)%'
    and pg_catalog.pg_get_functiondef(
      'public.revoke_reception_invitation(uuid,text,uuid)'::regprocedure
    ) like '%app_private.has_recent_totp_step_up(600)%'
    and pg_catalog.pg_get_functiondef(
      'public.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)'::regprocedure
    ) like '%app_private.has_recent_totp_step_up(600)%',
  'owner team mutations require a recent TOTP step-up'
);

select is(
  pg_catalog.pg_get_function_result(
    'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
  ),
  'TABLE(request_id uuid, request_status text)',
  'owner invitation creation returns only a generic request receipt'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_attribute
    where attrelid = 'app_private.access_command_receipts'::regclass
      and attname = 'recipient_verifier'
  )
    and pg_catalog.pg_get_functiondef(
      'public.create_reception_invitation(uuid,uuid,text,uuid)'::regprocedure
    ) like '%extensions.crypt(%access_email_verifier_input%',
  'recipient-bound idempotency retains only a salted slow verifier'
);

select ok(
  has_function_privilege(
    'supabase_auth_admin',
    'app_private.before_user_created_access_invitation(jsonb)',
    'EXECUTE'
  ),
  'Supabase Auth admin may execute the deny-by-default creation hook'
);

select ok(
  (
    select count(*) = 2
    from public.organization_roles as role
    join public.organizations as organization on organization.id = role.organization_id
    where organization.external_key = 'riad-tifawt'
      and role.external_key in ('owner', 'receptionist')
      and role.lifecycle_status = 'active'
  ),
  'Riad Tifawt has exactly the approved owner and receptionist roles'
);

select ok(
  (
    select count(*) = 6
    from public.organization_role_permissions as permission
    join public.organization_roles as role
      on role.organization_id = permission.organization_id
     and role.id = permission.role_id
    join public.organizations as organization on organization.id = role.organization_id
    where organization.external_key = 'riad-tifawt'
      and role.external_key = 'owner'
  ),
  'owner has exactly six approved access permissions'
);

select ok(
  (
    select count(*) = 4
    from public.organization_role_permissions as permission
    join public.organization_roles as role
      on role.organization_id = permission.organization_id
     and role.id = permission.role_id
    join public.organizations as organization on organization.id = role.organization_id
    where organization.external_key = 'riad-tifawt'
      and role.external_key = 'receptionist'
      and permission.permission_key not like 'membership.%'
  ),
  'receptionist has four approved reads and no membership permission'
);

select ok(
  exists (
    select 1
    from public.properties as property
    join public.organizations as organization on organization.id = property.organization_id
    where organization.external_key = 'riad-tifawt'
      and property.external_key = 'riad-tifawt-ouarzazate'
      and property.display_name = 'Riad Tifawt'
      and property.city = 'Ouarzazate'
      and property.country_code = 'MA'
      and property.declared_unit_count = 12
      and (select count(*) from public.units as unit where unit.property_id = property.id) = 0
  ),
  'Riad Tifawt shell contains confirmed totals and no invented unit rows'
);

select ok(
  (select count(*) = 0 from public.organization_memberships)
    and (select count(*) = 0 from public.property_assignments)
    and (select count(*) = 0 from app_private.access_invitations)
    and exists (
      select 1
      from app_private.initial_owner_capabilities
      where capability_status = 'dormant'
        and authorized_at is null
        and authorization_expires_at is null
        and authorized_email_fingerprint is null
        and invitation_id is null
    ),
  'migration seeds no identity and leaves initial-owner authorization dormant'
);

select * from finish();
rollback;
