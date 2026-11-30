# «Packs Lo Vásquez»: la página y lo que lleva a ella (2026-11-29)

El dueño aprobó tres packs para la noche del 7 al 8 de diciembre en el
bosquejo del lienzo «Vinabike.cl con vida» (versión 97) y pidió: «publica la
pagina de packs, has que todos los lugares necesarios queden apuntando a
ella, pero no publiques historia de instagram de eso». No hay historia.

| Pack | Servicio del catálogo | Precio | Por separado |
|---|---|---|---|
| 1 · Puesta a punto (sólo servicio) | M017 | $14.990 | presión, frenos ×2, cambios ×2, lubricación y aprietes |
| 2 · Noche segura | M018 | $27.990 | lo anterior + luz delantera AE0322 + luz trasera AE0253 |
| 3 · Completo | M019 | desde $37.990 | lo anterior + cámara + bombín 180GP46L |

La regulación de frenos (M003) y la de cambios (M004) se cobran por freno y
por cambio: el pack cuenta dos de cada una (`priceQuantities`). Ningún precio
está escrito: cada uno es `{precio}` leído del catálogo, el del pack de su
servicio y el «Por separado» de la suma de lo que trae; si alguien cambia un
precio en el ERP, la página cambia sola. La cámara del «por separado desde»
es la 23209 (10TEN 26 × 1.95/2.20, $3.990): la 23211 ($3.800) es más barata
pero no tiene foto, la tienda no la muestra y su precio no se puede decir
ahí. Por eso el pack 3 dice «por separado desde $48.990» y no los $48.800 del
bosquejo.

## Qué escribe

Todo es dato del editor, que una persona reabre y cambia sin agentes:

- **Los tres packs** (`packs_lo_vasquez_2026_11.items.sql`, modo `items`):
  servicios copiados de M001 (categoría, impuesto, imagen, publicación) con
  su nombre, sus palabras para el cliente y su precio; M019 con «Desde» en la
  tienda (`website_price_mode = from`). La descripción interna dice qué
  incluye cada uno: las luces, la cámara y el bombín no descuentan stock
  solos, se agregan a la orden en $0. Se crearon el 2026-11-29 a las 22:56.
- **La página** `/pagina/packs-lo-vasquez` (`packs_lo_vasquez_2026_11.page.json`):
  plantilla `default` y tres bloques Lienzo a todo el ancho, cada uno con su
  composición de escritorio (1120 de ancho) y de teléfono (390; la tableta
  dibuja la del teléfono): la apertura sobre el cielo de la ruta, los tres
  packs y «Dónde y cuándo» con la dirección, el horario real
  (`business_hours_json`) y los enlaces a WhatsApp y a la guía. Cada pack
  reserva por WhatsApp con su mensaje escrito.
- **El inicio**: el segundo enlace de la diapositiva de Lo Vásquez decía
  «Frenos al día antes del 7: $4.000» y llevaba a `/servicios`; ahora dice
  «Packs Lo Vásquez desde {precio}» (M017) y lleva a la página. En el
  teléfono no había segundo enlace: se agrega `lovasquez_m_enlace` bajo la
  bajada, con el mismo aspecto.
- **La guía** `/guias/en-bici-a-lo-vasquez`: su tercera diapositiva (una
  imagen con «regulación de frenos a $4.000» dibujado, que además se leía
  como el precio de los dos frenos) pasa a ser la de los packs: el cielo sin
  palabras de fondo y encima capas del editor (cartel, título, «Desde
  {precio}» y el botón «Ver los packs»), y va **primera**: «en la guía en
  mobile, cambia el orden de las diapostivas del carrousel, haz que la de los
  packs sea la primera» (el dueño, la misma noche; las otras dos siguen en su
  orden: la ruta y qué llevar). La sección «En el taller» suma su
  enlace «Ver los packs Lo Vásquez» (el «Ver todos» del bloque Productos),
  que se ve también en escritorio, donde el carrusel no aparece.

Las imágenes están en `assets/images/campaigns/packs-lo-vasquez-2026-11/` y,
con los mismos bytes, en el bucket del selector de medios
(`website-images/packs-lo-vasquez-2026-11-*`). Las herramientas que las
dibujaron y que arman los datos están en `packs_lo_vasquez_2026_11_tools/`.

## Orden, que importa

1. `items` (hecho): los packs existen antes que lo que dice su precio.
2. **Publicar el servidor de la tienda** con `{precio}`
   (`services/storefront_html/deploy_cloud_run.sh`): uno anterior escribiría
   el marcador tal cual. El guion se niega mientras la tienda en vivo no sea
   la de este código (`x-storefront-source`).
3. `apply`: la página, sus bloques y los tres enlaces en una sola
   transacción. Una página sin publicar no recibe enlaces (la tienda los
   esconde), así que nacen juntos.

```bash
scripts/website/campaigns/apply_packs_lo_vasquez_2026_11.sh validate
scripts/website/campaigns/apply_packs_lo_vasquez_2026_11.sh preview /carpeta/existente
scripts/website/campaigns/apply_packs_lo_vasquez_2026_11.sh apply
scripts/website/campaigns/apply_packs_lo_vasquez_2026_11.sh rollback
```

Cada lugar se compara con lo que tenía al revisarlo y con lo que deja este
guion; si alguno no es ni lo uno ni lo otro (alguien lo editó después), no
se escribe nada. `preview` deja la página, el carrusel del inicio y los
bloques de la guía como quedarían, para dibujarlos con el motor de la tienda
antes de escribir.

`rollback` oculta la página (la fila y sus bloques quedan, para reabrirla),
devuelve el enlace del inicio, la diapositiva y la sección de la guía a lo
que eran, y saca los tres packs del sitio. No borra imágenes.
