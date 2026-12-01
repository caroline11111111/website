-- Make inventory adjustment retries idempotent while rejecting event-key reuse.
create or replace function public.adjust_inventory(
  p_product_id uuid,
  p_variant_id uuid,
  p_quantity_change integer,
  p_reason text,
  p_event_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_product public.products%rowtype;
  v_variant public.product_variants%rowtype;
  v_existing public.inventory_movements%rowtype;
  v_stock integer;
  v_reserved integer;
  v_reason text := nullif(trim(p_reason), '');
  v_event_key text := nullif(trim(p_event_key), '');
begin
  if v_actor is null or not app_private.has_permission('inventory.adjust') then
    raise exception 'Permission denied';
  end if;

  if v_reason is null or v_event_key is null or p_quantity_change is null or p_quantity_change = 0 then
    raise exception 'Reason, event key and non-zero quantity change are required';
  end if;

  if (p_product_id is null)::int + (p_variant_id is null)::int <> 1 then
    raise exception 'Select exactly one product or variant';
  end if;

  -- A retry with the same key and identical payload is a safe no-op.
  -- Reusing a key for a different payload is rejected.
  select *
    into v_existing
  from public.inventory_movements
  where event_key = v_event_key
  for update;

  if found then
    if v_existing.movement_type = 'stock_adjustment'
       and v_existing.product_id is not distinct from p_product_id
       and v_existing.variant_id is not distinct from p_variant_id
       and v_existing.quantity_change = p_quantity_change
       and v_existing.reason = v_reason
       and v_existing.created_by is not distinct from v_actor then
      return;
    end if;

    raise exception 'Inventory event key is already used by a different event';
  end if;

  if p_variant_id is null then
    select * into v_product
    from public.products
    where id = p_product_id
    for update;

    if not found then
      raise exception 'Product not found';
    end if;

    v_stock := v_product.stock_quantity + p_quantity_change;
    v_reserved := v_product.reserved_quantity;

    if v_stock < 0 or v_stock < v_reserved then
      raise exception 'Adjustment would reduce stock below reserved quantity';
    end if;

    if v_product.inventory_mode = 'single_item' and v_stock > 1 then
      raise exception 'Single-item inventory cannot exceed one';
    end if;

    update public.products
    set stock_quantity = v_stock, updated_at = now()
    where id = p_product_id;
  else
    select * into v_variant
    from public.product_variants
    where id = p_variant_id
    for update;

    if not found then
      raise exception 'Product variant not found';
    end if;

    v_stock := v_variant.stock_quantity + p_quantity_change;
    v_reserved := v_variant.reserved_quantity;

    if v_stock < 0 or v_stock < v_reserved then
      raise exception 'Adjustment would reduce stock below reserved quantity';
    end if;

    update public.product_variants
    set stock_quantity = v_stock, updated_at = now()
    where id = p_variant_id;
  end if;

  insert into public.inventory_movements(
    product_id, variant_id, movement_type, quantity_change,
    reason, event_key, created_by
  )
  values (
    p_product_id, p_variant_id, 'stock_adjustment', p_quantity_change,
    v_reason, v_event_key, v_actor
  );

  insert into public.admin_audit_logs(
    admin_user_id, actor_user_id, action, target_type,
    target_id, new_values, reason
  )
  select
    au.id, v_actor, 'inventory.adjust', 'inventory_item',
    coalesce(p_product_id, p_variant_id),
    jsonb_build_object('quantity_change', p_quantity_change),
    v_reason
  from public.admin_users au
  where au.user_id = v_actor;
end;
$function$;

revoke all on function public.adjust_inventory(uuid, uuid, integer, text, text) from public;
revoke all on function public.adjust_inventory(uuid, uuid, integer, text, text) from anon;
grant execute on function public.adjust_inventory(uuid, uuid, integer, text, text) to authenticated;
