create or replace function public.export_warehouse_order_items(
  p_from timestamptz default null,
  p_to timestamptz default null
)
returns table(
  order_id uuid,
  order_number text,
  created_at timestamptz,
  order_status text,
  product_name text,
  brand_name text,
  variant_snapshot jsonb,
  quantity integer,
  unit_price numeric,
  line_total numeric,
  currency_code text
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    o.id,
    o.order_number,
    o.created_at,
    o.order_status,
    oi.product_name,
    oi.brand_name,
    oi.variant_snapshot,
    oi.quantity,
    case
      when app_private.has_permission('orders.view')
        or app_private.has_permission('payments.review')
      then oi.unit_price
      else null
    end,
    case
      when app_private.has_permission('orders.view')
        or app_private.has_permission('payments.review')
      then oi.line_total
      else null
    end,
    case
      when app_private.has_permission('orders.view')
        or app_private.has_permission('payments.review')
      then oi.currency_code
      else null
    end
  from public.orders o
  join public.order_items oi on oi.order_id = o.id
  where (
      app_private.has_permission('shipments.manage')
      or app_private.has_permission('orders.view')
      or app_private.has_permission('payments.review')
    )
    and (p_from is null or o.created_at >= p_from)
    and (p_to is null or o.created_at < p_to)
    and (
      app_private.has_permission('orders.view')
      or app_private.has_permission('payments.review')
      or (
        o.payment_status = 'verified'
        and o.order_status in ('processing', 'partially_shipped', 'shipped')
      )
    )
  order by o.created_at, o.order_number, oi.created_at, oi.id;
$function$;

comment on function public.export_warehouse_order_items(timestamptz,timestamptz)
is 'Warehouse-safe order item export: shipment-only users see only verified processing, partially shipped, or shipped orders; financial values remain hidden unless orders.view or payments.review is granted.';
