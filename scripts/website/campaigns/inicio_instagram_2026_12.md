# El collage de Instagram en el inicio (2026-12-01)

El dueño pidió cambiar el video de la mitad del inicio («Vive la Aventura»,
entre «Marcas» y «Reseñas») por algo conectado a Instagram. Eligió el collage
del lienzo «Portada con Instagram» (`KnF9z5Hs28w62459oV6Trt`), con dos
correcciones: cubre el bloque entero, de borde a borde, sin márgenes ni
espacios, y el texto es una pieza más del collage. Lo aprobó con «dale,
construye el collage en el editor».

## Qué queda en el editor

Una «Galería» nueva (`1a571a00-…-202612010001`) en el lugar del video. Cada
clave de `inicio_instagram_2026_12.plan.json` tiene su control en el panel:

| Control del panel | Valor |
|---|---|
| Diseño | Collage |
| Fotos | Lo último de Instagram |
| Antetítulo / Título / Texto | «Instagram · @vina.bike» / «Desde el taller» / lo último de las historias y publicaciones |
| Botón | «Síguenos en Instagram» (sin enlace: abre la cuenta del sitio) |
| Nota | «Se actualiza solo con cada historia y publicación.» |
| De borde a borde (sin márgenes) | sí |
| Fotos de Instagram | cinco ocultas, dos con enlace y diez con su encuadre |

- **Ocultas:** la publicación de Lo Vásquez del 29-nov (repite la historia),
  el reel de julio y tres historias de agosto que sólo decían que el taller
  estaba abierto.
- **Con enlace:** «Prepara tus regalos» lleva a «Bicicletas para niños» y la
  historia de Lo Vásquez lleva a la guía.
- **El video no se borra:** queda oculto, en el lugar siguiente. «Mostrar» lo
  devuelve desde el editor.

Las fotos las copia el barrido de Meta cada 15 minutos (`meta-channel-sweep`)
a la clave pública `instagram_media_v1`. Las 13 historias de julio a
noviembre, que Instagram ya no entrega, se cargaron desde el archivo de la
cuenta con su fecha.

## Orden, que importa

1. **Publicar el servidor de la tienda** (`services/storefront_html/deploy_cloud_run.sh`).
   Un servidor anterior no conoce el collage y dibujaría una galería vacía. El
   guion se niega mientras la tienda en vivo no sea la de este código
   (`x-storefront-source`).
2. Push a `main` (la web del ERP trae los controles) y la app.
3. `apply_inicio_instagram_2026_12.sh apply`.

Una app anterior (1.0.67) no tiene los controles del collage. En su lienzo
Flutter la galería sale vacía; la «Vista HTML» la muestra bien. Al guardar
deja las claves como están: la normalización no cambia un diseño que no
conoce.

```bash
scripts/website/campaigns/apply_inicio_instagram_2026_12.sh validate
scripts/website/campaigns/apply_inicio_instagram_2026_12.sh preview /ruta/bloques.json
scripts/website/campaigns/apply_inicio_instagram_2026_12.sh apply
scripts/website/campaigns/apply_inicio_instagram_2026_12.sh rollback
```

El guion toma el mismo candado del editor para la página
(`website_page_blocks:<tenant>:<page>`). Dentro de la transacción comprueba
que el video y las reseñas sigan donde se leyeron; si alguien cambió el inicio
en el editor, no escribe nada.

## Primero las fotos reales (2026-12-01, la tarde)

Con el collage en vivo, el dueño vio en su teléfono las dos promociones hechas
para Instagram (Navidad y Lo Vásquez) en los dos lugares altos: «dale
prioridad a que se vean fotos reales… del taller… gente trabajando…
bicicletas reales… esas historias… artificiales… está bien que salgan, pero
no… en la primera capa… siempre darle prioridad a lo más real, a las
publicaciones». Y después, mirando su perfil: «Cant you use those images of
the reels? Like that blue bicycle».

El collage ordena ahora las publicaciones del perfil (fotos y reels: la bici
azul, la mesa afuera del local, el rider, las herramientas) primero, después
las historias y al final las marcadas «Gráfica», cada grupo de la más nueva a
la más antigua. `apply_inicio_instagram_reales_2026_12.sh` marca «Gráfica»
(`graphic`), como el interruptor de cada fila de «Fotos de Instagram», las dos
historias del 29-nov y los avisos de junio de la maza Novatec y de las
potencias Wake. Sin la marca, esos dos avisos son publicaciones y saldrían
primero. También marca «Destacada» (`featured`) el reel de la bici azul
Pantani («pon la de la bici azul al centro»): va al lugar principal. Y da su
encuadre a dos reels que caen en una franja ancha: la mesa afuera del local
(`focalPointY` 0,37, se ven las caras) y el rider (0,12, se ve el casco).

Las marcas las ignora el servidor anterior, y esos dos reels no tienen lugar
en el collage anterior: el guion puede correrse antes o después de publicarlo.

```bash
scripts/website/campaigns/apply_inicio_instagram_reales_2026_12.sh validate
scripts/website/campaigns/apply_inicio_instagram_reales_2026_12.sh apply
scripts/website/campaigns/apply_inicio_instagram_reales_2026_12.sh rollback
```

Una app anterior (1.0.68 o antes) no tiene el interruptor «Gráfica»: si alguien
cambia en ella el encuadre, el enlace o «Mostrar» de una de esas cuatro, esa
foto pierde la marca.

## La cinta en lugar del collage (2026-12-02)

Del lienzo «Portada con Instagram» el dueño eligió la opción 1: «Entrar ahora
la opción 1 del banner de Instagram en la página web. Ya no lo vas a hacer
con el collage». Pidió dos cambios: «que los posts de Instagram cubran la
altura completa del bloque» y que la fecha que iba bajo cada foto quedara
«dentro del mismo card». Al ver el teléfono, con el título, el texto y el
botón encima de las fotos: «compacta mucho más la parte azul… puedes poner
simplemente instagram · vina.bike (y un botón tipo icono minimalista para
seguirnos)», y después «Instagram en blanco y bold».

Es la misma «Galería» con «Diseño» › «Cinta» (`layout: ribbon`). Las fotos,
sus marcas («Destacada», «Gráfica», encuadre, enlace) y los textos siguen
iguales: la cinta los lee como el collage. `apply_inicio_instagram_cinta_2026_12.sh`
escribe lo mismo que ese selector, con el candado del editor, y sólo si el
bloque sigue en «collage». El servidor anterior no conoce `ribbon`, así que el
guion va **después** de publicar la tienda.

```bash
scripts/website/campaigns/apply_inicio_instagram_cinta_2026_12.sh validate
scripts/website/campaigns/apply_inicio_instagram_cinta_2026_12.sh apply
scripts/website/campaigns/apply_inicio_instagram_cinta_2026_12.sh rollback
```

Una app anterior a la que trae «Cinta» muestra el bloque en el lienzo como un
mosaico de las fotos propias del bloque (ninguna) y no ofrece «Cinta» en el
selector. Si alguien guarda el inicio desde ella, el diseño no cambia.

