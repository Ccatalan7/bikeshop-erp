---
titulo: Instagram y Meta Business Suite
resumen: lo observado al publicar en la cuenta vina.bike y las guías consultadas sobre historias y sus enlaces, con fecha
tipo: externa
revisado: 2026-12-25
---

# Instagram y Meta Business Suite `[IG]`

Lo que el sitio publica en Instagram (`vina.bike`) sale desde el Chrome del
dueño: las publicaciones del feed por `instagram.com` y las historias sin
enlace por Meta Business Suite (`business.facebook.com`), con su sesión. Una
historia con enlace se arma en la app de su teléfono, enchufado por USB. Esta
ficha guarda lo que se vio ahí con fecha y qué guías se leyeron; el detalle de
uso está en [marca y tema](../paginas/marca-y-tema.md).

Una etiqueta `[IG fecha]` es una de dos cosas, y la frase dice cuál: algo
**observado** en la cuenta ese día (la interfaz cambia sin aviso: se vuelve a
mirar antes de darlo por cierto) o algo **leído** en una guía de terceros, que
no es documentación de Meta.

## Observado en la cuenta

| Fecha | Dónde | Qué se vio |
|---|---|---|
| 2026-11-29 | `instagram.com`, menú Crear | ofrece Publicación, Video en vivo y Anuncio: no deja crear historias desde el computador |
| 2026-11-29 | Meta Business Suite › Crear historia | publica historias en Instagram y en la página de Facebook (las dos vienen marcadas); hasta 10 imágenes o videos; compartir ahora o programar |
| 2026-11-29 | Meta Business Suite › Editar › Más stickers › Enlace | un sticker de enlace por historia; dirección y texto propio de hasta 25 letras; se ve como una pastilla blanca con ícono y letra con serifa, sin otros estilos; se arrastra en la vista previa |
| 2026-11-29 | historia publicada, vista en `instagram.com/stories/vina.bike/` | la pastilla sale igual que en la vista previa de Business Suite y ofrece «Visit link» a la dirección puesta, con sus parámetros |
| 2026-11-29 | enlace de la biografía | Instagram le agrega `utm_source=ig`, `utm_medium=social` y `utm_content=link_in_bio` |
| 2026-11-29 | Meta Business Suite › Editar (sin publicar) | el sticker de enlace acepta como texto caracteres en blanco y queda la pastilla sola con su ícono; «Texto» tiene ocho fuentes y queda sobre el sticker en la vista previa; «Más stickers» son el de enlace y emojis; «Agregar enlace» dice que sus enlaces salen sólo en historias de Facebook |
| 2026-11-29 | app de Instagram 457 en el teléfono del dueño (Android), editor de historias | bandeja de stickers con «Link Sticker» y «Photo sticker»; el de enlace mide 543 × 116 px con «Ver bicicletas» en una pantalla de 1080; el de foto entra a 540 px de ancho, con las esquinas redondeadas por la app (radio 9,33 % del ancho), y queda encima del que se puso antes |
| 2026-11-29 | historia publicada desde la app, vista en la cuenta del negocio | un sticker de foto que tapa el de enlace no le quita el toque: tocar ahí ofrece «Visit Link» con la dirección |
| 2026-11-29 | app de Instagram, menú «More» de una historia propia | «Delete» pide confirmar y deja la historia 24 horas en «Recently deleted» (30 días si estaba archivada) |
| 2026-11-29 | app de Instagram, sticker de foto con un PNG transparente | la transparencia se respeta: un botón inclinado sale con su forma, sin caja ni sombra; el redondeo de esquinas sólo se nota en una imagen opaca |
| 2026-11-29 | app de Instagram, menú «More» de una historia propia | no hay «editar»: Delete, Archive, Save photo, Send to, Highlight, Edit AI label, Share, ajustes y comentarios. Cambiar el enlace es subirla de nuevo |
| 2026-11-29 | app de Instagram, «Activity» › «Stories Insights» | por historia: espectadores, vistas, interacciones, «Link clicks» y navegación (adelante, salieron, siguiente historia, atrás). Lo Vásquez con la pastilla blanca, a 5 horas: 98 personas, 129 vistas, 7 toques al enlace, 1 me gusta, 23 salidas. Bicis de niños con botón propio, a 45 minutos: 38 personas, 43 vistas, sin toques al enlace todavía |
| 2026-11-30 | Meta Business Suite › Estadísticas › Contenido (`/latest/insights/content`) | lista las historias y las publicaciones de Instagram con visualizaciones, alcance, interacciones, compartidas, «Clics en el enlace» y respuestas, sin el teléfono. Cada historia se reconoce por su miniatura (no tiene texto) y su hora sale en la zona del navegador (Seattle). Una historia borrada desaparece de la lista: sus números hay que leerlos antes de borrarla. Al entrar puede aparecer un aviso de «Objetivos», que se cierra con «Mostrar más tarde» |

## Cuánto llega (2026-12-25)

573 seguidores. En 30 días: 448 personas alcanzadas, 13 conversaciones con 12
personas (9 nuevas), 73,3 % respondidas, en 3 h 17 min de mediana. Lo único
que se escapó del promedio en 2026 fue el video del 8 de julio, 407 personas;
las historias rondan las 140, sean fotos del taller o piezas diseñadas. No hubo
publicaciones entre el 21 de agosto y el 29 de noviembre `[IG 2026-12-25]`. La
ciudad de los seguidores no sirve: dice Santiago porque ahí salen a internet los
celulares.

## Qué deja leer la API con los permisos del canal (2026-12-16)

Documentación de Meta, [cuenta](https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user)
y [publicación](https://developers.facebook.com/docs/instagram-platform/reference/instagram-media):
con `instagram_basic` y `pages_read_engagement`, que el canal ya tiene, se leen
los seguidores, la cantidad de publicaciones y, de cada una, los me gusta
(salvo que la cuenta los esconda) y los comentarios. Las historias vivas también.
El alcance, las vistas y los toques al enlace son de `insights` y piden
`instagram_manage_insights`, que no está pedido: hoy se miran en la app o en
Meta Business Suite.

## Cuánto dura la conexión (2026-12-25)

Meta entrega una llave del negocio que vence a los 60 días y de ella salen las
de cada página. Se cambia por otra de 60 días sólo mientras siga viva
(`grant_type=fb_exchange_token` con `set_token_expires_in_60_days=true`,
[documentación de Meta](https://developers.facebook.com/docs/business-management-apis/system-users/install-apps-and-generate-tokens/));
vencida, hay que conectar de nuevo desde el ERP `[IG 2026-12-25]`. Meta no
dice si la de la página sigue viva después: el ERP toma la fecha más próxima.
Al conectar queda guardada en Vault y una pasada diaria la renueva `[Repo]`.

## Guías leídas (2026-11-29)

No son de Meta; coinciden entre sí y se anotan con sus palabras resumidas.

- Hootsuite, «Instagram swipe up» (fechada el 2024-01-10):
  `https://blog.hootsuite.com/instagram-swipe-up/`. En la app, el sticker se
  agranda con los dedos y al tocarlo cambia entre esquemas de color; su texto
  se puede escribir. Describe el botón propio: una imagen PNG con fondo
  transparente puesta encima del sticker desde la galería, que deja pasar el
  toque. Comprobado aquí el 2026-11-29 con el sticker de foto de la app.
- Linktree, «How to add a link to an Instagram Story»:
  `https://linktr.ee/blog/how-to-add-link-to-instagram-story`. El mismo botón
  propio hecho en una herramienta de diseño, y llamados concretos en vez de
  genéricos.
- SocialBee y Bitly, guías de buenas prácticas:
  `https://socialbee.com/blog/how-to-add-link-to-instagram-story` y
  `https://bitly.com/blog/bring-your-links-to-life-on-instagram/`. Contraste,
  flechas o un marco alrededor del sticker y un diseño despejado.
- Storrito, ayuda del producto:
  `https://storrito.com/help-center/b292ab6f-ef24-423d-b33f-7f93bc6bae63`.
  Herramienta de pago que publica desde el computador con el sticker
  invisible. No se probó.

La ayuda oficial de Instagram sobre el sticker de enlace no entregó su texto
a una lectura automática; lo oficial que se tiene es lo observado arriba.
