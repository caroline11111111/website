-- Prevent direct edits to product archival metadata.
-- Archiving and restoration must go through the audited, permission-checked RPCs:
-- public.archive_product(...) and public.restore_product(...).

REVOKE UPDATE (
  is_archived,
  archived_at,
  archived_by,
  archive_reason
) ON TABLE public.products FROM authenticated;
