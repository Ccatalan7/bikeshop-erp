# Registro del wiki del sitio web

Una línea por operación, la más nueva arriba: `fecha — operación — qué cambió`.
Operaciones: **ingesta**, **consulta archivada**, **revisión** (lint),
**corrección**.

- 2026-12-31 — corrección — [medición](paginas/medicion.md#eventos-clave): escribir al local cuenta como resultado en GA4, y
  volver de Google o de Mercado Pago ya no cuenta como una visita desde ahí. [Consola]
- 2026-12-31 — corrección — [estado](paginas/estado-y-pendientes.md): seis últimas unidades escondidas por un costo mal puesto
  vuelven a la tienda con su liquidación, sin tocar precio ni costo; otras diez esperan foto. [Prod]
- 2026-12-31 — publicación — [estado](paginas/estado-y-pendientes.md#hecho): en vivo la guía «Medidas de neumáticos de
  bicicleta», con el botón en la guía de pinchazos y las categorías Cámaras y Neumáticos apuntando a ella. [Prod]
- 2026-12-31 — corrección — [mapa](paginas/mapa-del-sistema.md), [rendimiento](paginas/rendimiento.md#borde-y-datos),
  [publicación](paginas/publicacion-y-despliegue.md): sale el caché de Cloudflare que ya nadie leía, y el esquema del mapa dice
  lo que se midió hoy: todas las páginas las responde el servidor HTML y Flutter queda de reserva. [Repo] [Prod]
- 2026-12-31 — capacidad — [editor](paginas/editor-del-sitio.md#bloques): bloques «Imagen» (rótulos sobre una foto) y «Tabla»,
  y «Productos» en lista o por medida, con lo que cada ficha dice que calza. Con ellos, la guía «Medidas de neumáticos de
  bicicleta», lista para publicar. «Sigue leyendo» parte por las guías que se enlazan. [Repo]
- 2026-12-31 — ingesta — [medidas de neumáticos](fuentes/medidas-de-neumaticos.md): 14 medidas en pulgadas y milímetros,
  comprobadas en Michelin, Schwalbe, Cycling UK y Sheldon Brown, y las dos válvulas. Una medida con fracción puede ser dos
  aros: la primera versión de la guía decía que no.
- 2026-12-31 — capacidad — [catálogo](paginas/catalogo-y-fichas.md#cuándo-sale-un-producto): la foto que le falta a un producto la saca quien está en el local, con su teléfono y sobre una hoja blanca; las del frente y del interior se suben en la misma página. Tres listas de fotos salen de lo que espera al dueño. [Repo]
- 2026-12-30 — capacidad — [checkout](paginas/checkout-y-pedidos.md#entrar-con-google-al-pagar-2026-12-30): «Continuar con Google» al
  pagar, con lo escrito y el carro intactos, y oculto donde Google lo rechaza; el login y el QR salen por el mismo camino. Tres
  fallas de Safari y del teléfono que se vieron al probarlo, en «Trampas». [Repo]
- 2026-12-30 — ingesta — [ingreso con Google](fuentes/ingreso-con-google.md): dónde rechaza Google el ingreso, cómo se reconoce hoy el
  navegador de otra app y cómo pide su botón.
- 2026-12-30 — revisión — [catálogo y fichas](paginas/catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15): la guía de tallas se guardó desde la app real; un cambio de un centímetro llegó a los dos colores y a la ficha de la tienda en el mismo minuto, y se devolvió. Sale de los pendientes. [Prod]
- 2026-12-30 — corrección — [rutas y navegación](paginas/rutas-y-navegacion.md): ocho menús del encabezado, por lo que más se vende y no de la Z a la A; ordenados en el editor. [Prod]
- 2026-12-30 — corrección — [rutas y navegación](paginas/rutas-y-navegacion.md): las subcategorías que se agregan a un menú entran de la A a la Z (la lectura ordenaba al revés), y quedan siete menús guardados como antes. [Repo] [Prod]
- 2026-12-28 — publicación — [SEO técnico](paginas/seo-tecnico.md#la-foto-al-lado-del-resultado-2026-12-28): lo de las fotos
  y la página de 715IND, en vivo; diez páginas pedidas a Google entre las 21:50 y las 21:58 de Chile `[Prod 2026-12-28]`.
- 2026-12-28 — corrección — [SEO técnico](paginas/seo-tecnico.md#la-foto-al-lado-del-resultado-2026-12-28),
  [datos estructurados](paginas/datos-estructurados.md), [rendimiento](paginas/rendimiento.md#imágenes),
  [catálogo](paginas/catalogo-y-fichas.md#modelos-con-tallas-y-colores-2026-11-20) y la ficha de Google: por qué nuestros
  resultados casi no llevaban foto (40 % contra 76 % de otra tienda), qué se creía y no era, y lo que quedó: una foto por
  página, su nombre en los listados, los colores de una lista corta, las fotos abiertas a Google y la página de 715IND.
- 2026-12-26 — capacidad — [merchant](paginas/merchant-y-perfil-de-google.md#ficha-de-google-business-profile-y-reseñas): cada reseña de Google queda con su cliente (29 de 51 reconocidas) y a quien ya la dejó no se le vuelve a pedir; la lectura mira cada hora si toca. [Prod]
- 2026-12-26 — corrección — [catálogo](paginas/catalogo-y-fichas.md#cuándo-sale-un-producto): el estado de un producto lo decide `catalog_web_states_internal_v1`; lo que se vende con plazo está «En venta» en el ERP, y el editor avisa si la tienda no muestra lo elegido. [Prod]
- 2026-12-24 — corrección — [Transferencias](paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado): un pedido por confirmar lo dice en la lista, el chat y el asistente, y contar lo único que lleva lo confirma. [Prod]
- 2026-12-23 — capacidad — [Transferencias](paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado): contar manda aunque el pedido ya esté confirmado, el pago se anota aunque falte el producto, el reloj sólo le cree a lo que alguien vio en 90 días, y hay un recordatorio antes de vencer que espera su texto. [Prod]
- 2026-12-23 — capacidad — [Transferencias](paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado) encendida: el reloj confirma solo tras una hora de taller si sobra stock, el pedido va primero en «Hoy» con su producto, y la ficha dice qué mirar antes de entregar. [Prod]
- 2026-12-21 — corrección — [Transferencias](paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado): un solo correo al pagar un retiro, y la respuesta que sólo pregunta sigue en Correo. Pedido de prueba WEB-26-00026 en sombra, anulado sin mover stock ni libro. [Prod]
- 2026-12-21 — corrección — [Transferencias](paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado): medido con pagos reales, el cruce pedía un número de operación que la cartola por correo no trae y el mismo día exacto; ahora nombre, monto y hasta cuatro días, más el aviso del banco. Base y funciones en producción, en sombra. [Prod]
- 2026-12-21 — corrección — [Mi cuenta](paginas/portal-de-clientes.md) prueba el aviso de transferencia con un pedido creado en el checkout y visible para el comprador. [Repo]
- 2026-12-21 — ingesta — [Transferencias](paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado) en sombra. Editor, Hoy, Correo y cartola. Referencias de Shopify y WooCommerce. Sin publicación. [Repo]
- 2026-12-19 — corrección — [catálogo y fichas](paginas/catalogo-y-fichas.md#las-categorías-y-productos-en-el-editor) distingue el filtro local del editor de la búsqueda pública.
- 2026-12-19 — corrección — [rendimiento](paginas/rendimiento.md#trampas): los listados y los filtros de categoría dejan
  de leer lo que no puede estar disponible (18,2 → 8,7 y 42,0 → 20,6 ms en la base); la medición en vivo de la ficha,
  de 153 a 100 ms de espera a la base `[Prod]`.
- 2026-12-19 — corrección — [rendimiento](paginas/rendimiento.md#trampas): la ficha de producto guarda sus planes
  (35,1 → 13,6 ms en la base) y se lee en un viaje; quién pide las fichas, contado por agente: 74 % es el rastreador de
  Meta `[Prod]` `[Repo]`.
- 2026-12-17 — corrección — [portal](paginas/portal-de-clientes.md#qué-ve-de-un-trabajo-2026-12-17): «Mi cuenta», los dos
  PDF y los correos dejan de mostrar las notas del taller; los trabajos y las bicicletas llegan por su función, con los
  nombres de los papeles `[Repo]`.
- 2026-12-15 — consulta archivada — [consolas](fuentes/consolas-google.md): qué guarda «Reportes» de una historia de
  Instagram (canal y página de entrada, no la campaña) y las visitas de Meta desde el norte de Suecia `[GA]` `[Repo]`.
- 2026-12-15 — corrección — [rendimiento](paginas/rendimiento.md#presupuesto-del-bundle): la tienda ya no compila el marco ni el
  chat del ERP; lo diferido baja un 26 % y una prueba lo cuida. La 1.0.114 no se había publicado por eso `[Repo]`.
- 2026-12-15 — publicación — [catálogo](paginas/catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15): la guía de tallas, en vivo
  en las 8 fichas del cuadro 715IND; su descripción ya no repite la estatura ni el reach `[Prod 2026-12-15]`.
- 2026-12-15 — ingesta — [catálogo](paginas/catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15),
  [datos estructurados](paginas/datos-estructurados.md), [editor](paginas/editor-del-sitio.md), [Merchant](paginas/merchant-y-perfil-de-google.md)
  y las fichas de Google, schema.org y Merchant: la guía de tallas de un modelo, con los datos en la ficha de cada variante y
  su edición en el ERP; qué se dejó fuera del lienzo y por qué. Base aplicada y 8 cuadros con sus medidas `[Prod 2026-12-15]`;
  la tienda y el ERP esperan su publicación.
- 2026-12-14 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [checkout](paginas/checkout-y-pedidos.md#despacho-por-zona):
  las copias de fotos hacen fila y se reintentan (`20261214234000`), la versión liviana queda siempre anotada, y la ficha
  dice el despacho que paga ese precio en vez del tramo más barato.
- 2026-12-14 — ingesta — [catálogo](paginas/catalogo-y-fichas.md): categoría nueva «Cuadros» bajo Componentes y las primeras
  cinco publicaciones del segundo catálogo a pedido (un cuadro en 3 colores y 3 tallas, una rueda armada y una maza en dos
  núcleos, una tee y un asiento): 17 fichas, plazo propio de cada una `[Prod 2026-12-14]`.
- 2026-12-14 — corrección — [rendimiento](paginas/rendimiento.md#imágenes): la portada mostró tres días una copia rota de una
  foto sana; cada copia se compara con su foto antes de publicarse, y cómo saber qué copia usa una ventana.
- 2026-12-14 — ingesta — [catálogo](paginas/catalogo-y-fichas.md): tres mazas nuevas (SRAM 716 y 746 Boost, que se compran
  con su plazo, y e*thirteen Race, que se cotiza); el costo de lo que se vende a pedido sigue al del proveedor en cada
  lectura (`20261214100000`), porque dos productos se vendían bajo el costo; y una categoría muestra primero lo suyo y
  después lo de sus subcategorías (`20261214110000`).
- 2026-12-14 — marca — [marca-y-tema](paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11): dos historias para las mazas SRAM 716 y 746 Boost en «Lo más buscado», más una alternativa con las dos (lienzo, versión 120, sin veredicto); la medida va en grande porque decide la compra. La categoría «Mazas» abre con 11 ejes y deja las SRAM en la página 2 `[Prod 2026-12-14]`.
- 2026-12-11 — ingesta — [catálogo](paginas/catalogo-y-fichas.md#ocultos-a-propósito-410-parecidos-y-su-mapa-2026-12-11):
  en el ERP, apagar «Vender en la web» con stock pregunta por qué; «Stock mal contado» es un conteo con su asiento que
  deja el producto a la venta y en Google, y «Ocultos» pasa a ser «Ocultos con stock». Base aplicada; la app espera su
  publicación.
- 2026-12-11 — consulta archivada — [catálogo](paginas/catalogo-y-fichas.md#ocultos-a-propósito-410-parecidos-y-su-mapa-2026-12-11):
  los parecidos de H616 cuestan 5 a 8 veces su precio, aunque el orden castiga el precio, porque las 8 horquillas web bajo
  $200.000 están agotadas y sin plazo.
- 2026-12-11 — ingesta — [catálogo](paginas/catalogo-y-fichas.md#ocultos-a-propósito-410-parecidos-y-su-mapa-2026-12-11),
  [SEO técnico](paginas/seo-tecnico.md#sitemap), [rutas](paginas/rutas-y-navegacion.md) y [mapa](paginas/mapa-del-sistema.md):
  un producto oculto a propósito responde 410 con parecidos que se compran hoy (primero con stock, después a pedido: las 31
  horquillas web se compran a pedido) y el botón a la categoría más cercana con algo a la venta; el build escribe
  `sitemap-retirados.xml` (111 fichas) para que Google pase y las saque. Base aplicada; la tienda espera su publicación.
- 2026-12-11 — marca — [marca-y-tema](paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11): el MT200 de la historia pasó a las fotos oficiales de Shimano (palanca y caliper), porque el dueño lo vio «rarísimo»; `scripts/dev/gpt_cut_out.mjs` ahora deja de GPT sólo el borde y pone adentro los píxeles de la foto, porque GPT cambió el «SHIMANO» en relieve de la palanca por «SHIMANG». Precisa la nota del 29 de noviembre sobre «la foto redibujada».
- 2026-12-11 — marca — [marca-y-tema](paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11) y [referentes](fuentes/referentes.md#lo-más-vendido-en-tienda-ride-2026-12-11): segunda vuelta de las historias con lo que eligió el dueño: «En stock» (MT200 y tee Wake), «Lo más buscado» de MKR (rodillera Leatt 3DF 5.0, medidor Topeak SmartGauge D2, elegidos por lo que más vende Tienda Ride) y «Navidad» (tres Royal Baby); lo a pedido lleva «Despacho en 3 a 5 días hábiles» y nunca «En stock».
- 2026-12-11 — marca — [marca-y-tema](paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11): sobre un fondo oscuro el producto lo recorta GPT, no Vision (dueño: «si son fondos más oscuros, hazlo con gpt»); el sillín y el manubrio de la serie salieron con sus letras intactas y sin filo («muchísimo mejor»). Herramienta nueva `scripts/dev/gpt_cut_out.mjs`; corrige dos notas del 27 y el 29 de noviembre.
- 2026-12-11 — marca — [marca-y-tema](paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11) y [referentes](fuentes/referentes.md#historias-de-producto-en-serie-2026-12-11): la serie de historias «En stock», en la idea de Sherpa Life (nombre de serie, producto real grande, marca, nombre y precio), con la placa del precio como único color fuerte y como enlace; tres historias en el lienzo, sin veredicto. De 264 productos con stock, 55 tienen foto de 1000 px o más y unos 15 sirven para una historia `[Prod 2026-12-11]`.
- 2026-12-11 — publicación — [estado](paginas/estado-y-pendientes.md#hecho): la 1.0.95 con «Publica bro»: tienda (Cloud Run
  `storefront-html-00152-4hr`), Mac 690, Android 2170 y web desde `dea730fe6`. Todo lo del 2026-12-10 y 11 que este registro
  dice «sin publicar» salió ahí.
- 2026-12-10 — ingesta — [editor](paginas/editor-del-sitio.md#la-app-de-verdad-2026-12-10-lo-que-faltaba-de-las-cinco-etapas),
  [rutas](paginas/rutas-y-navegacion.md): `/contacto` y las cinco páginas de información son páginas de bloques, y los
  títulos de página, el menú y el pie se escriben tocándolos. Sin publicar.
- 2026-12-09 — ingesta — [editores de sitios](fuentes/editores-de-sitios.md) y [editor](paginas/editor-del-sitio.md#edición-directa-2026-12-09-medida-y-propuesta):
  la edición directa medida en el ERP web publicado (inicio, Servicios, Productos, una guía) contra la ayuda de Wix Studio,
  Squarespace, Framer, Webflow, Elementor y Shopify; la propuesta en cinco etapas, alto y espaciado primero, espera su visto
  bueno. Tres defectos del ERP web al registro de raíz (R-49 a R-51).
- 2026-12-09 — consulta archivada — [estado](paginas/estado-y-pendientes.md#depende-del-dueño),
  [datos estructurados](paginas/datos-estructurados.md) y [merchant](paginas/merchant-y-perfil-de-google.md): el calendario
  del taller (R-48) ya está en la base, pero el sitio y la ficha de Google siguen con la semana sola. Mostrar los días
  cerrados en `/contacto` y en el `BikeStore` publica la tienda; el 31-oct Google mostró cerrado un sábado que se trabajó.
- 2026-12-06 — corrección — [rendimiento](paginas/rendimiento.md) y [estado](paginas/estado-y-pendientes.md#hecho): el
  menú del teléfono una vez por sitio, publicado con «Sí, publica» (Cloud Run `storefront-html-00149-qfl`) y comprobado en vivo.
- 2026-12-06 — corrección — [rendimiento](paginas/rendimiento.md), [rutas y navegación](paginas/rutas-y-navegacion.md)
  y [estado](paginas/estado-y-pendientes.md#depende-del-dueño): el menú del teléfono ya no va escrito en cada página.
  Sus 21 niveles, que repetían los enlaces del menú ancho, pasan a un archivo del sitio (`menu-levels`, `PhoneMenu`)
  que el teléfono pide al terminar de cargar y guarda un año; cada página baja unos 5,5 KB comprimidos. Probado con el
  servidor nuevo contra los datos reales; espera la palabra del dueño para publicarse.
- 2026-12-05 — corrección — [checkout y pedidos](paginas/checkout-y-pedidos.md): el 400 de la cotización sin región
  que la consola muestra al abrir el pago es el «Según tu región» esperado. Comprobado en vivo con la tienda liviana
  (Cloud Run `storefront-html-00148-5d8`): carro y pago con un producto, los once archivos compartidos en 200 e
  inmutables, la portada en teléfono.
- 2026-12-05 — corrección — [rendimiento](paginas/rendimiento.md) y [estado](paginas/estado-y-pendientes.md#depende-del-dueño):
  las reglas de los bloques de la portada, el editor y las guías, y las del carro y el pago, como una hoja por sitio
  nombrada por su contenido; los scripts del carro y el pago como archivos. Publicada esa noche con «Publica ambas».
- 2026-12-05 — arreglo — [medición](paginas/medicion.md) y [consolas](fuentes/consolas-google.md#el-informe-cada-dos-días):
  «Presencia en internet» pasó a ser Sitio Web › Reportes, en el menú, con la revisión cada dos días arriba, el camino
  hasta la compra en personas por período (`web_presence_funnel`), las páginas de entrada por canal
  (`web_presence_landing_daily`) y lo que dicen Search Console y Merchant (`web_presence_readings`, que guarda la
  revisión con `web_presence_record_readings_v1`). Analytics ya no se lee a mano y el informe aparte dejó de
  actualizarse.
- 2026-12-05 — consulta archivada — [consolas](fuentes/consolas-google.md) y [medición](paginas/medicion.md):
  Search Console, Analytics y Merchant releídos a pedido del dueño. La guía «En bici a Lo Vásquez» trajo 30 de los
  85 clics de la semana 28-nov→4-dic y diciembre arranca en 12,75 clics al día; 3 personas llegaron a elegir cómo
  pagar en 4 semanas y ninguna pagó; Merchant sigue suspendido. El informe «Viñabike en Google» quedó con cifras que
  siguen solas a los datos, la semana página por página (`destacadas`) y un armado con
  `armar_informe_google.py`; la tarea `vinabike-presencia-semanal` pasó a cada dos días con el procedimiento
  «El informe cada dos días».

- 2026-12-05 — corrección — [catálogo y fichas](paginas/catalogo-y-fichas.md),
  [mapa del sistema](paginas/mapa-del-sistema.md) y [estado](paginas/estado-y-pendientes.md#hecho): 25 productos
  cargaban su foto desde el servidor de AliExpress (creados al leer una factura). La base copia ahora toda foto de
  producto de otro servidor al guardarse (`20261205084500`, función `product-photo-copy`); las 25 quedaron copiadas
  y la portada no carga nada de AliExpress `[Prod 2026-12-05]`.
- 2026-12-04 — corrección — [catálogo y fichas](paginas/catalogo-y-fichas.md) y
  [estado](paginas/estado-y-pendientes.md#hecho): la vitrina mostró a un proveedor como marca; un pendiente del
  2026-11-30 que esperaba un sí. La regla pasó del código de cada pantalla a la base (`20261205030000`), sale de la
  tabla de proveedores (ningún nombre en el repositorio) y tiene un interruptor en la ficha del proveedor. 183
  productos limpiados, búsqueda en cero por proveedor `[Prod 2026-12-04]`.
- 2026-12-04 — corrección — [rendimiento](paginas/rendimiento.md#lo-que-se-midió-en-vivo) y
  [rutas y navegación](paginas/rutas-y-navegacion.md#menús-y-destinos): del menú ancho de «Cadenas» a «Volantes»
  el dueño veía cerrarse el panel y la página vieja un segundo y medio. Medido: una respuesta mínima del mismo
  servidor por vinabike.cl tarda 0,36 s y la categoría (guardada) 0,75 s; 49 de sus 75 KB comprimidos eran las
  mismas reglas y scripts en cada página `[Prod 2026-12-04]`. Ahora son archivos en `/_a/` que el navegador guarda
  un año (categoría 27,6 KB, estilos calculados idénticos a producción) y el clic se nota: panel abierto con el
  enlace marcado y una barra arriba hasta que llega la página. Publicado con «Sí, publica» (Cloud Run
  `storefront-html-00146-htj`, push `74de055af`): en vivo la categoría bajó de ~0,78 a ~0,55 s `[Prod 2026-12-04]`.
- 2026-12-04 — corrección — [catálogo](paginas/catalogo-y-fichas.md#búsqueda): publicada la caja con «Marcas»
  (Cloud Run `storefront-html-00145-llx`, «Sí, publica» del dueño). En vivo: «rock shox» → RockShox 17 y «weinmann» →
  Weinmann 9 con su logo, escritorio y teléfono; con «Incluir agotados», «Llantas 18» y «Weinmann 18» llevan a las 18
  `[Prod 2026-12-04]`.
- 2026-12-04 — corrección — [catálogo](paginas/catalogo-y-fichas.md#búsqueda): «rock shox» se buscaba
  como «lock shoe» y no encontraba nada: la corrección juzgaba una palabra con una regla más estricta que la
  búsqueda. Ahora no corrige lo que la búsqueda encuentra y separa dos palabras de la tienda escritas juntas
  («royalbaby»); en vivo «rock shox» 0 → 17 `[Prod 2026-12-04]` (`20261204233000`). La caja suma «Marcas»
  bajo «Categorías» con el logo de cada marca (`get_public_search_facet_counts_v1`, `20261204234000` en
  producción; la caja espera publicar la tienda), dice lo escrito cuando no encuentra nada y sus enlaces
  conservan «Incluir agotados».
- 2026-11-22 — corrección — [catálogo](paginas/catalogo-y-fichas.md):
  Viñabike no arrienda bicicletas. La ficha «Arriendo de bicicleta» estaba publicada desde el 6-oct y
  Google la mostraba en el puesto 7 (4 clics del 14 al 20-nov). Quedó inactiva y fuera de la web, y su
  categoría pasó a llamarse «Armado». La solicitud para quitarla de Google, enviada desde Search Console `[Prod 2026-11-22]`.
- 2026-11-22 — corrección — [rutas y navegación](paginas/rutas-y-navegacion.md) y
  [catálogo](paginas/catalogo-y-fichas.md): la insignia del menú de marcas toma el fondo del logo
  (su pixel de arriba a la izquierda), así un recuadro de color llena la insignia entera, y el logo va
  al 125 % de su alto; el logo de SunRace pasa del círculo «SR» de su Facebook a la palabra de su sitio
  `[Prod 2026-11-22]`. Al cambiar de talla o color, las fotos ya dibujadas conservan su elemento y las
  nuevas en vista se decodifican antes: medidas en vivo, las 8 entraban vacías `[Prod 2026-11-22]`.
- 2026-11-22 — corrección — [checkout y pedidos](paginas/checkout-y-pedidos.md#compra-directa-con-plazo):
  el pedido abierto de cada proveedor sale solo el primer día hábil a su hora (09:30 por defecto), con
  su PDF dibujado por la tienda; feriados de Chile en la base; aviso y teléfono con el resultado
  (`20261122030000`, `20261122040000`). Encendido para Viñabike con la tienda, las funciones y la
  1.0.65 ya en vivo (web del ERP y vinabike.cl en `60da343cc`); hoy no hay pedido abierto con ventas
  web y el primer turno es el lunes 23 a las 09:30 `[Prod 2026-11-22]`.
- 2026-11-21 — corrección — [checkout y pedidos](paginas/checkout-y-pedidos.md#compra-directa-con-plazo):
  un solo pedido abierto por proveedor (`20261122010000`, en producción con su read-back). Cada venta a
  pedido pagada abría su propio PED; «Enviar al proveedor» fuera de las 24 h mandaba sólo el saludo y lo
  dejaba «Enviado» sin que el proveedor viera un producto; lo vendido se descontaba 2 días desde la venta.
  Ahora las ventas se juntan hasta que se envía, el PDF sale por el chat (plantilla de documento fuera de
  la ventana) y la base marca enviado comparando líneas; lo vendido cuenta hasta 2 días después de enviado.
  Leído como el admin en producción: el chat de MKR que elige es el de Álvaro, con la ventana cerrada desde
  el 19-nov `[Prod 2026-11-21]`. La app que lo usa sale en la próxima versión.
- 2026-11-21 — corrección — [rutas y navegación](paginas/rutas-y-navegacion.md#menús-y-destinos):
  en vivo. Cloud Run `storefront-html-00124-nhf` y push `854dec90f..4023a8f0f`; el contenido se cargó como lo
  escribe «Navegación» (Bicicletas en 1, Marcas en 4 con 20 marcas) y vinabike.cl lo mostró a la primera. La
  página de una marca dice «Productos / Shimano» (`00125-xx9`, push `..ec0ede107`). Ida y vuelta en la app:
  «Editar» abre la marca elegida y «Bajar/Subir Shimano» llegó a la tienda en ~15 s `[Prod 2026-11-21]`.
- 2026-11-21 — corrección — [rutas y navegación](paginas/rutas-y-navegacion.md#menús-y-destinos):
  ítems de tipo «Marca» en «Navegación» (varias de una vez, con logo y buscador) y menú ancho de marcas: tarjetas
  con el logo en una insignia blanca de un tamaño y el nombre al lado, porque los logos de la base son avatares
  cuadrados; `get_public_storefront_shell_v1` suma `brands` (`20261121230000`, aplicada con su read-back). El
  encabezado de escritorio se compacta cuando el menú no cabe (con ocho entradas, bajo ~1310 px) en vez de
  montarse sobre la lupa y el carro. Probado en la copia local con datos reales `[Repo]`.
- 2026-11-21 — corrección — [checkout](paginas/checkout-y-pedidos.md#despacho-de-bicicletas-2026-11-21) y
  [catálogo](paginas/catalogo-y-fichas.md): en vivo. Cloud Run `storefront-html-00123-zlf`
  (`core-8567439ac338.server-5d75350c289a`), las 11 bicis de niño publicadas con plazo (tope 2 o 3 por compra) y
  push `ba8a94abb..3754fe028`; `release.json` = `3754fe028`. El checkout de una rodillera y una Freestyle a Biobío
  cobra $43.480: $29.990 de la bici y $13.490 del paquete, igual que la base `[Prod 2026-11-21]`.
- 2026-11-21 — corrección — [catálogo](paginas/catalogo-y-fichas.md): cambiar de talla o color ya no recarga
  la ficha (era 1,2 a 1,4 s por elección): la página pide por detrás la parte del producto de cada variante
  (`x-vinabike-part: product`, 7,8 KB) y la cambia en su sitio, con las fotos quietas si el color es el mismo.
  El botón de la barra fija abre una capa para elegir antes de agregar.
- 2026-11-21 — ingesta — [checkout](paginas/checkout-y-pedidos.md#despacho-de-bicicletas-2026-11-21):
  despacho de bicicletas (`20261121120000`): precio por bicicleta por zona, categorías que se despachan como
  bicicleta y cotización con las líneas del carrito; cómo lo cobran Padrobikes, Tienda Ride, Rideshop y Better
  Bike, leído de su «calcular envío» (tablas de Shopify por zona, ninguna API de courier en vivo).
- 2026-11-21 — corrección — [portal](paginas/portal-de-clientes.md): «Cómo te saludamos» en «Mi cuenta ›
  Perfil»: el cliente elige el nombre con que empiezan avisos, correos y mensajes, el mismo dato que el taller
  elige en la ficha (20261121200000); el encabezado saluda con `greeting_name`.
- 2026-11-21 — consulta archivada — [catálogo](paginas/catalogo-y-fichas.md): «¿una compra en la web se descuenta
  del stock de MKR?». No: MKR descuenta recién con el pedido que manda el equipo. La tienda resta lo vendido sólo
  2 días; pasado ese plazo, sin pedido enviado, sólo protege el colchón de 5. Medido en producción.
- 2026-11-21 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md):
  relacionados nuevos en vivo (`get_public_related_v2`): primero lo que reemplaza al producto, después lo que el local vende
  junto, sin lo que no calza ni lo de niño para un adulto. Rodillera, codera y guía de cadena entran al vocabulario. Dos
  trampas: un concepto sin palabras no se guarda, y la cifra de un read-back se saca de la consulta de la migración.
- 2026-11-20 — corrección — [catálogo](paginas/catalogo-y-fichas.md): en el teléfono, las fotos de la ficha
  se pasan deslizando el dedo, con puntos bajo la foto como en el lienzo aprobado, y «Tienda y taller» y
  «Retiro en tienda» dicen la dirección real, sin «Chile», con el mapa. Los dos los pidió el dueño mirando
  la ficha publicada en su teléfono; el primer despliegue llevó el deslizar sin los puntos y él los echó de
  menos («no le pusiste ningún hint visual»): el lienzo los tenía. El lienzo quedó igual a la tienda (versión 43).
- 2026-11-20 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md):
  los modelos con tallas y colores, en vivo con «publica» (Cloud Run `storefront-html-00118-dhc`, después `00119-g8s` desde `73ade974`, y la función
  `google-merchant-feed`). Comprobado en vinabike.cl con la rodillera Leatt 3DF: una tarjeta, la ficha con color y
  talla marcados y el `ProductGroup` con sus cuatro variantes. En pendientes queda sólo igualar los precios «Desde».
- 2026-11-20 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md):
  modelos con tallas y colores construidos en el ERP y la tienda. La base está en producción
  (`20261120230000`) con 13 modelos y 33 variantes; la tienda y el feed esperan el «publica». La captura
  de la tienda local contra producción mostró la ficha sin talla elegida y todas tachadas: la fila de
  `get_public_product_page_v2` no trae `options` y la prueba se las daba. Corregido y anotado como trampa.
- 2026-11-19 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md):
  el tablero «Servicios: página completa» del lienzo quedó arreglado (versión 36): lleva la hoja real completa
  de /servicios y se verificó dibujándolo con el motor del lienzo contra la página en vivo. Sale de pendientes.
- 2026-11-19 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md):
  el tablero «Servicios: página completa» del lienzo se dibuja sin estilos: el recorte de su CSS partió
  selectores con `:is(…)` por sus comas y el navegador descartó casi toda la hoja. Se publicó sin mirarlo
  dibujado; lo vio el dueño y lo dejó pendiente. /servicios en vivo no cambia.
- 2026-11-19 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md):
  la portada baja de /servicios quedó publicada (Cloud Run `storefront-html-00115-lwk`, push
  `077b4b96..12e1c624`) y se midió en vivo. La página entera quedó en el tablero «Servicios: página
  completa» del lienzo «Vinabike.cl con vida», donde el dueño mira los cambios en vivo antes de construirlos.
- 2026-11-18 — corrección — [catálogo](paginas/catalogo-y-fichas.md), [marca y tema](paginas/marca-y-tema.md)
  y [estado](paginas/estado-y-pendientes.md): el dueño encontró enorme la portada de /servicios. Medía 413 px
  a 1280×720 y la tabla de planes quedaba fuera de la pantalla. Ahora es una franja baja, con la
  calificación en una línea y el botón al lado: 162 px, y los planes empiezan en la primera pantalla
  también en el teléfono. Las otras portadas del sitio ya eran bajas. Listo en local; espera su «publica».
- 2026-11-18 — corrección — [catálogo](paginas/catalogo-y-fichas.md), [editor](paginas/editor-del-sitio.md) y
  [estado](paginas/estado-y-pendientes.md): publicados /servicios con los planes lado a lado y después la guía
  «En bici a Lo Vásquez», en ese orden, como lo pidió el dueño. Cloud Run `storefront-html-00114-krt`. El primer
  despliegue cayó porque se cortó la red mientras `gcloud` esperaba: el build quedó listo, pero sin revisión. Las
  filas se escribieron con el modelo del editor y su guardado con `updated_at`; el mapa base de la ruta subió como
  WebP porque Flutter no dibuja SVG.
- 2026-11-18 — corrección — [catálogo](paginas/catalogo-y-fichas.md), [marca y tema](paginas/marca-y-tema.md)
  y [estado](paginas/estado-y-pendientes.md): el dueño volvió a ver escalonados los «Agendar por
  WhatsApp» de /servicios y preguntó si alguien había revertido el arreglo. La tabla al estilo de
  TradingView del 2026-11-01 vivió sólo en el lienzo de la portada: se sacó de ahí el 2 de noviembre
  para dejarla en /servicios y nunca se construyó. La marca «La más completa», que se salía de la
  tarjeta, sí se arregló el 24 de octubre, pero la deshizo esa misma mañana el revert del aspecto.
  Ahora los planes van lado a lado, con cabeza, precio y botón en las mismas líneas. Las filas para
  comparar se arman en el editor (`plan_rows`, «Filas para comparar»). Listo en local; espera su
  «publica».
- 2026-11-17 — consulta archivada — [SEO técnico](paginas/seo-tecnico.md): el dueño preguntó dónde
  quedaría la guía de Lo Vásquez y pidió verla en la portada antes de publicar. El `h1` de la
  portada es el título de la primera diapositiva simple; una de capas no escribe ninguno, así que
  la diapositiva de Lo Vásquez (capas, como la de cámaras) se propuso segunda. Vista previa local
  de la portada real con la diapositiva en memoria, sin escribir en la base.
- 2026-11-17 — corrección — [editor](paginas/editor-del-sitio.md): nace el bloque «Ruta» para
  la guía de Lo Vásquez (capacidad del editor primero, regla 1): salidas, trazado, perfil y
  puntos se escriben en el panel y las cifras se calculan en el núcleo, igual en Flutter y el
  HTML. Probado en local contra producción, sin escribir en la base. Al probarlo cayeron tres
  cosas: el encuadre cortaba el nombre del destino (ahora incluye cada etiqueta y el crédito),
  las etiquetas del perfil se montaban sobre la línea o entre ellas (ahora van sobre la línea
  en todo su ancho y bajo ella si taparían otra), y el lienzo del editor se caía en escritorio
  (`IntrinsicHeight` sobre un mapa que se mide con `LayoutBuilder`).
- 2026-11-17 — corrección — [editor](paginas/editor-del-sitio.md) y [estado](paginas/estado-y-pendientes.md):
  publicadas con «publica las guías con fotos». Fotos en `og_image_url` de las cinco guías (read-back,
  `updated_at` intacto), Cloud Run `storefront-html-00113-r2m`, push `a2ff5f75`. En vivo, `/guias` tiene
  cinco filas con foto y cada guía su «Sigue leyendo» con foto; el editor las dibuja igual. En el
  diálogo, «Plantilla» desbordaba 16 px con «Guía»: cerrada muestra sólo el nombre.
- 2026-11-17 — corrección — [editor](paginas/editor-del-sitio.md): el dueño eligió «Guías del taller»
  en «Ir a página» y la página quedó sola, sin barra, secciones, panel ni vista HTML.
  `/tienda/pagina/:slug` era una ruta suelta fuera del shell del editor desde la primera tienda; ahora
  es una rama del shell, como Inicio y el catálogo (sale con la próxima versión del ERP).
- 2026-11-17 — corrección — [editor](paginas/editor-del-sitio.md) y
  [estado](paginas/estado-y-pendientes.md): a la lista sin tarjetas le faltaba «un poco de vida» y
  ninguna guía tenía foto. El diálogo de la página edita ahora «Foto de la página»
  (`og_image_url`), y la fila de cada guía la muestra en una celda gris de línea a línea. Las
  fotos son piezas reales del catálogo y se escriben con su «publica».
- 2026-11-17 — corrección — [editor](paginas/editor-del-sitio.md) y
  [estado](paginas/estado-y-pendientes.md): `/guias` seguía igual y el dueño preguntó qué se había
  hecho. Medido en vivo: siete bordes izquierdos en una guía. La plantilla «Guía» pone todo en una
  columna, sin tarjetas ni franja oscura; listo en local, espera su «publica».
- 2026-11-17 — corrección — [marca y tema](paginas/marca-y-tema.md) y
  [estado](paginas/estado-y-pendientes.md): el dueño pidió las guías de borde a borde, sin cajas
  flotando y con simetría. Quedó escrito qué delata a la IA y qué va en su lugar. El lienzo de las
  guías se rehízo así (versión 7) y espera su «publica».
- 2026-11-16 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y
  [estado](paginas/estado-y-pendientes.md): el dueño dijo «sí, arregla las palabras». En vivo
  el buscador que lee la frase y las velocidades de la bici (`20261116234500`); Maza, Motor y
  Herraduras juntas con su madre (301 y fuera del menú); Parches y Tapabarros visibles;
  Caramayolas, Repuestos y Aceites y lubricantes como los busca Google. Guantes sale de Google
  por stock (2 de 34), no por una falla. Nuevo pendiente del dueño: reponer lo que se busca y
  está agotado.
- 2026-11-16 — corrección — [estado](paginas/estado-y-pendientes.md): fuera el pendiente de
  inscribir el sitio en Bing, que el dueño descartó. Nuevos pendientes suyos: la propuesta de guías
  en un lienzo, con Lo Vásquez a publicar a más tardar el 25-nov, y decir si «forro» pasa a
  neumático en el buscador (hoy trae fundas).
- 2026-11-16 — consulta archivada — [referentes](paginas/seo-de-referentes.md): cómo subir sin pedir
  enlaces: ganar las búsquedas exactas y locales (las de un modelo ya salen en 2–8). Contenido de
  las fichas al día: 423 de 1.479 con descripción, ninguna con más de una foto.
- 2026-11-16 — consulta archivada — [consolas](fuentes/consolas-google.md),
  [estado](paginas/estado-y-pendientes.md): el «puesto 39» de los repuestos, con datos al 15-nov.
  Las categorías aparecen casi 5 veces más (158 → 750) y suben de 38,1 a 32,8; las páginas por
  medida van en 12–22 y las búsquedas genéricas («cámara bicicleta aro 26») en 28–61. Los títulos
  ya calzan con la búsqueda: lo que falta son enlaces de otros sitios y surtido.
- 2026-11-15 — corrección — [checkout](paginas/checkout-y-pedidos.md),
  [medición](paginas/medicion.md), [seguridad](paginas/seguridad.md),
  [mapa](paginas/mapa-del-sistema.md), [estado](paginas/estado-y-pendientes.md): la vuelta
  de Mercado Pago a una pestaña sin el token cambia su `preference_id` por un acceso de sólo
  lectura (`issue_public_online_order_return_access_v1`, `20261116001300`). La dirección de
  vuelta trae la preferencia (visto en GA4 con el pedido del 11-nov), y un token en esa
  dirección habría quedado guardado en GA4 y en el historial.
- 2026-11-15 — consulta archivada — [consolas](fuentes/consolas-google.md),
  [medición](paginas/medicion.md), [checkout](paginas/checkout-y-pedidos.md),
  [estado](paginas/estado-y-pendientes.md), [SEO técnico](paginas/seo-tecnico.md): Google y
  Analytics del 18-oct al 14-nov. La compra del 11-nov no llegó a GA4: el comprador volvió de
  Mercado Pago en otra pestaña o navegador y la página del pedido sólo lee el acceso de
  `sessionStorage`. El informe de fichas de comercio es una muestra (31 contra 55 el 11-nov) y la
  inspección de una ficha del 14-nov las trae válidas. La consulta del informe queda en
  `scripts/knowledge/informe_google.sql`.
- 2026-11-13 — corrección — [marca y tema](paginas/marca-y-tema.md): la pestaña se veía pixelada
  porque Chrome elegía el ícono de 16 px por calce exacto; se suman los de 32, 48 y 64.
- 2026-11-12 — consulta archivada — [catálogo](paginas/catalogo-y-fichas.md): una búsqueda de
  prueba también queda en «Búsquedas» (la marca de no medir no la detiene); el script que pruebe
  la caja bloquea `/buscar/sin-resultados`.
- 2026-11-12 — ingesta — [referentes](fuentes/referentes.md), [catálogo](paginas/catalogo-y-fichas.md),
  [checkout](paginas/checkout-y-pedidos.md): Tienda Ride como referencia de venta sin stock (185
  productos sobre $500.000, la mitad de los caros en «Preventa» y ninguno con fecha); lo que le
  falta a nuestra ficha (ninguno de 1.479 con más de una foto); y lo que condiciona vender con
  fecha de llegada: stock mayorista, reglamento de comercio electrónico y devoluciones de Mercado
  Pago.
- 2026-11-11 — corrección — [consolas](fuentes/consolas-google.md): «Vistas por título de
  página» de GA4 no compara octubre con septiembre: del 4 al 6 de octubre la tienda pasó de
  Flutter («Tienda») al servidor HTML, con un título por página. «Productos para bicicletas»
  +5.566 % y «Tienda» −93 % son las mismas páginas con otro nombre; se compara por ruta o por
  el total. De paso, la entrada del 11-nov que había quedado al final sube aquí.
- 2026-11-11 — ingesta — [consolas](fuentes/consolas-google.md), [medición](paginas/medicion.md),
  [merchant](paginas/merchant-y-perfil-de-google.md), [estado](paginas/estado-y-pendientes.md):
  evolución desde el 23-sep, con el informe «Viñabike en Google». Cuatro semanas contra cuatro:
  clics 68 → 163, apariciones 2.222 → 5.884, sitemap indexado 47 % → 80 %, visitas desde Chile
  103 → 337. El taller sube al puesto 7 pero el mapa se lleva los clics; ChatGPT ya trae 52
  sesiones; el embudo del ERP suma veces (13 al carro eran 6 personas); las guías siguen sin
  clics tras el texto del 24-oct.
- 2026-11-07 — ingesta — [portal](paginas/portal-de-clientes.md), [rutas](paginas/rutas-y-navegacion.md): el presupuesto y el comprobante llegan en PDF arriba del aviso de WhatsApp (`taller_presupuesto_pdf_v1` con «Aprobar presupuesto», `taller_entregada_pdf_v1`, 20261107130000); los dibuja el servidor HTML en `POST /cuenta/aviso.pdf` con un código de un solo uso. Meta dejó `taller_lista_v2` como MARKETING: los avisos salen sólo con plantillas UTILITY y nace `taller_lista_v3` (20261107140000).
- 2026-11-07 — corrección — [portal](paginas/portal-de-clientes.md), [merchant](paginas/merchant-y-perfil-de-google.md): los avisos del taller y el pedido de reseña llevan título, pie y botón en vez del link en el texto (`taller_*_v2`, `resena_google_v2`, 20261107120000); «Listo para retirar» con el mapa y el horario. En revisión de Meta; hasta aprobarse sigue la `_v1`.
- 2026-11-05 — corrección — [merchant](paginas/merchant-y-perfil-de-google.md): el pedido de reseña por WhatsApp quedó encendido; la primera pasada mandó 11 y omitió 1 sin celular.
- 2026-11-05 — corrección — [portal](paginas/portal-de-clientes.md): los avisos del taller siguen a la bici o el componente recibido y no al modo comercial (20261105185000): casi todo trabajo vive en `quotation` hasta facturarse; prueba de punta a punta con «Test» (PG-00667) y las cuatro plantillas `taller_*_v1` en revisión de Meta.
- 2026-11-05 — ingesta — [portal](paginas/portal-de-clientes.md): los avisos del taller (recibida, presupuesto, lista, entregada) por correo y WhatsApp llevan a `/cuenta/servicios` o a `/cuenta/vincular#c=`; «Avisos del taller» en el perfil deja elegir el canal (20261105130000). [estado](paginas/estado-y-pendientes.md): la plantilla con el enlace ya existe (`taller_recibida_v1`).
- 2026-11-05 — corrección — [estado](paginas/estado-y-pendientes.md): la 1.0.47 en vivo (ERP web, Mac, Android y Cloud Run `00108`) y dos pendientes: encender «Confirmar teléfono» cuando Meta apruebe la plantilla, y una plantilla con el enlace de la cuenta para mandarlo fuera de las 24 h.
- 2026-11-05 — corrección — [portal](paginas/portal-de-clientes.md), [rutas](paginas/rutas-y-navegacion.md): la cuenta queda con la ficha del taller por el QR (`/cuenta/vincular`), por el correo confirmado o por el teléfono confirmado por WhatsApp (bidireccional); comprobante de entrega en `/cuenta/comprobante.pdf` y garantía y factura en cada trabajo entregado.
- 2026-11-02 · Cotizaciones con stock y a pedido: `/cotizacion`, botón en la ficha, base y bandeja del ERP; documentado en [checkout](paginas/checkout-y-pedidos.md).
- 2026-10-25 — corrección — [estado](paginas/estado-y-pendientes.md): menú y
  buscador publicados (1.0.40, `be5a9b6e`) y comprobados en vivo.
- 2026-10-25 — corrección — [rutas](paginas/rutas-y-navegacion.md),
  [catalogo](paginas/catalogo-y-fichas.md), [estado](paginas/estado-y-pendientes.md):
  menú B construido en las dos tiendas (riel con iconos, foto, ayuda,
  teléfono por niveles), ítems «Sólo agrupa», iconos en `website_navigation`,
  regla nueva de categorías (toda la del menú con algo a la venta; con menos
  de 3, `noindex` y fuera del sitemap) y 85 de 147 publicadas; la trampa de
  Chrome con paneles apilados.
- 2026-10-24 — corrección — [referentes](fuentes/referentes.md),
  [editor](paginas/editor-del-sitio.md): el rediseño del 24-oct se revirtió
  (portada, categorías, ficha, Servicios, franja, reseñas y portada partida)
  salvo el grid de productos, que el dueño pidió de vuelta. Se midieron 16
  fichas de referentes: 11 de 14 escriben el nombre como en el catálogo y la
  foto va sobre blanco o gris claro plano.
- 2026-10-23 — corrección — [catalogo](paginas/catalogo-y-fichas.md): el
  despacho de la ficha y del pago lee las zonas (decía 1 a 3 y 3 a 12 contra
  zonas de 1 a 10) y los relacionados se ordenan por la ficha técnica que
  comparten con el producto.
- 2026-10-23 — consulta archivada — [catalogo](paginas/catalogo-y-fichas.md):
  guías y 12 páginas por medida o marca escritas en vivo tras la 1.0.38;
  las 17 direcciones responden 200, 10 páginas indexables con su canonical,
  `FAQPage` y migas, 301 desde la categoría filtrada por su valor.
- 2026-10-23 — corrección — [catalogo](paginas/catalogo-y-fichas.md),
  [seo-de-referentes](paginas/seo-de-referentes.md) (brechas 4 y 6),
  [rutas](paginas/rutas-y-navegacion.md), [estado](paginas/estado-y-pendientes.md):
  categorías como las tiendas grandes («Guía y preguntas», «Páginas por medida
  o marca» en `/productos/categoria/<c>/<página>`, cifras al día en los textos
  de Google, página 2 canonical propia); las dos brechas llevaban 19 días
  abiertas por decisión de un agente.
- 2026-10-23 — consulta archivada — [seo-de-referentes](paginas/seo-de-referentes.md)
  (brecha 5), [estado](paginas/estado-y-pendientes.md) y
  [merchant](paginas/merchant-y-perfil-de-google.md): las seis guías
  indexadas, 290 impresiones y 2 clics del 9 al 21-oct (mantención 148 y 0);
  «taller» 62 → 95 vistas por semana; la portada de la ficha ya no está
  pendiente pero la miniatura de la búsqueda sigue siendo la foto del cliente.
- 2026-10-23 — corrección — [editor](paginas/editor-del-sitio.md),
  [medicion](paginas/medicion.md), [estado](paginas/estado-y-pendientes.md):
  textos de Google de las seis guías con la pregunta de la búsqueda y precios
  reales (319 vistas y 2 clics en 14 días); el centro SEO marca un precio del
  texto de Google que la página ya no muestra; Analytics conectado (13 meses);
  la tarea semanal nunca había corrido.
- 2026-10-14 — corrección — [publicacion](paginas/publicacion-y-despliegue.md):
  la tienda no se publicó en 21 builds (13→14-oct); causa y arreglo en
  «Trampas», y la preparación de versiones ahora se detiene si la tienda no
  publica.
- 2026-10-14 — corrección — [publicacion](paginas/publicacion-y-despliegue.md),
  [estado](paginas/estado-y-pendientes.md) y [mapa](paginas/mapa-del-sistema.md):
  el registro de publicaciones del editor se aplicó (despacho apagado hasta la
  GitHub App) y el pie por defecto quedó como `20261014170000`; el inicio de
  «Sitio web» fecha el sitio con `release.json`, que ahora se deja leer desde
  el ERP web.

- 2026-10-14 — ingesta — [medicion](paginas/medicion.md) y
  [mapa](paginas/mapa-del-sistema.md): las cifras de Google quedan en el ERP
  cada día (`web-presence-collect`, tablas `web_presence_*`, «Sitio Web ›
  Presencia en internet») y la tarea `vinabike-presencia-semanal` las analiza
  cada lunes; Analytics espera que el dueño dé acceso a la cuenta de servicio.
- 2026-10-14 — consulta archivada — [consolas](fuentes/consolas-google.md):
  desde los cambios del 23-sep, 3,3 clics y 104 vistas al día (antes 2,2 y 69)
  y posición 12,6 → 9,9; el taller sube («arreglo de bicicletas» 19,1 → 4,8,
  «taller de bicicletas» 27,3 → 11,6) y la portada 16,0 → 7,0; del sitemap
  nuevo Google lleva 373 de 807 revisadas indexadas.
- 2026-10-14 — ingesta — [checkout](paginas/checkout-y-pedidos.md): seis
  zonas en vivo (Valparaíso desde $6.490 hasta austral desde $15.990) y
  `/envios` sin montos escritos: el texto remite al checkout.
- 2026-10-14 — ingesta — [checkout](paginas/checkout-y-pedidos.md): despacho
  por zona (región de destino × tramo de subtotal), como cobran Oxford, Cycling
  Store, Tienda Ride y Padrobikes; «Envíos» en el editor; los tramos de antes
  quedan en «Todo Chile».
- 2026-10-14 — consulta archivada — [checkout](paginas/checkout-y-pedidos.md):
  el despacho cobrado es una línea de la venta con IVA; con boleta de Correos
  el envío de WEB-26-00021 dejó −$366, con factura dejaría +$630.
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md): la
  lista de pedidos abre en «Activos» (todo lo no entregado), con «Por
  atender» como segunda.
- 2026-10-13 — ingesta — [checkout](paginas/checkout-y-pedidos.md): el
  despacho registra el costo del transportista como gasto en la misma
  transacción (o después desde ENVÍO), y la fecha de admisión se coteja con
  el pedido: una boleta del día se había leído «13/10/2020».
- 2026-10-13 — ingesta — [checkout](paginas/checkout-y-pedidos.md): vista
  previa del correo «va en camino» antes de registrar el despacho (el correo
  mismo, armado por el constructor que usa la cola); primer correo de
  despacho entregado, una prueba en WEB-26-00012.
- 2026-10-13 — ingesta — [checkout](paginas/checkout-y-pedidos.md): despacho
  con la foto de la boleta (lectura con IA, código releído de cerca, cotejo
  con el pedido, `record_online_order_shipment`) y correos al cliente con
  diseño nuevo y la marca del tema del editor; las páginas de seguimiento no
  reciben el código en el enlace y no hay formato oficial del código de
  Correos.
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md): las
  ventas ERP de pedidos de prueba eran 15 activas, no 22; anuladas (7
  descartadas, 8 con nota de crédito, el cobro real queda como saldo a favor).
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md): el
  Dashboard del sitio contaba 41 «por revisar» y 78 históricos con un pedido
  real; ahora cuenta como la lista, sin pruebas.
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md): 77 de
  78 pedidos eran pruebas sin marca; ahora `is_test` + comando auditado, la
  lista del ERP abre en «Por atender» y oculta las pruebas. 22 pruebas tienen
  venta ERP: queda para el dueño.
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md):
  etiqueta de despacho desde la ficha del pedido (10 × 15 cm o carta para
  recortar, N bultos), con lo que piden Chilexpress, Starken, Pullman Cargo y
  Correos de Chile; peso, medidas y un RUT que el cliente no dio se escriben a
  mano en el mesón.
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md): la
  ficha del pedido en el ERP es `online_order_sheet.dart` (dirección «B» que
  eligió el dueño): franja con total, pago, entrega y avance; hoja con
  productos, cliente y pago; barra con WhatsApp, llamar y el siguiente paso.
  Las horas del pedido se leen en hora de Chile, no del equipo.
- 2026-10-13 — corrección — [checkout](paginas/checkout-y-pedidos.md): la
  primera venta web oficial (WEB-26-00021) se pagó completa con despacho, pero
  el webhook comparaba sólo `transaction_amount` y la rechazó por monto;
  ahora suma `shipping_amount`, la observación se reparó y los correos
  muestran productos, despacho y si el total está pagado.
- 2026-10-11 — consulta archivada — [datos](paginas/datos-estructurados.md) y
  [catalogo](paginas/catalogo-y-fichas.md): aviso de Search Console «No global
  identifier» en 7 fichas: 5 genéricas, 2 llantas Vision con el distribuidor de
  marca; «La marca está en el nombre» las corrigió y enlazó 39 marcas escritas
  sin enlazar; por qué no se publica el modelo como MPN.
- 2026-10-10 — corrección — [catalogo](paginas/catalogo-y-fichas.md): un
  destacado nuevo pasa por la regla de venta; antes se guardaba uno que ya no
  se vendía y el ERP lo daba por agregado.
- 2026-10-10 — corrección — [rendimiento](paginas/rendimiento.md): la tienda
  no se publicó con la 1.0.20 porque el catálogo metía el marco del ERP en el
  fragmento del editor (2,09 de 1,6 MB); separado, 1,43 MB.
- 2026-10-10 — corrección — [catalogo](paginas/catalogo-y-fichas.md),
  [estado](paginas/estado-y-pendientes.md),
  [rendimiento](paginas/rendimiento.md), [editor](paginas/editor-del-sitio.md)
  y [mapa](paginas/mapa-del-sistema.md): regla única de venta online, catálogo
  de la tienda nuevo con vista previa real, modo de precio de los servicios,
  foto sólo para productos, lo aplicado con la pantalla y por qué una
  subconsulta duplicó el listado.
- 2026-10-09 — corrección — [catalogo](paginas/catalogo-y-fichas.md) y
  [estado](paginas/estado-y-pendientes.md): los consumibles del taller pasaban
  la política de stock y se vendían; 130 ocultos con el editor; el código de
  barras está en el SKU de 178 productos (corrige «5 con EAN»).
- 2026-10-09 — consulta archivada — [estado](paginas/estado-y-pendientes.md) y
  [consolas](fuentes/consolas-google.md): indexación pedida para `/guias` y
  las cinco guías (6/6, 18:16–18:22 de Chile); la cuota no vuelve a
  medianoche del Pacífico y calza con 24 h por pedido.
- 2026-10-09 — corrección — [checkout](paginas/checkout-y-pedidos.md) y
  [estado](paginas/estado-y-pendientes.md): el aviso de un pedido web llega al
  teléfono del equipo aunque la app esté cerrada.
- 2026-10-09 — corrección — [merchant](paginas/merchant-y-perfil-de-google.md),
  [estado](paginas/estado-y-pendientes.md) y
  [fuente Merchant](fuentes/merchant-center.md): cuenta de Ads del dueño y
  nueva revisión pedida a soporte; cómo es el formulario y qué no deja hacer
  el clasificador.
- 2026-10-08 — consulta archivada — [seo-tecnico](paginas/seo-tecnico.md),
  [datos estructurados](paginas/datos-estructurados.md) y
  [estado](paginas/estado-y-pendientes.md): de qué dependen los vínculos a
  sitio, la rama bajo el resultado y la grilla con fotos (Merchant); la
  categoría declara su rama completa y las páginas permiten la foto grande.
- 2026-10-08 — corrección — [editor](paginas/editor-del-sitio.md) y
  [estado](paginas/estado-y-pendientes.md): ancho de diseño por dispositivo y
  la diapositiva de cámaras en tableta.
- 2026-10-07 — corrección — [editor](paginas/editor-del-sitio.md) y
  [estado](paginas/estado-y-pendientes.md): la Vista HTML del editor (fases
  5b y 5c) y lo que le falta.
- 2026-10-07 — corrección — [rendimiento](paginas/rendimiento.md),
  [catálogo](paginas/catalogo-y-fichas.md) y
  [estado](paginas/estado-y-pendientes.md): el 503 del catálogo con muchas
  visitas juntas; lecturas que hacen menos (`20261007020000`), cuatro
  consultas a la vez desde el servidor, filtros opcionales y filtros activos
  que no desaparecen. Números antes y después.
- 2026-10-06 — corrección — [estado](paginas/estado-y-pendientes.md) y
  [editor](paginas/editor-del-sitio.md): la causa real del cuelgue de debug
  entre catálogo, categoría y ficha (una página tapada en el `Navigator` de la
  tienda, dentro del scroll, que el `Overlay` no vuelve a medir); el
  diagnóstico anterior era falso. Arreglado sin mantener páginas tapadas.
- 2026-10-06 — corrección — [catálogo](paginas/catalogo-y-fichas.md),
  [editor](paginas/editor-del-sitio.md) y [estado](paginas/estado-y-pendientes.md):
  etapa 3d, la ficha de producto como plantilla en el lienzo; despacho y retiro
  editables y la tarifa más barata también en Flutter; la propuesta del editor
  completa; la aserción de debug también entre categoría y ficha, y por qué
  cambiar el visor de la tienda no la arregla.
- 2026-10-06 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y
  [editor](paginas/editor-del-sitio.md): etapa 3c, una plantilla para las 11
  categorías (`@catalog/categories`, «Diseño propio» por categoría, la misma
  regla en Flutter y en el servidor HTML).
- 2026-10-06 — corrección — [editor](paginas/editor-del-sitio.md) y
  [catálogo](paginas/catalogo-y-fichas.md): etapa 3b sin plantillas (Catálogo
  en tablas, todo lo de una categoría en su página, Ajustes del sitio con
  índice, versiones automáticas, copiar y pegar secciones); «Frenos» son tres
  categorías y el guardia de enlaces ahora sigue la regla de la ruta;
  [estado](paginas/estado-y-pendientes.md) con la aserción de debug anterior
  al lienzo.
- 2026-10-06 — corrección — [catálogo](paginas/catalogo-y-fichas.md) y
  [editor](paginas/editor-del-sitio.md): etapa 3a, `/productos` y las 11
  categorías se editan sobre su página; la trampa de la recarga en caliente
  con un campo nuevo; [estado](paginas/estado-y-pendientes.md) con el ERP
  1.0.12 publicado y la etapa 3b pendiente.
- 2026-10-06 — corrección — [editor](paginas/editor-del-sitio.md): etapa 2b,
  la lista «Secciones» (columna a la izquierda desde 1584 px o el panel sin
  selección) y la trampa del documento que sobrevive a su página;
  [estado](paginas/estado-y-pendientes.md) con el ERP 1.0.11 publicado.
- 2026-10-06 — corrección — [editor](paginas/editor-del-sitio.md): etapa 2a,
  la barra de arriba con los tres lugares, la página a la vista y «Guardar»
  siempre arriba; [estado](paginas/estado-y-pendientes.md) al día.
- 2026-10-06 — corrección — [editor](paginas/editor-del-sitio.md): etapa 1
  del rediseño aprobado, `/servicios` se edita sobre la página (secciones,
  textos en el lugar, panel de la selección, «Guardar» común) y la trampa del
  atajo de `Espacio` que se come los espacios;
  [catálogo](paginas/catalogo-y-fichas.md) dice dónde se edita;
  [estado](paginas/estado-y-pendientes.md) con las etapas 2 y 3 y el ERP
  1.0.10 publicado.
- 2026-10-06 — corrección — [catálogo](paginas/catalogo-y-fichas.md):
  `/servicios` como lista de precios (portada, planes, servicios por grupo,
  cierre), decidido en `Catálogo web > Presentación`; las 10 categorías de
  servicios; [editor](paginas/editor-del-sitio.md) y
  [estado](paginas/estado-y-pendientes.md) con el pendiente de rediseñar las
  páginas de configuración del editor.
- 2026-10-06 — corrección — [estado](paginas/estado-y-pendientes.md): los
  bloques del editor que ninguna página usa no se copian con el aspecto viejo
  de Flutter; el dueño pidió verlos rediseñados antes (propuesta en Claude
  Design) y la tercera tanda de la fase 5a espera su visto bueno.
- 2026-10-06 — corrección — [editor](paginas/editor-del-sitio.md): el HTML
  dibuja también preguntas, llamado a la acción, características y «sobre
  nosotros», y dice qué tipos faltan; [estado](paginas/estado-y-pendientes.md)
  al día.
- 2026-10-06 — corrección — [rutas](paginas/rutas-y-navegacion.md): las
  páginas del editor (`/pagina/<slug>`) en el servidor HTML con texto, botón
  y separador (fase 5a); [editor](paginas/editor-del-sitio.md) dice qué
  bloques dibuja el HTML y que uno con superficie propia queda en Flutter;
  [estado](paginas/estado-y-pendientes.md) con el ERP 1.0.9.
- 2026-10-06 — corrección — [portal](paginas/portal-de-clientes.md): el
  login en el servidor HTML (fase 4c), con Auth desde el navegador y los
  enlaces del correo en Flutter; el teléfono de la cuenta nueva se guarda al
  entrar; [seguridad](paginas/seguridad.md) (la contraseña no llega al
  servidor; la regla de Hosting de `/cuenta/**` pisaba el `no-store`),
  [rutas](paginas/rutas-y-navegacion.md) y [estado](paginas/estado-y-pendientes.md)
  al día.
- 2026-10-06 — corrección — [portal](paginas/portal-de-clientes.md): perfil y
  direcciones en el servidor HTML (fase 4b), guardados con `POST
  /cuenta/accion` como el cliente; tres arreglos de las dos tiendas al
  mudarlo; [seguridad](paginas/seguridad.md), [rutas](paginas/rutas-y-navegacion.md)
  y [estado](paginas/estado-y-pendientes.md) al día.
- 2026-10-06 — corrección — [portal](paginas/portal-de-clientes.md): las
  páginas de lectura del portal en el servidor HTML (fase 4a), leídas con el
  token del cliente; reglas al núcleo; [rutas](paginas/rutas-y-navegacion.md)
  y [seguridad](paginas/seguridad.md) al día.
- 2026-10-06 — consulta archivada — [rendimiento](paginas/rendimiento.md):
  celular lento con todo lo público en HTML: 0,8–2,8 s por página contra
  20,5 s de la cuenta, que sigue en Flutter.
- 2026-10-06 — corrección — [rutas](paginas/rutas-y-navegacion.md): el menú
  ancho de escritorio en las páginas HTML, como Flutter (la función del menú
  trae `css_class` desde `20261006120000`); cerrada la diferencia abierta.
- 2026-10-06 — corrección — [rutas](paginas/rutas-y-navegacion.md): el
  encabezado HTML muestra la cuenta con sesión y el menú del teléfono usa la
  regla de Flutter; el menú ancho de escritorio queda como diferencia abierta.
- 2026-10-06 — corrección — [checkout](paginas/checkout-y-pedidos.md) y
  [rutas](paginas/rutas-y-navegacion.md): `/checkout` abierto al servidor; la
  página del pedido en HTML (fase 3c) con su PDF en el servidor; la clave
  publicable pasa la puerta de las funciones; el token del pedido nunca va en
  la dirección.
- 2026-10-06 — corrección — [checkout](paginas/checkout-y-pedidos.md): checkout HTML
  en `/_html/checkout` (fase 3b), tienda de prueba local, y el pedido por
  transferencia de un cliente con sesión que la base deshacía desde el 11-jul.
- 2026-10-06 — corrección — [checkout](paginas/checkout-y-pedidos.md) y
  [rutas](paginas/rutas-y-navegacion.md): `/carrito` pasa al servidor HTML (fase 3a).
- 2026-10-06 — consulta archivada — [publicación](paginas/publicacion-y-despliegue.md):
  costo de Hosting (rastreadores de IA y versiones sin límite) y cómo medirlo.
- 2026-10-06 — corrección — [rendimiento](paginas/rendimiento.md): la foto de
  cámaras del carrusel, 2,1 MB en PNG, pasa a WebP de 118 KB por el editor.
- 2026-10-05 — consulta archivada — [rendimiento](paginas/rendimiento.md):
  portada en vivo, teléfono lento: foto principal 2,7 s, carga 2,8 s.
- 2026-10-05 — corrección — [rendimiento](paginas/rendimiento.md): «Productos
  destacados» baja la copia pequeña de la foto optimizada, no el original.
- 2026-10-05 — corrección — [rutas](paginas/rutas-y-navegacion.md): los
  enlaces `?category=<id>` de los bloques salen con la ruta limpia, sin 301.
- 2026-10-05 — corrección — [rutas](paginas/rutas-y-navegacion.md): desde el
  carrito o la cuenta, un clic de Flutter hacia una ruta del servidor recarga
  la página (fase 2f); ya no dibuja su copia de la portada o del catálogo.
- 2026-10-05 — corrección — [rutas](paginas/rutas-y-navegacion.md): `/contacto`
  pasa al servidor HTML (fase 2e); Instagram de Contacto ya no es un enlace roto.
- 2026-10-05 — corrección — [rutas](paginas/rutas-y-navegacion.md): `/servicios`
  y sus categorías pasan al servidor HTML (fase 2d).
- 2026-10-05 — corrección — [rendimiento](paginas/rendimiento.md): las fuentes
  sí pesaban; WOFF2 latino (21 KB) delante del TTF, foto principal de la
  portada 4,8 → 3,7 s en el teléfono lento.
- 2026-10-05 — corrección — `/` abierta al servidor HTML: Flutter entra por
  `app.html`, el `index.html` raíz se borra en el build; medidas de la portada
  en un teléfono lento (texto ~1 s, foto ~4,8 s, Flutter ~20 s) en el plan de
  migración; pendientes nuevos: fuentes WOFF2 y el PNG de 2 MB del carrusel.
- 2026-10-05 — corrección — la tienda HTML se ve como la Flutter: tarjetas,
  grilla, riel de filtros, hojas «Filtro / Ordenar por» del teléfono,
  paginador, pie de escritorio y de teléfono y ficha de producto medidos a
  1 px contra vinabike.cl; Flutter dibuja Oswald «bold» con el peso 400
  engordado ([marca y tema](paginas/marca-y-tema.md),
  [estado](paginas/estado-y-pendientes.md)).

- 2026-10-05 — corrección — miniaturas de tarjeta: un trabajo copia a 400 y
  800 px la foto de cada tarjeta (de cualquier origen) y la anota en
  `public_image_thumbnails`; las tarjetas HTML las ofrecen en `srcset`; un HEAD
  a Storage dice `no-cache` aunque el GET traiga un año
  ([rendimiento](paginas/rendimiento.md), [mapa](paginas/mapa-del-sistema.md)).

- 2026-10-05 — corrección — rutas públicas abiertas a la tienda HTML:
  `/productos`, categorías, fichas y `/producto/<uuid>` en Cloud Run; Hosting
  sirve un archivo estático antes que una reescritura, así que el build ya no
  escribe instantáneas ahí y la publicación revisa el servidor y su fuente
  ([rutas](paginas/rutas-y-navegacion.md),
  [mapa](paginas/mapa-del-sistema.md),
  [estado](paginas/estado-y-pendientes.md)).

- 2026-10-05 — corrección — fase 1 de la tienda HTML en la ruta oculta:
  catálogo, categorías y fichas; reglas movidas al núcleo; dos defectos de
  Flutter corregidos al compartirlas (filtros técnicos indexables, categorías
  de nombre repetido); la cookie `vb_sin_medir` no llega a Cloud Run; la página
  reenviada viajaba sin comprimir; LCP del catálogo frenado por fotos de
  1.200 px ([rutas](paginas/rutas-y-navegacion.md),
  [catalogo](paginas/catalogo-y-fichas.md), [medicion](paginas/medicion.md),
  [rendimiento](paginas/rendimiento.md)).

- 2026-10-05 — corrección — marca por navegador: `?sin_medir` deja de contar
  un navegador propio en GA4 y el píxel, `?medir` la saca; cookie del dominio
  más `localStorage` ([medicion](paginas/medicion.md)).

- 2026-10-05 — consulta archivada — arranque en frío del servidor HTML con
  `min-instances 0`: usable a los 3,0 s contra 2,5 s despierto; despertar suma
  ~0,3–0,5 s ([rendimiento](paginas/rendimiento.md)).

- 2026-10-04 — consulta archivada — GA4 por nombre de host y ciudad (6-sep→3-oct):
  de 1.185 vistas, 279 no eran de vinabike.cl y 515 eran de vinabike.cl desde
  Seattle, que es el Mac del dueño y los agentes; quedan 391 de clientes. El
  «alza de Estados Unidos» del 24-sep fue nuestra ([medicion](paginas/medicion.md),
  [consolas](fuentes/consolas-google.md)).

- 2026-10-04 — corrección — GA4 contaba como usuarios de la tienda las
  sesiones del ERP web, las vistas previas y `localhost`, que comparten la
  página de la tienda; y las mediciones de los agentes, que abren un perfil
  nuevo en cada carga. Ahora mide sólo el dominio de la tienda y las
  herramientas bloquean la analítica ([medicion](paginas/medicion.md)).

- 2026-10-04 — corrección — medido en vivo por `vinabike.cl/_html/`: usable a
  los 2,6 s contra 24,1 s, pero el primer byte (0,90 s) no bajó como prometía
  el plan; lo fija la ficha técnica (~300 ms por lectura). Corregido en el plan
  y en [rendimiento](paginas/rendimiento.md).

- 2026-10-04 — corrección — el servidor HTML corre en Cloud Run y
  `vinabike.cl/_html/**` lo alcanza. Dos trampas del primer despliegue en
  `services/storefront_html/README.md`: la cuenta de compilación necesita
  `roles/run.builder` aunque tenga Editor, y `dart compile exe` no crea su
  carpeta de salida.

- 2026-10-04 — corrección — el dueño aprobó la migración y empezó la fase 0:
  núcleo Dart compartido en un paquete (los archivos se movieron y las rutas
  viejas los reexportan), dos lecturas públicas `SECURITY INVOKER` en
  producción, servidor Jaspr que reemplaza a la prueba. Medido en producción:
  la ficha técnica cuesta ~275 ms por lectura, también en la tienda Flutter
  ([rendimiento](paginas/rendimiento.md)). Falta Cloud Run, que espera el
  inicio de sesión del dueño en Google Cloud ([estado](paginas/estado-y-pendientes.md)). La revisión de Codex
  (sin P0/P1) encontró marcas sin filtro de empresa y relacionados sin los
  campos del sitio en la lectura (corregido en `20261004190000`), y menús y pie
  que no seguían la regla de Flutter.

- 2026-10-04 — consulta archivada — el dueño preguntó si el sitio y el editor
  podían migrar a HTML sin perder el editor dentro del ERP ni la frescura de los
  datos. Ninguno de los dos requisitos necesitaba Flutter. Se escribió el plan
  (`docs/architecture/storefront-html-migration-plan.md`: núcleo Dart
  compartido, servidor junto a la base, lienzo del editor como visor web en el
  ERP, cuatro fases reversibles) y una ficha de prueba que importa el núcleo
  Dart sin copiarlo, medida en [rendimiento](paginas/rendimiento.md). Espera la
  decisión del dueño ([estado](paginas/estado-y-pendientes.md)).

- 2026-10-04 — corrección — datos estructurados hechos y medidos con un build
  local sobre datos reales: ficha técnica como `additionalProperty` en 1.232 de
  1.295 fichas, migas completas y un solo armado para snapshot y página (la
  página borraba las migas del snapshot al cargar); `BikeStore` con horario,
  logo, mapa y link a `/devoluciones`
  ([datos-estructurados](paginas/datos-estructurados.md)). El envío por tramos
  se implementó (con la función nueva `get_public_online_shipping_tiers`) y se
  retiró tras la revisión: Google no puede acotar «Chile continental» y
  declarar `CL` promete despacho a las islas, con Merchant suspendido por
  información engañosa. Codex encontró además un horario mal tipado que tumbaba
  `/contacto` y el build, un calendario lunes–viernes sin dueño y lecturas sin
  plazo; corregidos, y en la segunda pasada horas imposibles (`24:30`,
  `99:99`) que todavía pasaban.
  Tres afirmaciones anteriores eran falsas: «la ficha no declara
  `description`» (sí la declara; sólo 29 de 1.541 productos tienen texto), «quitar
  el bloqueo de `/pedido/` en robots» (protege el token del pedido; descartado en
  [rutas](paginas/rutas-y-navegacion.md)) y que `web/index.html` fuera fuente: lo
  regenera el build, y el script de doble navegación nunca llegó a producción
  ([publicación](paginas/publicacion-y-despliegue.md)).

- 2026-10-04 — ingesta — el dueño pidió aplicar «absolutamente toda la
  configuración de SEO» de los referentes. Se midió en vivo (portada, categoría,
  ficha, robots, sitemaps) a Oxford Store, Better Bike, Cycling Store, Express
  Bike, RudolfBike, ExtremeZone, Bike Center, Sparta, Canyon, Specialized y
  Commencal. Nace [seo-de-referentes](paginas/seo-de-referentes.md) con la
  comparación y diez brechas en orden de impacto, la ficha
  [referentes](fuentes/referentes.md) y la etiqueta `[Ref]`. Corrección en el
  camino: nuestro HTML sí trae la descripción del producto, pero en
  `<noscript>`, que Google descarta; no son 13 palabras para un rastreador sin
  JavaScript sino ~100. Ingesta de la guía de reseñas de Google (2026-09-08).

- 2026-10-04 — consulta archivada — el dueño fijó el objetivo (tienda premium,
  moderna, segura y bien conectada; venta, correos y creación de cuenta
  impecables) y se revisó el flujo de venta en producción: correos del pedido
  activos y sin errores, pero sólo `order_received` y `cancelled` se han enviado
  en vivo; la última venta web pagada es del 3-may; los 13 correos de cuenta
  coinciden con el repo y hay servidor de correo propio (30/h); el taller no
  recibe correo de pedido nuevo; la tienda sí despacha por tramos y
  `shipping_enabled` es una clave vieja. Ingesta de Google: políticas de
  devolución y de envío a nivel de organización (2026-09-08). Anotado en
  checkout, datos estructurados y pendientes.

- 2026-10-04 — corrección — el dueño precisó la regla 1: si pide algo que el
  editor no puede representar, el agente es libre de crear primero la función o
  el componente en el editor y después aplicar el cambio, sin pedir permiso
  aparte. Escrito como libertad explícita (no sólo como obligación) en
  [principios](paginas/principios.md), la skill, `AGENTS.md`, el aviso de sesión
  y `website-editor-contract.md`.

- 2026-10-04 — corrección — el dueño preguntó si el wiki tenía «esa idea que si
  los agentes aplican cambios, esos no pueden ser implementaciones paralelas a lo
  que se podría hacer en el editor». Estaba en los contratos como invariante no
  negociable, pero en el wiki sólo como una línea del editor y no salió en el
  resumen. Pasa a ser la **regla 1** de [principios](paginas/principios.md), con
  lo permitido y lo prohibido, la prueba de ida y vuelta y un precedente propio
  (23-sep, textos SEO y bloque «MARCAS» por SQL directo); también en el README,
  el índice, la página del editor, la skill, `AGENTS.md` y el aviso de inicio de
  sesión.

- 2026-10-03 — creación — el dueño pidió «una nueva carpeta de second brain…
  como una especie de master schema experto en nuestro sitio web y editor del
  sitio». Se escribieron 17 páginas y 8 fichas de fuente con lo que había
  repartido en el contrato del editor, el handoff, la página instantánea, el
  runbook de pedidos, 11 notas de memoria y el diagnóstico del 23-sep; cada
  número se contrastó con producción y con vinabike.cl ese día. Ingesta de
  Google Search Central (JS SEO, canonical, sitemaps, robots, indexación, fichas
  de comercio, negocio local), Merchant (tergiversación), web.dev (Core Web
  Vitals), Flutter (web FAQ), GA4 (comercio) y schema.org (`BikeStore`). Nacen la
  skill `.claude/skills/sitio-web/`, el lint `scripts/knowledge/lint_site_wiki.py`,
  el hook `.claude/hooks/site_wiki_router.py` y la prueba
  `test/unit/site_wiki_contract_test.dart`.
- 2026-10-03 — consulta archivada — al contrastar con lo vivo salieron cosas que
  ningún documento decía: `robots.txt` bloquea `/cuenta/` y `/pedido/` y eso
  impide que Google lea su `noindex`; el JSON-LD de ficha no declara
  `description`, envío ni devoluciones; el negocio se declara `LocalBusiness`
  genérico (existe `BikeStore`); el píxel de Meta está apagado (sin ID);
  `get_public_store_data` devuelve configuración y bloques de portada (no
  navegación); la precarga la toma `WebsiteService`; la tabla de alias es
  `product_url_aliases`; `banners_management_page.dart`,
  `content_management_page.dart` y la clave `header_nav_links` ya no se usan.
  Anotado en sus páginas y en [estado y pendientes](paginas/estado-y-pendientes.md).

## 2026-10-05 — Páginas de información en HTML (fase 2a)

- Las cinco páginas de información las dibuja el servidor en `/_html/`; las
  trampas medidas (normalización al cargar, espaciado heredado de Material 3,
  líneas redondeadas, densidad −1, bandas de ancho, la llave sobrante de la
  hoja) quedaron en el plan de migración.
- El bloque de contacto mostraba al visitante el aviso del editor en tres
  páginas públicas; ahora usa los datos de Configuración → Contacto. Anotado
  en [estado y pendientes](paginas/estado-y-pendientes.md).

## 2026-10-05 — Portada en HTML (fase 2b)

- La portada completa la dibuja el servidor en `/_html/`, medida contra
  Flutter; las trampas (encabezado que no reserva alto, lienzo que no escala
  el texto, altura mínima, `Wrap` arriba, color del ítem actual) quedaron en
  el plan de migración. Abrir `/` queda en
  [estado y pendientes](paginas/estado-y-pendientes.md).

## 2026-10-07 — La vista HTML del editor dibuja cualquier página

- El borrador lleva la ruta pública en pantalla y el servidor la dibuja con el
  manejador de las visitas, a través de lecturas que llevan el borrador
  (`EditorDraftReads`): catálogo, categorías, ficha e información salen sin un
  dibujo aparte. Las marcas son una capa sobre la página.
- Trampas medidas: una categoría entrada desde el catálogo se empuja y sólo
  `GoRouter.state` la nombra; la vista nativa de macOS no recibe movimientos
  del puntero; la captura de una ventana en segundo plano es vieja (runbook
  de control de la app).
- Hallazgo: el lienzo Flutter lista 1.615 productos y la tienda 538; queda en
  [estado y pendientes](paginas/estado-y-pendientes.md).

## 2026-10-07 — Escribir los textos sobre la vista HTML (5d)

- Con el bloque elegido, un clic en un título o texto lo vuelve editable en
  la página; el editor lo arrienda por el mismo dueño que el lienzo
  (`WebsiteInlineFieldBinding`) y lo escribe como un paso del historial.
- Trampa medida en la app: un bloque dibujado una vez por banda tiene dos
  elementos con el mismo `data-block-id`, uno oculto; la página marcaba el
  primero. Se marca el que se ve.
- El carrusel no avanza solo en el borrador (como el lienzo), y sus flechas
  lo mueven.

## 2026-10-07 — La vista HTML en el ERP web

- Probada con la sesión del dueño en Chrome: el visor de la web carga la
  página como `data:` URL, de otro origen; el editor no podía ejecutar nada
  en ella (ni marco, ni barra, ni escritura). Ahora se hablan por mensajes en
  los dos sentidos, firmados con la ficha de la vista.

## 2026-10-07 — Segunda prueba de la vista HTML en el ERP web

- El editor no le contestaba a la página: guardar la ventana del marco con
  `event.source!` la lee, y una ventana de otro origen no se deja leer. Se
  guarda sin leerla y sólo se le escribe.
- El ERP web no arrancaba después del deploy: el service worker de Flutter
  mezclaba partes de dos builds. El ERP web va sin service worker y retira el
  viejo; una pestaña de antes de un deploy avisa «Hay una versión nueva».
- Verificado en el ERP web publicado (2450c55e): la página recibe la
  selección (barra, «Agregar aquí», alto) y se escribe un título con ⌘↵, que
  se deshace. El worker viejo se fue solo; la primera carga aún corrió el
  programa viejo, y `index.html` lo retira ahora antes de arrancar.

## 2026-10-07 — Las secciones del muestrario, en Flutter y en HTML

- Construidas desde el lienzo aprobado: cifras, carta del taller, planes,
  testimonios, galería, equipo, preguntas, franja de marcas y llamado, con
  tonos de la marca y anchos por el bloque decididos en el núcleo. El HTML
  ya cubre todos los tipos salvo `canvas` y `footer`.
- `text-wrap: balance` en el HTML y una `Row` por línea base dentro de
  `IntrinsicHeight` en Flutter rompían la paridad; el detalle está en la fase
  5a del plan de migración.
- Vistas en la app real antes de publicar: el bloque nuevo de cifras decía
  «4,8 en Google» con la nota real en 4,4. Ahora la nota y las reseñas salen
  de la sincronización, los precios de ejemplo son los del catálogo y nada
  inicial afirma plazos ni certificaciones. Dos bandas seguidas se tocan.

## 2026-10-07 — El bloque canvas en HTML

- `canvas` lo dibuja el HTML (escenario + capas del carrusel); siguen en
  Flutter los que tienen una capa de producto o un video de fondo.
- Al compararlo apareció que el lienzo Flutter cortaba el texto de una capa
  que no cabe y el HTML no: el carrusel en vivo ya tenía ese caso en la
  tableta. Ahora Flutter tampoco corta.

## 2026-10-07 — Código muerto del sitio fuera

- Borradas las páginas sin ruta del editor viejo (banners, contenido) y del
  portal viejo (cuenta, tablero «premium»), más la lista y el detalle viejos
  del chat. `/cuenta/mensajes` redirige al centro de chats en vez de dibujar
  una lista distinta. La clave `header_nav_links` se queda: nadie la lee y
  borrarla es una escritura que borra.

## 2026-10-07 — El catálogo del lienzo es el del cliente

- Causa de los 1.615 productos del lienzo: Editar no usaba la lectura de la
  tienda, cargaba todo lo editable (no publicado y agotado) y filtraba y
  paginaba en la app. «Ver como cliente» lo heredaba porque cambiar de modo
  no vuelve a cargar. Se quitó ese camino: los tres modos piden al servidor.

## 2026-10-07 — Los botones en la vista HTML

- Un botón del bloque elegido se edita en su lugar con la tarjeta del
  lienzo (texto, destino, estilo). Los campos de cada botón los nombra el
  núcleo (`WebsiteButtonFields`) y la página los pide por nombre.
- Comprobado antes con clics reales: un diálogo de Flutter sobre la vista web
  de macOS recibe los clics.
- Las capas de una campaña (diapositiva de cámaras, 33 capas) se eligen con
  un clic en la vista HTML; antes sólo se elegía el carrusel.
- Las fotos de sobre nosotros, servicios, galería y equipo se cambian con
  un clic en la vista HTML (selector de imágenes del lienzo).
- La capa elegida se mueve y cambia de tamaño arrastrando en la vista HTML,
  por la manipulación directa del lienzo.
- La capa arrastrada en la vista HTML cae como en el lienzo: se pega a bordes
  y centros (del canvas y de otras capas) con línea guía, o a la grilla del
  documento; Mayús y Escape como en el lienzo.
- Revisión de Codex: un botón o una foto pedida para otro tipo de bloque se
  rechaza (hero y CTA comparten la llave del texto).
- En macOS las flechas de la vista HTML no hacían nada: un clic no le da el
  teclado a la vista nativa. El editor lo toma y se lo pasa; Suprimir y ⌘D
  borran y duplican la capa como en el lienzo.
- La capa elegida se gira en la vista HTML con su manilla; su marco se
  dibuja girado y una capa girada cambia de tamaño en sus propios ejes.
- El HTML pinta la superficie propia de un bloque (pestaña Estilo) como
  Flutter: antes una página con un bloque con estilo volvía entera a Flutter.
- La vista HTML es el lienzo con que abre el editor en macOS y el ERP web;
  cada equipo recuerda si se apaga.
- Formato y fondo iguales en el lienzo y la tienda: el HTML dibuja el formato
  del hero, la nota de testimonios, el cargo del equipo y el título de
  reseñas; el banner de video lo dibuja en los dos; se quitó «Formato» donde
  nadie lo usaba. El título de reseñas lee el fondo real. Cambiar de vista ya
  no ofrece «Restaurar» el borrador propio.
- Una diapositiva de carrusel con video se dibuja en HTML (archivo o
  YouTube, sólo la que se ve reproduce); antes mandaba la página a Flutter.
- Todo bloque de productos se dibuja en HTML: destacados, lo nuevo y una
  categoría (antes sólo los elegidos a mano) y el diseño carrusel. La tienda
  no tiene productos destacados hoy: un bloque nuevo sale vacío.
- La grilla de categorías sin fotos se dibuja en HTML con las categorías
  publicadas, como Flutter.
- El video de fondo de un lienzo se dibuja en HTML (sólo en el escenario
  visible, después de cargar la página) y el llamado de alto fijo con
  relleno también: ya ningún estilo de bloque manda la página a Flutter.
- Las capas de producto del lienzo se dibujan en HTML. Antes, el lienzo de
  Flutter leía la tabla de productos directo (mostraba agotados y enlazaba
  por id); ahora los dos leen como la tienda. Codex revisó el bloque: la
  portada Flutter cortaba un bloque de destacados a 8, una lista caída
  tumbaba la página entera, el video del lienzo cargaba lejos de la pantalla
  y el botón de color no decía su valor; todo corregido.
- El embudo de GA4 está completo: la tienda manda también qué listas se ven
  y cuál tarjeta se abre, el carrito (ver, sumar, restar, quitar) y los pasos
  de envío y pago del checkout. Probado en la tienda local de prueba.
- La vista HTML del editor responde al dedo: mover, cambiar de tamaño y
  girar capas, mover bloques y cambiar su alto, sin perder el desplazamiento
  de la página. Codex revisó las capas de producto y el embudo de GA4:
  cuatro arreglos (una lectura por lienzo, pasos del checkout medidos sólo
  por decisión del cliente, carrito sin eventos falsos).
- El nodo del local en los datos estructurados publica sus coordenadas
  (`geo`) y el país como `CL`, tomados de la ficha de Google por el refresco
  diario y la sincronización del editor.
- Séptima revisión de Codex (geo): el refresco vacía las coordenadas y el
  código que el lugar ya no trae, y el generador del `index.html` recorta los
  espacios de cada ajuste como el servidor HTML. Refresco forzado una vez: el
  nodo vivo ya publica `geo` y `CL`.

## 2026-10-08 — Lo que ninguna regla nombra va al servidor

- Un recorrido de vinabike.cl encontró las dos últimas páginas de Flutter
  fuera de sus rutas: una dirección inexistente respondía la app con **200**
  (soft 404) y `/tienda/producto/<uuid>` era una copia estática de la página
  de Flutter que redirigía en el navegador. Ahora `**`, `/tienda` y
  `/tienda/**` van al servidor HTML (404 real y 301 reales) y Flutter queda
  sólo en `/auth/callback`, `/cuenta/chats(/**)` y
  `/cuenta/descargas/android`. `/shop/**` ya eran 125 redirecciones de
  Hosting, que corren antes que cualquier reescritura.
- La vuelta de Google y la confirmación de una cuenta las canjea el login
  HTML (`grant_type=pkce` desde el navegador, `enter`, «Mi cuenta»); Flutter
  queda con la recuperación, la invitación y la vuelta de Google del editor.
  Probado contra el Auth local: un `auth.flow_state` hecho a mano necesita
  `provider_access_token` y `provider_refresh_token` en `''`, no NULL (con
  NULL GoTrue 2.188 cae en un 500 por puntero nulo al leerlo).
- Recuperar la contraseña y aceptar una invitación también son del login
  HTML: verifica el `token_hash` del correo, pide la clave y la cambia por la
  tienda. Flutter ya no arranca para ningún enlace de Auth de un cliente.
  Probado con enlaces reales de `auth/v1/admin/generate_link` contra el Auth
  local (un cambio de hash en la misma página no recarga: probar entrando
  desde otra página, como llega un correo).

## 2026-10-08 — La descarga de Android del equipo, en HTML

- `/cuenta/descargas/android` pasó al servidor (`android_download_page.dart`)
  con las palabras en el núcleo (`android_download_words.dart`) y el
  manifiesto validado por el mismo `AndroidReleaseManifest`, que se movió al
  núcleo. Flutter queda en vinabike.cl sólo para los chats y la vuelta de
  Google del editor.
- Trampa de Storage: firma el nombre tal como viene en la dirección. Firmar
  cada tramo con `encodeComponent` (`1.0.16%2B116`) da un enlace que responde
  «Invalid signature»; la ruta va como la escribe `createSignedUrl`.
- Storage esconde lo que la seguridad de filas no deja leer: una cuenta sin
  perfil del equipo recibe 404 y ve «todavía no está publicada», como en
  Flutter.

## 2026-10-08 — «Soporte» en HTML

- Los chats del portal pasaron al servidor (fase 4h): ninguna reescritura de
  la tienda va ya a `app.html`. Palabras y reglas en el núcleo
  (`customer_chat_words.dart`), compartidas con la copia Flutter del ERP.
- El stack local de Supabase corre **sin Realtime** (los recorridos lo
  excluyen); levantarlo a mano deja una ranura de replicación en la base
  compartida. El saludo del protocolo se probó contra el Realtime de
  producción con la llave pública (unión y latido `ok`, sin filas) y el
  evento → redibujo con un socket simulado en la página.
- Trampas de la base local al armar un chat de prueba: `messages.type` sólo
  admite `text|image|file|system|action_request`; un archivo privado necesita
  su fila `attached` en `messaging_attachments`; el contexto de una
  conversación exige su fila primaria en `conversation_contexts` (un
  disparador diferido lo revisa al confirmar); aprobar un presupuesto exige
  al menos una línea (rechazar no).

- Buscar una llave y después insertar no evita un duplicado: dos envíos a la
  vez no se ven. La regla de «un mensaje por `client_message_id`» quedó en la
  base (`20261008010000`), y los topes de largo de la consulta y de la nota
  salen de las funciones de la base, no de una cifra puesta en el servidor
  (décima revisión de Codex).

## 2026-10-08 — La vista HTML del editor en Android

- Medida en el emulador con el dedo y por DevTools del WebView: funciona y
  queda por defecto en Android. Defectos corregidos (plan, fase 5e): las
  marcas «Agregar aquí» del lienzo Flutter encima de la página, terminar de
  escribir sin teclado físico («Listo» y ✕), el texto bajo el encabezado con
  el teclado abierto, el menú de selección de Android sobre la barra, el
  bloque oculto que desaparecía del borrador y otra página que abría en el
  lugar de la anterior. Windows y el iPhone siguen en el lienzo Flutter.

## 2026-10-08 — El editor en el iPhone, que es el ERP web

- Sin app de iOS publicada (ML Kit no compila para el simulador arm64), el
  iPhone usa el ERP web en Safari. Medido en el simulador contra la base
  local: con una hoja o un menú del editor abierto, el toque se lo llevaba
  la página de abajo. Corregido en `WebsiteHtmlDraftView` (la vista le quita
  el puntero a su marco mientras una ruta está encima y se lo devuelve tras
  el `click` sintético del toque).
- El perfil local del ERP web (`web_preview.sh --local`) le pedía el
  borrador a vinabike.cl con la sesión local; ahora usa el servidor HTML
  local.
- Diapositiva de cámaras: en teléfono su primera línea quedaba bajo el
  encabezado (las capas se ubican desde el borde del bloque y el encabezado
  transparente flota encima, en el editor igual que en la tienda). Corregida
  desde el editor; en tableta sigue montada (pendiente).

## 2026-10-08 — Una tableta propia para la diapositiva de cámaras

- La composición sólo tenía escritorio (1200) y teléfono (390). Entre 600 y
  900 px el escritorio se achicaba con el texto del mismo tamaño y el título
  montaba la segunda línea; entre 900 y ~1046 la primera línea quedaba bajo
  el encabezado y las flechas del carrusel tapaban el botón.
- El editor no tenía cómo darle a Tablet su propio ancho de diseño (el dato
  existía; faltaba el control). Se agregó «Ancho de diseño» en «Reglas del
  lienzo», con valor propio por dispositivo.
- Al actualizar la diapositiva, el editor la seguía mostrando como
  «Configuración anterior»: la proyección que lee el inspector inventaba el
  ancho de teléfono viejo y perdía el registro de la migración. Corregido,
  con pruebas que lo reproducen (también afectaba a toda diapositiva compuesta
  en el editor). Codex revisó el cambio y halló que restaurar una diapositiva
  que nunca guardó su ancho de teléfono dejaba escrito el 390; corregido.
- Desde el editor de producción: actualizar, 24 valores de escritorio, ancho
  de tableta 768 y 55 valores de tableta, cada capa comprobada antes de
  escribir; el guardado quedó igual a la simulación local. Con el documento
  actualizado el carrusel pone sus flechas a los costados desde 600 px (antes
  640): la línea naranja de tableta se corrió 8 unidades por eso.

## 2026-10-08 — ficha de Google y pedido de reseñas

- Comparación con la competencia en Maps y guías de ranking local; ficha con
  descripción y categoría «Tienda de bicicletas» (pendientes de Google); el
  resto quedó bloqueado por el control de seguridad.
- Pedido automático de reseña por WhatsApp después de cada entrega
  (`20261008200000`, plantilla `resena_google_v1`).

## 2026-10-08 — categorías que Google puede encontrar

- 19 categorías publicadas (30 en total) y texto propio en las 30, en su
  «Descripción» del ERP; título por defecto «… para bicicleta | Viñabike Viña
  del Mar». «Neumáticos» respondía 404.

## 2026-10-08 — feed de Merchant al día y marcas del fabricante

- `google-merchant-feed` seguía en la versión del 21-jul; la regla del 24-jul
  que exigía GTIN o MPN, al desplegarse, dejó el feed en 1 producto. Ahora la
  falta de identificadores es aviso (Google: rendimiento limitado) y el feed
  vuelve a 65, sin «Aliexpress» ni «Andes Industrial» como marca.
- 139 productos reciben la marca del fabricante que ya decía su nombre.
- Pendiente para cuando se levante la suspensión: 359 productos listos y 65
  marcados para Merchant.

## 2026-10-08 — contenido de catálogo, marcas y fichas de servicio

- El dueño pidió todo lo que lleve más clientes («todo lo relacionado a eso
  que se pueda mejorar, hay que hacerlo»). Diagnóstico de SEO hecho con Search
  Console, el sitemap y el JSON-LD de las 1.295 fichas: casi ninguna tenía
  descripción y 429 tenían el nombre del proveedor en MAYÚSCULAS.
- Llenado de `website_name` y `website_description` para las 1.295 fichas
  visibles y 59 servicios, con las reglas que quedaron en
  [catálogo y fichas](paginas/catalogo-y-fichas.md). Se escribió por el
  conector de Supabase: desde la red del Mac (salida por Seattle) el pooler
  de São Paulo no respondía en 5432/6543.
- Al revisar el JSON-LD se vio «Aliexpress» como marca, también visible en la
  ficha y en las tarjetas: regla `isPublicProductBrand` en el núcleo y en el
  feed de Merchant.
- La ficha de un servicio decía «En stock», «Agregar al carrito» y «Despacho
  a domicilio»: ahora se agenda, se declara `Service` y entra al sitemap.


## 2026-10-09 — guías del taller

- La búsqueda real es del taller (719 impresiones con «taller» contra 51 con
  «neum» en tres meses), así que el contenido que faltaba eran guías de
  reparación, no páginas de filtro. El editor ganó la plantilla «Guía»
  (`/guias/<slug>`, índice `/guias`, `Article`, fecha y minutos de lectura) y
  se publicaron cinco con sus operaciones: mantención, frenos, cadena,
  pinchazos y ruedas, con las cifras de 472 trabajos entregados
  ([editor](paginas/editor-del-sitio.md), [rutas](paginas/rutas-y-navegacion.md)).
- La lectura de una página del servidor no traía la plantilla, y las pruebas
  no lo vieron porque sus dobles la traían: toda guía volvía a `/pagina/`.
  Ahora una prueba mira las columnas que pide la lectura real.
- Para que un menú o un botón enlace directo a una guía, el shell de la
  tienda trae la plantilla de cada página (`20261009010000`).
- Un bloque Productos con sólo servicios mostraba el logo de la tienda en
  cada tarjeta (los servicios tienen el logo como foto): ahora es la lista de
  precios de `/servicios`. El bloque Botón cruzaba la página en naranjo sobre
  blanco (2,9:1): ahora va centrado y en el color principal.
- Codex revisó el cambio (sólo lectura): `/Guias/...` con mayúscula daba 404
  (ahora 301 a minúsculas, también `/Pagina/...`) y la tarjeta destacada
  escribía en blanco fijo sobre el color principal (ahora en el que el tema
  lee sobre él). Lo que una guía omitiría si tuviera un bloque que el HTML no
  dibuja quedó anotado en [editor](paginas/editor-del-sitio.md).
- El dueño creó la cuenta de Google Ads (sin campañas: decidió no pagar
  anuncios) y con su ID se mandó a soporte de Merchant el pedido de nueva
  revisión. El clasificador bloqueó elegir el país en el formulario; el dueño
  terminó el envío ([merchant](paginas/merchant-y-perfil-de-google.md)).
- La miniatura del paquete local para «taller de bicicletas viña del mar» era
  una foto de un cliente: la ficha no tiene portada y sólo trae logo y frente.
  El clasificador bloqueó subir la portada; queda para el dueño
  ([merchant](paginas/merchant-y-perfil-de-google.md)).
- 2026-10-24 — Calidad premium de la portada: el editor ganó la portada
  «Partida» con un destacado del catálogo y la nota de Google, la «Franja de
  promesas», una tarjeta de producto nueva para todo el sitio (con «+» al
  carrito y «En stock») y reseñas renovadas; la portada se rearmó con esas
  operaciones ([editor](paginas/editor-del-sitio.md)).
- 2026-10-24 — El carrito vende lo que falta: «Te puede faltar» ofrece las
  cámaras que calzan con el neumático (o los neumáticos de la cámara), con
  «Agregar» sin salir, y el carrito estrena el diseño de la tienda nueva en
  HTML y Flutter ([checkout](paginas/checkout-y-pedidos.md)).
- 2026-10-24 — Las páginas del servidor HTML no declaraban ícono y
  `/favicon.ico` daba 404: vuelven el «VB» en la pestaña y para Google
  ([marca](paginas/marca-y-tema.md)).
- 2026-10-24 — En el teléfono, la ficha deja el precio y «Agregar al
  carrito» fijos abajo cuando su botón sale de la vista (opción de la
  plantilla de ficha); Servicios y «Lo que va con esto» pasan a títulos como
  se escriben ([catálogo](paginas/catalogo-y-fichas.md)).
- 2026-10-24 — La búsqueda del catálogo entiende las palabras del taller
  chileno, la ficha técnica y las medidas como se escriben («camara fv»,
  «29x2.25», «cadena 11v», «pata de cambio»), en producción
  (`20261024030000`); el buscador del encabezado vuelve en el servidor HTML,
  aún sin publicar ([catálogo](paginas/catalogo-y-fichas.md)).
- 2026-10-24 — «Incluir agotados» en la búsqueda: la tienda lo ofrece desde
  «Reglas de la tienda» y la base lo aplica sólo a una búsqueda, con lo que
  hay en stock primero (`20261024050000`, `060000`; «camara fv» 3 → 40)
  ([catálogo](paginas/catalogo-y-fichas.md)).
- 2026-10-24 — «Pregunta por este producto»: caja bajo la compra y hoja con
  preguntas para tocar; WhatsApp o el chat del portal con el producto en el
  mensaje y, por el chat, como contexto `product` de la consulta; vuelve del
  login y se envía sola. Aún sin publicar
  ([catálogo](paginas/catalogo-y-fichas.md), [medición](paginas/medicion.md)).
- 2026-10-24 — Lo que se busca y no se encuentra: `20261024070000` y `080000`
  en producción (tabla `catalog_search_misses`, nombres con tildes de los 94
  grupos); la tienda lo manda por `POST /buscar/sin-resultados` y el ERP lo
  muestra en «Búsquedas» del catálogo, con el vocabulario editable. La búsqueda
  vacía del catálogo pregunta por WhatsApp con lo buscado. Envío sin publicar
  ([catálogo](paginas/catalogo-y-fichas.md), [rutas](paginas/rutas-y-navegacion.md)).
- 2026-10-24 — Menú del encabezado medido: 78 de 106 categorías del menú están
  sin publicar y no salen (631 productos para la web, 235 con stock); su enlace
  abre «Productos» genérico sin filtrar. La publicación del 2026-10-08 no era
  «sólo Google». Propuesta de menú en columnas o riel, con referentes (Bike24,
  bike-components, Evans, Specialized) ([rutas](paginas/rutas-y-navegacion.md),
  [pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-25 — El buscador: una medida decide y una pieza es esa pieza
  (`20261025010000`, en producción). «cassette 7v» traía cassettes de 8 y 9
  porque la etiqueta de identidad de la opción HG dice «… 7v sólo según filas
  C-731»; los decimales se partían («camara 20» encontraba «2.20»); otra pieza
  que sólo mencionaba la buscada salía como ella. Batería de 54 búsquedas reales
  medida antes de desplegar con el cuerpo de la función como `select`
  ([catálogo](paginas/catalogo-y-fichas.md)).
- 2026-10-25 — El buscador, rápido: documentos de búsqueda por producto
  (`20261025040000`, `050000`, en producción; «cadena» 585 → ~130 ms en la
  base, 1,3–2,0 → 0,67–1,0 s por tecla en vivo). La caja directa a Cloud Run,
  sin esperar la respuesta para pintar, queda esperando «publica». Trampas: una
  función SQL grande se planifica en cada llamada aunque no haga nada; un
  `not exists` entre CTE es un bucle anidado
  ([catálogo](paginas/catalogo-y-fichas.md), [rendimiento](paginas/rendimiento.md)).
- 2026-10-25 — 1.0.41 publicada: la caja pregunta directo a Cloud Run. La
  huella de los documentos no se incrustaba (`immutable` sobre `concat_ws`,
  que es `stable`, y con `set`): 44 ms en toda lectura del catálogo;
  `20261025060000` la arregla (sin término 110 → 60–78 ms; sugerencias en la
  base ~105–119 ms). El Mac del dueño sale por Seattle: ~200 ms de viaje a
  São Paulo que un cliente en Chile no paga
  ([rendimiento](paginas/rendimiento.md)).
- 2026-10-28 — El buscador como escribe el cliente: batería de ~220 búsquedas
  de cliente; en producción `20261028010000`–`040000` (la última palabra es un
  comienzo, «27» es 27.5, corrección contra las palabras de la tienda, plural y
  género, el lado es del producto, servicios para «taller»); la caja con
  corrección y agotados, sin publicar. Herramienta
  `tool/customer_search_battery.py` ([catálogo](paginas/catalogo-y-fichas.md)).
- 2026-10-29 — Cómo va en Google, contra septiembre: octubre es el mejor mes
  en 16 (165 vistas y 5 clics al día; septiembre 79 y 2,6), la portada trae
  101 de los 139 clics en posición 6,4, las categorías están en posición 35,
  el sitemap tiene 1.323 direcciones con 812 indexadas (61 %; 47 % el
  14-oct) y en GA4 Chile hubo 263 sesiones (máximo), 24 de asistentes de IA.
  Las «noindex» del sitemap son lecturas viejas de la tienda Flutter
  ([SEO técnico](paginas/seo-tecnico.md), [consolas](fuentes/consolas-google.md),
  [pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-29 — Categorías en Google: guía con tres preguntas y textos de
  Google en 21 categorías más (Componentes como «repuestos», Ruedas, Frenos,
  Transmisión, Dirección, Luces, Pedales…) y `/productos` como «Repuestos y
  accesorios para bicicleta en Viña del Mar», escritos con el modelo del
  editor. `{desde}` sólo en categorías de una pieza (Frenos decía «desde
  $ 300»). El editor no guardaba las categorías con nombre repetido en
  «Servicio»: corregido en el código, sale con la próxima publicación
  ([catálogo](paginas/catalogo-y-fichas.md),
  [pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-29 — El buscador fallaba una de cada seis veces con la base
  ocupada. Desde la caja directa a Cloud Run nada guardaba las respuestas
  entre visitas, el conteo de agotados releía los filtros de categoría, y la
  caja no reintentaba ni avisaba. Arreglado en el código, sale con «publica».
  Lo de fondo es que la base Micro se satura con poca carga
  ([rendimiento](paginas/rendimiento.md),
  [catálogo](paginas/catalogo-y-fichas.md),
  [pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-29 — Publicado: 1.0.42 (`0a3a382b`) y el servidor HTML en
  `storefront-html-00101-dqf` (`eb9e87b6`). En vivo, 66 búsquedas sin 503 y
  p90 0,41 s en el servidor. El tamaño de la base pasó a «Depende del dueño»
  ([pendientes](paginas/estado-y-pendientes.md)). Al revisar en vivo
  apareció «1 productos» en el listado y en la caja, y un 503 del buscador que
  la consola mostraba como error de CORS. Los dos se arreglaron en el servidor
  (`storefront-html-00102-rwk`) ([rendimiento](paginas/rendimiento.md)).
- 2026-10-29 — Fotos de productos: de 69 con stock sin foto, 6 tenían foto
  oficial en tiendas Shopify y ya se venden; los otros 63 ($763 mil a precio
  web) son marcas de AliExpress y repuestos genéricos sin foto confiable, y van
  a la lista del dueño. El camino quedó en
  `scripts/product_image_pipeline_README.md`
  ([pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-29 — Las dos decisiones del pago quedaron con pantallazos para el
  dueño: el carrito de ahora contra el de antes, y el pago con y sin
  «Continuar con Google» (el botón, sólo en una copia local). El navegador
  integrado de Claude quedó marcado con `?sin_medir`
  ([pendientes](paginas/estado-y-pendientes.md),
  [medición](paginas/medicion.md)).
- 2026-10-29 — Con el Chrome del dueño conectado: pedí indexación de 11
  páginas con guía nueva (la cuota se agotó en la 12.ª; quedan 10). Merchant
  está cerrado para siempre: el correo del 2026-10-09, sin leer hasta hoy,
  dice que se alcanzó el máximo de apelaciones. La ficha de Google ya tenía
  `https://vinabike.cl/`. Instagram sólo deja editar enlaces desde el teléfono,
  y la página de Facebook (4 seguidores) no tiene sitio, teléfono ni dirección
  ([merchant](paginas/merchant-y-perfil-de-google.md),
  [pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-30 — Página de Facebook completa como las de Padro y Doctor Bike:
  presentación sin eslóganes, Bicicletería y reparación, teléfono, correo,
  Instagram, «Tienda online» a vinabike.cl, horario del sitio y WhatsApp como
  botón principal (el número ya estaba verificado en Instagram, no pidió
  código). Faltan la contraseña de facebook.com/vinabikecl, la portada y el
  horario que no calza con Instagram
  ([pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-30 — facebook.com/vinabikecl activa (el dueño escribió su
  contraseña) y el pie y /contacto del sitio la enlazan: campo Facebook de
  «Redes sociales» del pie en el editor, guardado desde la app instalada;
  `website_settings.facebook` y el HTML en vivo lo confirman. El JSON-LD sigue
  sin `sameAs` para las redes ([pendientes](paginas/estado-y-pendientes.md)).
- 2026-10-31 — El tráfico de Supabase (20,8 GB el ciclo anterior, 94 % PostgREST)
  venía de lecturas repetidas, no de visitas: el armazón de la tienda en cada
  página (~4.400 al día, ~37 kB comprimido cada una) y, en el ERP, avisos cada
  20 s, tareas cada 30 s y chat cada 90 s con Realtime vivo. El armazón ahora
  viaja sólo cuando cambia su huella
  ([rendimiento](paginas/rendimiento.md#borde-y-datos)).
- 2026-11-01 — Revisión del buscador en vivo, por la pregunta del dueño «¿es
  óptimo, fácil de usar y rápido?». 0 errores en 135 preguntas letra a letra y
  en 48 h; el servidor responde p50 196 ms y p90 314 ms; lo usan 2 o 3
  personas al día y casi no le cuesta a la base. Las categorías de la caja
  ahora cuentan lo de las subcategorías sin publicar («sillin» → Asientos 9,
  no 2) ([catálogo](paginas/catalogo-y-fichas.md#búsqueda),
  [rendimiento](paginas/rendimiento.md#lo-que-se-midió-en-vivo)). Pendientes:
  el orden de «rueda», «grasa» y «cono», y publicar «Herramientas»
  ([pendientes](paginas/estado-y-pendientes.md)).
- 2026-11-01 — «dale, arregla el orden del buscador y publica Herramientas».
  Herramientas: 21 productos de «Viñabike › Herramientas» pasaron a la raíz
  por Edición masiva, se publicó (86 de 147) y quedó en «Accesorios › Inflado
  y más» ([rutas](paginas/rutas-y-navegacion.md#menús-y-destinos)). El
  diálogo «Agregar enlace» guardaba sólo las subcategorías marcadas y perdía el
  enlace con nombre: arreglado en el editor. El buscador (`20261101010000`):
  palabra entera, la descripción no basta al pedir una pieza y 11 piezas
  nuevas en el vocabulario ([catálogo](paginas/catalogo-y-fichas.md#búsqueda)).
- 2026-11-01 — «darle vida a esta página web»: plan con referentes
  (marcas de MTB y aventura, talleres premium, tiendas de Chile), evidencia
  sobre carruseles, señales de IA, la ley del consumidor (arts. 28, 33 y 35) y
  datos reales del taller y del stock, en el documento
  [«Darle vida a vinabike.cl»](https://claude.ai/artifact/3fn5NfDnTQSx4gkHgyZSkr).
  Hallazgos: la foto principal es de un piloto profesional que no es del
  taller; la portada no se mide; 70 % de los clics de Google caen en la
  portada. Además, 6 imágenes de prueba con Gemini, de las que se aprobaron 3
  ([fuentes](fuentes/referentes.md#portadas-que-rotan-2026-11-01),
  [marca](paginas/marca-y-tema.md#imágenes-generadas-2026-11-01),
  [pendientes](paginas/estado-y-pendientes.md)).
- 2026-11-01 — Vista previa interactiva de la portada con el plan aplicado, en
  un lienzo de Claude Design ([«Vinabike.cl con vida»](https://claude.ai/artifact/Pw8w5mWFtp3wLbgJzR3KKa)):
  destacado por mes sin giro automático, precios del taller, buscador, carrito
  y navegación, con productos, precios, stock y reseñas reales. De paso: la
  Mantención Semi y la Full con frenos mecánicos no dicen qué incluyen
  ([pendientes](paginas/estado-y-pendientes.md)). **Corregido el mismo día:** sí lo
  dicen. Sus fichas y /servicios lo publican; el error salió de leer un campo
  vacío sin abrir la página.
- 2026-11-01 — La vista previa de la portada se rehízo en el mismo lienzo
  (versión 3). La anterior se armó con los textos de las páginas de referencia,
  sin mirarlas, y el dueño la vio «AI'ish». Esta parte de capturas de RockShox,
  SRAM, Canyon, Fox, DJI, Commencal, Cannondale, GoPro y Better Bike, y se
  revisó dibujada en local antes de entregarla. Lo que se tomó de cada una y
  las trampas quedaron en [marca-y-tema](paginas/marca-y-tema.md).
- 2026-11-01 — Versiones 4 y 5 de la vista previa, en el mismo lienzo. La 4
  parte del HTML y el CSS publicados en vez de un diseño propio, porque así lo
  pidió el dueño. La 5 cambia el destacado por tres clases de diapositiva: foto,
  producto real recortado y precios en letra grande. Además pasa los planes a
  una tabla con los botones parejos, como TradingView, y convierte la guía del
  mes en un bloque con piezas de MTB que enlaza a la guía publicada. Lo que
  pidió el dueño y la herramienta de recorte quedaron en
  [marca-y-tema](paginas/marca-y-tema.md).
- 2026-11-01 — Versión 6 de la vista previa: los productos van sobre fotos de
  cerro y de sendero del sitio, oscurecidas, en vez de tonos escogidos a mano.
  La guía del mes muestra sus piezas en una franja que se mueve sola. Los
  colores que quedan salen del tema ([marca-y-tema](paginas/marca-y-tema.md)).
- 2026-11-01 — Versión 7 de la vista previa. Lleva imágenes nuevas generadas
  con Gemini: cerro costero, desierto, bosque y sendero de noche, nítidas y sin
  desenfoque agregado. «Precios del taller» quedó a todo el ancho. Cómo pedir
  las imágenes quedó en [marca-y-tema](paginas/marca-y-tema.md).
- 2026-11-01 — Versión 8 de la vista previa. El bosque de la guía y del
  regalo cambió por un sendero vacío con día nublado. El desierto cambió por
  un sendero de mediodía sin ciclista. Las dos se hicieron describiendo fotos
  reales de Google Imágenes. La mitad izquierda de la guía tiene más sombra y
  las piezas de la franja se apagan al entrar en ella. Qué pidió el dueño y
  cómo pedir las imágenes quedó en [marca-y-tema](paginas/marca-y-tema.md).
- 2026-11-01 — Versiones 9 y 10 de la vista previa. El destacado tenía nueve
  diapositivas iguales: letra gigante, botones naranjos y fondo de naturaleza.
  Ahora cada una sigue el diseño de una referencia distinta, con el color de esa
  referencia o de su producto y no los del tema, porque el dueño corrigió esa
  lectura. Ya no se repite el Rekon: entraron el cassette, las cadenas, los
  bombines, los lentes y los candados. Quedó en
  [marca-y-tema](paginas/marca-y-tema.md) y el pendiente del editor en
  [estado](paginas/estado-y-pendientes.md).
- 2026-11-02 — Versión 11 de la vista previa. La tabla de precios del taller
  salió de la portada y queda para /servicios. La tercera de noviembre ahora es
  «Neumáticos a pedido» de Maxxis, con la marca en letras enormes, y no un
  precio solo ni el centrador. Los títulos ya no son preguntas y WhatsApp quedó
  donde es la acción. El catálogo a pedido (TeknoBike) quedó como pendiente en
  [estado](paginas/estado-y-pendientes.md).
- 2026-11-02 — Cotizaciones: mensajes al cliente (correo por el worker, WhatsApp «Por enviar» para el
  equipo, omitidos si la oferta deja de valer) y la bandeja del ERP junta las del sitio con las
  «Cotización» del taller, que siguen abriéndose en Trabajos. Ver
  [checkout](paginas/checkout-y-pedidos.md) y [estado](paginas/estado-y-pendientes.md).
- 2026-11-02 — Cotizar pide cuenta (dueño: «no queremos estafadores») y el cliente elige sus avisos:
  correo, WhatsApp o los dos, con los datos de su cuenta, que la cotización sigue si cambian. Con
  su enlace cambia los avisos; «Mi cuenta» suma Cotizaciones (`/cuenta/cotizaciones`). Ver
  [checkout](paginas/checkout-y-pedidos.md), [portal](paginas/portal-de-clientes.md) y
  [rutas](paginas/rutas-y-navegacion.md).
- 2026-11-02 — Aceptar una cotización es pagarla (`20261103010000`): el pedido web nace al precio
  de la oferta, aparta lo que hay, pide al proveedor lo que viene a pedido con un borrador de
  compra al pagar y emite la venta sola cuando llega (revisión cada 10 minutos o «Revisar si
  llegó»). Probado en la forma de producción sin sus datos (`test_production_shape.sh`). Ver
  [checkout](paginas/checkout-y-pedidos.md).
- 2026-11-02 — La ficha del producto en el ERP muestra el enlace a su página en la tienda bajo el
  interruptor «Publicado» (y en SEO y WhatsApp): la dirección exacta, con nombre web antes que el
  comercial, sólo si lo guardado está activo y publicado. «Abrir en la tienda» de la lista llegaba
  por un 301 con el nombre comercial; ahora usa la misma función. Ver
  [rutas](paginas/rutas-y-navegacion.md).
- 2026-11-02 — Un pedido de cotización pagado que todavía espera se anula devolviendo la plata
  («Anular y devolver», `20261103030000`), el cliente ve «Te devolvimos el pago» en su historia
  (`20261103040000`) y una cotización nueva suena en el teléfono del equipo (`20261103020000`).
  Ver [checkout](paginas/checkout-y-pedidos.md).
- 2026-11-03 — La oferta de una cotización sale en PDF: «Descargar PDF» en la página
  (`POST /cotizacion/oferta.pdf`) y «PDF de la oferta» en el ERP dibujan el mismo documento del
  núcleo, con el membrete que el pedido ya congelaba, ahora en `storefront_identity_internal`
  (`20261103050000`). De paso: el PDF del resumen de pedido respondía «Pedido no encontrado» a todo
  pedido real porque la lectura del servidor no decodificaba la respuesta. Ver
  [checkout](paginas/checkout-y-pedidos.md) y [rutas](paginas/rutas-y-navegacion.md).
- 2026-11-03 — Ajustes de cotizaciones en el ERP (Ventas › Cotizaciones): vigencia, recordatorio,
  plazo del proveedor y cuánto sirve una disponibilidad confirmada, cada uno con lo que significa.
  Los cambia administración; el comando ya no lo corre cualquiera del equipo ni acepta un abono
  menor al 100 % (`20261103060000`). Ver [checkout](paginas/checkout-y-pedidos.md).
- 2026-11-03 — «Crear cotización» en un chat de cliente (Mensajería › Gestión y el menú del
  teléfono): abre la «Cotización» de Trabajos encima del chat, con el cliente que escribe ya
  elegido (su vínculo de WhatsApp, o el vinculado al chat si no tiene ficha). Ver
  [checkout](paginas/checkout-y-pedidos.md).
- 2026-11-03 — «Se vende a pedido» en la ficha del producto del ERP (Inventario): quién lo trae y en
  cuántos días hábiles llega, guardado con el producto. Es lo que la cotización lee para confirmar
  sola lo agotado y lo que dirá la tienda («A pedido · llega en 3 a 5 días hábiles»). Ver
  [checkout](paginas/checkout-y-pedidos.md).
- 2026-11-03 — «A pedido» en la tienda: un agotado que se vende a pedido dice «● A pedido» y su
  plazo en la ficha, «A pedido» (lleno, color de la marca) en su tarjeta y en el buscador, y
  `BackOrder` en su JSON-LD; el carrito y Merchant lo siguen viendo agotado. El plazo se lee sólo
  para las filas agotadas. Trampa: la clase `.order` es de la fila «Ordenar por» del catálogo y se
  esconde en el teléfono; las nuevas llevan nombre de dueño (`on-order`, `srch-order`), y una
  prueba ahora falla si una clase con regla propia es modificador de otra (encontró
  `.pt-steps.sheet`; regla en [marca](paginas/marca-y-tema.md)). Los listados de categoría
  siguen sin mostrarlo (etapa 6). Ver [catálogo](paginas/catalogo-y-fichas.md#agotados).
- 2026-11-03 — corrección — [estado](paginas/estado-y-pendientes.md): cotizaciones, «A pedido» y
  el PDF de la oferta publicados en la 1.0.45 (`release.json` = `fda59519` en vinabike.cl y en
  la web del ERP; Cloud Run `core-c43c14870865.server-8805c67d7525`).
- 2026-11-03 — ingesta — [catálogo](paginas/catalogo-y-fichas.md), [checkout](paginas/checkout-y-pedidos.md),
  [estado](paginas/estado-y-pendientes.md): qué agotado se cotiza (`20261103070000`): la ficha decide y, si
  no, la lista de marcas de Ajustes; `get_public_sold_out_offers_v1` reemplaza a
  `get_public_on_order_terms_v1` en el servidor HTML y la cotización pide lo que no se ofrece sólo hasta su
  stock. Medición de los 766 agotados y la selección inicial de 31 marcas.
- 2026-11-03 — corrección — [catálogo](paginas/catalogo-y-fichas.md): qué agotado se cotiza quedó en
  vivo con la 1.0.46 (`6395fad9`): Cloud Run `storefront-html-00106`
  (`core-676f292a7913.server-fd21b414fa18`) y `20261103080000` aplicada con su read-back, en ese
  orden, para que la tienda vieja nunca ofreciera lo que la base ya rechaza. En vivo, el cambio
  Shimano Altus agotado ofrece «Cotízalo a pedido» y el neumático Arisun agotado no.
- 2026-11-20 — corrección — [catálogo](paginas/catalogo-y-fichas.md): lo a pedido entra a los
  listados (`20261120140000`, desplegada con su read-back) y no a la lista de compras; primeros 25
  de MKR en vivo y la categoría Cascos publicada. La descripción de la ficha respeta sus líneas
  (`descriptionText`).
- 2026-11-20 — corrección — [publicación](paginas/publicacion-y-despliegue.md): el push de `525298e7`
  (núcleo y servidor HTML) se hizo antes de publicar el servidor; el workflow de la tienda falló en la
  verificación de rutas hasta que `deploy_cloud_run.sh` publicó `storefront-html-00116-rbj`, con la
  frase del dueño. El orden sigue siendo commit → deploy → push.
- 2026-11-20 — corrección — [catálogo](paginas/catalogo-y-fichas.md),
  [checkout](paginas/checkout-y-pedidos.md#compra-directa-con-plazo) y
  [Merchant](paginas/merchant-y-perfil-de-google.md): lo que el proveedor trae se compra directo con
  su plazo (`20261120210000`). La tienda dejó de decir «a pedido» (dueño: «eso ahuyenta mucho a los
  clientes»): sólo «Despacho en 3 a 5 días hábiles»; una regla con el stock de MKR (menos 5) y un
  tope por compra decide qué y cuánto; el pago sigue el camino de las cotizaciones sin cotización;
  Merchant lo recibe como `backorder` con fecha.

- 2026-11-20 — corrección — [catálogo](paginas/catalogo-y-fichas.md),
  [publicación](paginas/publicacion-y-despliegue.md) y [estado](paginas/estado-y-pendientes.md):
  la compra directa con plazo está en vivo con la 1.0.60. `20261120210000` se aplicó con su
  read-back (127 de 131 a la venta). Cloud Run `storefront-html-00117-74d`
  (`core-a350bdfb9669.server-8e4537f501ba`), `google-merchant-feed` y los dos del correo del
  pedido desplegados, y push `9a610e30..ef9ab0c2`; `release.json` = `ef9ab0c2` tras reintentar un
  522 de Supabase en los snapshots. En vivo `[Prod 2026-11-20]`: la rodillera Leatt 3DF 5.0 S/M dice
  «Despacho en 3 a 5 días hábiles», se agrega al carrito, y el carrito y el pago repiten el plazo,
  con el aviso «Plazo de entrega» antes de pagar; JSON-LD `BackOrder`; el feed manda las dos
  marcadas como `backorder` con fecha. Dos decisiones del dueño quedaron en pendientes: Google para
  los 129 sin marcar y juntar variantes.

- 2026-11-22 — lienzo — [estado](paginas/estado-y-pendientes.md): destacado de Navidad en
  «Vinabike.cl con vida» (versión 45), cuatro diapositivas que venden algo del catálogo (bicis de
  niño, Lo Vásquez, regalos por precio y cascos Smith), contra portadas capturadas a 1440 px (woom,
  Oxford, Haute Route, Strava, Trek, Patagonia, Specialized y Apple). El sitio no cambió: espera su
  «publica».
- 2026-11-22 — lienzo — [estado](paginas/estado-y-pendientes.md): el dueño rechazó mis
  diapositivas y pidió que GPT dibuje la diapositiva completa. Ocho diseños de GPT (versión 46),
  pedidos con el logo y las fotos reales de los productos como referencia; espera que elija.
- 2026-11-22 — lienzo — [estado](paginas/estado-y-pendientes.md): el destacado sigue el boceto del
  dueño y se edita de a una imagen sobre la que aprobó (versiones 47 a 54). Huellas de neumático, azul
  medianoche y figuras navideñas quedaron atrás; la quinta versión del living lleva el encabezado
  translúcido del sitio sobre la diapositiva, una trama de puntos con estrellas doradas y un texto
  para los papás. El sitio no cambió: espera su «publica».
- 2026-11-22 — lienzo — [estado](paginas/estado-y-pendientes.md): la quinta versión del destacado,
  armada en HTML y CSS (versión 55): encabezado copiado de las reglas en vivo, foto del living sin interfaz
  en una capa y trama de puntos como máscara SVG, en escritorio y teléfono; dibujado con el motor real del
  lienzo sin errores. Lo que le falta al editor para construirla quedó en pendientes.
- 2026-11-22 — corrección — [marca y tema](paginas/marca-y-tema.md#imágenes-generadas-2026-11-01): editar sobre la
  última salida deformó las bicis del destacado de Navidad. Los productos se dibujan desde la foto del catálogo
  en cada generación, y la interfaz se itera en HTML. El tablero HTML del lienzo (versión 56) ya lleva la foto
  rehecha desde el catálogo.
- 2026-11-22 — ingesta — [referentes](fuentes/referentes.md) y [marca y tema](paginas/marca-y-tema.md): GoPro y Fox
  Racing como vara de diseño, con sus conceptos en palabras propias, y la receta del dueño para que una foto generada no se
  note IA. El destacado tiene dos propuestas nuevas en el lienzo (versión 57) ([estado](paginas/estado-y-pendientes.md)).
- 2026-11-24 — catálogo — [catálogo](paginas/catalogo-y-fichas.md#agotados): 23 horquillas RockShox de MKR
  publicadas a pedido, con ficha técnica; la regla de 6 deja 2 a la venta y el cambio para lo caro espera
  el sí del dueño ([estado](paginas/estado-y-pendientes.md#depende-del-dueño)).
- 2026-11-24 — catálogo — [catálogo](paginas/catalogo-y-fichas.md#agotados): con el sí del dueño, lo de más de
  $200.000 a pedido se vende con 2 en el proveedor (`20261124230000`); 17 de las 23 horquillas RockShox a la venta
  ([estado](paginas/estado-y-pendientes.md#hecho)).
- 2026-11-24 — consolas — [consolas](fuentes/consolas-google.md#mediciones-archivadas): Google al 23-nov (178 clics y
  7.015 apariciones en 4 semanas; noviembre, el mejor mes), Merchant sin cambios, informe nuevo de resúmenes con IA;
  la portada infla `view_item` ([medición](paginas/medicion.md#trampas)) y dos personas de regiones se quedaron en
  el despacho ([estado](paginas/estado-y-pendientes.md#depende-del-dueño)). La consulta del informe trae los nombres.
- 2026-11-24 — medición — [medición](paginas/medicion.md#trampas): la portada ya no manda `view_item` de la primera tarjeta
  del bloque de productos (`32d37ef6`, Cloud Run `storefront-html-00129-br6`); la frase «arregla» no bastó para el
  despliegue y hubo que pedir «publica» ([estado](paginas/estado-y-pendientes.md#hecho)).
- 2026-11-24 — publicación — [estado](paginas/estado-y-pendientes.md#depende-del-dueño): la corrida diaria de la tienda
  cae desde el 23-nov por un 522 de Supabase y el sitemap no trae las horquillas; el arreglo (reintentos) espera su push.
- 2026-11-24 — publicación — [estado](paginas/estado-y-pendientes.md#hecho): el arreglo del sitemap salió en `2d6d7d6c`; la tienda se construyó bien y el sitemap en vivo trae 1.411 direcciones con las 23 horquillas RockShox.
- 2026-11-24 — publicación — [publicación](paginas/publicacion-y-despliegue.md): la trampa del 522 en «Generate SEO snapshots» ya no pide reintentar a mano; el generador reintenta solo (`f8138562`).
- 2026-11-24 — visibilidad — [estado](paginas/estado-y-pendientes.md#depende-del-dueño): «¿se justifica pagar Google Ads?»: para la tienda no (sin Shopping, 1 compra de 358 personas en 4 semanas); para el taller, una prueba chica que decide el dueño.
- 2026-11-24 — marca — [marca-y-tema](paginas/marca-y-tema.md#imágenes-generadas-2026-11-01) y [referentes](fuentes/referentes.md): el dueño rechazó la receta «persona al aire libre» en las publicaciones de producto; se miraron POC y RockShox y el producto va solo, en estudio.
- 2026-11-24 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): repertorio de recursos de las publicaciones de producto y la regla que el dueño repitió tres veces (un «me gusta» no es plantilla; variar sin salirse del MTB); Apple, Muc-Off y YT Industries en [referentes](fuentes/referentes.md).
- 2026-11-25 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): el texto de una publicación es de tienda, sin frases de afiche; primera con ese tono, «Cámaras en general», sin medidas; Tubolito en [referentes](fuentes/referentes.md).
- 2026-11-25 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): las cámaras se muestran con su caja; seis cámaras con stock no salen en el sitio por falta de foto ([estado](paginas/estado-y-pendientes.md#depende-del-dueño)).
- 2026-11-25 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): el elástico de una cámara es negro y delgado; pintarlo encima se vio falso y se rehízo con el generador. Un objeto mal dibujado se vuelve a generar.
- 2026-11-25 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24) y [referentes](fuentes/referentes.md): mantenciones, cassette, neumáticos y accesorios. Tres rechazos seguidos por copiar el motivo de una marca y no lo que hace su foto; varios productos no van en fila, la letra es seria y «sutil y real» no es quieto. Lo que queda del dueño (Maxxis sin stock, cassette sin publicar, cascos) en [estado](paginas/estado-y-pendientes.md#depende-del-dueño).
- 2026-11-26 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): sin GPT; las publicaciones se hacen en Claude Design con fotos reales enteras (multiply sobre fondo claro, sin recortar) y un mismo sistema de letra, botón y control para todo el carrusel; Pirelli, Shimano y ABUS en [referentes](fuentes/referentes.md).
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24) y [referentes](fuentes/referentes.md): tres publicaciones nuevas (bicis de niño, Lo Vásquez, horquillas) salieron recargadas y el dueño las rechazó; rehechas con una sola cosa por diapositiva. Lo que abro en el chat él lo ve, y una foto de catálogo puede venir agrandada.
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24) y [referentes](fuentes/referentes.md): simple no es plano (capas y color) y el carrusel entero pasó a un lenguaje de MTB (título inclinado, grano, curvas de nivel, franja, huella) porque lo limpio le pareció «retail… Macy's»; el recorte automático sirve para la horquilla, no para la bici ni el cassette. Fox en referentes.
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): el dueño pidió fotos de fondo como capas, generadas o de internet; corrige «sólo fotos reales», que queda para el producto. Seis fondos generados sin gente ni bicis y cómo entra cada uno.
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): «está todo muy negro»: cada diapositiva pasa a tener su oscuro con color (vino, petróleo, café, grafito con paño hueso) y un claro que lo contrasta.
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24) y [pendientes](paginas/estado-y-pendientes.md#depende-del-dueño): detalles sobre las siete aprobadas. La del taller se titula «Servicios» y lleva de fondo un mecánico real (foto de Unsplash); el cassette va sin precio; queda por decidir si «mantención» sale también del sitio.
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): el mecánico de la diapositiva del taller pasó de una foto de banco a uno generado con la API de GPT, con pinta chilena y jockey; el dueño no quiso «una persona random que no conocemos».
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24): la persona de fondo en la diapositiva del taller. De perfil y nítida fue «demasiado protagonista»; oscurecida y medio tapada, «lo tapaste mucho». Queda entera, de espalda y con desenfoque escalonado: fuerte bajo el texto, suave sobre ella.
- 2026-11-27 — editor — [editor-del-sitio](paginas/editor-del-sitio.md#bloques): las siete diapositivas en vivo en la portada, 181 capas; el lienzo puede achicar su texto con la composición, el carrusel su alto con el ancho, y lleva contador con barras y título de página. Cuatro trampas nuevas (una versión del bloque para las tres bandas, imágenes diferidas en un conjunto oculto, el color de un botón, la app anterior y los valores por dispositivo).
- 2026-11-27 — marca — [marca-y-tema](paginas/marca-y-tema.md#del-lienzo-al-sitio-2026-11-27): cómo pasa a capas del editor un marco aprobado en Claude Design.
- 2026-11-27 — seo — [seo-tecnico](paginas/seo-tecnico.md): el `h1` de la portada ya no es el título visible de la primera diapositiva; queda por mirar en Search Console.
- 2026-11-27 — editor — [editor-del-sitio](paginas/editor-del-sitio.md#bloques): «Mostrar los medios de pago» en el panel del pie; apagado en Viñabike por pedido del dueño.
- 2026-11-27 — catálogo — [catalogo-y-fichas](paginas/catalogo-y-fichas.md): cassette SRAM XS-1270 publicado a pedido desde MKR, a $5.000 bajo Rideshop.
- 2026-11-27 — rendimiento — [rendimiento](paginas/rendimiento.md#trampas): revisar de más el sitio en vivo dejó a la base sin responder tres veces; pesos del carrusel nuevo; evidencia para el tamaño de la base en [pendientes](paginas/estado-y-pendientes.md#depende-del-dueño).
- 2026-11-28 — rendimiento — [rendimiento](paginas/rendimiento.md#lo-que-se-midió-en-vivo): «el sitio está lento» no era una caída: cada visita armaba su página (~0,45 s) y el relevo de Hosting suma 0,6–0,75 s desde Seattle. El servidor guarda las páginas armadas mientras la huella de cambios de la base no se mueva, Chrome adelanta la página siguiente y las conexiones a Supabase duran 30 s. Siete trampas nuevas; tres pendientes de agente y una decisión del dueño en [pendientes](paginas/estado-y-pendientes.md).
- 2026-11-28 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): publicada la 1.0.66 (`3943911af`) en Android, macOS, la web y la tienda; ya no queda nada local esperando «publica la app».
- 2026-11-28 — medición — [medicion](paginas/medicion.md#las-diapositivas-como-promociones-2026-11-28): «¿ya tienen visitas los banners nuevos?» sólo se pudo contestar por descarte; cada diapositiva pasa a ser una promoción de GA4 con el nombre de su título (`view_promotion`, `select_promotion`). Escrito y probado, sin publicar. Desde el adelanto de páginas, los registros del servidor ya no sirven para contar visitas.
- 2026-11-28 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): publicada la medición por banner con el «Sí, publícala» del dueño (Cloud Run `storefront-html-00134-r4g`, push `672c6e6f0`); comprobada en vivo con Analytics bloqueado.
- 2026-11-28 — marca — [marca-y-tema](paginas/marca-y-tema.md#una-publicación-para-instagram-desde-el-lienzo-2026-11-28): la guía de Lo Vásquez pasa a una publicación de Instagram (cuatro imágenes y una historia) con el lenguaje del banner aprobado y los datos de la guía; en el lienzo, sin veredicto.
- 2026-11-28 — corrección — [seo-tecnico](paginas/seo-tecnico.md#sitemap) y [consolas](fuentes/consolas-google.md): «¿las páginas de las bicicletas ya tienen visitas?, ¿están indexadas?». La categoría «Bicicletas» tuvo 13 vistas y las 11 fichas, una; Google no conocía «Bicicletas para niños». Ocho categorías que la tienda deja indexar no estaban en el sitemap: el generador juzgaba el listado sólo por stock y no sabía de lo que se vende a pedido ni de los modelos. Arreglado y probado contra producción (50 → 58 categorías), sin publicar.
- 2026-11-29 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): con «publica y pídeselo a Google» del dueño, publicado el arreglo del sitemap (`9b583546f`): 58 categorías y 1.395 URL en vivo, reenviado y leído por Google el mismo día; siete pedidos de indexación aceptados para las bicis de niño.
- 2026-11-29 — marca — [marca-y-tema](paginas/marca-y-tema.md#con-una-foto-del-dueño-de-fondo-2026-11-29): el dueño mandó su foto del santuario para el fondo de la publicación de Instagram; quedó como prueba sólo en la portada (versión 89 del lienzo), recortada por GPT («ask gpt to do it») y mezclada como luminosidad bajo el diseño. Sin veredicto.
- 2026-11-29 — marca — [marca-y-tema](paginas/marca-y-tema.md#con-una-foto-del-dueño-de-fondo-2026-11-29): segunda vuelta de la portada de prueba (versión 90): sin cifras («para la gente no significa mucho»), con un botón de amanecer y el ciclista con su bici a la vista.
- 2026-11-29 — corrección — [marca-y-tema](paginas/marca-y-tema.md#con-una-foto-del-dueño-de-fondo-2026-11-29): la versión 90 exageró la foto y movió cerros y botón sin que nadie lo pidiera («te fuiste al chancho»); la 91 vuelve a lo sutil, con el botón centrado donde iba la cifra.
- 2026-11-29 — publicación — [marca-y-tema](paginas/marca-y-tema.md#con-una-foto-del-dueño-de-fondo-2026-11-29): Lo Vásquez salió en Instagram (sólo la portada, con el botón hacia la guía) con «lo vas a publicar» del dueño.
- 2026-11-29 — editor — [editor-del-sitio](paginas/editor-del-sitio.md#guías-del-taller-2026-10-09): la guía de Lo Vásquez abre en el teléfono con un carrusel de las otras tres imágenes; un bloque de sólo teléfono al principio corría la ruta 48 px en escritorio, y ahora cada ancho mira su primer bloque dibujado. En local, sin publicar.
- 2026-11-29 — corrección — [editor-del-sitio](paginas/editor-del-sitio.md#guías-del-taller-2026-10-09): el carrusel de la guía iba bajo el título y el dueño lo quería primero, con el encabezado del sitio encima («el header lo integre solito»). Una guía que parte con un carrusel ahora abre con él, bajo el encabezado flotante, sólo donde el carrusel se ve; las imágenes van sin logo. En local, sin publicar.
- 2026-11-29 — publicación — [editor-del-sitio](paginas/editor-del-sitio.md#guías-del-taller-2026-10-09): la guía de Lo Vásquez abre en el teléfono con su carrusel bajo el encabezado flotante, con «Sí, publícalo» del dueño; escritorio y tableta, igual que antes.
- 2026-11-29 — corrección — [marca-y-tema](paginas/marca-y-tema.md#una-publicación-para-instagram-desde-el-lienzo-2026-11-28): lo de Instagram era una historia, no una publicación; la publicación se queda y en adelante se suben historias salvo que el dueño pida publicación.
- 2026-11-29 — publicación — [marca-y-tema](paginas/marca-y-tema.md#una-publicación-para-instagram-desde-el-lienzo-2026-11-28): la historia de Lo Vásquez salió en Instagram con el botón en vez del «36 km» y un sticker de enlace a la guía; cómo se sube una historia desde el computador (Meta Business Suite).
- 2026-11-29 — fuente — [instagram-y-meta](fuentes/instagram-y-meta.md): nueva ficha y etiqueta `[IG]` para lo observado en Instagram y Business Suite y las guías de historias.
- 2026-11-29 — publicación — [marca-y-tema](paginas/marca-y-tema.md#una-publicación-para-instagram-desde-el-lienzo-2026-11-28): historia «Prepara tus regalos» (bicicletas para niños) con el enlace como botón diseñado; el dueño pidió no repetir el sticker suelto de Lo Vásquez.
- 2026-11-29 — corrección — [marca-y-tema](paginas/marca-y-tema.md#una-publicación-para-instagram-desde-el-lienzo-2026-11-28): el botón blanco alrededor del sticker de enlace era «el mismo botón»; la historia de bicicletas para niños se volvió a subir desde la app del teléfono con un botón diseñado encima del sticker, y la primera se borró.
- 2026-11-29 — fuente — [instagram-y-meta](fuentes/instagram-y-meta.md): lo observado en la app del teléfono (sticker de foto sobre el de enlace, medidas, borrado) y en el editor de Business Suite sin publicar.
- 2026-11-29 — publicación — [marca-y-tema](paginas/marca-y-tema.md#una-publicación-para-instagram-desde-el-lienzo-2026-11-28): la historia de Lo Vásquez se rehízo con su botón de amanecer como enlace (PNG transparente sobre el sticker); una historia publicada no se edita, se sube de nuevo.
- 2026-11-29 — medición — [consolas-google](fuentes/consolas-google.md): a horas de pedir la indexación, «Bicicletas para niños» y 9 de 11 fichas de Royal Baby indexadas; la guía de Lo Vásquez con 34 apariciones en su primer día; lo de las historias sólo se ve en vivo el mismo día.
- 2026-11-29 — pendiente — [estado-y-pendientes](paginas/estado-y-pendientes.md#lo-puede-hacer-un-agente): los precios del sitio salen del catálogo salvo los escritos en las diapositivas del inicio (nueve) y los dibujados en imágenes; ese día coincidían.
- 2026-11-29 — pendiente — [estado-y-pendientes](paginas/estado-y-pendientes.md#lo-puede-hacer-un-agente): packs de Lo Vásquez propuestos y bosquejados en el lienzo (versión 95); esperan el veredicto del dueño.
- 2026-11-29 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#bloques): un texto o un botón de una diapositiva lee su precio del catálogo (`{precio}`, «Precio del catálogo»); en el repo, sin publicar. La lectura de las tarjetas (sólo con stock) dejaba sin precio lo que se vende a pedido: el precio se lee aparte.
- 2026-11-29 — corrección — [estado-y-pendientes](paginas/estado-y-pendientes.md#lo-puede-hacer-un-agente): los precios de los packs estaban mal sumados (la regulación de frenos y de cambios se cobra por freno y por cambio); propuesta corregida en la versión 96 del lienzo.
- 2026-11-29 — pendiente — [estado-y-pendientes](paginas/estado-y-pendientes.md#lo-puede-hacer-un-agente): packs de Lo Vásquez aprobados («publica la pagina de packs…», sin historia de Instagram); M017–M019 creados en el catálogo y la página con sus enlaces lista en `apply_packs_lo_vasquez_2026_11.sh`, que se aplica tras publicar el servidor de la tienda. La lista de precios de la portada baja a 17 capas.
- 2026-11-29 — corrección — [editor-del-sitio](paginas/editor-del-sitio.md#bloques): tres trampas del lienzo al armar la página de los packs: un producto sin foto no tiene precio en el sitio; un botón de estilo texto toma su color de «Fondo» y centra sus palabras en la caja; un enlace a una página sin publicar no se dibuja.
- 2026-11-29 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): publicada la página de los packs Lo Vásquez y los enlaces del inicio y de la guía que llevan a ella (Cloud Run `storefront-html-00136-xjx`, push `7b90d9ba1`, `apply_packs_lo_vasquez_2026_11.sh apply`); comprobada en vivo a 390 y 1.440 px. Sin historia de Instagram.
- 2026-11-29 — corrección — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): con «haz que la de los packs sea la primera», el carrusel de la guía de Lo Vásquez abre con los packs, seguido de la ruta y qué llevar (`apply_packs_lo_vasquez_2026_11.sh` reconoce el orden anterior y lo devuelve en su vuelta atrás). En Analytics, las dos imágenes sin título se nombran por su posición («Diapositiva 2» y «3»), así que cambiaron de nombre con el orden.
- 2026-11-30 — medición — [consolas-google](fuentes/consolas-google.md): las dos historias del 29-nov, a unas 18 h. Lo Vásquez: 10 toques al enlace entre las dos versiones y 9 visitas reales de Chile. «Prepara tus regalos»: 131 personas, 1 toque y ninguna visita real comprobada. Ningún pedido ni WhatsApp que venga de ellas. Prineville, como Dublín, es Meta.
- 2026-11-30 — fuente — [instagram-y-meta](fuentes/instagram-y-meta.md): las estadísticas de cada historia se leen en Business Suite desde el computador, sin el teléfono.
- 2026-11-30 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#bloques): la vitrina del bloque de productos. Trae «Lo más visto» (vistas de Chile, clics, carrito, ventas del mesón y novedad), «Varias listas en pestañas», «Mezclar en cada visita», «Avanzar solo» con pausa y «De borde a borde»; la tarjeta se refina. Construida sin publicar: espera el «publica»; el inicio lo deja como en el lienzo `apply_inicio_vitrina_2026_11.sh` `[Repo 2026-11-30]`.
- 2026-11-30 — medición — [medicion](paginas/medicion.md#presencia-en-internet-las-cifras-de-google-en-el-erp-2026-10-14): `web-presence-collect` guarda las vistas por producto de Analytics en `web_presence_items_daily` (453 filas de Chile y 577 del sitio desde el 26-oct-2025); en Chile, la primera es la cámara Maxxis 29 y no la rodillera Leatt `[Prod 2026-11-30]`.
- 2026-11-30 — corrección — [catalogo-y-fichas](paginas/catalogo-y-fichas.md#agotados): la vitrina sólo muestra lo que el carrito vende, y lo «Se vende a pedido» que sólo se cotiza no sale (17 de 165, `20261130240000`). Además, «sólo disponibles» del inicio deja pasar lo que el carrito vende a pedido (`soldOnOrder`); sin eso la pestaña «Bicicletas» quedaba vacía `[Prod 2026-11-30]`.
- 2026-11-30 — ingesta — [referentes](fuentes/referentes.md#vitrinas-de-productos-en-la-portada-2026-11-30): las vitrinas de portada de Specialized («Favoritos de los ciclistas», una fila que se desliza), Padrobikes (dos grillas apiladas) y Canyon (grilla fija).
- 2026-11-30 — capacidad — [catalogo-y-fichas](paginas/catalogo-y-fichas.md#servicios-la-lista-de-precios): «Más pestañas de planes» (`plan_tabs`): una categoría de servicios en su pestaña junto a los planes, fuera de la lista; se va sola cuando sus servicios dejan de publicarse. Los packs de Lo Vásquez, que eran copias de una mantención con su categoría, pasaron a «Servicio / Packs Lo Vásquez».
- 2026-11-30 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): publicadas la vitrina del inicio y la pestaña de los packs en /servicios (Cloud Run `storefront-html-00137-fjr`, push `9d08ba5c9`, los dos guiones como el editor); comprobadas en vivo. Mac y Android esperan «publica la app»: guardar el catálogo desde la 1.0.67 borra la pestaña.
- 2026-12-01 — propuesta — [estado-y-pendientes](paginas/estado-y-pendientes.md#depende-del-dueño): bloque «Instagram» en lugar del video del inicio, en el lienzo «Portada con Instagram» (cinta o mosaico, con historias reales). La conexión de Meta ya tiene `instagram_basic`; Instagram da sólo las historias de las últimas 24 h, así que el bloque guarda copia de cada una.
- 2026-12-01 — regla — [checkout-y-pedidos](paginas/checkout-y-pedidos.md#estados-del-pedido): un pedido de Mercado Pago ya no manda «Recibimos tu pedido» antes de pagar (su primer correo es «Confirmamos tu compra») y, si nadie lo paga, se cierra solo al terminar su plazo después de preguntarle a Mercado Pago por sus pagos (`20261201120000`, `mercadopago_order_settlement.ts`); lo destapó WEB-26-00023.
- 2026-12-01 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): el collage de Instagram reemplaza al video del inicio (Cloud Run `storefront-html-00138-4c6`, push `f6cb64a7b`, `apply_inicio_instagram_2026_12.sh apply`), comprobado en vivo a 1.440 y 390 px; pendiente, copias livianas de sus fotos.
- 2026-12-01 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): ERP 1.0.68 (Mac `macos-v1.0.68-593`, Android APK 2143, web) desde `91bac539b`: el editor de Mac y Android ya tiene la vitrina, las pestañas de planes y el collage.
- 2026-12-01 — arreglo — [editor-del-sitio](paginas/editor-del-sitio.md): el collage nombraba sus estilos como las capas del carrusel (`.cl`, `.cl-btn`) y las siete diapositivas de la portada se vieron vacías de 08:30 a 14:44; ahora `.clg-*`, con una prueba que lo exige (Cloud Run `storefront-html-00139-mz5`).
- 2026-12-01 — regla — [editor-del-sitio](paginas/editor-del-sitio.md): en el collage van primero las publicaciones y reels del perfil, después las historias y al final las marcadas «Gráfica» (dueño); el teléfono, 390 × 680 en espejo; una historia en un lugar alto dice su fecha.
- 2026-12-01 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): collage con la bici azul destacada, publicaciones y reels primero y teléfono 390 × 680 (Cloud Run `storefront-html-00140-27j`, push `a60e5ddb1`), con «Luego de eso, publica».
- 2026-12-01 — arreglo — [editor-del-sitio](paginas/editor-del-sitio.md): las fotos del collage (z-index hasta 21) tapaban el encabezado fijo (z-index 10) al bajar en el computador; `.clg` ahora aísla sus capas (`isolation:isolate`).
- 2026-12-02 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): el inicio pasa del collage a la cinta de Instagram (Cloud Run `storefront-html-00142-pt8`, push `99df570bf`, guion `apply_inicio_instagram_cinta_2026_12.sh`).
- 2026-12-02 — regla — [editor-del-sitio](paginas/editor-del-sitio.md): en la cinta cada foto mide el alto del bloque y lleva su fecha adentro; en el teléfono, una sola línea con dos botones de ícono y las fotos debajo (dueño).
- 2026-12-03 — consulta archivada — [rendimiento](paginas/rendimiento.md#trampas): el aviso «Disk IO Budget» de Supabase fue memoria, no disco. Un rastreador a dos fichas por segundo en horario de taller dejó la base 96 minutos atrasada (3.202 de 4.608 respuestas en 503); el mismo recorrido de madrugada, el 27-nov, tomó doce minutos `[Prod 2026-12-03]`.
- 2026-12-03 — arreglo — [rendimiento](paginas/rendimiento.md#borde-y-datos): los programas esperan su turno y, con la base atrasada, se les pide volver sin leer nada (`machine_turns.dart`); las lecturas de las personas pasan de a dos; Cloud Run, dos instancias.
- 2026-12-03 — regla — [estado-y-pendientes](paginas/estado-y-pendientes.md#depende-del-dueño): el tamaño de la base vuelve al dueño con la medición de la máquina (`just db-machine`); la ficha sigue costando ~200 ms de base y queda como trabajo de agente.
- 2026-12-03 — corrección — [estado-y-pendientes](paginas/estado-y-pendientes.md#depende-del-dueño): el dueño no sube el tamaño de la base; el desperdicio va primero. Esa noche, sin costo: `shared_buffers` de 256 a 128 MB y la lectura del catálogo del proveedor (`20261204004000`). La lista de lo que más gasta quedó en «Lo puede hacer un agente» `[Dueño 2026-12-03]`.
- 2026-12-04 — corrección — [estado-y-pendientes](paginas/estado-y-pendientes.md): la lista de «lo que más gasta» del 2026-12-03 estaba ordenada por el tiempo de la puerta de entrada, que no es tiempo de base. Por `pg_stat_statements`: Realtime 35 %, el número de «Correo» 14 % (arreglado ese día), los no leídos del chat 12 %, la ficha de la tienda 10 % y las tareas de cada minuto 8 %. Regla del dueño: lo mal hecho se arregla en su dueño, sin caché ni límite encima; el turno de los rastreadores es una defensa, no el arreglo de la ficha
- 2026-12-04 — arreglo — [rendimiento](paginas/rendimiento.md#trampas): la ficha le costaba a la base 220 ms porque leer un producto pasaba por el buscador (37 kB planificados en cada una de nueve llamadas), «relacionados» leía el nombre de todo lo ofrecido y «va con» armaba todos los neumáticos y cámaras. Cada regla quedó con una dueña y el buscador sólo ordena (`20261204060000`, `20261204070000`): 62–105 ms, con las mismas respuestas comparadas contra el catálogo real
- 2026-12-04 — regla — [catalogo-y-fichas](paginas/catalogo-y-fichas.md): qué se puede mostrar en la tienda lo decide `catalog_public_eligible_products_internal_v1` y cómo se ve cada producto `catalog_public_product_rows_internal_v1`; una lectura nueva del catálogo las llama, no copia sus condiciones
- 2026-12-04 — arreglo — [catalogo-y-fichas](paginas/catalogo-y-fichas.md): los documentos del buscador se rehacen con lo que las escrituras anotan (`catalog_search_documents_pending`, `20261204080000`) y no comparando todo el catálogo cada minuto; la comparación de todo es la defensa de cada noche (`catalog_search_documents_reconcile_v1`).
- 2026-12-04 — arreglo — [rendimiento](paginas/rendimiento.md): las tareas de cada minuto de la tienda (el buscador, el programa de correos de pedidos, el de Mercado Pago, los pedidos a proveedor y el despacho de publicación) ya no tienen tarea propia: las escrituras anotan en `work_wakeups` que hay algo que mirar y una sola pasada (`run_due_work_v1`, `20261204100000`) las llama; sin trabajo nadie pregunta. Tocó [catalogo-y-fichas](paginas/catalogo-y-fichas.md), [checkout-y-pedidos](paginas/checkout-y-pedidos.md) y [publicacion-y-despliegue](paginas/publicacion-y-despliegue.md).
- 2026-12-06 — corrección — [marca-y-tema](paginas/marca-y-tema.md): el dueño mandó sacar todas las reglas antiguas de UI; se borraron las guías de `.github/` y las citas del wiki a ellas pasan a `CLAUDE.md` («El diseño del ERP: sin reglas de aspecto»). La marca del sitio sigue saliendo del editor.
- 2026-12-09 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): Lo Vásquez sale del inicio, del carrusel y de «En el taller» de la guía; `/pagina/packs-lo-vasquez` queda oculta y los packs M017–M019 fuera del sitio (`apply_retire_lo_vasquez_2026_12.sh apply`). La guía sigue. Lo temporal sin fecha de término es R-42 del plan de raíz.
- 2026-12-09 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md): «Cuándo se muestra» (R-42) en cada diapositiva y cada bloque: «Desde» y «Hasta» en hora de Chile; el sitio no muestra lo que está fuera de fecha, el editor lo deja velado y nombrado, y la copia en memoria de una página vence cuando cambia por sus fechas (`x-storefront-valid-until`). En el repo, sin publicar ([estado-y-pendientes](paginas/estado-y-pendientes.md)).
- 2026-12-09 — publicación — [estado-y-pendientes](paginas/estado-y-pendientes.md#hecho): «Cuándo se muestra» (R-42) en vivo con «sí, despliega la tienda y publica Mac»: Cloud Run `storefront-html-00150-gfl` desde las 15:41 y el editor en la 1.0.93. La portada a 1.440 px sale idéntica byte a byte a la de esa mañana y los textos del lienzo en dos líneas ya se leen como dos palabras `[Prod 2026-12-09]`.
- 2026-12-09 — corrección — [rendimiento](paginas/rendimiento.md), [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md#hecho): las facetas se guardan con el documento del buscador (R-46, `20261209203700`, 19:56). Las respuestas son las mismas, comparadas contra las de antes; la ficha de la luz trasera bajó de 124 a 80 ms `[Prod 2026-12-09]`.
- 2026-12-09 — corrección — [rendimiento](paginas/rendimiento.md), [catálogo](paginas/catalogo-y-fichas.md) y [estado](paginas/estado-y-pendientes.md#hecho): «Catálogo de la tienda» calcula el estado web una vez (R-39, `20261209214300`, 20:56). La lista bajó de 2,77 s a 0,16 s con la misma respuesta; lo caro era la marca sugerida desde el nombre `[Prod 2026-12-09]`.
- 2026-12-10 — corrección — [rendimiento](paginas/rendimiento.md) y [estado](paginas/estado-y-pendientes.md#hecho): la pregunta «¿cambió el armazón?» ya no lo arma (R-40, `20261209235117`, 03:27): la huella sale de las versiones de las filas que lee, en la misma foto; con la huella vigente, de 31 ms a 1,6–1,9 ms. `20261209235343` (03:28) agrega `catalog_search_documents_pending` a lo que vigila la huella de las páginas, cuya comprobación estaba roja desde R-46 `[Prod 2026-12-10]`.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md): etapa 1 de la edición directa en la rama `claude/modest-cori-ab3a1c`: alto en el borde de abajo con su cifra, imanes (Contenido, Pantalla, Foto, Diseño) y «Auto» bajo el contenido; relleno de arriba y de abajo y separación arrastrables sobre la página, por la misma transacción que el panel; «+» en cada costura; y R-49 a R-51 del ERP web. Sin publicar ([estado](paginas/estado-y-pendientes.md)). Dos trampas del guion de la página, en «Trampas».
- 2026-12-10 — corrección — [editor-del-sitio](paginas/editor-del-sitio.md): lo que se arrastra en la vista HTML es lo que queda (R-55), medido en los 27 tipos a 1.440, 1.247 y 390 px contra el dibujo del servidor: el carrusel que se achica va en píxeles de su diseño, el borrador declara lo que cambia con un alto (`sizeHints`), el tope del alto sube a 3.000, las secciones toman sólo el lado definido y su tabla de valores por defecto dice el diseño (112/88/64), y la cinta, el collage y la ruta no ofrecen un relleno que no dibujan.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#etapa-2-construida-2026-12-10-texto-botón-y-elementos-sobre-la-página): etapa 2 de la edición directa en la rama `claude/modest-cori-ab3a1c`: estilos y colores del tema (capacidades nuevas, también en el panel), enlace dentro del texto con el buscador del editor, alineación, el botón escrito sobre sí mismo con su tarjeta (destino, estilo y tamaño S/M/L, capacidad nueva), la ruta de lo que se escribe, pegar sin formato y, en el teléfono, las barras al borde de abajo. Faltan listas y los textos del catálogo ([estado](paginas/estado-y-pendientes.md)). Sin publicar.
- 2026-12-10 — corrección — [editor-del-sitio](paginas/editor-del-sitio.md#trampas): lo que se escribe en la vista HTML es lo que queda, medido en cinco textos, seis botones y un enlace a 1.440, 1.247 y 390 px contra el dibujo del servidor; las mayúsculas pasan a ser estilo y lo escrito se lee sin ellas (`innerText` habría guardado «RESERVA HOY»). Cuatro trampas del guion, en «Trampas».
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#etapa-3-construida-2026-12-10-la-foto-sobre-la-página): etapa 3 de la edición directa: toda foto que un bloque guarda (también portada, diapositivas, fondo del llamado a la acción, socios, video y tarjetas de Categorías) se reemplaza, se encuadra arrastrándola (igual en vivo y guardada a 1.440, 1.247 y 390 px) y se describe en su lugar; soltar un archivo encima la sube y la cambia. Faltan Capa y Zoom; «Fondo» y «Posición» pasan a la etapa 4. Dos trampas en «Trampas». Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#etapa-4-2026-12-10-teclas-y-clic-derecho): etapa 4, primera parte: el bloque elegido responde a Supr, ⌘D, ⌘C, ⌘V, ⌥↑/⌥↓, ↑/↓, Esc y ⌘Z/⇧⌘Z en la página y en el editor del Mac, y el clic derecho abre sus acciones con su tecla. Siguen las tarjetas, «Fondo» y «Posición». Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#etapa-4-2026-12-10-teclas-y-clic-derecho): etapa 4, las tarjetas: cada elemento de una lista del bloque elegido (preguntas, características, cifras, servicios, planes, testimonios, galería, equipo, categorías) se arrastra con su lugar a la vista («Frenos → 5.º»), se duplica, se elimina o recibe una nueva después, con los comandos y límites de la lista del panel; igual en vivo y en el dibujo del servidor. La grilla de categorías mueve cada tarjeta entre las de su tamaño y ganó su control «Tamaño». Tres trampas en «Trampas». Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#etapa-4-2026-12-10-teclas-y-clic-derecho): etapa 4, Fondo y Posición en la barra del bloque: los tonos de las secciones, la foto y la capa de la portada, el carrusel, el llamado a la acción y el video (la capa en vivo con la fórmula del servidor), y dónde van las palabras de la portada (campo nuevo `verticalAlignment`, con su margen y el del encabezado flotante). Las tarjetas suman flechas y su copia al arrastrar. Tres trampas en «Trampas». Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#etapa-5-2026-12-10-el-ancho-de-un-texto): etapa 5 de la edición directa: el «Ancho máximo» del Texto se arrastra desde sus dos lados sobre la página (imanes 640, 800 y 1.000; Esc; doble clic), con lo que se ve igual al dibujo del servidor; las columnas de «Sobre nosotros» y el ancho de las secciones quedan sin construir porque ningún bloque del sitio los pide. Trampa: las clases `vb-` del banner de video chocan con las de la página.
- 2026-12-10 — regla — [principios](paginas/principios.md): regla 2 nueva, todo se ajusta y se adapta al recuadro que lo contiene (dueño); lo mismo se edita igual en todas partes y un control que no mueve nada no existe. Las demás corren un número.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#la-app-de-verdad-2026-12-10-lo-que-faltaba-de-las-cinco-etapas): lo que faltaba de las cinco etapas, probado en la app: estirar estira lo de adentro, cada medida es un campo, la misma barra en todas partes, sin recargas, «Agregar» arrastrable, una sola ventana de «Enlace» (con secciones de la página, teléfono y correo) y una sola lista de productos que busca en el servidor. Sin publicar.
- 2026-12-10 — capacidad — [rendimiento](paginas/rendimiento.md#imágenes): copias WebP en seis anchos de todas las fotos del sitio y los productos, y las fotos llegan antes de bajar hasta ellas: la portada del teléfono, de 2,06 a 1,24 MB. Cambia la fila de `public_image_thumbnails` en el [mapa](paginas/mapa-del-sistema.md) y cierra el pendiente del 2026-10-24 ([estado](paginas/estado-y-pendientes.md)). Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#la-app-de-verdad-2026-12-10-lo-que-faltaba-de-las-cinco-etapas): los deslizadores, los colores y la letra se ven mientras se mueven, con un solo «Deshacer»; «Letra» del panel con el tamaño real; el fondo propio manda en todos los bloques; borrar no pregunta. Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md#la-app-de-verdad-2026-12-10-lo-que-faltaba-de-las-cinco-etapas): Servicios, las categorías y la ficha de producto se editan sobre la página (textos, letra, medidas y botón), y «Ir a página» llega a ellas. Sin publicar.
- 2026-12-10 — capacidad — [editor-del-sitio](paginas/editor-del-sitio.md): «Ajustes del sitio» rehecho entero (Datos y contacto, Pagos, Dominio, Páginas, Menús, Enlaces, Buscadores, Integraciones) con una sola forma; los menús se arrastran a su lugar (`move_website_navigation`, ya en la base) y «Enlaces» deja de acusar categorías llenas. Sin publicar.
- 2026-12-12 — corrección — [publicacion-y-despliegue](paginas/publicacion-y-despliegue.md#los-pasos-del-build): el servidor HTML de Cloud Run lo publica el flujo de la tienda, en su trabajo `build_and_deploy` y antes de subirla, sólo si no sirve ya la fuente del commit; un push basta, desde el Mac o desde la nube. Por unas horas fue un trabajo aparte, que con dos pushes a 30 s podía cambiar el servidor mientras la otra corrida subía la tienda. A mano, `storefront-html-server.yml` o el script, sólo si ese paso falló.
- 2026-12-16 — capacidad — [medicion](paginas/medicion.md): el Instagram se anota día a día (seguidores, publicaciones e historias con sus me gusta y comentarios) y se ve en Sitio Web › Reportes; qué permiso falta para el alcance queda en [Instagram y Meta](fuentes/instagram-y-meta.md).
- 2026-12-16 — capacidad — [publicacion-y-despliegue](paginas/publicacion-y-despliegue.md#los-pasos-del-build): la tienda usa el resultado de la suite de ese commit en vez de repetirla; antes esperaba 35 a 41 minutos el día de una publicación y 20 el build diario.
- 2026-12-18 — corrección — [catalogo-y-fichas](paginas/catalogo-y-fichas.md): «pata de cambio» trae los cambios traseros y no las postizas (`20261218191000`, R-123); la postiza responde a «postiza», «pata postiza», «colgador de cambio» y «fusible de cambio», y su grupo se llama «Postiza». Medido en los trabajos del taller y en las tiendas chilenas.
- 2026-12-18 — rendimiento — [catalogo-y-fichas](paginas/catalogo-y-fichas.md): los relacionados leen talla, ancho de cadena y niño guardados con el documento del buscador (`20261218230000`, `20261218231000`, R-132); mismas 503 listas, 23,4 → 22,1 ms por llamada. La ficha sigue siendo lo que más pesa en la base: 87,5 ms y 9.118 bloques por llamada desde el 4-dic.
- 2026-12-20 — corrección — [catalogo-y-fichas](paginas/catalogo-y-fichas.md): la regla de plurales de la tienda es ahora la de toda búsqueda por palabras de la base (`20261220122000`, R-149); «ejes» encuentra «eje» y «postes» dejó de buscar «post».
- 2026-12-23 — corrección — [editor-del-sitio](paginas/editor-del-sitio.md): la garantía del taller pasa a 45 días por el trabajo y 6 meses por los repuestos nuevos en las seis páginas que la decían (las cinco guías con pregunta de garantía y `/terminos`). Se cambió la respuesta de cada bloque de preguntas con `replace_page_blocks` y quedó una versión, así que se reabre y se edita en su control `[Prod 2026-12-23]`. Quien cambie la política en Taller › Avisos y garantía cambia también esas seis.
- 2026-12-23 — capacidad — [portal-de-clientes](paginas/portal-de-clientes.md): `/cuenta/servicios` muestra la recepción de cada trabajo (cuándo y cómo se aceptó, o «Por aceptar») con su PDF en `POST /cuenta/recepcion.pdf`. En vivo desde la 1.14.0 (`storefront-html-00161-bb8`); los tres PDF se pidieron ese día al servidor con un trabajo de prueba `[Prod 2026-12-23]`.
- 2026-12-24 — capacidad — [portal-de-clientes](paginas/portal-de-clientes.md): `/cuenta/firmar#c=…`, donde el cliente firma con el dedo la recepción de su bici desde el mensaje de WhatsApp (`20261224080000`). Sin cuenta ni sesión: el código es la llave, sale de la dirección antes de pintar y vale sólo para la versión de ese mensaje. Página del papel, sin menú, carro ni GA4.
- 2026-12-24 — corrección — [portal-de-clientes](paginas/portal-de-clientes.md): la barra del navegador de WhatsApp entraba y salía sola al final de `/cuenta/firmar`; la causa es el anclaje del desplazamiento, y en el teléfono esa página corre ahora dentro de `main`. Además, la firma ya no se pierde si falla lo que viene después (`20261224110000`).
- 2026-12-25 — capacidad — [horario-de-atencion](paginas/horario-de-atencion.md): página nueva. El horario lo manda el ERP y ya no Google Maps: se publica en la ficha de Google (al conectar la cuenta), Facebook y el WhatsApp de los avisos; Instagram y el WhatsApp del local van a mano, y un lugar que cambia por su cuenta avisa (`20261225090000`, `20261225110000`, función `business-hours-sync`).
- 2026-12-25 — consulta archivada — [merchant](paginas/merchant-y-perfil-de-google.md), [Instagram y Meta](fuentes/instagram-y-meta.md): qué trae clientes en diciembre. La ficha de Google Maps, 159 interacciones en el mes; Instagram, 12 personas; el sitio, 25 que tocaron un contacto. La revisión de cada dos días mira ahora la ficha e Instagram ([consolas-google](fuentes/consolas-google.md#el-informe-cada-dos-días)).
- 2026-12-25 — contenido — [estado-y-pendientes](paginas/estado-y-pendientes.md): «Navidad» salió de la portada, que era el único lugar del sitio donde quedaba.
- 2026-12-25 — corrección — [consolas-google](fuentes/consolas-google.md#el-informe-cada-dos-días), [rutas](paginas/rutas-y-navegacion.md#trampas): lo que aprendió la primera revisión con Google Maps e Instagram. La consulta del informe cuenta sola las fichas que cambiaron de dirección por un cambio de nombre (`renombres`), y «abrieron un producto» no se compara con fechas de antes del 24 de noviembre, que venían infladas.
- 2026-12-28 — corrección — [rutas-y-navegacion](paginas/rutas-y-navegacion.md): el ERP ofrecía el enlace a la tienda de todo producto «Publicado», y 215 no tenían página (404 sin foto o bajo el costo; 410 apagado). Ahora le pregunta a la base, como el editor del sitio.
- 2026-12-29 — capacidad — [checkout-y-pedidos](paginas/checkout-y-pedidos.md): una cotización sin nada disponible se puede contestar (`20261230050000`), y la que pide algo de AliExpress llega con su costo de hoy y su plazo real (`20261230040000`). Lo mostró la primera cotización de un cliente: sólo se podía anular, y eso no le avisa.
- 2026-12-29 — capacidad — [checkout-y-pedidos](paginas/checkout-y-pedidos.md): un pedido de la web lo ve y lo prepara cualquiera del equipo; la página estaba cerrada a quien no edita ajustes, aunque «Hoy» y la campana se lo mostraban. Confirmar, revisar o devolver un pago sigue siendo de quien lleva la contabilidad, en la base y ahora también en la pantalla.
- 2026-12-29 — corrección — [checkout-y-pedidos](paginas/checkout-y-pedidos.md): pedir otra vez la misma cotización para agregar algo ya no abre una segunda: se junta con la que espera respuesta (`20261230120000`).
- 2026-12-29 — corrección — [rutas-y-navegacion](paginas/rutas-y-navegacion.md): el enlace compartido y el código de un celular abren la página del ERP en un iPhone, sin pasar por la app (`web/app-open.html`).
- 2026-12-30 — capacidad — [checkout-y-pedidos](paginas/checkout-y-pedidos.md): una transferencia web confirmada por error se corrige con «La transferencia no llegó» (`20261231321000`), sin devolución; antes sólo se podía decir que se devolvía plata que nunca entró. De paso, un pedido sin venta porque espera un producto ya ofrece «Confirmar pago». No ha pasado nunca con un pedido real; se ensayó con WEB-26-00027 sin guardar.
- 2026-12-31 — corrección — [horario-de-atencion](paginas/horario-de-atencion.md): Google Maps quedó conectado al ERP, y por qué la biografía de Instagram no se guarda desde el computador aunque la cuenta tenga correo: el formulario no lo manda.
