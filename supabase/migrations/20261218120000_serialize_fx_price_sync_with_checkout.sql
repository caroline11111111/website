-- Serialize foreign-currency checkout quotes/snapshots against FX price rebuilds.
-- The shared transaction lock is acquired by quote_shipping_currency and held
-- until the calling transaction commits, including the order-item snapshots.
-- The FX trigger takes the matching exclusive transaction lock before changing
-- the rate; its existing AFTER trigger then rebuilds currency price rows.

create or replace function private.lock_currency_price_sync()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_currency_code text;
begin
  if tg_op = 'DELETE' then
    v_currency_code := old.currency_code;
  else
    v_currency_code := new.currency_code;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('currency-price-sync:' || upper(v_currency_code), 0)
  );

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists currency_exchange_rates_lock_price_sync
  on public.currency_exchange_rates;

create trigger currency_exchange_rates_lock_price_sync
before insert or update of rate, is_configured or delete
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
declare
  v_user uuid := auth.uid();
  v_cart uuid;
  v_base jsonb;
  v_zone uuid;
  v_weight integer;
  v_item record;
  v_price numeric(14,4);
  v_subtotal numeric(14,4) := 0;
  v_rate public.shipping_rates%rowtype;
  v_fee numeric(14,4);
  v_currency public.store_currencies%rowtype;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  select * into v_currency
  from public.store_currencies
  where code = upper(p_currency_code) and is_active;

  if not found then
    raise exception 'Selected currency is not enabled';
  end if;

  -- In a checkout transaction this shared advisory lock remains held until
  -- commit, preventing the FX rebuild trigger from changing prices after quote
  -- validation but before order_items are written.
  if v_currency.code <> 'MYR' then
    perform pg_catalog.pg_advisory_xact_lock_shared(
      pg_catalog.hashtextextended('currency-price-sync:' || upper(v_currency.code), 0)
    );
  end if;

  select id into v_cart
  from public.carts
  where user_id = v_user and cart_status = 'active';

  if v_cart is null or coalesce(array_length(p_cart_item_ids, 1), 0) = 0 then
    raise exception 'No selected cart items';
  end if;

  v_base := public.quote_shipping(
    p_cart_item_ids, p_country_code, p_region_code
  );
  v_zone := (v_base->>'zone_id')::uuid;
  v_weight := (v_base->>'total_weight_grams')::integer;

  for v_item in
    select ci.*, p.name, p.price_myr, p.weight_grams,
           p.is_published, p.is_archived, pv.price_myr as variant_price_myr
    from public.cart_items ci
    join public.products p on p.id = ci.product_id
    left join public.product_variants pv on pv.id = ci.variant_id
    where ci.cart_id = v_cart and ci.id = any(p_cart_item_ids)
  loop
    if v_item.variant_id is null then
      select price into v_price
      from public.product_currency_prices
      where product_id = v_item.product_id
        and currency_code = v_currency.code;
    else
      select price into v_price
      from public.variant_currency_prices
      where variant_id = v_item.variant_id
        and currency_code = v_currency.code;
    end if;

    if v_price is null then
      raise exception 'Price not configured for %: %',
        v_currency.code, v_item.name;
    end if;

    v_subtotal := v_subtotal + v_price * v_item.quantity;
  end loop;

  select * into v_rate
  from public.shipping_rates
  where zone_id = v_zone
    and is_active
    and v_weight >= min_weight_grams
    and v_weight < max_weight_grams;

  if not found then
    raise exception 'Shipping rate is missing or ambiguous for this weight';
  end if;

  select base_fee, additional_fee into v_fee, v_price
  from public.shipping_rate_currency_prices
  where shipping_rate_id = v_rate.id
    and currency_code = v_currency.code;

  if not found then
    raise exception 'Shipping price not configured for %', v_currency.code;
  end if;

  if v_rate.additional_unit_grams > 0
     and v_weight > v_rate.min_weight_grams then
    v_fee := v_fee
      + ceil((v_weight - v_rate.min_weight_grams)::numeric
             / v_rate.additional_unit_grams) * v_price;
  end if;

  return jsonb_build_object(
    'currency_code', v_currency.code,
    'currency_symbol', v_currency.symbol,
    'decimal_places', v_currency.decimal_places,
    'subtotal', round(v_subtotal, v_currency.decimal_places),
    'shipping_fee', round(v_fee, v_currency.decimal_places),
    'total', round(v_subtotal + v_fee, v_currency.decimal_places),
    'subtotal_myr', case when v_currency.code = 'MYR' then round(v_subtotal, 2) else null end,
    'shipping_fee_myr', case when v_currency.code = 'MYR' then round(v_fee, 2) else null end,
    'total_myr', case when v_currency.code = 'MYR' then round(v_subtotal + v_fee, 2) else null end,
    'total_weight_grams', v_weight,
    'zone_id', v_zone
  );
end;
$$;

revoke all on function private.lock_currency_price_sync() from public;
revoke all on function public.quote_shipping_currency(uuid[], text, text, text) from public;
grant execute on function public.quote_shipping_currency(uuid[], text, text, text)
  to authenticated;
