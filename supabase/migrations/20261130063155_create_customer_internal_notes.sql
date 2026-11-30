create table if not exists public.customer_internal_notes (
  customer_id uuid primary key references auth.users(id) on delete cascade,
  note text not null default '',
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.customer_internal_notes is 'Private staff-only notes attached to customer accounts; never exposed to storefront users.';

alter table public.customer_internal_notes enable row level security;

revoke all on table public.customer_internal_notes from anon;
revoke all on table public.customer_internal_notes from authenticated;
grant select, insert, update on table public.customer_internal_notes to authenticated;

create policy customer_internal_notes_staff_select
  on public.customer_internal_notes for select to authenticated
  using (app_private.has_permission('customers.view'));

create policy customer_internal_notes_staff_insert
  on public.customer_internal_notes for insert to authenticated
  with check (app_private.has_permission('customers.view'));

create policy customer_internal_notes_staff_update
  on public.customer_internal_notes for update to authenticated
  using (app_private.has_permission('customers.view'))
  with check (app_private.has_permission('customers.view'));
