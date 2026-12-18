-- Require the JWT's session_id to remain present in auth.sessions before
-- granting Owner/Admin privileges. This blocks a still-unexpired access token
-- after its server-side session has been revoked.
--
-- This migration is committed to the feature branch only. Apply to a database
-- only through the separately authorized migration/deployment process.

create or replace function app_private.is_current_auth_session_valid()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    (select auth.uid()) is not null
    and exists (
      select 1
      from auth.sessions s
      where s.id = case
        when coalesce(auth.jwt() ->> 'session_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
          then (auth.jwt() ->> 'session_id')::uuid
        else null
      end
        and s.user_id = (select auth.uid())
        and (s.not_after is null or s.not_after > now())
    );
$function$;

revoke all on function app_private.is_current_auth_session_valid() from public, anon, authenticated;

create or replace function app_private.is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select app_private.is_current_auth_session_valid()
    and exists (
      select 1
      from app_private.owner_principal op
      where op.singleton = true
        and op.user_id = (select auth.uid())
    );
$function$;

create or replace function app_private.is_admin_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select app_private.is_current_auth_session_valid()
    and exists (
      select 1
      from public.admin_users au
      where au.user_id = (select auth.uid())
        and au.is_active
    );
$function$;

create or replace function app_private.has_permission(p_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select app_private.is_current_auth_session_valid()
    and (
      app_private.is_owner()
      or exists (
        select 1
        from public.admin_users au
        where au.user_id = (select auth.uid())
          and au.is_active
          and (
            exists (
              select 1
              from public.admin_user_permission_overrides o
              join public.permissions p on p.id = o.permission_id
              where o.admin_user_id = au.id
                and p.code = p_code
                and o.granted = true
            )
            or (
              not exists (
                select 1
                from public.admin_user_permission_overrides o
                join public.permissions p on p.id = o.permission_id
                where o.admin_user_id = au.id
                  and p.code = p_code
              )
              and exists (
                select 1
                from public.admin_user_roles aur
                join public.role_permissions rp on rp.role_id = aur.role_id
                join public.permissions p on p.id = rp.permission_id
                where aur.admin_user_id = au.id
                  and p.code = p_code
              )
            )
          )
      )
    );
$function$;
