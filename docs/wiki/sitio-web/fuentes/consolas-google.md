---
titulo: Consolas de Google (Search Console, GA4, Merchant)
resumen: lo que Google dice del sitio, medido con fecha; cómo entrar y cómo no leerlas mal
tipo: interna
revisado: 2026-12-05
---

# Consolas de Google `[Consola]`

Search Console (propiedad de dominio `vinabike.cl`), Google Analytics 4 (flujo
web con `G-FR5Q37BW43`) y Merchant Center (cuenta 5635601285). Las administra la
cuenta Google de Viñabike, que en el Chrome del dueño está en el índice `/u/2`
(la `/u/0` es otra cuenta sin propiedades). En GA4 se entra con
`?authuser=2`: con `authuser=1` abre «Welcome to Google Analytics», que parece
falta de acceso y es sólo la cuenta equivocada (2026-10-04). Se leen con la
extensión Claude in Chrome; el navegador integrado sirve para páginas públicas.
El navegador integrado no tiene sesión de Google: pide iniciar sesión.
Con Chrome cerrado o sin usar, una pestaña nueva de la extensión queda en blanco
(«No URL available for active tab»), también con sitios que no son de Google. Apenas
el dueño abrió Chrome, la misma llamada funcionó (2026-11-22). Se le pide eso, no un
permiso.

## Mediciones archivadas

| Fecha | Consola | Qué se midió |
|---|---|---|
| 2026-09-23 | Search Console | sitemap del 20-sep filtrado: 524 de 549 indexadas; todas las conocidas: 797 indexadas y 2.425 no (suma de motivos); 613 «página alternativa con canonical»: 606 `/productos/`; enlaces: 17 internos, 0 externos |
| 2026-09-23 | Search Console | `/productos/` en 3 meses: 175 clics, ~7 mil impresiones repartidas en > 1.000 URL, la mejor con 5 clics, en baja |
| 2026-09-23 | Prueba de resultados enriquecidos (render de Google, ficha) | Flutter monta; 4 elementos válidos; 2 `<a>` y ambos dentro de `<noscript>` (antes del arreglo) |
| 2026-09-24 | Prueba de resultados enriquecidos (ficha S56467) | 11 `<a href>` fuera de `noscript` tras la semántica para rastreadores |
| 2026-09-23 | Search Console | sitemap reenviado (lee 1.309 URL); indexación pedida para `/` y `/servicios` (éste «Rastreada: sin indexar», último rastreo 7-may) |
| 2026-09-23 | GA4 | llegan `view_item`, `add_to_cart`, `begin_checkout`, `contact`; `purchase` probado con un pedido de prueba (anulado) |
| 2026-09-24 | GA4 | dimensión personalizada «Tramo de carga» = `load_bucket` registrada |
| 2026-10-04 | GA4 (6-sep→3-oct) | 1.185 vistas: 279 fuera de vinabike.cl, 515 de vinabike.cl desde Estados Unidos (Seattle = el Mac del dueño y los agentes), 391 de clientes; ver [medicion](../paginas/medicion.md) |
| 2026-09-23 | Merchant | «Información engañosa»; apelación del 27-dic-2025 rechazada; consola en período de bloqueo sin fecha; información de empresa igual a la web; feed «PRODUCTS SOURCE 2» 66/66 con precio y stock iguales a `get_public_products` |
| 2026-09-24 | PageSpeed Insights (móvil, portada) | 62 → 38 tras la portada instantánea (LCP simulado 18,2 s con la foto pintada a 1,3 s en la traza); ver [rendimiento](../paginas/rendimiento.md) |
| 2026-10-14 | Search Console (API, `web_presence_search_daily`) | antes y después de los cambios SEO del 23-sep: 4→22 sep 2,2 clics y 69 vistas al día, posición 12,6; 23 sep→12 oct 3,3 clics y 104 vistas al día (+50 %), posición 9,9. En 16 meses: el máximo fue junio de 2026 (138 vistas/día), septiembre bajó a 79 y octubre va en 110 |
| 2026-10-14 | Search Console (API, consultas) | el taller sube: «taller de bicicletas» posición 27,3 → 11,6 con el doble de vistas, «taller bicicletas» 16,3 → 5,8, «arreglo de bicicletas» 19,1 → 4,8, «reparacion de bicicletas» 46,5 → 2,8, «taller de bicicletas cerca de mi» 47,2 → 2,4; la portada 16,0 → 7,0 (605 → 1.255 vistas, 22 → 43 clics); aparecen `/servicios` y `/guias/*` |
| 2026-10-14 | Search Console (interfaz) | 1.030 páginas indexadas en total (797 el 23-sep); filtrado al sitemap sólo 88 de ~1.400 (informe del 8-oct): el 8-oct cambiaron 1.264 direcciones de producto y las viejas responden 301, Google las recorre de a poco |
| 2026-10-14 | Search Console (inspección de URL, `web_presence_urls`) | de 807 direcciones del sitemap revisadas: 373 indexadas, 330 descubiertas sin rastrear, 86 que Google no conoce, 9 «noindex» y 7 «alternativa» con último rastreo de agosto–septiembre (la tienda Flutter; hoy responden `index,follow`) |
| 2026-10-14 | GA4 (interfaz) | desde el 23-sep: sesiones orgánicas +66 % por día, sesiones con interés 65 % → 80 %, aparece el canal «AI Assistant», 1 compra real (WEB-26-00021); «Directo» inflado por las visitas propias (Seattle) |
| 2026-10-29 | Search Console (API, `web_presence_search_daily`, al 28-oct) | octubre 1→28 es el mejor mes en 16: 139 clics y 4.621 vistas (165 al día; junio, el máximo anterior, 138), posición 11,8. Por semana: 60 vistas al día (14-sep) → 168 (12-oct) → 217 (19-oct) → 236 (26→28-oct); clics 7 → 45 → 38 → 23 en tres días |
| 2026-10-29 | Search Console (API, páginas, octubre contra septiembre) | portada 1.506 → 2.070 vistas y 52 → 101 clics, posición 12,0 → 6,4; `/servicios` 7 → 105 vistas en posición 5,9 y 0 clics; guías 469 vistas, 2 clics, posición 6; categorías 6 → 412 vistas en **posición 35** (5 clics); fichas 808 → 1.731 vistas, 30 clics, posición 12; unas 30 direcciones viejas `/productos/<uuid>` (301 a la nueva) suman 780 vistas en posición 26. Páginas distintas con vistas: 343 en septiembre, 712 en octubre (1.117 en junio, la tienda Flutter); búsquedas distintas 195 → 363, el máximo |
| 2026-10-29 | Search Console (API, consultas por familia y semana) | «taller», arreglo, reparación y mantención: 67–83 vistas por semana a inicios de septiembre en posición 13–27 → 125–154 desde el 21-sep en posición ~7, con 2–6 clics por semana; «tienda» y «bicicletas viña del mar»: 30–52 → 78–98 vistas, 4–9 clics; repuestos: 28–51 → 101–237 vistas (desde la tienda HTML del 8-oct) en posición ~40 y 0–2 clics; la marca «viñabike» 2–8. Sólo 1.318 de las 4.621 vistas de octubre traen la consulta (Google oculta las raras) |
| 2026-10-29 | Search Console (inspección de URL, `web_presence_index_daily`) | sitemap de 1.323 direcciones (1.238 fichas, 70 categorías, 6 guías, 8 páginas y la portada; leído por Google el 28-oct): indexadas 598 de 1.283 (47 %) el 14-oct → 812 de 1.323 (61 %) el 29-oct. Portada, páginas y guías 15/15; categorías 56/70; fichas 741/1.238 (365 descubiertas sin rastrear, 115 que Google no conoce). Las 14 «noindex» y 8 «alternativa» son lecturas de la tienda Flutter (último rastreo jul–sep): en vivo responden `index,follow` con su canonical |
| 2026-10-29 | GA4 (API, `web_presence_traffic_daily`, sólo Chile) | octubre 1→28: 263 sesiones (máximo; julio 155), 165 orgánicas (julio 132), 24 de «AI Assistant» (antes 0–4 al mes), 70 % con interés; eventos: 851 `view_item_list`, 234 `view_item`, 13 `contact`, 6 `begin_checkout`, 3 `add_to_cart`, 1 `purchase` |
| 2026-11-11 | Search Console (API, `web_presence_*`, 26-ago→22-sep contra 14-oct→10-nov) | clics 68 → 163, apariciones 2.222 → 5.884, posición 12,6 → 11,9, clics por aparición 3,1 % → 2,8 %. Noviembre 1→10: 6,3 clics y 217 apariciones al día, el máximo de 16 meses (octubre 4,9 y 169). Por tema: taller 336 → 581 apariciones, puesto 17 → 7, clics 4 → 10; tienda en Viña 101 → 290, 12,3 → 7, 3 → 20; repuestos genéricos 204 → 712, 33 → 39, 2 → 3. «taller de bicicletas viña del mar»: puesto 3, 116 apariciones, 3 clics. Sólo el 28 % de las apariciones trae la consulta. Clics por tipo: portada 96, fichas 48 (puesto 16), categorías 11 (puesto 34), servicios y guías 7 de 859 apariciones (puesto 6) |
| 2026-11-11 | Search Console (inspección de URL, `web_presence_index_daily`) | sitemap de 1.345: indexadas 598 de 1.283 (47 %) el 14-oct → 1.082 (80 %) el 11-nov; quedan 152 descubiertas sin indexar, 77 que Google no conoce, 14 rastreadas sin indexar y 15 «noindex» de la tienda Flutter |
| 2026-11-11 | Search Console (interfaz) | todas las conocidas: 1.455 indexadas y 3.107 no (797 y 2.425 el 23-sep); métricas web principales en celular: 94 buenas, 0 mejorables, 0 lentas (escritorio sin datos); fragmentos de productos y fichas de comerciante 55 válidas, 0 con error; migas 84/0; enlaces internos 21.976 (17 el 23-sep), externos 1 (bicicletaz.com, texto «sitio web»); acciones manuales: ninguna |
| 2026-11-11 | GA4 (interfaz, 14-oct→10-nov, todo el sitio) | 416 sesiones: google 210, directo 100, chatgpt.com 52, accounts.google.com 15, bing 14, gemini.google.com 5. Desde ChatGPT se llega a 31 páginas distintas, casi todas fichas y categorías de repuestos. Personas por evento: 300 en total, 267 `view_item_list`, 206 `view_item`, 6 `add_to_cart` (13 veces), 2 `view_cart` (3), 0 `begin_checkout`, 17 `contact` (20) |
| 2026-11-11 | GA4 (API, sólo Chile) y base | sesiones 103 → 337 (26-ago→22-sep contra 14-oct→10-nov), orgánicas 75 → 203, asistentes de IA 0 → 57, con interés 66 % → 61 %. Pedido web real WEB-26-00022 (11-nov, corona Deckas 38T AE0118): esa ficha tuvo 24 apariciones y 0 clics en Google y 3 visitas desde ChatGPT. Reseñas de la ficha: 36 (4,4) el 8-oct → 42 (4,5); 21 pedidos de reseña por WhatsApp desde el 5-nov y 3 reseñas de 5 estrellas en las 24 h siguientes al primer envío. Informe con gráficos: «Viñabike en Google» (artifact `5oabsvDAuafHyZGteuskyM`) |
| 2026-11-15 | Search Console (API, `web_presence_*`, 26-ago→22-sep contra 18-oct→14-nov) | clics 68 → 162, apariciones 2.222 → 6.231, posición 12,6 → 11,9, clics por aparición 3,1 % → 2,6 %. Contra la lectura del 11-nov (14-oct→10-nov): los mismos clics (163) y 6 % más apariciones. Noviembre 1→14: 6,1 clics y 230 apariciones al día, el máximo de 16 meses. Por tema: taller 336 → 580 apariciones, puesto 17 → 7,1, clics 4 → 11; tienda en Viña 103 → 327, 11,7 → 7,6, 3 → 19; repuestos 202 → 782, 33,6 → 38,6, 2 → 4 (el «antes» por tema difiere un poco del 11-nov porque la regla de temas se rehízo). «taller de bicicletas viña del mar»: puesto 2,1, 108 apariciones, 5 clics. Por tipo: portada 92 clics (puesto 6,1), fichas 47 (15,8), categorías 13 (33,4), servicios y guías 8 de 898 apariciones (0,9 %). El 28 % de las apariciones trae la consulta |
| 2026-11-15 | Search Console (inspección de URL, `web_presence_index_daily`) | sitemap de 1.345: indexadas 1.082 (80 %) el 11-nov → 1.272 (95 %) el 15-nov; quedan 23 descubiertas sin indexar, 10 que Google no conoce, 19 rastreadas sin indexar (Nosotros, categorías como accesorios, herramientas, tubeless y rotores, y algunas fichas) y 15 «noindex» de la tienda Flutter. Un error 5xx en una ficha de maza Eclipse leída el 12-nov: en vivo responde 200 |
| 2026-11-15 | Search Console (interfaz) | todas las conocidas: 1.570 indexadas y 2.943 no; métricas web principales en celular 94/0/0; fragmentos de productos y fichas de comerciante 31 válidas y 0 con error (55 el 11-nov: el gráfico subió a ~115 hacia el 22-oct y bajó desde ahí; es una muestra, y la inspección de una ficha rastreada el 14-nov trae los dos elementos válidos); migas 58/0 (84); enlaces internos 33.754 (21.976), externos 5 desde 2 sitios: facebook.com 4 y bicicletaz.com 1; acciones manuales y problemas de seguridad: ninguno |
| 2026-11-15 | GA4 (interfaz, 18-oct→14-nov, todo el sitio) | 441 sesiones, 61 % con interés: búsqueda orgánica 236, directo 107, asistentes de IA 65, referencias 17, social 16. Por origen: google 221, directo 107, chatgpt.com 60 (a 38 páginas), accounts.google.com 16, bing 13, ig 11, gemini.google.com 5. Personas por evento: 308 en total, 275 `view_item_list`, 226 `view_item`, 8 `add_to_cart` (15 veces), 4 `view_cart` (6), 1 `begin_checkout` (3), 0 `purchase`, 19 `contact` (22). El aviso de GA4 «page_view bajó a 11 el 20-oct» no es un corte de medición: ese día los clics de Google (3) y las visitas orgánicas (4) coinciden; fue un día flojo |
| 2026-11-15 | GA4 (página de destino del 11-nov) y base | El pedido WEB-26-00022 se pagó en Mercado Pago un minuto después de crearse (16:47 de Chile) y no tiene `purchase` en GA4; el de octubre (WEB-26-00021) sí. Ese día una visita empezó en su `/pedido/<id>`, de un navegador que ya conocía el sitio: es el regreso desde Mercado Pago en otra pestaña o navegador (en la misma pestaña habría seguido la visita del pago y la página tendría el acceso). La página guarda el acceso al pedido en `sessionStorage` y, sin él, muestra «Esta sesión no tiene acceso a ese pedido» y no mide ([checkout](../paginas/checkout-y-pedidos.md#trampas)). Reseñas: 43 (4,6); 25 pedidos de reseña por WhatsApp del 5 al 14-nov (8 omitidos). Informe actualizado en el mismo artifact |
| 2026-11-16 | Search Console (API, `web_presence_search_terms`, 21-sep→18-oct contra 19-oct→15-nov) | categorías: 158 → 750 apariciones, 3 → 13 clics, puesto 38,1 → 32,8, 28 → 54 páginas con apariciones. Las páginas por medida o marca van más arriba que su categoría: neumáticos aro 26 en 21,6 (madre 34,9), llantas aro 26 15,0 (38,8), neumáticos aro 29-700c 19,2, neumáticos Kenda 12,0. Búsquedas genéricas de repuestos, de todo Chile: «cámara bicicleta aro 26» 43,6 (30 apariciones, 0 clics), «repuestos de bicicletas» 30,1, «neumático bicicleta aro 26» 28,3, «dirección bicicleta» 36,1, «caliper de freno bicicleta» 61,4; las de un modelo exacto salen arriba: «kenda kinetics 26 x 2.35» 1,9 (2 clics), «maza hassns pro 7» 8,3. En vivo las categorías ya tienen el título de la búsqueda («Cámaras de bicicleta aro 26 desde $ 3.990», 959 palabras): lo que falta es autoridad (enlaces de otros sitios: 5 desde 2 sitios el 15-nov) y surtido |
| 2026-11-24 | Search Console (API, `web_presence_*`, 26-ago→22-sep contra 27-oct→23-nov) | clics 68 → 178, apariciones 2.222 → 7.015, posición 12,6 → 11,9, clics por aparición 3,1 % → 2,5 %. Noviembre 1→23: 6,5 clics y 258 apariciones al día, el máximo de 16 meses; la semana del 16-nov, 50 clics y 306 apariciones al día, la más alta. Por tema: taller 336 → 589 apariciones, puesto 17,0 → 7,5, clics 4 → 16; tienda en Viña 103 → 387, 11,7 → 7,4, 3 → 17; repuestos 202 → 1.127, 33,6 → 32,1, 2 → 6. «caramayolas», nueva: 105 apariciones en el puesto 10,2 y ningún clic. Por tipo: portada 84 clics (puesto 6,0), fichas 68 (12,2), categorías 16 (30,5), servicios y guías 9 de 975 apariciones (0,9 %). El 31 % de las apariciones trae la consulta |
| 2026-11-24 | Search Console (inspección de URL, `web_presence_urls`) | sitemap de 1.398: indexadas 1.242 (89 %; 95 % el 15-nov). No se perdió nada: de las 1.258 que ya estaban, Google tiene 1.195 (95 %); de las 140 nuevas desde el 16-nov, casi todas a pedido (Topeak, VP, OnGuard, Leatt, Radical, Smith, Royal Baby), tiene 47. Quedan 91 descubiertas sin indexar, 30 que no conoce y 18 rastreadas sin indexar |
| 2026-11-24 | Search Console (interfaz) | todas las conocidas: 1.657 indexadas y 2.886 no; métricas web principales en celular 66/0/0; fichas de comerciante y fragmentos de productos 28 válidas y 0 con error, con dos avisos no críticos que son a propósito (sin `hasMerchantReturnPolicy` ni `shippingDetails` en la oferta, 28; ver [datos estructurados](../paginas/datos-estructurados.md)) y 5 fichas sin GTIN ni marca; migas 60/0; enlaces internos 42.937, externos 16 desde 2 sitios (facebook.com 15, bicicletaz.com 1); acciones manuales y seguridad: ninguno; Eliminaciones: el arriendo NNV11 quedó «Temporarily removed». Informe nuevo **«Rendimiento en las funciones de IA de la Búsqueda»** (`/performance/search-analytics/ai`): 1,28 mil apariciones en los resúmenes con IA en 3 meses, en 354 páginas; portada 341, guía de mantención 166, cadena 87, pinchazos 36, servicios 27, frenos 21, rueda chueca 17. Las guías aparecen ahí y casi no reciben clics: Google responde arriba con lo nuestro |
| 2026-11-24 | GA4 (interfaz, 27-oct→23-nov, todo el sitio) | 510 sesiones, 58 % con interés: orgánica 274, directo 119, asistentes de IA 83, social 19, referencias 15. Por origen: google 258, directo 119, chatgpt.com 80 (a 50 páginas; la biela americana de 165 mm es la que más recibe), bing 16, ig 14, accounts.google.com 13, gemini.google.com 3. Personas por evento: 358 en total, 306 `view_item_list`, 285 `view_item` (inflado, ver la fila siguiente), 13 `add_to_cart` (22 veces), 7 `view_cart` (9), 3 `begin_checkout` (6), 3 `add_shipping_info`, 2 `add_payment_info`, 0 `purchase`, 23 `contact` (30). El 23-nov, dos personas de Chillán y Santiago eligieron el despacho y la de Chillán también el pago, y la base no tiene pedido: ese día se agregaron al carro un neumático RideXC Comp 26 de $10.000 y una cámara de 12 ½, y el despacho de una compra de hasta $29.999 cuesta $7.490 a Santiago y $10.490 al sur. El aviso «alza de Estados Unidos» del 22-nov es Seattle: 2 usuarios con 531 de los 709 eventos del día |
| 2026-11-24 | GA4 (Compras de comercio electrónico) y tienda | `view_item` inflado: 281 de 764 (37 %) son la cámara Maxxis aro 29 válvula auto (4717784040202), sin ningún carro. Del 17 al 23-nov la cámara sumó 119 y la portada tuvo 118 vistas: cada visita a la portada la cuenta. Causa en [medición](../paginas/medicion.md#trampas) |
| 2026-11-24 | Merchant Center | sin cambios: «Información engañosa», suspendida y sin más revisiones (la del 27-dic-2025 fue la última); 56 productos, 0 aprobados. Estadísticas › Resumen, 28 días: clics de producto 0; clics orgánicos a la tienda online 190 (+48,4 %) y al local 20 (−31,0 %). Search Console ofrece asociar esa cuenta («Merchant opportunities»): no se asocia una cuenta suspendida |
| 2026-11-24 | Base | reseñas 44 (4,6), 43 el 15-nov; pedidos de reseña por WhatsApp del 5 al 24-nov: 42 enviados y 14 omitidos, 17 de ellos desde el 15-nov, que trajeron una sola reseña. Pedidos web reales: siguen 2, el último WEB-26-00022 del 11-nov. Informe actualizado en el mismo artifact |
| 2026-11-28 | GA4 (interfaz, 21→29-nov, todo el sitio), Search Console y base | Las bicis de niño a una semana de publicadas. Categoría «Bicicletas»: 13 vistas de 10 personas (Santiago 4, Viña del Mar 4, Los Ángeles 2, Maipú 1, Mendoza 1, Seattle 1), unos 10 s cada una; ninguna visita empezó ahí: llegaron por el menú, en visitas que venían de Google (8 vistas, 7 personas), ChatGPT (3) y Bing (2). «Bicicletas para niños»: 0. Las 11 fichas: 1 vista (Crown aro 24 gris, Los Ángeles, 1 min 31 s). Ninguna bici al carro y ningún pedido web desde el 21-nov. Search Console (21→27-nov): 10 apariciones y 0 clics (categoría 4, Crown 24 roja 4, Chipmunk 12 azul 1, Freestyle 16 roja 1). Indexación: «Bicicletas» indexada (leída el 22-nov, «sin sitemap de referencia»), «Bicicletas para niños» «URL is unknown to Google», 5 de 11 fichas indexadas (una por modelo) y 6 «descubiertas, sin indexar». La causa, en [seo-tecnico](../paginas/seo-tecnico.md#trampas) |
| 2026-11-29 | Search Console (interfaz) | Sitemap reenviado tras publicar el arreglo: «Success», leído el mismo día, 1.395 páginas descubiertas (1.387 el 28-nov). Indexación pedida y aceptada para `/productos/categoria/bicicletas-para-ninos` y seis fichas de Royal Baby (Crown 24 gris, Crown 20 gris y verde, Freestyle 16 amarilla y azul, Chipmunk 12 rosa); antes del pedido, tres decían «URL is unknown to Google» y cuatro «Discovered - currently not indexed» |
| 2026-11-29 (noche) | Search Console (inspección de URL, `web_presence_urls`), GA4 e Instagram | A horas de pedir la indexación: «Bicicletas para niños» pasó de «URL is unknown to Google» a indexada (leída el 29-nov 05:23) y las fichas de Royal Baby de 5 a 9 de 11 indexadas (faltan Freestyle 16 amarilla, «unknown», y azul, «discovered»). Guía de Lo Vásquez: indexada (leída el 27-nov) y con 34 apariciones el 28-nov en el puesto 6,2, sin clics; las bicis de niño suman 16 apariciones del 23 al 28-nov (Crown 24 roja 9, puesto 7,2). GA4 procesado, 17→29-nov: la guía 13 vistas de 9 personas (Google 7 vistas de 3, directo 3, ChatGPT 2, Bing 1); «Bicicletas para niños» 0; «Bicicletas» 13 vistas de 10 personas, igual que el 28-nov. Las historias de Instagram de esa tarde todavía no aparecen procesadas (ninguna fila `instagram / social`; sí `ig / social`, el enlace de la biografía: 13 vistas de 5 personas del 27 al 30-nov). En vivo, a las 00:23 del 30-nov de Chile: 4 personas en 30 minutos, 4 vistas de la guía, 2 de «Bicicletas para niños» y 2 de la portada; de las 4, una es de Dublín (el revisor de enlaces de Meta) y otra de Seattle (el dueño). Instagram cuenta 7 toques al enlace de la primera historia de Lo Vásquez en 5 horas |
| 2026-11-30 (tarde) | GA4 (procesado, 29→30-nov), Meta Business Suite y base | Las dos historias del 29-nov, a unas 18 h, todavía vivas. Instagram (Business Suite › Estadísticas › Contenido): Lo Vásquez rehecha, 118 personas, 142 vistas y 3 toques al enlace, sin respuestas; la primera versión, ya borrada, llevaba 98 personas, 129 vistas y 7 toques. «Prepara tus regalos» rehecha, 131 personas, 151 vistas, 1 toque y 1 vez compartida. La publicación del feed de Lo Vásquez: 173 personas, 382 vistas, 7 me gusta, 1 comentario, 2 compartidas, 3 guardadas y 1 seguidor. GA4 `instagram / social`: 15 sesiones; `lo_vasquez_2026` 12 y `navidad_2026` 3. Sin Seattle (el dueño, 4), Dublín (1) ni Prineville (1, centro de datos de Meta) quedan 9 visitas reales de Chile, todas de Lo Vásquez: Valparaíso 3, Viña del Mar 3, Santiago 2 y Quintero 1. La mayoría duró segundos; las 2 de Santiago, unos 2 minutos. Una siguió a `/pagina/packs-lo-vasquez`. De la historia de regalos no queda ninguna visita real comprobada: en «Bicicletas para niños» hubo 1 vista de Santiago y 1 de Valparaíso, de pocos segundos. Ninguna bici de niño al carro. Base: 0 pedidos web y ningún WhatsApp que venga de las historias (el único que nombra Lo Vásquez es un cliente del taller) |
| 2026-12-05 | Search Console (API y consola), GA4, Merchant y base | 7-nov→4-dic: 227 clics y 9.489 apariciones (339 al día), puesto 11,8 (27-oct→23-nov: 178 y 7.015). Noviembre cerró en 7,13 clics al día, el mejor mes completo de 16; diciembre 1→4 va en 12,75. Del 28-nov al 4-dic, 85 clics (64 la semana anterior): 30 de la guía «En bici a Lo Vásquez» (892 apariciones en el puesto 6,4; 0 la semana anterior), que el Resumen de Search Console señaló como página con más impresiones que lo normal; la portada, 31. Sitemap 88 % (1.222 de 1.387): las de antes del 16-nov, 95 %; las 183 nuevas, 44 %. Consola: 1.666 indexadas, 120 rápidas en celular y 0 lentas, fichas de comerciante 79 y fragmentos de productos 75 válidos sin errores, enlaces igual que el 24-nov (16 desde 2 sitios), sin sanciones; funciones de IA, 59 clics y unas 2 mil apariciones en 3 meses. GA4, todo el sitio: 686 sesiones (google 344, directo 167, chatgpt.com 92 a 51 páginas, Instagram 35), 490 personas: 14 al carro, 7 empezaron a pagar, 4 eligieron despacho, 3 eligieron cómo pagar y 0 compraron. Base: el 29-nov un pedido de $18.000 más $7.490 de despacho a Santiago quedó sin pagar y se anuló solo; los 3 pedidos web de la tienda van a Santiago. Reseñas 45 (4,6): 20 pedidos de reseña desde el 24-nov trajeron una. Merchant: suspendido y sin más revisiones, 44 productos y 0 aprobados; 248 clics orgánicos a la tienda (+52 %) y 31 al local (+15 %). Informe actualizado en el mismo artifact, ahora con la semana página por página |
| 2026-12-28 | Google, los resultados mismos (Chrome del dueño, `hl=es-419&gl=cl`), y Search Console tipo «Imagen» | con seis búsquedas iguales para dos tiendas (`site:` y «cuadro enduro 715», «horquilla», «casco», «neumatico 29», «cadena kmc», o sólo el dominio): Viñabike, 18 de 45 resultados con foto y 0 tiras; la otra, 34 de 45 y 4. Se cuenta un resultado con foto si dentro de su bloque hay una imagen de 60 px o más, después de bajar la página entera, porque Google las trae al llegar. Imagen: 20 clics y 4.110 apariciones en 16 meses, posición 31; 15 y 3.150 en 3 meses. Google Imágenes, 34 fotos de 31 categorías | [SEO técnico](../paginas/seo-tecnico.md#la-foto-al-lado-del-resultado-2026-12-28) |
| 2026-12-31 | GA4 (administración) y la etiqueta de Google | `contact` marcado como evento clave; `accounts.google.com` y `mercadopago` en las referencias no deseadas, publicado como versión 3 del contenedor | [medición](../paginas/medicion.md#eventos-clave) |

Las cifras de la base del informe «Viñabike en Google» salen de
`scripts/knowledge/informe_google.sql`: ventanas, meses, semanas, indexación,
visitas, temas, búsquedas, tipos de página y pedidos, con «ahora» calculado
desde el último día que entregó Search Console. Lo demás se lee a mano en las
consolas. El 2026-11-15 hubo que rehacer y validar esas definiciones contra la
lectura anterior porque la consulta había quedado en una carpeta temporal.
Desde el 2026-11-24 la consulta también trae el `nombre` de cada tema y tipo de
página, en el orden de las tablas: sin él, la primera columna de «Qué búsquedas
crecieron» y «Qué páginas traen los clics» salía con «—», porque el archivo del
15-nov los había agregado a mano. Desde el 2026-12-05 trae además `destacadas`:
los 7 días que terminan en el último día de Search Console contra los 7
anteriores, todo el sitio y las 5 páginas con más clics (así se vio la guía de
Lo Vásquez sin sumar a mano). `informe_google_negocio.sql` trae reseñas, pedidos
de reseña, pedidos web de 60 días y el despacho de una compra chica. Las dos
consultas siguen siendo el paso 4 de la revisión de cada dos días. El informe
aparte se retiró el 2026-12-05, cuando todo pasó a Sitio Web › Reportes, y con
él `armar_informe_google.py`, que juntaba sus datos con las lecturas a mano.

## El informe cada dos días

El dueño, 2026-12-05: «vuelve a analizar el rendimiento de google search
console, analytics y merchant. Y deja una tarea programada para hacerlo cada 2
días. No debería estar diciéndote a cada rato que lo hagas». Y esa misma tarde:
«Podemos crear un nuevo submódulo ahí en el módulo de sitio web, que sea de
reportes? Y que esté toda la estadística de analytics, console y merchant?».
Lo hace la tarea programada `vinabike-presencia-semanal` del Mac (el nombre
quedó de cuando era semanal), cada dos días a las 03:30 hora del Mac (08:30 de
Chile en verano), y lo que deja se ve en el ERP, **Sitio Web › Reportes**
([medición](../paginas/medicion.md)). Éste es su procedimiento; si el texto de
la tarea y éste no coinciden, manda éste, y lo que se mejore se mejora aquí.

1. **La base.** En `web_presence_runs`, si no hay un `collect` correcto en las
   últimas 30 h, se pide uno (`select public.invoke_web_presence_collect('collect')`,
   escritura confirmada) y se espera su fila antes de leer. Analytics ya no se
   lee a mano: visitas por canal, páginas de entrada y el camino hasta la
   compra en personas los trae `collect`.
2. **Las consolas sin API, en el Chrome del dueño** (extensión, cuenta `/u/2`).
   Si Chrome no responde, no se insiste: Reportes sigue mostrando la lectura
   anterior con su fecha, y la nota y el aviso lo dicen.
   - Merchant: `mc/overview?a=5635601285&authuser=2` (estado, productos,
     aprobados) y `mc/reporting/performance/summary` (clics a la tienda online
     y al local, con su cambio). El texto de esa página no trae las cifras del
     resumen: se leen en una captura. El «Total de clics» de la Vista general
     es la suma de tienda online y local, no ventas de Shopping.
   - Search Console: Resumen (indexadas, celular rápidas, mejorables y lentas,
     fragmentos de productos y fichas de comerciante válidos y con error),
     Enlaces (externos y sitios que enlazan), Acciones manuales, Problemas de
     seguridad y «Rendimiento en las funciones de IA» (clics y apariciones
     redondeadas, 3 meses).
   - **Ficha de Google Maps** (desde el 2026-12-25; por ahí llegan más
     clientes que por el sitio):
     `google.com/local/business/u/2/1449166169386837611/promote/performance`.
     El mes en curso contra los anteriores: interacciones, y cada pestaña
     (llamadas, WhatsApp, cómo llegar, sitio web). Guarda seis meses. En
     `business.google.com/u/2/reviews`, cuántas reseñas hay sin responder; no
     se responde ninguna sin el sí del dueño. La página muestra 10 por vez y no
     da el total: se pasan las páginas y se suman los botones «Reply»
     («Responder»), que las respondidas no tienen.
   - **Instagram** (Meta Business Suite › Estadísticas,
     `business.facebook.com/latest/insights/overview`, 30 días, que es lo que
     trae puesto): alcance, conversaciones, porcentaje respondido y qué
     publicación llegó a más gente. La página abre en Facebook: se cambia a
     Instagram en el selector de arriba, y vuelve a Facebook cada vez que se
     recarga. Los seguidores ya los trae la base. No se abre ningún chat:
     abrirlo lo marca como leído.
3. **Guardar las lecturas** en una sola llamada (escritura confirmada):
   `select public.web_presence_record_readings_v1('vinabike', date '<día de Chile>', '[…]'::jsonb)`.
   Cada lectura lleva `source` (`search_console` o `merchant`), `key`,
   `label`, `figure` (la cifra, hasta 24 caracteres) y/o `detail` (hasta 240),
   `change_pct` cuando la consola da el cambio, y `tone` (`ok`, `warning`,
   `danger` o `neutral`). Las claves se repiten para poder comparar:
   `search_console` → `velocidad`, `datos_producto`, `sanciones`, `indexadas`,
   `enlaces`, `ia`; `merchant` → `estado` (sin `figure`: es la línea del
   estado), `productos`, `aprobados`, `clics_tienda`, `clics_local`. La
   función reemplaza las del mismo día y de la misma fuente.
4. **Leer la base para el análisis:** `scripts/db/query.sh production --file
   scripts/knowledge/informe_google.sql` (ventanas, meses, semanas, búsquedas,
   páginas, `destacadas`: la última semana página por página, indexación,
   `renombres` y visitas), `scripts/knowledge/informe_google_negocio.sql`
   (reseñas, pedidos web y despacho), y el camino a la compra de
   `web_presence_funnel` (`period_days` 28, `actual` contra `anterior`). Una
   baja de páginas indexadas se compara primero con `renombres`: las fichas
   que cambiaron de dirección porque cambió su nombre, y cuántas ya tomó
   Google con la nueva. Comparar con la nota
   anterior de `web_presence_notes` (`source` `analisis-google`).
5. **La nota** («Lo que vi», arriba en Reportes): una fila en
   `public.web_presence_notes` con kind `analisis`, day = la fecha de Chile,
   source `analisis-google` y source_key `analisis-google:<fecha>`, el
   `tenant_id` de `public.tenants` (subdomain `vinabike`), comillas de dólar y
   `on conflict (tenant_id, source_key) do update set title = excluded.title,
   body = excluded.body`; se lee de vuelta. `title`: menos de 120 caracteres
   con lo más importante. `body`: 6 a 12 líneas sin markdown, en español de
   Chile simple; las que empiezan con «• » son lo que se ve (las 4 semanas
   contra las anteriores, la última semana página por página, indexación,
   visitas y el camino a la compra, Merchant, qué cambio nuestro pudo causar
   qué) y las que empiezan con «→ » son 1 a 3 acciones concretas («Lo que
   haría»). Una compra pagada que Analytics no contó se dice: la franja de
   Reportes cuenta las de `online_orders`. Lo de Google Maps e Instagram va en
   dos líneas de la nota, con su cifra anterior: `web_presence_record_readings_v1`
   sólo guarda Search Console y Merchant.
   Lo primero de la nota es lo que trae clientes al local, no lo que más se
   movió: el 2026-12-25 la ficha de Google Maps dio 159 interacciones en el mes
   (98 «cómo llegar», 28 llamadas) y el sitio, 25 personas que tocaron un
   contacto.
6. **El aviso** al teléfono del dueño: dos líneas con lo que más cambió desde
   la nota anterior y «Sitio Web › Reportes».

La tarea no hace commits ni publica nada: si aprende algo (una trampa de una
consola), lo deja en su resumen para la sesión siguiente, que lo escribe aquí.

**Historia:** hasta el 2026-12-05 el resultado de esta revisión era el informe
aparte «Viñabike en Google» (artifact `5oabsvDAuafHyZGteuskyM`, tipo
Dashboard, armado con `scripts/knowledge/armar_informe_google.py` y lecturas
de GA4 a mano). Quedó con la lectura del 5-dic y un aviso de que ahora todo
vive en Reportes; ya no se actualiza.

## Cómo leerlas sin equivocarse

- **Search Console, indexación:** la vista por defecto suma todas las URL que
  Google conoce (redirecciones, alternativas, viejas). Para juzgar la
  publicación, filtrar **al sitemap enviado** y anotar la fecha del informe junto
  a la del build (`/release.json`). Sumar las filas de motivos en vez de leer la
  tarjeta redondeada.
- **GA4, de dónde vienen:** «Seattle, Estados Unidos» es el Mac del dueño y
  todo lo que corre en él, no clientes. Un aviso automático de GA4 de «alza de
  tráfico de Estados Unidos» casi seguro es una ronda de trabajo en el sitio.
  Agregar «Nombre de host» o «Ciudad» como dimensión secundaria antes de
  concluir.
- **GA4, personas y veces (2026-11-11):** el informe Eventos trae «Recuento de
  eventos» y «Usuarios totales»; el embudo de Presencia en internet sumaba lo
  primero (hasta el 2026-12-05: Reportes pide las personas por período). «11 agregaron al carro» eran 13 veces de 6 personas, y sólo 2
  abrieron el carro. Para hablar de personas se lee la columna de usuarios.
- **GA4, «Referral» de accounts.google.com:** es la vuelta del inicio de sesión
  con Google del portal `/cuenta`, no otro sitio que enlace (15 sesiones del
  14-oct al 10-nov). Se saca con la lista de referencias no deseadas del flujo
  web, un ajuste de la cuenta de Analytics que decide el dueño.
- **GA4, lo que llega de una historia de Instagram (2026-11-29):** el mismo
  día no está en los informes; sólo se ve en «Tiempo real». Ahí, una visita
  desde **Dublín** minutos después de publicar es el revisor de enlaces de
  Meta, no un cliente, y Seattle es el dueño probando el botón. **Prineville
  (Oregón)** también es Meta: ahí tiene un centro de datos, y su visita de
  6 s llegó con `navidad_2026` (2026-11-30). El 2026-12-15 el mapa mostró
  además un punto en el **norte de Suecia** minutos después de publicar; Meta
  tiene un centro de datos en Luleå (la ciudad no se leyó). Las visitas reales
  se cuentan con `sessionSourceMedium` × `city` en Adquisición de tráfico,
  filtradas por `instagram`, sacando esas ciudades. Lo que se
  compara al día siguiente es `instagram / social` (el enlace de las
  historias, con `utm_campaign`) contra los «Link clicks» que cuenta
  Instagram; `ig / social` es el enlace de la biografía. La recolección diaria
  (`web_presence_landing_daily`) guarda canal y página de entrada, no campaña
  ni `utm_content`: dos historias se separan en «Reportes» sólo si cada una
  lleva a una página distinta; si llevan a la misma, se miran en GA4.
- **GA4, compras de hoy:** el informe «Hoy» no muestra una compra hasta horas
  después: el pedido de las 16:46 del 11-nov no aparecía a las 20:56. La fuente
  de una venta se mira al día siguiente.
- **GA4, de qué asistente de IA:** el canal «AI Assistant» no dice cuál; con
  «Origen de la sesión» como dimensión secundaria en Adquisición de tráfico,
  y en «Página de destino» con el mismo origen y la búsqueda de la tabla
  (`chatgpt`), sale a qué páginas llegan (2026-11-11).
- **GA4, vistas por título de página (2026-11-11):** no sirven para comparar
  octubre con septiembre. Del 4 al 6 de octubre la tienda pasó de Flutter, cuyo
  título de app era «Tienda» (`lib/main_store.dart`), al servidor HTML, que pone
  un título por página. Por eso la tarjeta «Vistas por título de página» de
  octubre dio «Productos para bicicletas» +5.566 % y «Tienda» −93 %: son las
  mismas páginas con otro nombre. A través de ese cambio se compara por «Ruta de
  la página» o por el total de vistas.
- **GA4, un producto que domina «abrieron un producto» sin un solo carro
  (2026-11-24):** antes de creer que es la ficha estrella, comparar sus vistas
  por semana con las vistas de la portada. La cámara Maxxis aro 29 sumaba el
  37 % porque la portada la contaba en cada visita ([medición](../paginas/medicion.md#trampas)).
  Mientras el período anterior incluya días hasta el 23 de noviembre, su
  «abrieron un producto» viene inflado y la baja no es real: el 2026-12-25 la
  revisión leyó 208 personas contra 280, con las visitas en alza. Los 28 días
  anteriores quedan limpios recién desde el 2027-01-19.
- **GA4, informes por dirección (2026-11-24):** con `?authuser=2#/a362547457p498064152/reports/explorer?`
  van `r=ecomm-product` (Compras de comercio electrónico, por artículo: vistos,
  al carro, comprados), `r=landing-page`, `r=top-events` y
  `r=user-demographics-detail`. `r=ecomm-purchases` no existe y cae en Inicio.
  En `params=` van las fechas (`_u.date00%3D20261123%26_u.date01%3D20261123`),
  la dimensión (`_r.explorerCard..seldim%3D%5B%22city%22%5D`) y la página
  (`_r.explorerCard..startRow%3D10`). La dimensión secundaria se agrega con el
  «+» que aparece al pasar el mouse junto al título de la primera columna; si
  el clic cae en el buscador de arriba, escribe ahí. La búsqueda de la tabla
  filtra también por esa columna y se aplica con Enter.
- **GA4, vistas de unas páginas por ciudad, día u origen (2026-11-28):**
  `r=all-pages-and-screens` es «Páginas y pantallas». En `params=`,
  `_r.explorerCard..filterTerm%3D<texto>` deja las rutas que lo contienen y
  `_r.explorerCard..seldim%3D%5B%22unifiedPagePathScreen%22%2C%22city%22%5D`
  agrega la segunda columna sin tocar el «+» (`city`, `date` o
  `sessionSourceMedium`). El origen es el de la visita, no el de la página:
  para saber si alguien **entró** por una página se mira `r=landing-page` con
  el mismo filtro. Así se vio que la categoría «Bicicletas» recibía gente de
  Google que había entrado por otra página. La herramienta del navegador
  oculta los parámetros de la dirección («REDACTED»); se leen con
  `decodeURIComponent(location.hash)`.
- **Search Console, resúmenes con IA (2026-11-24):** el informe «Rendimiento
  en las funciones de IA de la Búsqueda» (`/performance/search-analytics/ai`)
  cuenta aparte las apariciones en los resúmenes con IA y el modo IA. Explica
  las guías que aparecen arriba y casi no reciben clics. La tarjeta da miles
  redondeados («1.28K»).
- **Merchant, clics con la cuenta suspendida:** Estadísticas › Resumen separa
  los «clics de producto» (anuncios y fichas gratuitas, 0 con la cuenta
  suspendida) de los orgánicos «en tienda online» y «en tienda física», que
  son la búsqueda normal y la ficha del local. No son ventas de Shopping.
- **El informe no es un documento (2026-12-05):** el conector de documentos
  responde «deny» con `5oabsvDAuafHyZGteuskyM`. Es un artifact hecho con el
  tipo Dashboard: `get_artifact` con ese id da el slug
  (`26e579c2-71e9-4d1e-97b1-8f36193e7140`), y su contenido vive en su base
  (`db_list`, `db_get`, `db_write`, `db_str_replace`), no en archivos.
- **`query.sh` no deja un `select *` en una consulta que lee pedidos
  (2026-12-05):** «Star projection over sensitive table(s): online_orders» sale
  aunque el asterisco esté sobre otro CTE de la misma sentencia. Se nombran las
  columnas. Costó una corrida del informe.
- **Render:** la Prueba de resultados enriquecidos (pestaña HTML, lupa) muestra
  lo que Google pintó; Chrome con user agent de Googlebot no es lo mismo.
- **Inspección de URL y «Solicitar indexación»:** un enlace directo a
  `/search-console/inspect?...&id=<url>` responde 404 (con `/u/2/` o con
  `authuser=2`); se entra por el cuadro «Inspeccionar cualquier URL» de
  arriba (clic, escribir, Enter). La prueba en vivo tras «Solicitar
  indexación» tarda 30–45 s; la cuota es de unas 10 URL por día, así que se
  gastan primero en las que Google tiene fuera del índice (2026-10-08).
- **Reenviar el sitemap:** el campo «Ingresar URL del sitemap» no toma el
  texto si se lo enfoca por referencia; sí con clic en el campo (2026-10-08).
  La propiedad es de dominio, así que va la dirección completa
  (`https://vinabike.cl/sitemap.xml`): `sitemap.xml` solo responde «Invalid
  sitemap address», y tras cerrar ese aviso el campo guarda el texto viejo:
  borrarlo antes de escribir (2026-10-09).
- **La cuota de «Solicitar indexación» no vuelve a medianoche de Chile:**
  la gastada el 8-oct seguía agotada el 9-oct a las 04:50 (Chile)
  («Quota Exceeded»). Reenviar el sitemap no la gasta.
  Tampoco vuelve a medianoche del Pacífico (04:00 de Chile): seguía agotada
  a las 07:22. El 9-oct a las 18:16 (Chile) ya había vuelto: seis URL
  pedidas seguidas sin aviso. Calza con «24 h después de cada pedido» (se
  gastó el 8-oct entre 17:40 y 17:50), pero no se probó entre 07:22 y 18:16,
  así que la hora exacta sigue sin confirmar (2026-10-09).
  El 2026-10-24 a las 02:16 (Chile) la sexta pedida seguida dio «Quota
  Exceeded»: la cuota puede ser menor que 10, o contar pedidos de las 24 h
  anteriores que el wiki no registra. Anotar aquí cada tanda con su hora.
  El 2026-11-29 entre las 04:55 y las 05:20 (Chile) pasaron siete seguidas
  sin aviso: «Bicicletas para niños» y seis fichas de bicis, con el visto
  bueno del dueño. Sin pedidos en las 24 h anteriores, siete caben.
  El 2026-12-28 entre las 21:50 y las 21:58 (Chile) pasaron **diez** seguidas
  sin aviso, para que Google relea las fotos: la página de 715IND y Cuadros
  (las dos eran «URL is unknown to Google»), la ficha del cuadro negro S1, la
  portada, horquillas, cascos, neumáticos, componentes, `/servicios` y cadenas.
- **El aviso «Indexing requested» y el cuadro, de corrido (2026-11-29):**
  cerrar el aviso con «Dismiss», esperar 3 s y recién ahí enfocar el cuadro
  por referencia funciona en un solo paso; la referencia del cuadro no cambia
  entre una inspección y la siguiente, la del botón «Request indexing» sí.
  La interfaz dice «URL is unknown to Google» de fichas que la API de
  inspección da por «Discovered - currently not indexed»: para el dueño es lo
  mismo, Google todavía no las lee.
- **El cuadro «Inspeccionar cualquier URL» tras cerrar un aviso:** el primer
  clic en el cuadro justo después de «Descartar» no lo enfoca y el texto se
  pierde sin error (el encabezado sigue con la URL anterior). Funciona
  enfocarlo por referencia en un paso aparte, después de cerrar el aviso
  (2026-10-09).
- **Filas por página** en Search Console: el selector no toma clics en la
  opción; sí clic en el selector + tecla End + Return (500 filas).
- **PageSpeed:** la API sin clave responde 429; `pagespeed.web.dev` en Chrome
  funciona si la pestaña está al frente; en el navegador integrado con el panel
  oculto no termina nunca.
- **GA4:** un evento nuevo tarda ~24 h en aparecer y recién ahí se puede marcar
  como evento clave.
- **Merchant:** el formulario de soporte exige un ID de Google Ads; la cuenta de
  Viñabike no tenía (2026-09-23). Desde el 2026-10-09 tiene una, sin campañas,
  y con ella se mandó el pedido de revisión.
- La conexión Google guardada en el ERP sólo tiene scope de identidad: el
  centro SEO del ERP no ve Search Console hasta reconectarla con `webmasters`.
