-- La página de contacto es una página del editor.
--
-- La tienda dibujaba /contacto con un código propio y sus textos fijos. Ahora
-- la dibujan el título de la página y sus bloques, como cualquier otra: donde
-- la página existe y no tiene bloques, recibe el bloque de contacto que ya se
-- veía (formulario, datos, horario, WhatsApp y redes).

-- El bloque de contacto gana horario, WhatsApp y redes, que parten
-- encendidos. Los que ya estaban guardados no los mostraban: quedan apagados.
update public.website_blocks
set block_data = jsonb_build_object(
      'showHours', false,
      'showWhatsapp', false,
      'showSocial', false
    ) || block_data,
    updated_at = now()
where block_type = 'contact'
  and not block_data ?| array['showHours', 'showWhatsapp', 'showSocial'];

-- «Nosotros» de Viñabike decía a mano un horario que no es el suyo (11:00 a
-- 19:30). Ahora muestra el de la tienda, que se edita en un solo lugar.
update public.website_blocks
set block_data = block_data || jsonb_build_object(
      'subtitle', 'Estamos ubicados en Álvarez 32, Local 17, Viña del Mar.',
      'showHours', true
    ),
    updated_at = now()
where id = 'd9fb7e4c-1bcc-4804-b087-f03d1cc7570d'
  and tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
  and block_data ->> 'subtitle' like '%11:00 a 19:30%';

insert into public.website_blocks (
  tenant_id, page_id, block_type, block_data, is_visible, order_index
)
select
  page.tenant_id,
  page.id,
  'contact',
  jsonb_build_object(
    'schemaVersion', 1,
    'title', '',
    'subtitle', '',
    'contentWidth', 1150,
    'surfaceStyle', jsonb_build_object('paddingTop', 16)
  ),
  true,
  0
from public.website_pages as page
where page.slug = 'contacto'
  and not exists (
    select 1
    from public.website_blocks as block
    where block.page_id = page.id
  );
