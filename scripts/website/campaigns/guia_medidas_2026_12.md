# «Medidas de neumáticos de bicicleta»: the size guide

The guide at `/guias/medidas-de-neumaticos-de-bicicleta` answers what someone
asks before buying a tube or a tyre: what the numbers on the sidewall mean,
which rim each size is and which tube fits, with the ones the shop has that
day. It was drawn on the board «Guía de medidas» of the canvas «Guías
Viñabike» on 2026-11-16.

It is a page of the editor with the «Guía» template and seven blocks. What
the editor could not hold was built first as blocks and controls anyone can
use on any page: «Imagen» (names over a photo), «Tabla», and in «Productos»
the «Lista» layout and «Elegir por medida» (docs/wiki/sitio-web, «El editor
del sitio», «Imagen y Tabla» and «Productos en lista y por medida»).

## What it writes

- Production project: `xzdvtzdqjeyqxnkqprtf`
- Tenant: `5443b130-cc28-45af-a420-cd500b288890`
- Page: `c3f0a0de-6d0e-4e0b-9a53-1f6f6d0c2e71`, template `blog`
- `guia_medidas_2026_12.page.json`: the page and its blocks, made by
  `guia_medidas_2026_12_tools/armar.py`
- `guia_medidas_2026_12.links.json`: the three places that lead to it

| # | Block | What it holds |
|---|---|---|
| 1 | Imagen | A 29 x 2.25 (57-622) drawn to scale, with a name on each of its four numbers |
| 2 | Productos | «Busca tu cámara»: wheel, width and valve, over the tubes in stock |
| 3 | Tabla | 14 sizes: what the sidewall says, the same in millimetres, where it is seen |
| 4 | Tabla | The two valves, side by side |
| 5 | Productos | Three pumps that fit both valves, as a list |
| 6 | Productos | Three services of the workshop with their price |
| 7 | Preguntas | Four questions |

The three places that lead to it, compared one by one before writing:

- the guide `pinchazos-camara-neumatico-tubeless` gets a button, «Busca tu
  medida y la cámara que le sirve», after «Las medidas más comunes»;
- the guides of the categories «Cámaras» and «Neumáticos» link to it instead
  of the puncture guide, which stays linked from «Bombines» and «Accesorios».

If any of them changed since the review, nothing is written.

Prices, names and stock are the catalogue's: none is written in the page.

## Where the sizes come from

Each row of the table was read in at least two of Michelin's conversion
table, Schwalbe's tyre sizes and Sheldon Brown's tyre sizing, and the valves
in Michelin and Park Tool. The addresses and what each one says are in
`docs/wiki/sitio-web/fuentes/medidas-de-neumaticos.md`.

Which tube fits is not written either: it is each product's own sheet (rim
and range of widths), read by `get_public_product_size_fits_v1`. A tube
without that part of its sheet is not offered in any size.

## Images

`assets/images/campaigns/guia-medidas-2026-12/`: the tyre and the two valves,
drawn by `guia_medidas_2026_12_tools/neumatico.mjs` and `valvulas.mjs` at one
scale, on a transparent background. They are uploaded to the folder where the
media picker keeps the shop's own,
`vinabike-assets/website/media/<tenant>/guia-medidas-2026-12-<file>.webp`,
and changed from the block like any other picture. The page's photo is a tyre
of the catalogue.

## Order

A store server that does not know a block type leaves it out of a guide, and
an app that does not know it reads it as a banner and would write that banner
if it saved the page. So the page goes last:

1. Migration `20261231640000_what_size_each_product_fits.sql` (read only; it
   creates one function).
2. The HTML store (`services/storefront_html/deploy_cloud_run.sh`).
3. The app version with the two blocks, on the computers where the site is
   edited.
4. `scripts/website/campaigns/apply_guia_medidas_2026_12.sh images`
5. `scripts/website/campaigns/apply_guia_medidas_2026_12.sh apply`

`validate` says what each place holds at any time, and `apply` ends with it.
`apply` refuses to run without the function, the images or a store built from
this source; when the store was already published from a later one, it is run
with `STOREFRONT_DRAWS_GUIDE_BLOCKS=yes`.

`preview <dir>` writes the two guides and the category pages as they would be
left, to draw them with the local store, and `sql` writes the change without
running it.

`rollback` hides the page, takes the button out and puts the two links back.
Both directions were rehearsed against production inside a transaction that
was rolled back (2026-12-31): the puncture guide and the categories came back
byte for byte.
