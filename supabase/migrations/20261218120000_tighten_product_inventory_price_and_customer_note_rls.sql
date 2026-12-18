-- Tighten direct-write permission boundaries for initial stock, converted prices,
-- and customer internal notes. Keep all existing role grants unchanged.

-- Initial stock must be zero unless the actor has inventory.adjust.
DROP POLICY IF EXISTS products_insert_authorized ON public.products;
CREATE POLICY products_insert_authorized
ON public.products
FOR INSERT
TO authenticated
WITH CHECK (
  app_private.has_permission('products.create')
  AND (
    app_private.has_permission('inventory.adjust')
    OR (COALESCE(stock_quantity, 0) = 0 AND COALESCE(reserved_quantity, 0) = 0)
  )
);

DROP POLICY IF EXISTS variants_insert_authorized ON public.product_variants;
CREATE POLICY variants_insert_authorized
ON public.product_variants
FOR INSERT
TO authenticated
WITH CHECK (
  (app_private.has_permission('products.create') OR app_private.has_permission('products.edit'))
  AND (
    app_private.has_permission('inventory.adjust')
    OR (COALESCE(stock_quantity, 0) = 0 AND COALESCE(reserved_quantity, 0) = 0)
  )
);

-- Create permission can insert a converted-price row. Updating or deleting
-- existing converted-price rows requires products.edit.
DROP POLICY IF EXISTS product_currency_prices_manage ON public.product_currency_prices;
CREATE POLICY product_currency_prices_insert_authorized
ON public.product_currency_prices
FOR INSERT
TO authenticated
WITH CHECK (
  app_private.has_permission('products.create')
  OR app_private.has_permission('products.edit')
);
CREATE POLICY product_currency_prices_update_authorized
ON public.product_currency_prices
FOR UPDATE
TO authenticated
USING (app_private.has_permission('products.edit'))
WITH CHECK (app_private.has_permission('products.edit'));
CREATE POLICY product_currency_prices_delete_authorized
ON public.product_currency_prices
FOR DELETE
TO authenticated
USING (app_private.has_permission('products.edit'));

DROP POLICY IF EXISTS variant_currency_prices_manage ON public.variant_currency_prices;
CREATE POLICY variant_currency_prices_insert_authorized
ON public.variant_currency_prices
FOR INSERT
TO authenticated
WITH CHECK (
  app_private.has_permission('products.create')
  OR app_private.has_permission('products.edit')
);
CREATE POLICY variant_currency_prices_update_authorized
ON public.variant_currency_prices
FOR UPDATE
TO authenticated
USING (app_private.has_permission('products.edit'))
WITH CHECK (app_private.has_permission('products.edit'));
CREATE POLICY variant_currency_prices_delete_authorized
ON public.variant_currency_prices
FOR DELETE
TO authenticated
USING (app_private.has_permission('products.edit'));

-- Viewing customer records is not sufficient to create or edit internal notes.
DROP POLICY IF EXISTS customer_internal_notes_staff_insert ON public.customer_internal_notes;
CREATE POLICY customer_internal_notes_staff_insert
ON public.customer_internal_notes
FOR INSERT
TO authenticated
WITH CHECK (app_private.has_permission('customers.manage'));

DROP POLICY IF EXISTS customer_internal_notes_staff_update ON public.customer_internal_notes;
CREATE POLICY customer_internal_notes_staff_update
ON public.customer_internal_notes
FOR UPDATE
TO authenticated
USING (app_private.has_permission('customers.manage'))
WITH CHECK (app_private.has_permission('customers.manage'));
