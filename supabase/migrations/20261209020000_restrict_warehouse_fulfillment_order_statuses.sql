create or replace function public.admin_list_fulfillment_orders(p_order_id uuid default null)
returns table(
  id uuid,
  order_number text,
  order_status text,
  created_at timestamptz,
  recipient_name text,
  recipient_phone text,
  shipping_address jsonb,
  order_items jsonb
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    o.id,
    o.order_number,
    o.order_status,
    o.created_at,
    o.recipient_name,
    o.recipient_phone,
    o.shipping_address,
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', oi.id,
        'product_name', oi.product_name,
        'brand_name', oi.brand_name,
        'product_image', oi.product_image,
        'variant_snapshot', oi.variant_snapshot,
        'quantity', oi.quantity
      ) order by oi.created_at, oi.id)
      from public.order_items oi
      where oi.order_id = o.id
    ), '[]'::jsonb) as order_items
  from public.orders o
  where app_private.has_permission('shipments.manage')
    and o.payment_status = 'verified'
    and o.order_status in ('processing', 'partially_shipped', 'shipped')
    and (p_order_id is null or o.id = p_order_id)
  order by o.created_at desc, o.id desc;
$function$;

comment on function public.admin_list_fulfillment_orders(uuid)
is 'Warehouse-safe fulfillment view: only verified orders in processing, partially_shipped, or shipped states; excludes cancelled and unpaid orders.';
