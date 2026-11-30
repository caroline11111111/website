create or replace function public.admin_list_customer_carts()
returns table (
  customer_id uuid,
  email text,
  display_name text,
  cart_id uuid,
  cart_status text,
  cart_updated_at timestamptz,
  product_id uuid,
  product_name text,
  product_sku text,
  variant_id uuid,
  variant_name text,
  variant_value text,
  quantity integer,
  item_updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required';
  end if;

  if not app_private.has_permission('customers.view') then
    raise exception 'Permission denied: customers.view is required';
  end if;

  return query
  select
    c.user_id,
    u.email::text,
    pr.display_name,
    c.id,
    c.cart_status,
    greatest(c.updated_at, ci.updated_at),
    p.id,
    p.name,
    p.sku,
    pv.id,
    pv.variant_name,
    pv.variant_value,
    ci.quantity,
    ci.updated_at
  from public.carts c
  join auth.users u on u.id = c.user_id
  left join public.profiles pr on pr.id = c.user_id
  join public.cart_items ci on ci.cart_id = c.id
  join public.products p on p.id = ci.product_id
  left join public.product_variants pv on pv.id = ci.variant_id
  where c.cart_status = 'active'
    and not exists (
      select 1 from public.admin_users au where au.user_id = c.user_id
    )
  order by greatest(c.updated_at, ci.updated_at) desc, u.email, p.name;
end;
$function$;

revoke all on function public.admin_list_customer_carts() from public, anon, authenticated;
grant execute on function public.admin_list_customer_carts() to authenticated;
