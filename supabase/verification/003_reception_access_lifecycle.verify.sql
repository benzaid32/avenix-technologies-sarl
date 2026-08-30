-- Read-only verification for proposals/002_reception_access_lifecycle.sql.
-- Run only on a disposable development branch after proposals 001 and 002.

begin transaction read only;
set local statement_timeout = '10s';
set local lock_timeout = '2s';

do $verify$
declare
  target_organization_id uuid;
  observed_integer integer;
  observed_boolean boolean;
  observed_interval interval;
  observed_text text;
  expected_policy record;
  rpc_signature text;
  denied_role text;
  denied_table text;
  denied_privilege text;
begin
  select organization.id
    into strict target_organization_id
  from public.organizations as organization
  where organization.external_key = 'riad-tifawt';

  select pg_catalog.make_interval(secs => policy.maximum_lifetime_seconds)
    into strict observed_interval
  from app_private.reception_invitation_policies as policy
  where policy.organization_id = target_organization_id;

  if observed_interval <> interval '24 hours' then
    raise exception 'Riad Tifawt must have the CEO-approved 24-hour invitation lifetime';
  end if;

  select count(*)
    into observed_integer
  from app_private.reception_invitations;

  if observed_integer <> 0 then
    raise exception 'Proposal 002 must not seed any invitation';
  end if;

  select count(*)
    into observed_integer
  from public.organization_roles;

  if observed_integer <> 0 then
    raise exception 'Proposal 002 must not invent owner or receptionist roles';
  end if;

  select count(*)
    into observed_integer
  from public.organization_memberships;

  if observed_integer <> 0 then
    raise exception 'Proposal 002 must not seed any Auth membership';
  end if;

  select bool_and(c.relrowsecurity and c.relforcerowsecurity)
    into observed_boolean
  from pg_catalog.pg_class as c
  join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
  where (n.nspname, c.relname) in (
    ('app_private', 'reception_invitation_policies'),
    ('app_private', 'reception_invitations')
  );

  if observed_boolean is distinct from true then
    raise exception 'Both private invitation tables must have ENABLE and FORCE RLS';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_class as relation
  join pg_catalog.pg_namespace as namespace
    on namespace.oid = relation.relnamespace
  where (namespace.nspname, relation.relname) in (
      ('app_private', 'reception_invitation_policies'),
      ('app_private', 'reception_invitations')
    )
    and pg_catalog.pg_get_userbyid(relation.relowner) = 'postgres';

  if observed_integer <> 2 then
    raise exception 'Private invitation tables must be owned by postgres';
  end if;

  if not (
    select role.rolbypassrls
    from pg_catalog.pg_roles as role
    where role.rolname = 'postgres'
  ) then
    raise exception 'postgres must retain BYPASSRLS for the forced-RLS command functions';
  end if;

  select exists (
    select 1
    from pg_catalog.pg_class as c
    join pg_catalog.pg_namespace as n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind in ('r', 'p', 'v', 'm', 'f')
      and c.relname like '%invitation%'
  ) into observed_boolean;

  if observed_boolean then
    raise exception 'Invitation PII/state must not be exposed through a public table or view';
  end if;

  select count(*)
    into observed_integer
  from information_schema.columns
  where table_schema = 'app_private'
    and table_name = 'reception_invitations'
    and column_name in ('invitee_email', 'email', 'raw_token', 'invitation_token');

  if observed_integer <> 0 then
    raise exception 'Invitation storage must contain neither plaintext email nor raw token columns';
  end if;

  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'app_private'
      and table_name = 'reception_invitations'
      and column_name in ('invitee_email_fingerprint', 'token_digest')
      and data_type <> 'bytea'
  ) then
    raise exception 'Email fingerprint and token digest must be bytea';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_constraint
  where conname in (
    'reception_invitation_policies_organization_fk',
    'reception_invitations_property_fk',
    'reception_invitations_role_fk',
    'reception_invitations_creator_membership_fk',
    'reception_invitations_acceptor_membership_fk',
    'reception_invitations_revoker_membership_fk'
  )
    and contype = 'f';

  if observed_integer <> 6 then
    raise exception 'Invitation policy and lifecycle composite foreign keys are incomplete';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_trigger as trigger
  join pg_catalog.pg_class as relation on relation.oid = trigger.tgrelid
  join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
  where not trigger.tgisinternal
    and (namespace.nspname, relation.relname, trigger.tgname) in (
      ('app_private', 'reception_invitations', 'reception_invitations_assert_scope'),
      ('app_private', 'reception_invitations', 'reception_invitations_prevent_identity_reparenting'),
      ('app_private', 'reception_invitations', 'reception_invitations_prevent_delete'),
      ('app_private', 'reception_invitations', 'reception_invitations_prevent_truncate'),
      ('public', 'organization_memberships', 'organization_memberships_prevent_delete'),
      ('public', 'organization_memberships', 'organization_memberships_prevent_truncate'),
      ('public', 'organization_memberships', 'organization_memberships_prevent_role_change'),
      ('public', 'property_assignments', 'property_assignments_prevent_delete'),
      ('public', 'property_assignments', 'property_assignments_prevent_truncate')
    );

  if observed_integer <> 9 then
    raise exception 'Access lifecycle, immutability, or no-hard-delete triggers are missing';
  end if;

  -- Check every relation/policy mapping independently. A name count alone can
  -- pass with disabled RLS, the wrong role, or a permissive USING (true).
  for expected_policy in
    select *
    from (values
      ('organizations', 'organizations_select_aal2'),
      ('organization_onboardings', 'organization_onboardings_select_aal2'),
      ('properties', 'properties_select_aal2'),
      ('unit_categories', 'unit_categories_select_aal2'),
      ('units', 'units_select_aal2'),
      ('organization_roles', 'organization_roles_select_aal2'),
      ('organization_role_permissions', 'organization_role_permissions_select_aal2'),
      ('organization_memberships', 'organization_memberships_select_aal2'),
      ('property_assignments', 'property_assignments_select_aal2')
    ) as expected(relation_name, policy_name)
  loop
    select relation.relrowsecurity and relation.relforcerowsecurity
      into strict observed_boolean
    from pg_catalog.pg_class as relation
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = relation.relnamespace
    where namespace.nspname = 'public'
      and relation.relname = expected_policy.relation_name;

    if observed_boolean is distinct from true then
      raise exception 'Public relation % must retain ENABLE and FORCE RLS',
        expected_policy.relation_name;
    end if;

    select pg_catalog.pg_get_expr(policy.polqual, policy.polrelid)
      into strict observed_text
    from pg_catalog.pg_policy as policy
    join pg_catalog.pg_class as relation on relation.oid = policy.polrelid
    join pg_catalog.pg_namespace as namespace on namespace.oid = relation.relnamespace
    where namespace.nspname = 'public'
      and relation.relname = expected_policy.relation_name
      and policy.polname = expected_policy.policy_name
      and not policy.polpermissive
      and policy.polcmd = 'r'
      and policy.polroles = array[to_regrole('authenticated')::oid];

    if position('auth.jwt()' in lower(observed_text)) = 0
      or position('''aal''' in lower(observed_text)) = 0
      or position('''aal2''' in lower(observed_text)) = 0
      or position('coalesce' in lower(observed_text)) = 0
      or lower(observed_text) ~ '(^|[^a-z])or([^a-z]|$)'
      or lower(observed_text) ~ '(^|[^a-z])true([^a-z]|$)' then
      raise exception 'AAL2 policy % on % has an unexpected role or USING expression: %',
        expected_policy.policy_name,
        expected_policy.relation_name,
        observed_text;
    end if;
  end loop;

  select count(*)
    into observed_integer
  from pg_catalog.pg_indexes
  where schemaname = 'app_private'
    and tablename = 'reception_invitations'
    and indexname in (
      'reception_invitations_pending_recipient_uq',
      'reception_invitations_pending_hook_lookup_idx'
    );

  if observed_integer <> 2 then
    raise exception 'Pending-recipient uniqueness or Auth-hook lookup index is missing';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_proc as procedure
  join pg_catalog.pg_namespace as namespace on namespace.oid = procedure.pronamespace
  join pg_catalog.pg_roles as owner on owner.oid = procedure.proowner
  where namespace.nspname = 'app_private'
    and procedure.proname in (
      'require_reception_owner',
      'assert_reception_invitation',
      'create_reception_invitation',
      'revoke_reception_invitation',
      'accept_reception_invitation',
      'manage_receptionist_access',
      'list_reception_team',
      'list_reception_invitations',
      'before_user_created_reception_invitation'
    )
    and procedure.prosecdef
    and owner.rolname = 'postgres'
    and coalesce(array_to_string(procedure.proconfig, ','), '')
      in ('search_path=', 'search_path=""');

  if observed_integer <> 9 then
    raise exception 'Expected nine postgres-owned, empty-search-path private definer functions';
  end if;

  select pg_catalog.pg_get_functiondef(
      to_regprocedure(
        'app_private.create_reception_invitation(uuid,uuid,bytea,bytea,uuid)'
      )
    )
    into strict observed_text;

  if position('pg_advisory_xact_lock' in observed_text) = 0
    or position('hashtextextended' in observed_text) = 0 then
    raise exception 'Invitation creation must serialize concurrent tenant/request idempotency keys';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_proc as procedure
  join pg_catalog.pg_namespace as namespace on namespace.oid = procedure.pronamespace
  where namespace.nspname = 'public'
    and procedure.proname in (
      'create_reception_invitation',
      'revoke_reception_invitation',
      'accept_reception_invitation',
      'manage_receptionist_access',
      'list_reception_team',
      'list_reception_invitations'
    )
    and not procedure.prosecdef
    and coalesce(array_to_string(procedure.proconfig, ','), '')
      in ('search_path=', 'search_path=""');

  if observed_integer <> 6 then
    raise exception 'Public reception RPC entry points must all be SECURITY INVOKER with empty search paths';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_proc as procedure
  join pg_catalog.pg_namespace as namespace on namespace.oid = procedure.pronamespace
  where namespace.nspname = 'public'
    and procedure.proname in (
      'create_reception_invitation',
      'revoke_reception_invitation',
      'accept_reception_invitation',
      'manage_receptionist_access',
      'list_reception_team',
      'list_reception_invitations'
    );

  if observed_integer <> 6 then
    raise exception 'Public reception RPC names must have exactly one reviewed overload each';
  end if;

  select count(*)
    into observed_integer
  from pg_catalog.pg_proc as procedure
  join pg_catalog.pg_namespace as namespace on namespace.oid = procedure.pronamespace
  where namespace.nspname = 'app_private'
    and procedure.proname in (
      'email_fingerprint',
      'invitation_token_digest',
      'require_reception_owner',
      'assert_reception_invitation',
      'prevent_access_history_delete',
      'create_reception_invitation',
      'revoke_reception_invitation',
      'accept_reception_invitation',
      'manage_receptionist_access',
      'masked_email_hint',
      'list_reception_team',
      'list_reception_invitations',
      'before_user_created_reception_invitation'
    )
    and pg_catalog.pg_get_userbyid(procedure.proowner) = 'postgres';

  if observed_integer <> 13 then
    raise exception 'Private reception routine names must have exactly one postgres-owned overload each';
  end if;

  if to_regprocedure(
    'public.create_reception_invitation(uuid,uuid,bytea,bytea,uuid)'
  ) is null
    or to_regprocedure(
      'public.revoke_reception_invitation(uuid,text,uuid)'
    ) is null
    or to_regprocedure(
      'public.accept_reception_invitation(text,uuid)'
    ) is null
    or to_regprocedure(
      'public.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)'
    ) is null
    or to_regprocedure(
      'public.list_reception_team(uuid,uuid,uuid)'
    ) is null
    or to_regprocedure(
      'public.list_reception_invitations(uuid,uuid,uuid)'
    ) is null then
    raise exception 'One or more exact public RPC signatures are missing';
  end if;

  foreach rpc_signature in array array[
    'public.create_reception_invitation(uuid,uuid,bytea,bytea,uuid)',
    'public.revoke_reception_invitation(uuid,text,uuid)',
    'public.accept_reception_invitation(text,uuid)',
    'public.manage_receptionist_access(uuid,uuid,uuid,text,text,uuid)',
    'public.list_reception_team(uuid,uuid,uuid)',
    'public.list_reception_invitations(uuid,uuid,uuid)'
  ] loop
    if not has_function_privilege('authenticated', rpc_signature, 'execute') then
      raise exception 'Authenticated EXECUTE is missing for %', rpc_signature;
    end if;

    foreach denied_role in array array[
      'anon',
      'service_role',
      'supabase_auth_admin'
    ] loop
      if has_function_privilege(denied_role, rpc_signature, 'execute') then
        raise exception 'Unexpected % EXECUTE on %', denied_role, rpc_signature;
      end if;
    end loop;
  end loop;

  if not has_function_privilege(
      'supabase_auth_admin',
      'app_private.before_user_created_reception_invitation(jsonb)',
      'execute'
    )
    or has_function_privilege(
      'anon',
      'app_private.before_user_created_reception_invitation(jsonb)',
      'execute'
    )
    or has_function_privilege(
      'authenticated',
      'app_private.before_user_created_reception_invitation(jsonb)',
      'execute'
    )
    or has_function_privilege(
      'service_role',
      'app_private.before_user_created_reception_invitation(jsonb)',
      'execute'
    ) then
    raise exception 'Before-user-created hook grants must be exclusive to Supabase Auth';
  end if;

  foreach denied_table in array array[
    'app_private.reception_invitation_policies',
    'app_private.reception_invitations'
  ] loop
    foreach denied_role in array array[
      'anon',
      'authenticated',
      'service_role',
      'supabase_auth_admin'
    ] loop
      foreach denied_privilege in array array[
        'SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'
      ] loop
        if has_table_privilege(denied_role, denied_table, denied_privilege) then
          raise exception 'Unexpected % % on private table %',
            denied_role, denied_privilege, denied_table;
        end if;
      end loop;
    end loop;
  end loop;

  foreach denied_table in array array[
    'public.organization_roles',
    'public.organization_role_permissions',
    'public.organization_memberships',
    'public.property_assignments'
  ] loop
    foreach denied_privilege in array array[
      'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE'
    ] loop
      if has_table_privilege('service_role', denied_table, denied_privilege) then
        raise exception 'Service role retains unreviewed % on %',
          denied_privilege, denied_table;
      end if;
    end loop;
  end loop;

  foreach denied_table in array array[
    'public.organizations',
    'public.organization_onboardings',
    'public.properties',
    'public.unit_categories',
    'public.units',
    'public.organization_roles',
    'public.organization_role_permissions',
    'public.organization_memberships',
    'public.property_assignments'
  ] loop
    foreach denied_role in array array['anon', 'authenticated'] loop
      foreach denied_privilege in array array[
        'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE'
      ] loop
        if has_table_privilege(denied_role, denied_table, denied_privilege) then
          raise exception 'Browser role % retains write privilege % on %',
            denied_role, denied_privilege, denied_table;
        end if;
      end loop;
    end loop;
  end loop;
end;
$verify$;

rollback;
