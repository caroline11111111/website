-- Serialize foreign-currency checkout quotes/snapshots against FX price rebuilds.
-- The quote wrapper acquires a shared transaction advisory lock before calling
-- the existing protected implementation. The lock remains held through order
-- item snapshot creation in the same checkout transaction.
-- The BEFORE trigger takes the matching exclusive lock before FX updates; the
-- existing AFTER trigger then rebuilds the currency price rows.

create or replace function private.lock_currency_price_sync()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'currency-price-sync:' || upper(new.currency_code), 0
    )
  );
  return new;
end;
$$;

drop trigger if exists currency_exchange_rates_lock_price_sync
  on public.currency_exchange_rates;

create trigger currency_exchange_rates_lock_price_sync
before insert or update of rate, is_configured
on public.currency_exchange_rates
for each row
execute function private.lock_currency_price_sync();

create or replace function public.quote_shipping_currency(
  p_cart_item_ids uuid[],
  p_country_code text,
  p_region_code text,
  p_currency_code text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is not null
     and app_private.has_permission('shipments.manage')
     and not app_private.has_permission('orders.view') then
    raise exception 'This account is not authorised to access product pricing.';
  end if;

  if upper(p_currency_code) <> 'MYR' then
    perform pg_catalog.pg_advisory_xact_lock_shared(
      pg_catalog.hashtextextended(
        'currency-price-sync:' || upper(p_currency_code), 0
      )
    );
  end if;

  return public.quote_shipping_currency_unchecked_20261209(
    p_cart_item_ids, p_country_code, p_region_code, p_currency_code
  );
end;
$$;

revoke all on function private.lock_currency_price_sync() from public;
revoke all on function public.quote_shipping_currency(uuid[], text, text, text) from public;
grant execute on function public.quote_shipping_currency(uuid[], text, text, text)
  to authenticated;
