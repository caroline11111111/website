-- Keep legacy SECURITY DEFINER quote implementations private, and expose guarded wrappers.
-- Warehouse can manage fulfilment but must not use checkout quote RPCs as a pricing oracle.
alter function public.quote_shipping(uuid[], text, text)
  rename to quote_shipping_unchecked_20261209;
alter function public.quote_shipping_currency(uuid[], text, text, text)
  rename to quote_shipping_currency_unchecked_20261209;

revoke all on function public.quote_shipping_unchecked_20261209(uuid[], text, text) from public, anon, authenticated;
revoke all on function public.quote_shipping_currency_unchecked_20261209(uuid[], text, text, text) from public, anon, authenticated;

create function public.quote_shipping(
  p_cart_item_ids uuid[],
  p_country_code text,
  p_region_code text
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
  return public.quote_shipping_unchecked_20261209(p_cart_item_ids, p_country_code, p_region_code);
end;
$$;

create function public.quote_shipping_currency(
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
  return public.quote_shipping_currency_unchecked(p_cart_item_ids, p_country_code, p_region_code, p_currency_code);
end;
$$;

revoke all on function public.quote_shipping(uuid[], text, text) from public, anon;
revoke all on function public.quote_shipping_currency(uuid[], text, text, text) from public, anon;
grant execute on function public.quote_shipping(uuid[], text, text) to authenticated;
grant execute on function public.quote_shipping_currency(uuid[], text, text, text) to authenticated;