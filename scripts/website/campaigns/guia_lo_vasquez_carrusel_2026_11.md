# «En bici a Lo Vásquez»: a carousel opens the guide on a phone

This reviewable patch adds one block to the guide `/guias/en-bici-a-lo-vasquez`:
a carousel of three images, first in the page and shown only on a phone. The
owner asked for it on 2026-11-29: the guide read as plain text on a phone, and
the images drawn for Instagram (the route, what to carry, brakes) were not
going to be posted there. Desktop and tablet are left as they were; how those
images enter a wide screen is still to be decided.

It is editor-native data, not a renderer branch or content in code: a
Carousel block with its visibility per screen, each slide a Canvas with one
image layer the inspector reopens, replaces or deletes.

## Canonical owners

- Production project: `xzdvtzdqjeyqxnkqprtf`
- Tenant: `5443b130-cc28-45af-a420-cd500b288890`
- Guide page: `d1de5adb-0151-4da7-bea8-62c1103cd59b` (`en-bici-a-lo-vasquez`, template `blog`)
- New block: `26d5fbc6-46c7-4250-8cb7-5ff29d50c50a` (`carousel`, order 0)

`guia_lo_vasquez_carrusel_2026_11.block.json` is the reviewed block. The
guide's other ten blocks are not rewritten: they only move one place down,
and the script refuses to run if any of them changed since the review.

## What it holds

| # | Slide (`campaignKey`) | Image | What its alternative text says |
|---|---|---|---|
| 1 | `guia-lo-vasquez-2026-11-ruta` | `ruta.webp` | 36 km by Agua Santa and Ruta 68, 530 m of climbing |
| 2 | `guia-lo-vasquez-2026-11-que-llevar` | `que-llevar.webp` | the eight things to carry at night |
| 3 | `guia-lo-vasquez-2026-11-frenos` | `frenos.webp` | brake adjustment at $4.000, the shop's address |

Each slide is a 390 × 531,5 composition: the image (4:5, drawn for Instagram
at 1080 × 1350) on top and a 44-unit strip in the colour of the image's
hills under it, where the counter («1 / 3») and its bars sit without covering
the image. The carousel does not play on its own (a list is read at the
reader's pace); it moves with a swipe or the bars.

What the block sets, all of it controls of the Carousel panel:
`visibility` (phone only), `scaleHeight` («El alto acompaña al ancho», so a
wider phone gets the same picture larger and nothing is cropped),
`indicatorStyle: bars` with `indicatorBottomCompact`, `autoPlay: false`,
`showArrows: false`.

The text inside the images is not editable in the editor: it is part of the
picture. The $4.000 of the third image is the brake adjustment's price read
from the catalogue on 2026-11-28; if it changes, that image is drawn again
and replaced in its layer. The same facts are real text further down the
guide, which is what a search engine reads.

## Media path

The three images live in `assets/images/campaigns/guia-lo-vasquez-2026-11/`
and in the Carousel image picker's public bucket and prefix, as
`vinabike-assets/website-images/guia-lo-vasquez-2026-11-<file>.webp`.

## Review and apply

1. The storefront has to be running the renderer that keeps what opens a
   guide against its header at every width
   (`services/storefront_html/deploy_cloud_run.sh`). With an older one the
   block still shows, but the route drops 48 px on a desktop and the carousel
   sits 48 px under the header on a phone.
2. Upload the images (from the repository root, absolute paths):
   `VINABIKE_SUPABASE_STORAGE_WRITE_CONFIRM=xzdvtzdqjeyqxnkqprtf scripts/supabase_cli.sh storage cp <file> ss:///vinabike-assets/website-images/guia-lo-vasquez-2026-11-<file> --linked --experimental --content-type image/webp --cache-control "max-age=31536000, immutable"`
3. `scripts/website/campaigns/apply_guia_lo_vasquez_carrusel_2026_11.sh validate`
   says `absent`; `apply` writes and reads back `applied`.

`rollback` takes the block out and puts the other ten back in their places.
The images stay in Storage as unused media.
