-- Keep the MYR currency-price rows as an exact mirror of the canonical base prices.
-- This repairs stale MYR snapshots without changing products or variant prices.
create or replace function private.sync_myr_product_price_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'products' then
    insert into public.product_currency_prices(product_id, currency_code, price, updated_at, updated_by)
    values (new.id, 'MYR', new.price_myr, now(), auth.uid())
    on conflict (product_id, currency_code) do update
      set price = excluded.price,
          updated_at = excluded.updated_at,
          updated_by = excluded.updated_by;
  elsif tg_table_name = 'product_variants' then
    insert into public.variant_currency_prices(variant_id, currency_code, price, updated_at, updated_by)
    values (new.id, 'MYR', new.price_myr, now(), auth.uid())
    on conflict (variant_id, currency_code) do update
      set price = excluded.price,
          updated_at = excluded.updated_at,
          updated_by = excluded.updated_by;
  end if;
  return new;
end;
$$;

drop trigger if exists products_sync_myr_price_row on public.products;
create trigger products_sync_myr_price_row
after insert or update of price_myr on public.products
for each row execute function private.sync_myr_product_price_row();

drop trigger if exists variants_sync_myr_price_row on public.product_variants;
create trigger variants_sync_myr_price_row
after insert or update of price_myr on public.product_variants
for each row execute function private.sync_myr_product_price_row();

insert into public.product_currency_prices(product_id, currency_code, price, updated_at, updated_by)
select id, 'MYR', price_myr, now(), null
from public.products
on conflict (product_id, currency_code) do update
  set price = excluded.price,
      updated_at = excluded.updated_at;

insert into public.variant_currency_prices(variant_id, currency_code, price, updated_at, updated_by)
select id, 'MYR', price_myr, now(), null
from public.product_variants
on conflict (variant_id, currency_code) do update
  set price = excluded.price,
      updated_at = excluded.updated_at;