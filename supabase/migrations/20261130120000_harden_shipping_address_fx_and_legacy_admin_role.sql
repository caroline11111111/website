-- Security maintenance: validate shipping-address payloads, avoid fabricated FX rates,
-- and protect the Owner identity from the legacy role-management RPC.
-- Forward-only migration. Review and apply separately; this file is not applied here.

ALTER TABLE public.orders
  ADD CONSTRAINT orders_shipping_address_complete_check
  CHECK (
    shipping_address IS NOT NULL
    AND jsonb_typeof(shipping_address) = 'object'
    AND jsonb_typeof(shipping_address->'address_line_1') = 'string'
    AND nullif(btrim(shipping_address->>'address_line_1'), '') IS NOT NULL
    AND jsonb_typeof(shipping_address->'city') = 'string'
    AND nullif(btrim(shipping_address->>'city'), '') IS NOT NULL
    AND jsonb_typeof(shipping_address->'country_code') = 'string'
    AND upper(btrim(shipping_address->>'country_code')) ~ '^[A-Z]{2}$'
    AND (
      upper(btrim(shipping_address->>'country_code')) <> 'MY'
      OR (
        jsonb_typeof(shipping_address->'region_code') = 'string'
        AND nullif(btrim(shipping_address->>'region_code'), '') IS NOT NULL
      )
    )
  ) NOT VALID;

ALTER TABLE public.orders
  VALIDATE CONSTRAINT orders_shipping_address_complete_check;

ALTER TABLE public.order_shipping_change_requests
  ADD CONSTRAINT order_shipping_change_requested_address_complete_check
  CHECK (
    requested_shipping_address IS NOT NULL
    AND jsonb_typeof(requested_shipping_address) = 'object'
    AND jsonb_typeof(requested_shipping_address->'address_line_1') = 'string'
    AND nullif(btrim(requested_shipping_address->>'address_line_1'), '') IS NOT NULL
    AND jsonb_typeof(requested_shipping_address->'city') = 'string'
    AND nullif(btrim(requested_shipping_address->>'city'), '') IS NOT NULL
    AND jsonb_typeof(requested_shipping_address->'country_code') = 'string'
    AND upper(btrim(requested_shipping_address->>'country_code')) ~ '^[A-Z]{2}$'
    AND (
      upper(btrim(requested_shipping_address->>'country_code')) <> 'MY'
      OR (
        jsonb_typeof(requested_shipping_address->'region_code') = 'string'
        AND nullif(btrim(requested_shipping_address->>'region_code'), '') IS NOT NULL
      )
    )
  ) NOT VALID;

ALTER TABLE public.order_shipping_change_requests
  VALIDATE CONSTRAINT order_shipping_change_requested_address_complete_check;

CREATE OR REPLACE FUNCTION public.request_shipping_address_change(
  p_order_id uuid,
  p_recipient_name text,
  p_recipient_phone text,
  p_address jsonb,
  p_reason text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_order public.orders%rowtype;
  v_id uuid;
  v_country_code text;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT *
  INTO v_order
  FROM public.orders
  WHERE id = p_order_id
    AND user_id = v_user
  FOR UPDATE;

  IF NOT FOUND OR v_order.order_status <> 'pending' THEN
    RAISE EXCEPTION 'Only pending orders can request address changes';
  END IF;

  IF nullif(btrim(p_recipient_name), '') IS NULL
     OR nullif(btrim(p_recipient_phone), '') IS NULL THEN
    RAISE EXCEPTION 'Complete recipient and address details are required';
  END IF;

  IF p_address IS NULL OR jsonb_typeof(p_address) <> 'object' THEN
    RAISE EXCEPTION 'A complete shipping address is required';
  END IF;

  IF jsonb_typeof(p_address->'address_line_1') <> 'string'
     OR nullif(btrim(p_address->>'address_line_1'), '') IS NULL
     OR jsonb_typeof(p_address->'city') <> 'string'
     OR nullif(btrim(p_address->>'city'), '') IS NULL
     OR jsonb_typeof(p_address->'country_code') <> 'string' THEN
    RAISE EXCEPTION 'Address line 1, city, and country are required';
  END IF;

  v_country_code := upper(btrim(p_address->>'country_code'));
  IF v_country_code !~ '^[A-Z]{2}$' THEN
    RAISE EXCEPTION 'Country code must be a two-letter ISO code';
  END IF;

  IF v_country_code = 'MY'
     AND (
       jsonb_typeof(p_address->'region_code') <> 'string'
       OR nullif(btrim(p_address->>'region_code'), '') IS NULL
     ) THEN
    RAISE EXCEPTION 'State or region is required for Malaysian addresses';
  END IF;

  INSERT INTO public.order_shipping_change_requests(
    order_id,
    user_id,
    original_recipient_name,
    original_recipient_phone,
    original_shipping_address,
    requested_recipient_name,
    requested_recipient_phone,
    requested_shipping_address,
    customer_reason
  )
  VALUES (
    v_order.id,
    v_user,
    v_order.recipient_name,
    v_order.recipient_phone,
    v_order.shipping_address,
    btrim(p_recipient_name),
    btrim(p_recipient_phone),
    p_address,
    p_reason
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_shipping_rate_currency_prices()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  c record;
BEGIN
  FOR c IN
    SELECT
      sc.code,
      sc.is_active,
      er.rate,
      er.is_configured
    FROM public.store_currencies sc
    LEFT JOIN public.currency_exchange_rates er
      ON er.currency_code = sc.code
    WHERE sc.is_active
  LOOP
    IF c.code = 'MYR' OR (c.is_configured IS TRUE AND c.rate > 0) THEN
      INSERT INTO public.shipping_rate_currency_prices(
        shipping_rate_id,
        currency_code,
        base_fee,
        additional_fee,
        flat_fee,
        volume_fee_per_litre,
        per_item_fee,
        updated_at,
        updated_by
      )
      SELECT
        NEW.id,
        c.code,
        CASE WHEN c.code = 'MYR' THEN NEW.base_fee_myr ELSE NEW.base_fee_myr * c.rate END,
        CASE WHEN c.code = 'MYR' THEN NEW.additional_fee_myr ELSE NEW.additional_fee_myr * c.rate END,
        CASE WHEN c.code = 'MYR' THEN NEW.flat_fee_myr ELSE NEW.flat_fee_myr * c.rate END,
        CASE WHEN c.code = 'MYR' THEN NEW.volume_fee_per_litre_myr ELSE NEW.volume_fee_per_litre_myr * c.rate END,
        CASE WHEN c.code = 'MYR' THEN NEW.per_item_fee_myr ELSE NEW.per_item_fee_myr * c.rate END,
        now(),
        auth.uid()
      ON CONFLICT (shipping_rate_id, currency_code) DO UPDATE SET
        base_fee = EXCLUDED.base_fee,
        additional_fee = EXCLUDED.additional_fee,
        flat_fee = EXCLUDED.flat_fee,
        volume_fee_per_litre = EXCLUDED.volume_fee_per_litre,
        per_item_fee = EXCLUDED.per_item_fee,
        updated_at = now(),
        updated_by = auth.uid();
    ELSE
      -- Do not retain an old price when its FX rate has become unconfigured.
      DELETE FROM public.shipping_rate_currency_prices
      WHERE shipping_rate_id = NEW.id
        AND currency_code = c.code;
    END IF;
  END LOOP;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_admin_role(
  p_target_user_id uuid,
  p_role_name text,
  p_assign boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_target_id uuid;
  v_role public.roles%rowtype;
  v_owner_id uuid;
BEGIN
  IF v_actor IS NULL OR NOT app_private.has_permission('admins.manage') THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  IF p_target_user_id IS NULL OR p_role_name IS NULL OR p_assign IS NULL THEN
    RAISE EXCEPTION 'Target user, role, and assignment action are required';
  END IF;

  SELECT *
  INTO v_role
  FROM public.roles
  WHERE name = p_role_name;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Role not found';
  END IF;

  SELECT user_id
  INTO v_owner_id
  FROM app_private.owner_principal
  WHERE singleton = true;

  -- The Owner identity and Owner role are established through the dedicated
  -- Owner bootstrap/recovery flow, never through this legacy admin RPC.
  IF p_target_user_id = v_owner_id THEN
    RAISE EXCEPTION 'The Owner account is protected from routine role changes';
  END IF;

  IF v_role.name = 'Owner' THEN
    RAISE EXCEPTION 'The Owner role cannot be assigned or revoked through this RPC';
  END IF;

  SELECT id
  INTO v_target_id
  FROM public.admin_users
  WHERE user_id = p_target_user_id
  FOR UPDATE;

  IF v_target_id IS NULL THEN
    IF NOT p_assign THEN
      RAISE EXCEPTION 'Admin user not found';
    END IF;

    INSERT INTO public.admin_users(user_id, is_active)
    VALUES (p_target_user_id, true)
    RETURNING id INTO v_target_id;
  END IF;

  IF p_assign THEN
    INSERT INTO public.admin_user_roles(admin_user_id, role_id, assigned_by)
    VALUES (v_target_id, v_role.id, v_actor)
    ON CONFLICT DO NOTHING;
  ELSE
    DELETE FROM public.admin_user_roles
    WHERE admin_user_id = v_target_id
      AND role_id = v_role.id;
  END IF;

  INSERT INTO public.admin_audit_logs(
    admin_user_id,
    actor_user_id,
    action,
    target_type,
    target_id,
    new_values
  )
  SELECT
    au.id,
    v_actor,
    CASE WHEN p_assign THEN 'admin.role.assign' ELSE 'admin.role.revoke' END,
    'admin_user',
    v_target_id,
    jsonb_build_object('role', p_role_name)
  FROM public.admin_users au
  WHERE au.user_id = v_actor;
END;
$function$;
