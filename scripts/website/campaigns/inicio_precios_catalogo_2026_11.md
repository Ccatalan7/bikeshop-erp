# Los precios de la portada, leídos del catálogo (2026-11-29)

El dueño preguntó si los precios del sitio «están pintados manualmente» o
vienen de la base, porque no quiere que nadie los cambie a mano en dos
lugares. Todo lo que es bloque de datos los lee del catálogo; los únicos
escritos eran nueve precios en 18 capas de texto y de botón del carrusel de
la portada; quedan ocho en 17 (ver abajo). Este cambio los deja leídos del catálogo con el control «Precio
del catálogo» de cada capa (`{precio}` en sus palabras y `priceProductIds`,
`priceMode`): la regla está en `WebsiteCatalogPrice`
(`packages/vinabike_public_core/lib/modules/website/models/website_catalog_price.dart`)
y el cómo se usa, en `docs/wiki/sitio-web/paginas/editor-del-sitio.md`.

## Qué lee cada capa

`inicio_precios_catalogo_2026_11.map.json` es la lista revisada: la capa, el
precio que tenía escrito, los productos de los que se lee y si es el más
barato de varios (`mode: lowest`).

El segundo enlace de Lo Vásquez (`lovasquez_d_enlace`, «Frenos al día antes
del 7: $4.000») salió de esta lista el mismo día: lo reemplazó «Packs Lo
Vásquez desde {precio}», que ya nace leído del catálogo (M017) y lo escribe
`apply_packs_lo_vasquez_2026_11.sh` (`packs_lo_vasquez_2026_11.md`). Con él
adentro, este guion habría visto la capa cambiada y no habría aplicado
ninguna.

| Diapositiva | Capas | Decía | Se lee de |
|---|---|---|---|
| Bicicletas para niños | `ninos_*_bajada_fuerte` | Desde $139.990. | la más barata de las 11 Royal Baby |
| Bicicletas para niños | `ninos_d_enlace_2`, `ninos_m_enlace` | $149.990 | Freestyle 7 aro 16 rojo |
| Servicios | `servicios_*_precio` | $24.990 | M001 Mantención Básica |
| Servicios | `servicios_*_precio_2` | $40.000 | NNV96 Mantención Semi |
| Servicios | `servicios_*_precio_3` | $70.000 | M002 Mantención Full, frenos mecánicos |
| Servicios | `servicios_*_detalle_3` | … Con frenos hidráulicos, $90.000. | M016 Mantención Full, frenos hidráulicos |
| Horquillas | `horquillas_*_bajada_fuerte` | Desde $511.990. | la más barata de las 23 RockShox |
| Horquillas | `horquillas_d_enlace_2` | $1.084.990 | Lyrik Ultimate RC2 27,5″ |
| Accesorios | `accesorios_*_bajada_fuerte` | desde $4.000. | lo más barato de 7 luces, 6 candados y 2 bombines |

Un «desde» lee una lista escrita a mano de productos, no una categoría: un
producto nuevo más barato no cuenta hasta que alguien lo agrega en el panel.
Lo que dice sigue siendo cierto (es el precio de algo que se vende), y cuando
el más barato se agota pasa solo al siguiente. Las bicicletas de niño y las
horquillas se venden con despacho a pedido: su precio se dice igual, porque
el carrito las acepta. La Judy Silver ($436.990) está en la lista de
horquillas y hoy no cuenta: no se puede comprar.

## Orden, que importa

1. **Publicar el servidor de la tienda** (`services/storefront_html/deploy_cloud_run.sh`).
   Un servidor anterior no conoce `{precio}` y lo escribiría tal cual a cada
   visitante; el guion se niega mientras la tienda en vivo no sea la de este
   código (`x-storefront-source`).
2. Publicar la web y la app, para que el lienzo del editor también lo lea.
   Una app anterior muestra `{precio}` en su lienzo (la vista HTML del editor
   lo muestra bien) y no borra nada al guardar.
3. `apply_inicio_precios_catalogo_2026_11.sh apply`.

```bash
scripts/website/campaigns/apply_inicio_precios_catalogo_2026_11.sh validate
scripts/website/campaigns/apply_inicio_precios_catalogo_2026_11.sh preview /ruta/carrusel.json
scripts/website/campaigns/apply_inicio_precios_catalogo_2026_11.sh apply
scripts/website/campaigns/apply_inicio_precios_catalogo_2026_11.sh rollback
```

Es un parche por capa, no un reemplazo del bloque: lo demás que haya
cambiado en el carrusel queda como está. Una capa que ya no tiene el precio
que este archivo espera (alguien la reescribió) se nombra y no se cambia
ninguna. La escritura toma el candado de la página que usa el editor y sólo
ocurre si el bloque sigue igual a como se leyó.

## Comprobado antes de publicar (2026-11-29, sin escribir)

`preview` deja el carrusel como quedaría; dibujado por el servidor nuevo con
los datos reales de producción, la portada sale **idéntica byte a byte** a la
de hoy: los nueve precios escritos coincidían ese día con el catálogo, y el
cambio no mueve nada a la vista.

## Lo que queda escrito a mano

Los precios dibujados dentro de una imagen (la tercera del carrusel de la
guía de Lo Vásquez dice $4.000) y cualquier texto de un bloque que no sea una
capa de lienzo o de diapositiva.
