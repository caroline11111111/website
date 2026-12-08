-- Bind each checkout idempotency key to the exact request payload.
alter table public.order_submission_requests
  add column if not exists request_fingerprint text;

alter function public.submit_order_confirmed_currency(
  uuid[], text, text, jsonb, text, text, text, bigint, text, numeric, numeric, uuid
) rename to submit_order_confirmed_currency_internal;

revoke all on function public.submit_order_confirmed_currency_internal(
  uuid[], text, text, jsonb, text, text, text, bigint, text, numeric, numeric, uuid
) from public, anon, authenticated;

create or replace function public.submit_order_confirmed_currency(
  p_cart_item_ids uuid[],
  p_recipient_name text,
  p_recipient_phone text,
  p_shipping_address jsonb,
  p_payment_proof_path text,
  p_original_filename text,
  p_mime_type text,
  p_file_size bigint,
  p_currency_code text,
  p_expected_subtotal numeric,
  p_expected_shipping_fee numeric,
  p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_user uuid := auth.uid();
  v_fingerprint text;
  v_request public.order_submission_requests%rowtype;
  v_result jsonb;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;
  if p_idempotency_key is null then
    raise exception 'Idempotency key is required';
  end if;

  -- jsonb gives deterministic object-key ordering; sort selected cart IDs
  -- because their order does not change the checkout selection.
  v_fingerprint := md5(jsonb_build_object(
    'cart_item_ids', (select coalesce(jsonb_agg(x.id order by x.id), '[]'::jsonb)
                      from unnest(p_cart_item_ids) as x(id)),
    'recipient_name', trim(coalesce(p_recipient_name, '')),
    'recipient_phone', trim(coalesce(p_recipient_phone, '')),
    'shipping_address', p_shipping_address,
    'payment_proof_path', p_payment_proof_path,
    'original_filename', p_original_filename,
    'mime_type', p_mime_type,
    'file_size', p_file_size,
    'currency_code', upper(trim(coalesce(p_currency_code, ''))),
    'expected_subtotal', p_expected_subtotal,
    'expected_shipping_fee', p_expected_shipping_fee
  )::text);

  insert into public.order_submission_requests(
    user_id, idempotency_key, request_status, request_fingerprint
  )
  values (v_user, p_idempotency_key, 'processing', v_fingerprint)
  on conflict (user_id, idempotency_key) do nothing;

  select * into v_request
  from public.order_submission_requests
  where user_id = v_user and idempotency_key = p_idempotency_key
  for update;

  if v_request.request_fingerprint is null then
    raise exception 'This idempotency key predates request verification. Please start checkout again.';
  end if;

  if v_request.request_fingerprint is distinct from v_fingerprint then
    raise exception 'Idempotency key was already used with different checkout details. Please start checkout again.';
  end if;

  if v_request.request_status = 'completed' and v_request.order_id is not null then
    return jsonb_build_object(
      'order_id', v_request.order_id,
      'status', 'completed',
      'idempotent_replay', true
    );
  end if;

  v_result := public.submit_order_confirmed_currency_internal(
    p_cart_item_ids,
    p_recipient_name,
    p_recipient_phone,
    p_shipping_address,
    p_payment_proof_path,
    p_original_filename,
    p_mime_type,
    p_file_size,
    p_currency_code,
    p_expected_subtotal,
    p_expected_shipping_fee,
    p_idempotency_key
  );

  return v_result;
end;
$function$;

revoke all on function public.submit_order_confirmed_currency(
  uuid[], text, text, jsonb, text, text, text, bigint, text, numeric, numeric, uuid
) from public, anon;
grant execute on function public.submit_order_confirmed_currency(
  uuid[], text, text, jsonb, text, text, text, bigint, text, numeric, numeric, uuid
) to authenticated;
