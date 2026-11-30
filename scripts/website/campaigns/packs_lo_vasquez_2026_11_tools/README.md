# The «Packs Lo Vásquez» page, from the approved sketch to editor data

The scripts that drew the page's images and assembled its data
(`../packs_lo_vasquez_2026_11.md`), kept as they ran.

| Step | Script | What it does |
|---|---|---|
| 1 | `fondos.py <canvas project dir> <work dir>` | The night sky, the glow and the route profile of the approved Lo Vásquez slide (its `hill`, `mi`, `ma` and `rim` paths, read from the canvas board `Publicaciones-Claude-Design.dc.html`), with no words: the opening for desktop (1920 × 440) and phone (390 × 380), the guide's slide (390 × 507), the green check and the AE0322 lamp cut from its catalog photo |
| 2 | `disparar.cjs <work dir>` | Draws each of them in Chrome at its density (PNG); `cwebp -q 84 -m 6 -alpha_q 100` turns them into WebP |
| 3 | `tarjeta.py <work dir>` then `tarjeta.cjs <work dir>` | The 1200 × 630 card a shared link shows (JPEG): the opening with its sign, title and line, no prices |
| 4 | `armar.py <home slide layers> <guide carousel block> <out dir>` | The page row and its three Canvas blocks, and the home's and the guide's changes with what each held before |

The sky and grain photos come from the canvas board's blobs
(`build/instagram-lo-vasquez/herramientas/blobs/`). The fonts of the card are
the site's own (`web/fonts/`).

What cost time, so it does not again:

- A canvas button in `text` style takes the color of its words from `bgColor`;
  `fgColor` only colors a `filled` one. The first draw had white links on the
  light grey band.
- A text-style button centers its words in its box: a box wider than its
  words indents them, a narrower one clips them (`overflow: hidden`). Measure
  the words in the site's fonts and give the box their width.
- A preview drawn from a file needs the fonts by path: `/fonts/…` against
  vinabike.cl does not load from `file://`, the fallback fonts are wider and
  every measurement lies (the sign wrapped to two lines).
- The store hides a link to a page that is not published
  (`PublicPagePublication.allowsHref`): a preview of the home with the new
  link shows nothing until the page exists. To see it, point the copy at a
  published path.
- A product without a photo is not public (the catalog photo rule): its
  price cannot be said on the site, and a sum that includes it hides the
  whole line.
