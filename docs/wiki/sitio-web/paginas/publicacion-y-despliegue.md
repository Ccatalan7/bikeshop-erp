---
titulo: Publicación y despliegue de la tienda
resumen: cuándo lo guardado en el editor llega al HTML que ve Google, cómo se construye y publica la tienda, y cómo saber qué versión está en vivo
fuentes: [repositorio, flutter-web]
archivos: [.github/workflows/firebase-hosting-store.yml, .github/workflows/commit-integrity.yml, .github/workflows/storefront-html-server.yml, services/storefront_html/deploy_cloud_run.sh, scripts/sync_seo_index.sh, scripts/generate_product_seo_snapshots.dart, scripts/check_storefront_bundle_budget.sh, scripts/write_storefront_release_evidence.sh, supabase/functions/dispatch-storefront-publication/index.ts, lib/modules/website/services/storefront_publication_service.dart, supabase/migrations/20260728230000_add_storefront_publication_contract.sql]
tablas: [website_settings, website_pages, website_blocks, products]
revisado: 2026-12-16
---

# Publicación y despliegue de la tienda

## Lo esencial

Hay **dos velocidades** `[Repo]`:

| Qué cambia | Cuándo lo ve el visitante | Cuándo lo ve Google |
|---|---|---|
| Precio, stock, textos, bloques, tema (guardado en el ERP/editor) | al recargar: Flutter lee la base (con hasta 5 min de caché del Worker en los datos de portada) | cuando corre el **build de la tienda** y Google vuelve a rastrear |
| Código de la tienda | tras el build de la tienda | igual |

El build de la tienda corre con un push a `main` que toque la tienda, con el
**build diario** o a mano. Guardar en el editor **no** lo dispara
`[Repo: website-editor-contract.md «Known release-freshness residual»]`.

## El build diario

Cron `0 8 * * *` en `firebase-hosting-store.yml`. **Es la hora pedida, no la de
ejecución:** GitHub atrasa `schedule` con carga y puede saltarse una corrida; la
primera (24-sep) partió a las 13:10 UTC, y el otro cron del repo llegó entre
35 min y 6 h tarde. 08:00 UTC son las 05:00 de Chile en verano y las 04:00 en
invierno. Se describe como «una vez al día, pedido a las 08:00 UTC», nunca con una
hora o plazo máximo `[Repo]`.

## Los pasos del build

Antes de construir espera que la suite de ese commit haya pasado. Desde el
2026-12-16 usa el resultado de «ERP Integrity Gate» en vez de correr otra copia
(`commit-integrity.yml`); el build diario, sobre un commit ya revisado, parte al
tiro. Antes eran 20 minutos solo y 35 a 41 el día de una publicación
`[Repo 2026-12-16]`.

1. `scripts/sync_seo_index.sh` escribe los datos SEO del sitio en `web/index.html`.
2. `flutter build web --release -t lib/main_store.dart -o build/web_store`.
3. Presupuesto del bundle (`scripts/check_storefront_bundle_budget.sh`): 6,9 MB
   crudos, 1,95 MB gzip, 3,5 MB diferidos (1,6 MB por pedazo). Si se pasa, no
   publica; qué lo hace crecer está en
   [rendimiento](rendimiento.md#presupuesto-del-bundle).
4. `sync_seo_index.sh --check`: si alguien guardó durante el build, aborta.
5. `scripts/generate_product_seo_snapshots.dart` lee configuración, productos,
   disponibilidad, marcas, categorías, alias, páginas y bloques **como una sola
   revisión**: la lee dos veces idéntica y la revalida antes de aplicar las
   redirecciones; si algo cambió, aborta en vez de publicar HTML, sitemap y
   redirecciones mezclados `[Repo: website-editor-contract.md]`. Fuera de esa
   revisión lee, una vez, la ficha técnica de cada producto
   (`get_public_product_technical_specs`, 8 a la vez, 30 s por respuesta y 3
   intentos; si una no se puede leer, el build se cae nombrando el producto) y
   el logo del tenant, y completa el nodo
   del negocio de `index.html` antes de derivar todas las páginas
   ([datos-estructurados](datos-estructurados.md)). Con 1.295 fichas, el paso
   tarda ~120 s `[Repo 2026-10-04]`. Desde el 2026-10-05 no escribe nada bajo
   las rutas que `firebase.json` reescribe al servidor HTML (`/productos/**`,
   `/producto/**`): ni las escribe ni pide su ficha técnica, y falla si queda un
   archivo ahí, porque Hosting lo serviría antes que la reescritura `[Repo]`.
6. Verifica los activos, sella la revisión y escribe `release.json`. Publica
   el servidor HTML de Cloud Run (`services/storefront_html/deploy_cloud_run.sh`)
   si no sirve ya la fuente de este commit, despliega el target `store` y
   comprueba la evidencia en `vinabike.cl` y `vinabike-store.web.app`. El
   servidor va en este mismo trabajo, que corre de a una corrida por rama,
   desde el 2026-12-12: antes se publicaba a mano antes del push, y por unas
   horas fue un trabajo aparte que podía cambiarlo mientras otra corrida
   subía la tienda `[Repo]`.
7. `scripts/releases/check_storefront_html_routes.mjs` pide en los dos orígenes
   `/productos`, cada categoría, una muestra de fichas, dos enlaces UUID viejos
   y una categoría inexistente al servidor HTML, y compara su
   `x-storefront-source` con lo que compila este commit
   (`services/storefront_html/tool/source_id.sh`). Si el paso 6 no pudo
   publicar el servidor (la cuenta de GitHub sin sus permisos,
   `docs/development/RELEASES.md`) y el núcleo o el servidor cambiaron, la
   publicación falla aquí `[Repo]`.
   **También falla si Cloud Run va adelante:** el 2026-10-24 se empujó
   `a614c0f6` cuando el servidor ya corría commits locales posteriores sin
   empujar; el paso 6 alcanzó a publicar (`release.json` decía `a614c0f6`),
   el 7 falló en todas las rutas por huella distinta y `publication_finalize`
   quedó sin correr. No rompe nada en vivo, pero el run queda rojo. Con el
   servidor publicado por el flujo ya no se despliega antes del push; a mano
   (sólo si el paso 6 falló) va desde el commit empujado y sin otra
   publicación de la tienda en curso `[Repo]`.

## ¿Qué está en vivo?

`https://vinabike.cl/release.json` dice el commit, el run de Actions, la hora del
build (`built_at`), el target y la publicación. El 2026-10-03: commit `c4ed2fde`,
build `2026-10-04T05:20:54Z`, `publication: null` (build por push) `[Prod]`.
Antes de afirmar algo sobre el sitio desplegado, se lee este archivo.

## Publicar desde el editor (no activo)

Existe un contrato para que «Publicar» en el editor dispare el build: un registro
de publicaciones en Postgres (revisiones, coalescencia, reclamos con candado) y
la función `dispatch-storefront-publication`, que llama al workflow por la API de
GitHub. **No está activo**: la migración
`20260728230000_add_storefront_publication_contract` se aplicó el 2026-10-14 con
el despacho apagado (`dispatch_enabled = false`; desde `20261204100000` nadie
pregunta mientras siga apagado, y encenderlo despierta a la pasada única
`run_due_work_v1`, que vuelve a llamarlo cada minuto) y falta
una **GitHub App** (APP_ID, INSTALLATION_ID y llave privada) que tiene que crear
el dueño. Mientras tanto, el build diario y el de cada push cubren `[Prod]`
`[Repo]`. Esos builds no le informan al registro (`is_publication=false` en el
workflow), así que el registro todavía no sirve para fechar el sitio: el inicio
de «Sitio web» lee la fecha de `release.json` `[Repo 2026-10-14]`.

`/release.json` de la tienda lleva `Access-Control-Allow-Origin: *` desde el
2026-10-14 (`firebase.json`): el ERP web vive en otro origen y lo lee para decir
«Última publicación». El archivo no tiene nada privado (commit, run, hora del
build) `[Repo]`.

## Caché

- `index.html` y las rutas: `Cache-Control: public, max-age=0, must-revalidate`
  (cada visita revalida); Flutter advierte que el `max-age=3600` por defecto de
  Firebase sirve versiones viejas `[FL]` `[Prod]`.
- Los JS y CanvasKit: CanvasKit se sirve desde gstatic con caché inmutable; uno
  propio se descartó (mismo peso y Firebase lo serviría sin caché) `[Repo]`.
- Datos: sin caché en el camino; el servidor HTML guarda las páginas ya armadas
  hasta que algo cambia ([rendimiento](rendimiento.md#borde-y-datos)).

## Costo de Hosting (2026-10-06)

El sitio tiene que ser gratis. Lo que cobra Firebase Hosting (cuenta de
facturación en pesos, alerta en CLP 4.800):

- **Descargas**: 360 MB/día gratis. Del 2 al 5 de octubre la tienda mandó
  ~7 GB/día y costó **CLP 2.880** en cuatro días. No eran clientes: rastreadores
  de IA (`meta-externalagent`, `PerplexityBot`, también `OAI-SearchBot` y
  `facebookexternalhit`) recorrían todas las fichas cuando cada una era la
  página Flutter (~4,4 MB). Desde que las fichas y el catálogo son HTML
  (~15 KB, 2026-10-05 ~10:00 UTC) los mismos rastreadores bajan ~73 MB cada
  12 horas y la tienda entera ~120 MB/día `[Prod 2026-10-06]`. No se los
  bloquea: el costo desapareció con el HTML y pueden traer visitas.
- **Almacenamiento**: 10 GB gratis. Cada publicación guardaba su versión para
  siempre (`maxVersions: 999999` en la tienda): ~85 MB cada una de la tienda y
  ~39 MB del ERP web, 21,8 GB en total. Desde el 2026-10-06 cada sitio guarda
  las últimas **50** (`sites/{sitio}/config`, API de Hosting): ~6 GB, y el
  rollback sigue teniendo días de margen.
- Cómo mirarlo sin consola: la métrica
  `firebasehosting.googleapis.com/network/sent_bytes_count` de Cloud Monitoring
  por `site_name` y `domain_name`, por hora; Hosting no deja registro por
  ruta, pero Cloud Run sí (`gcloud logging read`, agente por `userAgent`).

## Trampas

- **Cloud Run adelante de GitHub deja en rojo la corrida de la tienda
  (2026-11-27; desde el 2026-12-12 sólo con un despliegue a mano, porque el
  flujo publica el servidor desde el commit empujado).**
  `deploy_cloud_run.sh` publica desde un commit de la carpeta;
  mientras ese commit no esté en el `main` de GitHub, la corrida diaria
  compila el anterior y su revisión de rutas
  (`check_storefront_html_routes.mjs`) falla, porque Cloud Run contesta con
  otra fuente. Hosting ya se publicó en ese punto, así que el sitio no cambia;
  lo que no corre es el trabajo que sigue, el de las copias de las fotos de
  tarjeta. Pasa cuando el push espera una decisión del dueño (el 27-nov, por
  los cambios de la app que venían antes en la fila). La corrida diaria está
  partiendo cerca de las 18:00 UTC (17:50 el 27-nov, 18:06 el 26, 18:24 el
  25), diez horas después de la hora pedida `[Prod 2026-11-27]`.
- **Después de desplegar se revisa lo que cambió, con pocas páginas.** Pedir
  cientos en fila sobre el servidor recién desplegado dejó a la base sin
  responder el 2026-11-27 ([rendimiento](rendimiento.md#trampas)).
- `web/index.html` copiado a `build/web_store` **no arranca Flutter**: el build
  reemplaza `$FLUTTER_BASE_HREF` y pega `flutter_bootstrap.js` en
  `{{flutter_bootstrap_js}}`. Para probar sin recompilar hay que hacer las dos
  cosas (`docs/architecture/storefront-instant-page.md`).
- El generador reescribe `firebase.json` y `scripts/generated_product_redirects.json`
  al correrlo en local: restaurarlos después (CI los regenera).
- `--build-dir` distinto de `build/web_store` aborta; la validación exige un solo
  nodo de negocio (`BikeStore`), un `h1` y un `main` por página.
- **`web/index.html` es salida de `sync_seo_index.sh`, no fuente.** El paso 1
  lo reescribe entero desde la plantilla del script. Lo que se edite a mano en
  `web/index.html` funciona en local y **nunca llega a producción**: el script
  que evita la doble navegación de los `<a href>` de Flutter (2026-09-23) vivió
  así hasta el 2026-10-04 (0 apariciones en vivo). Se cambia la plantilla y se
  regenera con `bash scripts/sync_seo_index.sh`; desde el 2026-10-04
  `test/unit/public_structured_data_test.dart` falla si un script del índice no
  está en la plantilla.
- Un push a `main` publica la web (también el ERP web); macOS, Windows y Android
  van por despacho aparte.
- **Un push no es una publicación: el workflow de la tienda puede fallar
  callado.** Del 13-oct 17:23 al 14-oct falló en 21 builds seguidos y el sitio
  quedó en el build del 13-oct, mientras salían versiones del ERP `[Repo]`.
  Primero falló el paso 7 (Cloud Run quedó atrás del núcleo); después el
  presupuesto de tamaño, por tres imports que ningún visitante usa: la tabla
  de husos horarios del mundo entero (~0,8 MB) para leer Santiago, el widget
  HTML de Dart (~0,6 MB) para la vista previa del correo de despacho, y el chat
  completo (~0,5 MB) que traía la página de pedidos web. Ahora
  `prepare_erp_update.sh` no prepara una versión si el último build de la
  tienda en `main` falló (`check_storefront_publication_health.mjs`), y un
  pedazo sobre su techo se lee por archivo (`--source-maps` y
  `scripts/dev/web_bundle_attribution.py`) antes de mover
  el techo (comentario de `check_storefront_bundle_budget.sh`).
- **Un 522 de Supabase en «Generate SEO snapshots» no es del cambio
  (2026-11-20).** El generador lee el catálogo por REST
  (`/rest/v1/product_categories…`). Si Cloudflare corta esa lectura con
  «error code: 522», el paso muere con «Unhandled exception: HttpException» y
  `release.json` se queda en el commit anterior. Las páginas de Cloud Run ya
  son las nuevas, porque no dependen de este paso. Pasó con la 1.0.59 y con la
  1.0.60 (`ef9ab0c2`, run 44849212626). Se reintenta sólo lo que falló
  (`gh run rerun <run> --failed`) y se confirma `release.json`; en el segundo
  intento salió verde. **Desde el 2026-11-24 el generador pide de nuevo él
  solo** (`seoSnapshotHttpGet`: 502–504 y 520–524 o una conexión caída, tras
  5, 20 y 60 s; `f8138562`). Antes, la corrida diaria cayó el 23 y el 24-nov y
  el sitemap pasó dos días sin las 23 horquillas publicadas. Si aun así cae,
  Supabase estuvo caído más de 1½ min: se mira su estado antes de reintentar.
- **La hora de la tienda es `shopLocation()`** (`vinabike_public_core`, sólo
  Santiago, ~4 KB). Importar `package:timezone/data/latest.dart` mete el mundo
  entero en el bundle; `test/unit/shop_clock_test.dart` falla si lo importa un
  archivo nuevo.

## En el código y la base

- Workflow: `.github/workflows/firebase-hosting-store.yml` (y
  `scripts/releases/storefront_publication_workflow.mjs`,
  `scripts/releases/check_storefront_html_routes.mjs`). El servidor HTML lo
  publica su trabajo `build_and_deploy` con
  `services/storefront_html/deploy_cloud_run.sh`; a mano,
  `.github/workflows/storefront-html-server.yml` (`force`).
- Evidencia: `scripts/write_storefront_release_evidence.sh` → `release.json`.
- Publicación desde el editor: `storefront_publication_service.dart`,
  `supabase/functions/dispatch-storefront-publication/`, migración sin aplicar.
- Para ver la tienda en un navegador real antes de publicar:
  `scripts/dev/web_preview.sh` (`docs/development/WEB_PREVIEW.md`).
