-- El buscador de RBX espera lo buscado en Windows-1252 (R-81, 2026-12-13).
--
-- Después de 20261213084300, «piñón 8v» contestó «no tiene» con el catálogo
-- lleno de piñones de 8 velocidades. Medido dentro de la sesión del taller:
--
--   · «pi%F1on 8» (la eñe en Latin-1) trae «PIÑON 8 VEL. 13 AL 21 INDEX» y
--     «PIÑON 8 VEL. 13 AL 28 INDEX»;
--   · «pi%C3%B1on 8» (la misma eñe en UTF-8, como la manda cualquier
--     navegador moderno fuera de un formulario de esa página) trae la página
--     de error: el portal es Windows-1252 y lee los dos bytes como «Ã±»;
--   · «c%E1mara 29» no trae nada y «camara 29» sí: los nombres no llevan
--     tildes, pero sí eñes;
--   · el mismo catálogo tiene «PIÑON 8 VEL.» y «PINON 6 VEL.», escritos por
--     personas distintas: se busca primero con eñe y después sin ella.
--
-- Va como dato de la sonda (`word_search.term_encoding`), en una migración
-- aparte porque la anterior ya quedó sellada en producción.

begin;

update public.supplier_portal_probes probe
set need_search_adapter = jsonb_set(
      probe.need_search_adapter,
      '{word_search,term_encoding}',
      to_jsonb('latin1'::text),
      true
    ),
    updated_at = now()
from public.suppliers supplier
where supplier.id = probe.supplier_id
  and supplier.tenant_id = probe.tenant_id
  and supplier.name = 'RBX'
  and probe.need_search_adapter #>> '{word_search,match}' = 'prefix'
  and probe.need_search_url_template like 'http://www.rburgos.cl/%';

commit;
