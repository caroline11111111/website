DO $patch$
DECLARE
  v_def text;
  v_old text := $old$IF jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Shipment items are required';
  END IF;$old$;
  v_new text := $new$IF p_items IS NULL OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Shipment items must be a JSON array';
  END IF;
  IF jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Shipment items are required';
  END IF;$new$;
BEGIN
  SELECT pg_get_functiondef('public.create_shipment(uuid,text,text,text,text,jsonb)'::regprocedure)
  INTO v_def;
  IF position(v_old IN v_def) > 0 THEN
    v_def := replace(v_def, v_old, v_new);
    EXECUTE v_def;
  ELSIF position(v_new IN v_def) = 0 THEN
    RAISE EXCEPTION 'Could not locate the expected create_shipment JSON validation block';
  END IF;
END;
$patch$;

DO $patch$
DECLARE
  v_def text;
  v_old text := $old$IF p_new_status NOT IN ('shipped','in_transit','delivered','exception') THEN$old$;
  v_new text := $new$IF p_new_status IS NULL OR p_new_status NOT IN ('shipped','in_transit','delivered','exception') THEN$new$;
BEGIN
  SELECT pg_get_functiondef('public.admin_update_shipment_status(uuid,text,text)'::regprocedure)
  INTO v_def;
  IF position(v_old IN v_def) > 0 THEN
    v_def := replace(v_def, v_old, v_new);
    EXECUTE v_def;
  ELSIF position(v_new IN v_def) = 0 THEN
    RAISE EXCEPTION 'Could not locate the expected shipment status validation block';
  END IF;
END;
$patch$;
