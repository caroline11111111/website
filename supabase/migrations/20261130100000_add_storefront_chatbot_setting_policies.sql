-- Expose only the storefront chatbot configuration publicly.
-- Admins with content.manage may edit this one setting; all other site settings
-- remain governed by the existing settings.manage permission.
drop policy if exists site_settings_anon_storefront_read on public.site_settings;
create policy site_settings_anon_storefront_read
on public.site_settings for select to anon
using (setting_key = any (array[
 'website_colour_theme','whatsapp_support_phone','storefront_currency_settings',
 'storefront_default_currency','storefront_favicon','admin_favicon','storefront_chatbot_settings'
]));

drop policy if exists site_settings_authenticated_read on public.site_settings;
create policy site_settings_authenticated_read
on public.site_settings for select to authenticated
using (
 setting_key = any (array[
  'website_colour_theme','whatsapp_support_phone','storefront_currency_settings',
  'storefront_default_currency','storefront_favicon','admin_favicon',
  'storefront_homepage_section_content','product_card_design','storefront_chatbot_settings'
 ])
 or app_private.has_permission('settings.manage')
);

drop policy if exists settings_insert_authorized on public.site_settings;
create policy settings_insert_authorized
on public.site_settings for insert to authenticated
with check (
 app_private.has_permission('settings.manage')
 or (setting_key='storefront_chatbot_settings' and app_private.has_permission('content.manage'))
);

drop policy if exists settings_update_authorized on public.site_settings;
create policy settings_update_authorized
on public.site_settings for update to authenticated
using (
 app_private.has_permission('settings.manage')
 or (setting_key='storefront_chatbot_settings' and app_private.has_permission('content.manage'))
)
with check (
 app_private.has_permission('settings.manage')
 or (setting_key='storefront_chatbot_settings' and app_private.has_permission('content.manage'))
);
