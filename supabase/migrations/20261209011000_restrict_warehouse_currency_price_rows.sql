-- Warehouse staff may manage fulfilment but must not read internal currency-price rows.
-- Anonymous storefront access remains public; customers and pricing-capable Admin/Owner
-- accounts retain the same published-catalogue price visibility.
drop policy if exists product_currency_prices_public_read on public.product_currency_prices;
create policy product_currency_prices_public_read
on public.product_currency_prices
for select
to anon, authenticated
using (
  not (
    app_private.has_permission('shipments.manage')
    and not app_private.has_permission('orders.view')
  )
  and exists (
    select 1
    from public.products p
    where p.id = product_id
      and (
        (p.is_published and not p.is_archived)
        or app_private.has_permission('products.view')
        or app_private.has_permission('products.edit')
        or app_private.has_permission('products.create')
      )
  )
);

drop policy if exists variant_currency_prices_public_read on public.variant_currency_prices;
create policy variant_currency_prices_public_read
on public.variant_currency_prices
for select
to anon, authenticated
using (
  not (
    app_private.has_permission('shipments.manage')
    and not app_private.has_permission('orders.view')
  )
  and exists (
    select 1
    from public.product_variants v
    join public.products p on p.id = v.product_id
    where v.id = variant_id
      and (
        (p.is_published and not p.is_archived and v.is_active)
        or app_private.has_permission('products.view')
        or app_private.has_permission('products.edit')
        or app_private.has_permission('products.create')
      )
  )
);