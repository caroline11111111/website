-- Require real shipment records, delivery completion, and full quantity dispatch
-- before an administrator can mark an order as completed.

CREATE OR REPLACE FUNCTION public.admin_complete_order(p_order_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.orders%rowtype;
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not app_private.has_permission('orders.complete') then
    raise exception 'Permission denied';
  end if;

  if nullif(trim(p_reason), '') is null then
    raise exception 'Completion reason is required';
  end if;

  select *
    into v_order
    from public.orders
   where id = p_order_id
   for update;

  if not found or v_order.order_status <> 'shipped' then
    raise exception 'Only shipped orders can be completed';
  end if;

  if not exists (
    select 1
      from public.shipments
     where order_id = p_order_id
  ) then
    raise exception 'At least one shipment is required before completing the order';
  end if;

  if exists (
    select 1
      from public.shipments
     where order_id = p_order_id
       and shipment_status <> 'delivered'
  ) then
    raise exception 'All shipments must be delivered before completing the order';
  end if;

  if exists (
    select 1
      from public.order_items oi
     where oi.order_id = p_order_id
       and (
         select coalesce(sum(si.quantity), 0)
           from public.shipment_items si
           join public.shipments s on s.id = si.shipment_id
          where s.order_id = p_order_id
            and si.order_item_id = oi.id
       ) < oi.quantity
  ) then
    raise exception 'All ordered quantities must be dispatched before completing the order';
  end if;

  update public.orders
     set order_status = 'completed',
         updated_at = now()
   where id = v_order.id;

  insert into public.order_status_history(order_id, old_status, new_status, reason, changed_by)
  values (v_order.id, 'shipped', 'completed', trim(p_reason), v_actor);

  insert into public.admin_audit_logs(admin_user_id, actor_user_id, action, target_type, target_id, old_values, new_values, reason)
  select au.id, v_actor, 'order.complete', 'order', v_order.id,
         jsonb_build_object('order_status', 'shipped'),
         jsonb_build_object('order_status', 'completed'),
         trim(p_reason)
    from public.admin_users au
   where au.user_id = v_actor;
end;
$function$;
