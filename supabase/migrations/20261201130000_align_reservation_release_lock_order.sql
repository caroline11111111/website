-- Align reservation release row locks with shipment consumption.
-- Acquire locks in the order -> reservation -> inventory item sequence to avoid
-- deadlocks when shipment and release requests overlap.
create or replace function public.release_reservation(p_reservation_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_res public.inventory_reservations%rowtype;
  v_order public.orders%rowtype;
  v_order_id uuid;
  v_cancellation_id uuid;
  v_rows integer;
  v_event_key text;
  v_existing public.inventory_movements%rowtype;
begin
  if v_actor is null or not app_private.has_permission('inventory.release') then
    raise exception 'Permission denied: inventory.release is required';
  end if;
  if nullif(trim(p_reason), '') is null then
    raise exception 'A release reason is required';
  end if;

  -- Read the parent key first, then lock order -> reservation -> inventory item.
  select order_id into v_order_id
  from public.inventory_reservations
  where id = p_reservation_id;

  if not found then
    raise exception 'Inventory reservation not found';
  end if;

  select * into v_order
  from public.orders
  where id = v_order_id
  for update;

  if not found then
    raise exception 'Reservation order not found';
  end if;

  select * into v_res
  from public.inventory_reservations
  where id = p_reservation_id
  for update;

  if not found then
    raise exception 'Inventory reservation not found';
  end if;
  if v_res.order_id is distinct from v_order.id then
    raise exception 'Reservation order changed during release; retry the operation';
  end if;

  if v_res.status = 'released' then
    return jsonb_build_object('status', 'already_released',
      'reservation_id', v_res.id, 'released_at', v_res.released_at);
  end if;
  if v_res.status <> 'reserved' then
    raise exception 'Only a reserved inventory allocation can be released';
  end if;
  if v_order.order_status <> 'cancelled' then
    raise exception 'Cancel the order through the approved cancellation workflow before releasing its reserved stock';
  end if;

  select id into v_cancellation_id
  from public.order_cancellation_requests
  where order_id = v_order.id and request_status = 'executed'
  order by executed_at desc limit 1;

  if v_cancellation_id is null then
    raise exception 'An executed cancellation record is required before stock release';
  end if;

  v_event_key := v_order.id::text || ':release:' || v_res.id::text;
  select * into v_existing from public.inventory_movements where event_key = v_event_key;
  if found then
    if v_existing.product_id is distinct from v_res.product_id
       or v_existing.variant_id is distinct from v_res.variant_id
       or v_existing.order_id is distinct from v_order.id
       or v_existing.reservation_id is distinct from v_res.id
       or v_existing.cancellation_request_id is distinct from v_cancellation_id
       or v_existing.movement_type is distinct from 'release'
       or v_existing.quantity_change is distinct from v_res.quantity
       or v_existing.reason is distinct from trim(p_reason) then
      raise exception 'Conflicting inventory movement exists for this reservation release';
    end if;
    raise exception 'Matching inventory release movement already exists while reservation is still reserved; manual inventory reconciliation is required';
  end if;

  if v_res.variant_id is null then
    update public.products set reserved_quantity = reserved_quantity - v_res.quantity
    where id = v_res.product_id and reserved_quantity >= v_res.quantity;
  else
    update public.product_variants set reserved_quantity = reserved_quantity - v_res.quantity
    where id = v_res.variant_id and reserved_quantity >= v_res.quantity;
  end if;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Reserved stock integrity check failed; no stock was released';
  end if;

  update public.inventory_reservations
  set status = 'released', released_at = now(), released_by = v_actor,
      release_reason = trim(p_reason)
  where id = v_res.id and status = 'reserved';
  if not found then
    raise exception 'Reservation state changed during release';
  end if;

  insert into public.inventory_movements(
    product_id, variant_id, order_id, reservation_id, cancellation_request_id,
    movement_type, quantity_change, reason, event_key, created_by
  ) values (
    v_res.product_id, v_res.variant_id, v_order.id, v_res.id, v_cancellation_id,
    'release', v_res.quantity, trim(p_reason), v_event_key, v_actor
  );

  insert into public.admin_audit_logs(
    admin_user_id, actor_user_id, action, target_type, target_id,
    old_values, new_values, reason
  )
  select au.id, v_actor, 'inventory.reservation.release', 'inventory_reservation',
    v_res.id,
    jsonb_build_object('status', 'reserved', 'reserved_quantity_reduction', 0),
    jsonb_build_object('status', 'released', 'released_quantity', v_res.quantity,
      'order_id', v_order.id, 'cancellation_request_id', v_cancellation_id),
    trim(p_reason)
  from public.admin_users au where au.user_id = v_actor;

  return jsonb_build_object('status', 'released', 'reservation_id', v_res.id,
    'order_id', v_order.id, 'cancellation_request_id', v_cancellation_id,
    'released_quantity', v_res.quantity);
end;
$function$;

revoke all on function public.release_reservation(uuid, text) from public, anon;
grant execute on function public.release_reservation(uuid, text) to authenticated;
