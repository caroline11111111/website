REVOKE EXECUTE ON FUNCTION public.submit_order_confirmed(
  uuid[], text, text, jsonb, text, text, text, bigint, numeric, numeric, uuid
) FROM authenticated;
