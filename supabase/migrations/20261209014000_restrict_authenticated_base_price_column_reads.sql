-- Authenticated users must not read canonical internal price columns directly.
-- Public anonymous storefront reads remain intact; authenticated storefront/Admin
-- use the currency-price tables with their role-aware RLS policies.
revoke select on public.products, public.product_variants from authenticated;
revoke select (price_myr) on public.products, public.product_variants from authenticated;

grant select (
  id, name, brand_id, category_id, description, condition, color, specifications,
  sku, inventory_mode, stock_quantity, reserved_quantity, is_published,
  sold_out_display, is_archived, archived_at, archived_by, archive_reason,
  created_at, updated_at, weight_grams, length_cm, width_cm, height_cm
) on public.products to authenticated;

grant select (
  id, product_id, variant_name, variant_value, sku, weight_grams,
  stock_quantity, reserved_quantity, is_active, display_order, created_at,
  updated_at, length_cm, width_cm, height_cm
) on public.product_variants to authenticated;