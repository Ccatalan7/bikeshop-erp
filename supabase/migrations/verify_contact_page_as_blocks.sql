-- Read-back for 20261211073012_contact_page_as_blocks.sql.

-- Toda página de contacto publicada tiene su bloque de contacto a la vista.
select 1 / (count(*) = 0)::integer as every_contact_page_shows_contact
from public.website_pages as page
where page.slug = 'contacto'
  and page.is_published
  and not exists (
    select 1
    from public.website_blocks as block
    where block.page_id = page.id
      and block.block_type = 'contact'
      and block.is_visible
  );

-- Los bloques de contacto de otras páginas dicen qué muestran.
select 1 / (count(*) = 0)::integer as saved_contact_blocks_say_what_they_show
from public.website_blocks as block
join public.website_pages as page on page.id = block.page_id
where block.block_type = 'contact'
  and page.slug <> 'contacto'
  and not block.block_data ?& array['showHours', 'showWhatsapp', 'showSocial'];

-- «Nosotros» ya no dice a mano un horario: muestra el de la tienda.
select 1 / count(*)::integer as about_page_shows_the_store_hours
from public.website_blocks
where id = 'd9fb7e4c-1bcc-4804-b087-f03d1cc7570d'
  and tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
  and block_data -> 'showHours' = 'true'::jsonb
  and block_data ->> 'subtitle' not like '%11:00%';
