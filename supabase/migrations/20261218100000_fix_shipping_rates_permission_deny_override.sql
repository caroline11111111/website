CREATE OR REPLACE FUNCTION app_private.can_manage_shipping_rates()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT app_private.has_permission('shipping_rates.manage');
$$;

REVOKE ALL ON FUNCTION app_private.can_manage_shipping_rates() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION app_private.can_manage_shipping_rates() TO authenticated;
