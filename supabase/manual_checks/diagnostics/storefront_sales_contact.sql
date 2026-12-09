-- The public store's contact addresses, as 20260718250000_sync_storefront_sales_contact.sql
-- left them. Read-only; every row should say ok = true:
--   bash scripts/db/query.sh production --file supabase/manual_checks/diagnostics/storefront_sales_contact.sql
--
-- It was a pgTAP suite in supabase/tests until 2026-12-07 (R-34), but it
-- reads Viñabike's own settings and pages, which no copy without data has: it
-- was red in every copy and guarded nothing. These are the owner's settings,
-- editable in the site editor; a later edit there is not a defect.
with settings as (
  select key, value
    from public.website_settings
   where tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
     and key in ('contact_email', 'seo_email', 'payment_transfer_contact_email')
), returns_page as (
  select block.block_data::text as data
    from public.website_pages page
    join public.website_blocks block on block.page_id = page.id
   where page.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
     and page.slug = 'devoluciones'
)
select check_name, ok
  from (values
    ('general public contact uses the domain mailbox',
     (select value from settings where key = 'contact_email')
       is not distinct from 'contacto@vinabike.cl'),
    ('structured public contact uses the domain mailbox',
     (select value from settings where key = 'seo_email')
       is not distinct from 'contacto@vinabike.cl'),
    ('bank transfer instructions use the sales mailbox',
     (select value from settings where key = 'payment_transfer_contact_email')
       is not distinct from 'ventas@vinabike.cl'),
    ('returns policy directs customers to the sales mailbox',
     exists (select 1 from returns_page where data like '%ventas@vinabike.cl%')),
    ('returns policy has no stale general-contact address',
     not exists (select 1 from returns_page where data like '%contacto@vinabike.cl%')),
    ('public commerce settings no longer expose the legacy Gmail address',
     not exists (select 1 from settings where lower(coalesce(value, '')) = 'vinabikechile@gmail.com'))
  ) as checks(check_name, ok);
