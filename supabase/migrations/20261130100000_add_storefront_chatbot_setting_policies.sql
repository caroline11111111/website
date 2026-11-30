-- Public can read only the storefront chatbot configuration.
-- Editors may manage this single setting when they have content.manage or settings.manage.
create policy site_settings_anon_chatbot_read
on public.site_settings for select to anon
using (setting_key = 'storefront_chatbot_settings');

create policy site_settings_authenticated_chatbot_read
on public.site_settings for select to authenticated
using (setting_key = 'storefront_chatbot_settings');

create policy site_settings_chatbot_insert
on public.site_settings for insert to authenticated
with check (
  setting_key = 'storefront_chatbot_settings'
  and (app_private.has_permission('content.manage') or app_private.has_permission('settings.manage'))
);

create policy site_settings_chatbot_update
on public.site_settings for update to authenticated
using (
  setting_key = 'storefront_chatbot_settings'
  and (app_private.has_permission('content.manage') or app_private.has_permission('settings.manage'))
)
with check (
  setting_key = 'storefront_chatbot_settings'
  and (app_private.has_permission('content.manage') or app_private.has_permission('settings.manage'))
);
