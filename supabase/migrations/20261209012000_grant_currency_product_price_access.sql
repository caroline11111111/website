-- The RLS policies govern access; grant the API roles the table privileges needed
-- for storefront reads and permission-checked Admin price maintenance.
grant select on public.product_currency_prices, public.variant_currency_prices to anon, authenticated;
grant insert, update, delete on public.product_currency_prices, public.variant_currency_prices to authenticated;