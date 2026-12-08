-- Fulfillment: partial dispatch, remaining-quantity protection, shipment lifecycle history.
-- Applied to the connected Supabase project through the Supabase migration runner.

ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_order_status_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_order_status_check
  CHECK (order_status = ANY (ARRAY['pending','processing','partially_shipped','shipped','completed','cancelled']::text[]));

CREATE TABLE IF NOT EXISTS public.shipment_status_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  shipment_id uuid NOT NULL REFERENCES public.shipments(id) ON DELETE CASCADE,
  old_status text,
  new_status text NOT NULL,
  note text,
  changed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS shipment_status_history_shipment_created_idx
  ON public.shipment_status_history (shipment_id, created_at DESC);

ALTER TABLE public.shipment_status_history ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.shipment_status_history TO authenticated;
REVOKE ALL ON public.shipment_status_history FROM anon;

DROP POLICY IF EXISTS shipment_status_history_select_manage ON public.shipment_status_history;
CREATE POLICY shipment_status_history_select_manage
  ON public.shipment_status_history
  FOR SELECT TO authenticated
  USING (app_private.has_permission('shipments.manage'));

CREATE OR REPLACE FUNCTION public.create_shipment(
  p_order_id uuid,
  p_shipment_number text,
  p_carrier text,
  p_tracking_number text,
  p_tracking_url text,
  p_items jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ship uuid;
  v_line jsonb;
  v_item public.order_items%rowtype;
  v_qty integer;
  v_take integer;
  v_res public.inventory_reservations%rowtype;
  v_sent integer;
  v_consumed_id uuid;
  v_old_status text;
  v_new_status text;
  v_item_count integer;
  v_distinct_item_count integer;
BEGIN
  IF v_actor IS NULL OR NOT app_private.has_permission('shipments.manage') THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  IF nullif(btrim(p_shipment_number), '') IS NULL THEN
    RAISE EXCEPTION 'Shipment / AWB number is required';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Shipment items must be a JSON array';
  END IF;
  IF jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Shipment items are required';
  END IF;

  SELECT count(*), count(DISTINCT value->>'order_item_id')
    INTO v_item_count, v_distinct_item_count
  FROM jsonb_array_elements(p_items);
  IF v_item_count <> v_distinct_item_count THEN
    RAISE EXCEPTION 'Each order item may appear only once per shipment';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.order_status NOT IN ('processing','partially_shipped') THEN
    RAISE EXCEPTION 'Only processing or partially shipped orders can be shipped';
  END IF;
  IF v_order.payment_status <> 'verified' THEN
    RAISE EXCEPTION 'Only orders with verified payment can be shipped';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.order_items WHERE order_id = p_order_id) THEN
    RAISE EXCEPTION 'Order has no items to dispatch';
  END IF;

  v_old_status := v_order.order_status;

  INSERT INTO public.shipments(
    order_id, shipment_number, carrier_name, tracking_number, tracking_url,
    shipment_status, shipped_at, created_by
  ) VALUES (
    p_order_id, btrim(p_shipment_number), nullif(btrim(p_carrier), ''),
    nullif(btrim(p_tracking_number), ''), nullif(btrim(p_tracking_url), ''),
    'shipped', now(), v_actor
  ) RETURNING id INTO v_ship;

  INSERT INTO public.shipment_status_history(
    shipment_id, old_status, new_status, note, changed_by
  ) VALUES (
    v_ship, NULL, 'shipped', 'Parcel handed to carrier and dispatch recorded', v_actor
  );

  FOR v_line IN SELECT value FROM jsonb_array_elements(p_items) LOOP
    IF jsonb_typeof(v_line) <> 'object'
       OR nullif(v_line->>'order_item_id','') IS NULL
       OR nullif(v_line->>'quantity','') IS NULL THEN
      RAISE EXCEPTION 'Each shipment line requires order_item_id and quantity';
    END IF;

    SELECT * INTO v_item
    FROM public.order_items
    WHERE id = (v_line->>'order_item_id')::uuid
      AND order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Shipment item does not belong to this order';
    END IF;

    v_qty := (v_line->>'quantity')::integer;
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'Shipment quantity must be positive';
    END IF;

    SELECT coalesce(sum(si.quantity),0)::integer INTO v_sent
    FROM public.shipment_items si
    JOIN public.shipments s ON s.id = si.shipment_id
    WHERE si.order_item_id = v_item.id;

    IF v_sent + v_qty > v_item.quantity THEN
      RAISE EXCEPTION 'Shipment quantity exceeds remaining ordered quantity';
    END IF;

    INSERT INTO public.shipment_items(shipment_id, order_item_id, quantity)
    VALUES (v_ship, v_item.id, v_qty);

    FOR v_res IN
      SELECT *
      FROM public.inventory_reservations
      WHERE order_item_id = v_item.id AND status = 'reserved'
      ORDER BY created_at, id
      FOR UPDATE
    LOOP
      EXIT WHEN v_qty = 0;
      v_take := least(v_qty, v_res.quantity);

      IF v_res.variant_id IS NULL THEN
        UPDATE public.products
        SET reserved_quantity = reserved_quantity - v_take,
            stock_quantity = stock_quantity - v_take
        WHERE id = v_res.product_id
          AND reserved_quantity >= v_take
          AND stock_quantity >= v_take;
      ELSE
        UPDATE public.product_variants
        SET reserved_quantity = reserved_quantity - v_take,
            stock_quantity = stock_quantity - v_take
        WHERE id = v_res.variant_id
          AND reserved_quantity >= v_take
          AND stock_quantity >= v_take;
      END IF;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'Inventory consumption integrity check failed';
      END IF;

      IF v_take = v_res.quantity THEN
        UPDATE public.inventory_reservations
        SET status = 'consumed', consumed_at = now()
        WHERE id = v_res.id;
        v_consumed_id := v_res.id;
      ELSE
        UPDATE public.inventory_reservations
        SET quantity = quantity - v_take
        WHERE id = v_res.id;
        INSERT INTO public.inventory_reservations(
          order_id, order_item_id, product_id, variant_id, quantity,
          status, reserved_at, consumed_at
        ) VALUES (
          v_res.order_id, v_res.order_item_id, v_res.product_id, v_res.variant_id,
          v_take, 'consumed', v_res.reserved_at, now()
        ) RETURNING id INTO v_consumed_id;
      END IF;

      INSERT INTO public.inventory_movements(
        product_id, variant_id, order_id, reservation_id, movement_type,
        quantity_change, reason, event_key, created_by
      ) VALUES (
        v_res.product_id, v_res.variant_id, p_order_id, v_consumed_id, 'consume',
        -v_take, 'Shipment dispatched',
        p_order_id::text || ':consume:' || v_consumed_id::text, v_actor
      );

      v_qty := v_qty - v_take;
    END LOOP;

    IF v_qty <> 0 THEN
      RAISE EXCEPTION 'Insufficient reserved inventory for shipment';
    END IF;
  END LOOP;

  IF EXISTS (
    SELECT 1
    FROM public.order_items oi
    WHERE oi.order_id = p_order_id
      AND (
        SELECT coalesce(sum(si.quantity),0)
        FROM public.shipment_items si
        JOIN public.shipments s ON s.id = si.shipment_id
        WHERE si.order_item_id = oi.id
      ) < oi.quantity
  ) THEN
    v_new_status := 'partially_shipped';
  ELSE
    v_new_status := 'shipped';
  END IF;

  IF v_new_status IS DISTINCT FROM v_old_status THEN
    UPDATE public.orders
    SET order_status = v_new_status, updated_at = now()
    WHERE id = p_order_id;

    INSERT INTO public.order_status_history(
      order_id, old_status, new_status, reason, changed_by
    ) VALUES (
      p_order_id, v_old_status, v_new_status,
      CASE WHEN v_new_status = 'partially_shipped'
        THEN 'Some order items or quantities have been dispatched'
        ELSE 'All order items have been dispatched'
      END,
      v_actor
    );
  END IF;

  INSERT INTO public.admin_audit_logs(
    admin_user_id, actor_user_id, action, target_type, target_id,
    old_values, new_values, reason
  )
  SELECT au.id, v_actor, 'shipment.create', 'shipment', v_ship,
    jsonb_build_object('order_status', v_old_status),
    jsonb_build_object(
      'shipment_number', btrim(p_shipment_number),
      'shipment_status', 'shipped',
      'order_status', v_new_status
    ),
    'Actual carrier handover recorded'
  FROM public.admin_users au
  WHERE au.user_id = v_actor;

  RETURN v_ship;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_update_shipment_status(
  p_shipment_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_note text := nullif(btrim(p_note), '');
BEGIN
  IF v_actor IS NULL OR NOT app_private.has_permission('shipments.manage') THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  IF p_new_status IS NULL OR p_new_status NOT IN ('shipped','in_transit','delivered','exception') THEN
    RAISE EXCEPTION 'Unsupported shipment status';
  END IF;

  SELECT * INTO v_shipment
  FROM public.shipments
  WHERE id = p_shipment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found';
  END IF;

  IF v_shipment.shipment_status = p_new_status THEN
    RAISE EXCEPTION 'Shipment is already in this status';
  END IF;

  IF v_shipment.shipment_status = 'delivered' THEN
    RAISE EXCEPTION 'Delivered shipments cannot be changed';
  END IF;

  IF v_shipment.shipment_status = 'preparing' AND p_new_status NOT IN ('shipped','exception') THEN
    RAISE EXCEPTION 'Preparing shipments can only be marked shipped or exception';
  ELSIF v_shipment.shipment_status = 'shipped' AND p_new_status NOT IN ('in_transit','delivered','exception') THEN
    RAISE EXCEPTION 'Shipped shipments can only move to in transit, delivered or exception';
  ELSIF v_shipment.shipment_status = 'in_transit' AND p_new_status NOT IN ('delivered','exception') THEN
    RAISE EXCEPTION 'In-transit shipments can only move to delivered or exception';
  ELSIF v_shipment.shipment_status = 'exception' AND p_new_status NOT IN ('in_transit','delivered') THEN
    RAISE EXCEPTION 'Exception shipments can only be resolved to in transit or delivered';
  END IF;

  IF p_new_status = 'exception' AND v_note IS NULL THEN
    RAISE EXCEPTION 'An exception note is required';
  END IF;

  UPDATE public.shipments
  SET shipment_status = p_new_status,
      shipped_at = CASE WHEN p_new_status = 'shipped' THEN coalesce(shipped_at, now()) ELSE shipped_at END,
      delivered_at = CASE WHEN p_new_status = 'delivered' THEN now() ELSE delivered_at END,
      updated_at = now()
  WHERE id = p_shipment_id;

  INSERT INTO public.shipment_status_history(
    shipment_id, old_status, new_status, note, changed_by
  ) VALUES (
    p_shipment_id, v_shipment.shipment_status, p_new_status, v_note, v_actor
  );

  INSERT INTO public.admin_audit_logs(
    admin_user_id, actor_user_id, action, target_type, target_id,
    old_values, new_values, reason
  )
  SELECT au.id, v_actor, 'shipment.status.update', 'shipment', p_shipment_id,
    jsonb_build_object('shipment_status', v_shipment.shipment_status),
    jsonb_build_object('shipment_status', p_new_status),
    v_note
  FROM public.admin_users au
  WHERE au.user_id = v_actor;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_update_shipment_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_shipment_status(uuid,text,text) TO authenticated;
