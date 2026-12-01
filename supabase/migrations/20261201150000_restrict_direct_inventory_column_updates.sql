-- Restrict direct catalogue edits from changing inventory counters.
-- Inventory stock changes must go through the audited inventory RPCs.

REVOKE UPDATE ON TABLE public.products FROM authenticated;
GRANT UPDATE (
  name,
  brand_id,
  category_id,
  description,
  price_myr,
  condition,
  color,
  specifications,
  sku,
  inventory_mode,
  is_published,
  sold_out_display,
  is_archived,
  archived_at,
  archived_by,
  archive_reason,
  updated_at,
  weight_grams,
  length_cm,
  width_cm,
  height_cm
) ON TABLE public.products TO authenticated;

REVOKE UPDATE ON TABLE public.product_variants FROM authenticated;
GRANT UPDATE (
  product_id,
  variant_name,
  variant_value,
  sku,
  price_myr,
  weight_grams,
  is_active,
  display_order,
  updated_at,
  length_cm,
  width_cm,
  height_cm
) ON TABLE public.product_variants TO authenticated;
