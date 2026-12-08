DO $patch$
DECLARE
  v_def text;
  v_old text := $old$if not found or v_order.order_status<>'shipped' then raise exception 'Only shipped orders can be completed'; end if;$old$;
  v_new text := $new$if not found or v_order.order_status<>'shipped' then raise exception 'Only shipped orders can be completed'; end if;
 if exists (select 1 from public.shipments where order_id=p_order_id)
    and exists (select 1 from public.shipments where order_id=p_order_id and shipment_status<>'delivered') then
   raise exception 'All shipments must be delivered before completing the order';
 end if;
 if exists (
   select 1 from public.order_items oi
   where oi.order_id=p_order_id
     and (select coalesce(sum(si.quantity),0)
          from public.shipment_items si
          join public.shipments s on s.id=si.shipment_id
          where s.order_id=p_order_id and si.order_item_id=oi.id)<oi.quantity
 ) and exists (select 1 from public.shipments where order_id=p_order_id) then
   raise exception 'All ordered quantities must be dispatched before completing the order';
 end if;$new$;
BEGIN
  SELECT pg_get_functiondef('public.admin_complete_order(uuid,text)'::regprocedure)
  INTO v_def;
  IF position(v_old IN v_def) > 0 THEN
    v_def := replace(v_def, v_old, v_new);
    EXECUTE v_def;
  ELSIF position(v_new IN v_def) = 0 THEN
    RAISE EXCEPTION 'Could not locate the expected admin_complete_order state guard';
  END IF;
END;
$patch$;
