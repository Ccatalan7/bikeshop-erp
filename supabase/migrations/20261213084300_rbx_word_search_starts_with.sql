-- El buscador por palabra de RBX sólo encuentra el comienzo del nombre
-- (R-81, 2026-12-13).
--
-- La primera vez que la app entró sola al portal con la clave guardada, el
-- asistente contestó «la página no se pudo leer». La sesión estaba bien: lo
-- que falló fue buscar como en una tienda. Medido ese día dentro de la sesión
-- del taller, palabra por palabra:
--
--   · «camara», «cadena», «eje», «pastilla freno», «camara 29» traen filas;
--   · «shimano» y «sellado», que sólo aparecen en medio del nombre, y una
--     palabra inventada traen la misma página: «No se puede mostrar la
--     página. Error interno en el servidor.» El buscador calza sólo nombres
--     que EMPIEZAN con lo escrito, y su «no hay» ya no es el aviso de agosto
--     sino esa página de error;
--   · «pastillas», «cámara 29» y «piñon» no traen nada; «pastilla»,
--     «camara 29» y «pinon» sí: ni plural ni tildes ni eñes;
--   · la página trae 10 filas fijas (`tamanopagina` no se respeta) y
--     `paginaabsoluta` las recorre;
--   · la dirección acepta frases mucho más largas que las 15 letras de la
--     casilla: se probó con 48.
--
-- Eso es un dato del portal y va en su sonda, donde el lector lo ejecuta sin
-- preguntar de qué proveedor es. Va en una llave aparte (`word_search`) y no
-- en `no_result_phrases`: esa lista también la lee la enumeración del
-- catálogo, y ahí una página de error NO es el fin de un nodo.
--
-- Cambiar el adaptador invalida el caché de taxonomía del proveedor
-- (`supplier_portal_probes_guard_catalog_cache`): la próxima necesidad lo
-- vuelve a descubrir. Es el comportamiento diseñado.

begin;

update public.supplier_portal_probes probe
set need_search_adapter = jsonb_set(
      probe.need_search_adapter,
      '{word_search}',
      jsonb_build_object(
        'match', 'prefix',
        'empty_phrases', jsonb_build_array('Error interno en el servidor'),
        'page_parameter', 'paginaabsoluta',
        'page_size', 10,
        'max_term_length', 48,
        -- Una palabra que siempre trae filas: separa «nada empieza así» de
        -- «el portal está fallando», que se ven igual.
        'control_term', 'camara'
      ),
      true
    ),
    notes = case
      when coalesce(probe.notes, '') like '%medido el 2026-12-13%' then probe.notes
      else btrim(coalesce(probe.notes, '') || ' Buscador por palabra (medido el '
        || '2026-12-13): sólo encuentra nombres que EMPIEZAN con lo escrito, '
        || 'sin plural, tildes ni eñes; cuando nada empieza así muestra «Error '
        || 'interno en el servidor»; páginas de 10 filas (paginaabsoluta).')
    end,
    updated_at = now()
from public.suppliers supplier
where supplier.id = probe.supplier_id
  and supplier.tenant_id = probe.tenant_id
  and supplier.name = 'RBX'
  and probe.need_search_adapter is not null
  and probe.need_search_url_template like 'http://www.rburgos.cl/%';

commit;
