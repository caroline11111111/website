-- Allow storefront visitors to read only the published FAQ chatbot configuration.
-- This does not grant access to any other site_settings rows or write operations.
create policy site_settings_anon_chatbot_config_read
on public.site_settings
for select
to anon
using (setting_key = 'storefront_chatbot_settings');
