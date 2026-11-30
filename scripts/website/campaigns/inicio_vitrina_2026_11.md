# La vitrina del inicio (2026-11-30)

El dueño pidió darle vida al bloque «Productos Destacados» del inicio:

- que se mueva y muestre cosas distintas en cada visita;
- que promocione lo más visto y lo más nuevo, con un ponderado de eso;
- quizás una fila de bicicletas;
- tarjetas más modernas, con referencias de marcas grandes.

La propuesta se armó en el lienzo de Claude Design «Vitrina del inicio»
(`GHfZV36KkiSijeGMBYX532`), con capturas reales del inicio y la lista real de
«Lo más visto» en Chile.

## Qué cambia en el bloque

`inicio_vitrina_2026_11.plan.json` es la lista revisada. Tiene cada clave del
bloque `5bb0b0de…` de la página `inicio`: cómo estaba (`before`) y cómo la
pide el lienzo (`after`).

| Control del panel | Antes | Después |
|---|---|---|
| Título | Productos Destacados | Para tu próxima salida |
| Subtítulo | Descubre nuestras mejores ofertas | (vacío) |
| Diseño de productos | Cuadrícula | Carrusel |
| Varias listas en pestañas | no | Lo más visto · Recién llegados · Bicicletas (lo más visto de la categoría y sus hijas) |
| Mezclar en cada visita | no | sí |
| Avanzar solo | no | sí |
| De borde a borde (sin márgenes) | no | sí |
| Mostrar marca | no | sí |
| Máximo de productos | 6 | 12 |

- **«Lo más visto»** muestra 12 de los 24 mejores, sorteados en el navegador
  con peso. «Recién llegados» va siempre en orden de llegada.
- **«De borde a borde»** deja la fila llegar al borde de la ventana, como en
  el lienzo. Sin él, el margen de la página (`--w-cp`, 24 px) la corta antes,
  también en el teléfono.

## Orden, que importa

1. **Publicar el servidor de la tienda** (`services/storefront_html/deploy_cloud_run.sh`).
   Un servidor anterior no conoce las pestañas ni la vitrina. Dibujaría
   «Destacados» bajo el título nuevo. El guion se niega mientras la tienda en
   vivo no sea la de este código (`x-storefront-source`).
2. Publicar la web y la app, para que el editor tenga los controles nuevos.
   Una app anterior no muestra las pestañas y no borra nada al guardar.
3. `apply_inicio_vitrina_2026_11.sh apply`.

```bash
scripts/website/campaigns/apply_inicio_vitrina_2026_11.sh validate
scripts/website/campaigns/apply_inicio_vitrina_2026_11.sh preview /ruta/bloque.json
scripts/website/campaigns/apply_inicio_vitrina_2026_11.sh apply
scripts/website/campaigns/apply_inicio_vitrina_2026_11.sh rollback
```

- **Es un parche por clave, no un reemplazo del bloque.** Si alguien cambió
  una clave en el editor desde que se leyó (`OTRO`), la nombra y no escribe
  ninguna.
- **La escritura toma el candado de la página que usa el editor** y comprueba
  el md5 del bloque dentro de su transacción.
- **`rollback` lo deja como estaba el 2026-11-30**, quitando las claves que
  no existían.

## Comprobado antes de publicar (2026-11-30, sin escribir)

`preview` deja el bloque como quedaría. Lo dibujó el servidor nuevo
(`tool/_vista_previa_inicio.dart`, local) con los bloques y los datos reales
de producción.

- **Escritorio:** el título y las tres pestañas; la pausa y las flechas; la
  fila desde la columna de 1.200 px hasta el borde derecho.
- **Teléfono:** márgenes de 16 px; «Ver todos» a la izquierda y la pausa a la
  derecha; la tarjeta siguiente asomando en el borde.

Dos defectos salieron sólo al dibujarlo con datos reales y se arreglaron
antes:

1. **La pestaña «Bicicletas» desaparecía.**
   - Las Royal Baby se venden a pedido, con stock 0.
   - La regla del sitio «sólo disponibles» del inicio las sacaba, mientras el
     catálogo las lista y el carrito las vende.
   - Ahora `PublicProductVisibilityPolicy.allowsProduct(soldOnOrder:)` las
     deja pasar cuando el carrito las vende con plazo.
2. **La vitrina daba por vendible todo lo «Se vende a pedido».**
   - El carrito sólo vende así lo que el proveedor tiene hoy; el resto lo
     cotiza.
   - Eran 17 de 165 ese día: una Freestyle 7 amarilla, horquillas RockShox,
     cadenas SRAM y guantes Leatt.
   - `20261130240000` pregunta la misma regla del carrito
     (`product_on_order_offer_internal_v1`).

## Lo que muestra la lista, que es dato y no diseño

Lo que encontré ese día y espera la palabra del dueño:

- «Lo más visto» en Chile son repuestos baratos (la cámara Maxxis 29
  encabeza). Esa es la lista real, y la pestaña «Bicicletas» la equilibra.
- Con «Mostrar marca» se leen las marcas mal puestas del catálogo: «China»,
  «Taiwan», «Genérico» y «Aliexpress».
