-- Restrict Warehouse from order-linked reservation and deadline data.
-- Warehouse retains inventory.view and shipments.manage; those permissions
-- must not grant direct access to reservations or deadline history.

DROP POLICY IF EXISTS inventory_reservations_admin_read ON public.inventory_reservations;
CREATE POLICY inventory_reservations_admin_read
  ON public.inventory_reservations
  FOR SELECT
  TO authenticated
  USING (
    app_private.has_permission('orders.view')
    OR app_private.has_permission('inventory.release')
  );

DROP POLICY IF EXISTS order_deadline_history_read_authorized ON public.order_deadline_history;
CREATE POLICY order_deadline_history_read_authorized
  ON public.order_deadline_history
  FOR SELECT
  TO authenticated
  USING (
    app_private.has_permission('orders.view')
    OR app_private.has_permission('inventory.release')
    OR app_private.has_permission('orders.deadline.extend')
    OR app_private.has_permission('payments.review')
  );

CREATE OR REPLACE FUNCTION public.list_inventory_reservations()
RETURNS TABLE(
  id uuid,
  order_id uuid,
  order_number text,
  order_status text,
  payment_status text,
  order_deadline_stage text,
  deadline_status text,
  order_current_deadline_at timestamptz,
  quantity integer,
  reservation_status text,
  reserved_at timestamptz,
  original_deadline_at timestamptz,
  current_deadline_at timestamptz,
  deadline_stage text,
  deadline_calendar_version integer,
  item_name text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
begin
  if not (
    app_private.has_permission('orders.view')
    or app_private.has_permission('inventory.release')
    or app_private.has_permission('orders.deadline.extend')
  ) then
    raise exception 'Permission denied';
  end if;

  return query
  select
    ir.id, ir.order_id, o.order_number, o.order_status, o.payment_status,
    o.deadline_stage, o.deadline_status, o.current_deadline_at,
    ir.quantity, ir.status, ir.reserved_at, ir.original_deadline_at,
    ir.current_deadline_at, ir.deadline_stage, ir.deadline_calendar_version,
    coalesce(p.name, concat_ws(' ', pv.variant_name, pv.variant_value), 'Inventory item')
  from public.inventory_reservations ir
  join public.orders o on o.id = ir.order_id
  left join public.products p on p.id = ir.product_id
  left join public.product_variants pv on pv.id = ir.variant_id
  where ir.status = 'reserved'
  order by ir.reserved_at desc
  limit 100;
end;
$function$;

REVOKE ALL ON FUNCTION public.list_inventory_reservations() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_inventory_reservations() TO authenticated;
