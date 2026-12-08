CREATE OR REPLACE FUNCTION private.sync_currency_prices_from_myr()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_code text;
  v_rate numeric(20,10);
  v_decimals smallint;
  v_id uuid;
BEGIN
  IF tg_table_name = 'products' THEN
    v_id := coalesce(new.id, old.id);
    DELETE FROM public.product_currency_prices WHERE product_id=v_id AND currency_code<>'MYR';
    FOR v_code,v_rate,v_decimals IN
      SELECT r.currency_code,r.rate,c.decimal_places
      FROM public.currency_exchange_rates r
      JOIN public.store_currencies c ON c.code=r.currency_code AND c.is_active
      WHERE r.currency_code<>'MYR' AND r.is_configured
    LOOP
      INSERT INTO public.product_currency_prices(product_id,currency_code,price,updated_at,updated_by)
      SELECT v_id,v_code,round(p.price_myr*v_rate,v_decimals),now(),auth.uid()
      FROM public.products p WHERE p.id=v_id
      ON CONFLICT(product_id,currency_code) DO UPDATE
      SET price=excluded.price,updated_at=excluded.updated_at,updated_by=excluded.updated_by;
    END LOOP;

  ELSIF tg_table_name = 'product_variants' THEN
    v_id := coalesce(new.id, old.id);
    DELETE FROM public.variant_currency_prices WHERE variant_id=v_id AND currency_code<>'MYR';
    FOR v_code,v_rate,v_decimals IN
      SELECT r.currency_code,r.rate,c.decimal_places
      FROM public.currency_exchange_rates r
      JOIN public.store_currencies c ON c.code=r.currency_code AND c.is_active
      WHERE r.currency_code<>'MYR' AND r.is_configured
    LOOP
      INSERT INTO public.variant_currency_prices(variant_id,currency_code,price,updated_at,updated_by)
      SELECT v_id,v_code,round(pv.price_myr*v_rate,v_decimals),now(),auth.uid()
      FROM public.product_variants pv WHERE pv.id=v_id
      ON CONFLICT(variant_id,currency_code) DO UPDATE
      SET price=excluded.price,updated_at=excluded.updated_at,updated_by=excluded.updated_by;
    END LOOP;

  ELSIF tg_table_name = 'shipping_rates' THEN
    v_id := coalesce(new.id, old.id);
    DELETE FROM public.shipping_rate_currency_prices WHERE shipping_rate_id=v_id AND currency_code<>'MYR';
    FOR v_code,v_rate,v_decimals IN
      SELECT r.currency_code,r.rate,c.decimal_places
      FROM public.currency_exchange_rates r
      JOIN public.store_currencies c ON c.code=r.currency_code AND c.is_active
      WHERE r.currency_code<>'MYR' AND r.is_configured
    LOOP
      INSERT INTO public.shipping_rate_currency_prices(
        shipping_rate_id,currency_code,base_fee,additional_fee,flat_fee,
        volume_fee_per_litre,per_item_fee,updated_at,updated_by
      )
      SELECT v_id,v_code,
        round(s.base_fee_myr*v_rate,v_decimals),
        round(s.additional_fee_myr*v_rate,v_decimals),
        round(s.flat_fee_myr*v_rate,v_decimals),
        round(s.volume_fee_per_litre_myr*v_rate,v_decimals),
        round(s.per_item_fee_myr*v_rate,v_decimals),
        now(),auth.uid()
      FROM public.shipping_rates s WHERE s.id=v_id
      ON CONFLICT(shipping_rate_id,currency_code) DO UPDATE
      SET base_fee=excluded.base_fee,additional_fee=excluded.additional_fee,
          flat_fee=excluded.flat_fee,volume_fee_per_litre=excluded.volume_fee_per_litre,
          per_item_fee=excluded.per_item_fee,updated_at=excluded.updated_at,updated_by=excluded.updated_by;
    END LOOP;

  ELSIF tg_table_name = 'currency_exchange_rates' THEN
    v_code := coalesce(new.currency_code,old.currency_code);
    IF v_code='MYR' THEN RETURN new; END IF;
    IF tg_op='DELETE' OR NOT coalesce(new.is_configured,false) THEN
      DELETE FROM public.product_currency_prices WHERE currency_code=v_code;
      DELETE FROM public.variant_currency_prices WHERE currency_code=v_code;
      DELETE FROM public.shipping_rate_currency_prices WHERE currency_code=v_code;
      RETURN new;
    END IF;
    SELECT decimal_places INTO v_decimals FROM public.store_currencies WHERE code=v_code AND is_active;
    IF v_decimals IS NULL THEN
      DELETE FROM public.product_currency_prices WHERE currency_code=v_code;
      DELETE FROM public.variant_currency_prices WHERE currency_code=v_code;
      DELETE FROM public.shipping_rate_currency_prices WHERE currency_code=v_code;
      RETURN new;
    END IF;

    DELETE FROM public.product_currency_prices WHERE currency_code=v_code;
    INSERT INTO public.product_currency_prices(product_id,currency_code,price,updated_at,updated_by)
    SELECT p.id,v_code,round(p.price_myr*new.rate,v_decimals),now(),auth.uid()
    FROM public.products p
    ON CONFLICT(product_id,currency_code) DO UPDATE
    SET price=excluded.price,updated_at=excluded.updated_at,updated_by=excluded.updated_by;

    DELETE FROM public.variant_currency_prices WHERE currency_code=v_code;
    INSERT INTO public.variant_currency_prices(variant_id,currency_code,price,updated_at,updated_by)
    SELECT pv.id,v_code,round(pv.price_myr*new.rate,v_decimals),now(),auth.uid()
    FROM public.product_variants pv
    ON CONFLICT(variant_id,currency_code) DO UPDATE
    SET price=excluded.price,updated_at=excluded.updated_at,updated_by=excluded.updated_by;

    DELETE FROM public.shipping_rate_currency_prices WHERE currency_code=v_code;
    INSERT INTO public.shipping_rate_currency_prices(
      shipping_rate_id,currency_code,base_fee,additional_fee,flat_fee,
      volume_fee_per_litre,per_item_fee,updated_at,updated_by
    )
    SELECT s.id,v_code,
      round(s.base_fee_myr*new.rate,v_decimals),
      round(s.additional_fee_myr*new.rate,v_decimals),
      round(s.flat_fee_myr*new.rate,v_decimals),
      round(s.volume_fee_per_litre_myr*new.rate,v_decimals),
      round(s.per_item_fee_myr*new.rate,v_decimals),
      now(),auth.uid()
    FROM public.shipping_rates s
    ON CONFLICT(shipping_rate_id,currency_code) DO UPDATE
    SET base_fee=excluded.base_fee,additional_fee=excluded.additional_fee,
        flat_fee=excluded.flat_fee,volume_fee_per_litre=excluded.volume_fee_per_litre,
        per_item_fee=excluded.per_item_fee,updated_at=excluded.updated_at,updated_by=excluded.updated_by;
  END IF;
  RETURN new;
END;
$function$;

-- Rebuild configured non-MYR shipping price rows from current MYR source values and FX rates.
DELETE FROM public.shipping_rate_currency_prices cp
WHERE cp.currency_code<>'MYR'
  AND NOT EXISTS (
    SELECT 1 FROM public.currency_exchange_rates er
    JOIN public.store_currencies sc ON sc.code=er.currency_code AND sc.is_active
    WHERE er.currency_code=cp.currency_code AND er.is_configured
  );

INSERT INTO public.shipping_rate_currency_prices(
  shipping_rate_id,currency_code,base_fee,additional_fee,flat_fee,
  volume_fee_per_litre,per_item_fee,updated_at,updated_by
)
SELECT sr.id,er.currency_code,
  round(sr.base_fee_myr*er.rate,sc.decimal_places),
  round(sr.additional_fee_myr*er.rate,sc.decimal_places),
  round(sr.flat_fee_myr*er.rate,sc.decimal_places),
  round(sr.volume_fee_per_litre_myr*er.rate,sc.decimal_places),
  round(sr.per_item_fee_myr*er.rate,sc.decimal_places),
  now(),auth.uid()
FROM public.shipping_rates sr
JOIN public.currency_exchange_rates er ON er.is_configured
JOIN public.store_currencies sc ON sc.code=er.currency_code AND sc.is_active
WHERE er.currency_code<>'MYR'
ON CONFLICT(shipping_rate_id,currency_code) DO UPDATE
SET base_fee=excluded.base_fee,additional_fee=excluded.additional_fee,
    flat_fee=excluded.flat_fee,volume_fee_per_litre=excluded.volume_fee_per_litre,
    per_item_fee=excluded.per_item_fee,updated_at=excluded.updated_at,updated_by=excluded.updated_by;
