-- Align refund status updates with refund creation lock order.
-- Both operations now lock order -> refund to avoid a row-lock inversion.
create or replace function public.update_order_refund_status(
  p_refund_id uuid,
  p_new_status text,
  p_external_reference text,
  p_note text
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_refund public.order_refunds%rowtype;
  v_order public.orders%rowtype;
  v_order_id uuid;
  v_other_reserved numeric(20,4);
begin
  if v_actor is null or not app_private.has_permission('refunds.manage') then
    raise exception 'Permission denied';
  end if;
  if p_new_status is null
     or p_new_status not in ('processing','completed','failed','cancelled') then
    raise exception 'Invalid refund status';
  end if;

  -- Lock parent order before child refund row, matching create_order_refund.
  select order_id into v_order_id
  from public.order_refunds where id = p_refund_id;
  if not found then raise exception 'Refund record not found'; end if;

  select * into v_order
  from public.orders where id = v_order_id for update;
  if not found then raise exception 'Refund order not found'; end if;

  select * into v_refund
  from public.order_refunds where id = p_refund_id for update;
  if not found then raise exception 'Refund record not found'; end if;
  if v_refund.order_id is distinct from v_order.id then
    raise exception 'Refund order changed during status update; retry the operation';
  end if;

  if v_order.payment_status <> 'verified' then
    raise exception 'Refund requires a verified payment';
  end if;
  if v_refund.currency_code is distinct from v_order.currency_code then
    raise exception 'Refund currency does not match the order currency';
  end if;

  if p_new_status = 'processing' and v_refund.status not in ('pending','failed') then
    raise exception 'Only pending or failed refunds can move to processing';
  elsif p_new_status = 'completed' and v_refund.status <> 'processing' then
    raise exception 'Only processing refunds can be completed';
  elsif p_new_status = 'failed' and v_refund.status <> 'processing' then
    raise exception 'Only processing refunds can be marked failed';
  elsif p_new_status = 'cancelled' and v_refund.status not in ('pending','failed') then
    raise exception 'Only pending or failed refunds can be cancelled';
  end if;

  if p_new_status = 'processing' then
    select coalesce(sum(amount),0) into v_other_reserved
    from public.order_refunds
    where order_id = v_order.id and id <> v_refund.id
      and status in ('pending','processing','completed');
    if v_other_reserved + v_refund.amount > v_order.total_amount then
      raise exception 'Refund amount exceeds the remaining refundable balance';
    end if;
  end if;

  if p_new_status = 'completed'
     and nullif(trim(p_external_reference),'') is null then
    raise exception 'A bank or transfer reference is required to complete a refund';
  end if;
  if p_new_status = 'failed' and nullif(trim(p_note),'') is null then
    raise exception 'A failure reason is required';
  end if;

  update public.order_refunds
  set status = p_new_status,
      external_reference = case
        when p_new_status = 'completed' then trim(p_external_reference)
        when nullif(trim(p_external_reference),'') is not null then trim(p_external_reference)
        else external_reference end,
      internal_note = coalesce(nullif(trim(p_note),''), internal_note),
      updated_by = v_actor,
      updated_at = now(),
      processed_by = case
        when p_new_status in ('completed','failed') then v_actor
        when p_new_status = 'processing' then null else processed_by end,
      processed_at = case
        when p_new_status in ('completed','failed') then now()
        when p_new_status = 'processing' then null else processed_at end
  where id = v_refund.id;

  insert into public.admin_audit_logs(
    admin_user_id, actor_user_id, action, target_type, target_id,
    old_values, new_values, reason
  ) values (
    (select au.id from public.admin_users au where au.user_id = v_actor limit 1),
    v_actor, 'refund.status_changed', 'order_refund', v_refund.id,
    jsonb_build_object('status', v_refund.status, 'external_reference', v_refund.external_reference),
    jsonb_build_object('status', p_new_status,
      'external_reference', coalesce(nullif(trim(p_external_reference),''),v_refund.external_reference)),
    nullif(trim(p_note),'')
  );
end;
$function$;

revoke all on function public.update_order_refund_status(uuid, text, text, text) from public, anon;
grant execute on function public.update_order_refund_status(uuid, text, text, text) to authenticated;
