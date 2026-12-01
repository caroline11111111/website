-- Bind refund evidence objects to their refund records and verify uploaded metadata.
create or replace function app_private.refund_evidence_path_is_valid(p_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_folder text;
begin
  if p_name is null
     or p_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png|webp)$' then
    return false;
  end if;

  v_folder := (storage.foldername(p_name))[1];
  return exists (
    select 1
    from public.order_refunds r
    where r.id::text = v_folder
  );
end;
$$;

revoke all on function app_private.refund_evidence_path_is_valid(text) from public, anon;
grant execute on function app_private.refund_evidence_path_is_valid(text) to authenticated;

create or replace function app_private.validate_order_refund_attachment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_metadata jsonb;
  v_mime text;
  v_size bigint;
  v_extension text;
begin
  if new.refund_id is null
     or not app_private.refund_evidence_path_is_valid(new.storage_path)
     or (storage.foldername(new.storage_path))[1] is distinct from new.refund_id::text then
    raise exception 'Refund evidence path must belong to the referenced refund record';
  end if;

  if new.mime_type not in ('image/jpeg', 'image/png', 'image/webp') then
    raise exception 'Unsupported refund evidence MIME type';
  end if;

  select o.metadata
    into v_metadata
  from storage.objects o
  where o.bucket_id = 'refund-evidence'
    and o.name = new.storage_path;

  if not found then
    raise exception 'Refund evidence object does not exist in Storage';
  end if;

  v_mime := v_metadata ->> 'mimetype';
  v_size := nullif(coalesce(v_metadata ->> 'size', v_metadata ->> 'contentLength'), '')::bigint;
  v_extension := lower(split_part(new.storage_path, '.', 2));

  if v_mime is distinct from new.mime_type then
    raise exception 'Refund evidence MIME type does not match Storage metadata';
  end if;

  if v_size is null or v_size < 1 or v_size > 5242880 then
    raise exception 'Refund evidence file size is missing or exceeds 5 MB';
  end if;

  if (new.mime_type = 'image/jpeg' and v_extension <> 'jpg')
     or (new.mime_type = 'image/png' and v_extension <> 'png')
     or (new.mime_type = 'image/webp' and v_extension <> 'webp') then
    raise exception 'Refund evidence file extension does not match its MIME type';
  end if;

  return new;
end;
$$;

revoke all on function app_private.validate_order_refund_attachment() from public, anon, authenticated;

drop trigger if exists validate_order_refund_attachment on public.order_refund_attachments;
create trigger validate_order_refund_attachment
before insert or update on public.order_refund_attachments
for each row execute function app_private.validate_order_refund_attachment();

drop policy if exists admins_upload_refund_evidence on storage.objects;
create policy admins_upload_refund_evidence
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'refund-evidence'
  and app_private.has_permission('refunds.manage')
  and app_private.refund_evidence_path_is_valid(name)
);
