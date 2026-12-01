CREATE OR REPLACE FUNCTION app_private.record_initial_product_stock_movement()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
BEGIN
  IF NEW.stock_quantity > 0 THEN
    INSERT INTO public.inventory_movements (
      product_id,
      movement_type,
      quantity_change,
      reason,
      event_key,
      created_by
    )
    VALUES (
      NEW.id,
      'stock_in',
      NEW.stock_quantity,
      'Initial stock recorded when product was created',
      'initial-stock:product:' || NEW.id::text,
      v_actor
    );
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.record_initial_variant_stock_movement()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
BEGIN
  IF NEW.stock_quantity > 0 THEN
    INSERT INTO public.inventory_movements (
      variant_id,
      movement_type,
      quantity_change,
      reason,
      event_key,
      created_by
    )
    VALUES (
      NEW.id,
      'stock_in',
      NEW.stock_quantity,
      'Initial stock recorded when product variant was created',
      'initial-stock:variant:' || NEW.id::text,
      v_actor
    );
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION app_private.record_initial_product_stock_movement() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION app_private.record_initial_variant_stock_movement() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS record_initial_product_stock_movement ON public.products;
CREATE TRIGGER record_initial_product_stock_movement
AFTER INSERT ON public.products
FOR EACH ROW
EXECUTE FUNCTION app_private.record_initial_product_stock_movement();

DROP TRIGGER IF EXISTS record_initial_variant_stock_movement ON public.product_variants;
CREATE TRIGGER record_initial_variant_stock_movement
AFTER INSERT ON public.product_variants
FOR EACH ROW
EXECUTE FUNCTION app_private.record_initial_variant_stock_movement();
