---
titulo: Tiendas de referencia (medición en vivo)
resumen: cómo se midió la configuración SEO pública de tiendas de bicicletas chilenas e internacionales, y con qué cuidado leerla
tipo: externa
revisado: 2026-12-11
---

# Tiendas de referencia `[Ref]`

El dueño pidió (2026-10-04) aplicar «absolutamente toda la configuración de SEO
que ocupan sitios web de venta profesionales, u otros referentes de venta de
bicicletas». Para no suponerla, se midió en vivo.

## Qué tiendas

- **Chilenas que aparecen en Google** al buscar repuestos y bicicletas online
  (búsqueda del 2026-10-04): Oxford Store (`oxfordstore.cl`), Better Bike
  (`betterbike.cl`), Cycling Store (`cyclingstore.cl`), Express Bike
  (`expressbike.cl`), RudolfBike (`rudolfbike.cl`), ExtremeZone
  (`extremezone.cl`), Bike Center, Sparta, Belda Cycles.
- **Marcas internacionales:** Canyon, Specialized, Commencal (Trek no entregó
  ficha a la lectura).
- No respondieron a una lectura automática: Belda (403), Decathlon (403), Bike24
  (403), REI.

## Cómo

Un script de sólo lectura (navegador de escritorio como user agent) leyó
`robots.txt`, los sitemaps, la portada, una categoría y una ficha de cada una, y
contó: título y descripción, canonical, robots, hreflang, Open Graph y Twitter,
tipos y propiedades de JSON-LD y microdatos, `h1`, **palabras y enlaces que el
HTML trae sin ejecutar JavaScript**, alt de imágenes y paginación. Se probó
primero sobre vinabike.cl.

## Cómo leerla

- Es una foto de una ficha y una categoría por tienda, el 2026-10-04; otra ficha
  puede traer otras propiedades.
- «Sin JavaScript» es lo que ve un rastreador que no ejecuta JS (Bing en su
  primera pasada, previsualizaciones de redes y la mayoría de los rastreadores
  de asistentes de IA). Google sí ejecuta JS en una segunda fase, más lenta.
- Que un referente haga algo no lo vuelve correcto: se contrasta con
  [Google Search Central](google-search-central.md). Ejemplo: varios declaran
  `SearchAction`, pero Google retiró el cuadro de búsqueda de enlaces del sitio.

## Ficha: foto y nombre (2026-10-24)

El dueño pidió decidir el aspecto de la ficha «basándote en referentes». Un
script de Chrome de sólo lectura abrió 16 fichas reales (tres no se dejaron
leer: Jenson y REI bloquean, y Chain Reaction y Wiggle redirigen a Evans), y
midió el fondo de la foto principal y el `text-transform` y la fuente del `h1`:

| Tienda | Fondo de la foto | Nombre |
|---|---|---|
| Specialized | gris claro plano (`#F1F1F1`), esquinas rectas | como se escribe |
| Canyon | gris claro plano (`#F2F2F2`), esquinas rectas | como se escribe |
| Tredz | gris claro plano (`#F3F3F3`), esquinas rectas | como se escribe |
| Trek | blanco, tarjeta con radio 16 y sombra | como se escribe |
| Oxford Store, Cycling Store, Bike24, Bike-Discount, Alltricks, Competitive Cyclist | blanco, sin recuadro | como se escribe |
| RudolfBike | blanco sobre una página gris, radio 3 | como se escribe |
| bike-components, Commencal | blanco | mayúsculas por CSS |
| ExtremeZone | blanco | Bebas Neue (fuente sólo de mayúsculas) |

Lectura: 11 de 14 escriben el nombre como en el catálogo. La foto va sobre
blanco o sobre un gris claro plano con esquinas rectas. Ninguna usa un
recuadro redondeado teñido con el color de la marca, que es lo que el diseño
del 2026-10-24 puso en la ficha y que se revirtió el mismo día.

## GoPro y Fox Racing como vara de diseño (2026-11-22)

El dueño las dejó abiertas en su Chrome para sacar conceptos, nunca para copiarlas («por ninguna razón quiero que copies lo mismo»). Se recorrieron sus portadas el 2026-11-22. **GoPro:** su carrusel de arriba tiene tres diapositivas:
- una foto de producto en contexto con un titular enorme en mayúsculas condensadas;
- dos partidas: un panel negro con una etiqueta chica en letra de máquina, el titular que lleva el precio, el producto y dos botones píldora (uno lleno y otro con borde), y al lado una foto de luz dramática.

Los controles (pausa y flechas) van juntos en una píldora translúcida. Arriba tiene una barra de avisos que rota y una franja de oferta de color. **Fox:** la foto es el diseño. Son personas reales en movimiento, con fondo desenfocado, colores sobrios y grano. Cada foto se oscurece entera o desde una esquina para que el título blanco, una sans geométrica limpia en minúsculas, y dos botones píldora tengan su zona. Las fotos van de borde a borde, separadas por una línea fina, y también hay tomas oscuras de estudio. El resultado se ve limpio y, sobre todo, humano. Lo que se pidió con eso está en [marca y tema](../paginas/marca-y-tema.md) `[Ref 2026-11-22]`.

## POC y RockShox: el producto sin escena (2026-11-24)

El dueño, al ver tres publicaciones de producto con ciclistas en cerros: «te
quedaste pegado con que tienen que si o si haber personas y lugares al aire
libre… la mayoría de las marcas utilizan otros recursos gráficos… se nota
demasiado que es IA». Se recorrieron ese día las portadas de las dos marcas.

- **POC:** arriba va un casco solo, casi en penumbra, sobre negro, con el
  titular grande en mayúsculas condensadas abajo a la izquierda y un botón
  píldora a la derecha. Más abajo, una grilla de antiparras repetidas con el
  lente de otro color en cada una, retratos de estudio recortados al cuerpo y
  una silueta del producto sobre blanco junto a un texto de ciencia.
- **RockShox:** arriba, recortes en blanco y negro de pilotos sobre rectángulos
  de rojo plano, con el titular blanco encima. Abajo, fotos de muy cerca de la
  pieza puesta en la bici y de las manos trabajándola (un dial, el aceite al
  caer), con titulares cortos y botones rectangulares chicos.

Lo que se saca: el producto puede ser toda la diapositiva; el color plano y la
tipografía arman la composición; un detalle técnico es un recurso gráfico; y
ningún efecto va exagerado ([marca-y-tema](../paginas/marca-y-tema.md#imágenes-generadas-2026-11-01)).

## Apple, Muc-Off y YT Industries: otros recursos (2026-11-24)

Apenas aprobó un casco solo en estudio, el dueño avisó que eso tampoco era la
plantilla: «necesitas ser más creativo, ir variando, buscando distintas
referencias, y variando el uso de distintos componentes gráficos». Se
recorrieron tres portadas más ese día.

- **Apple:** el titular y los botones van centrados arriba y el producto
  abajo. Una mano sostiene el computador desde abajo, sin más escena. La pieza
  de regalos es un mosaico de bloques de color que se tocan, con recortes del
  producto en cada uno. El iPad va en abanico, uno por color.
- **Muc-Off:** un bodegón armado. Un televisor viejo muestra una carrera, con
  los productos puestos alrededor como utilería, el descuento en letras de
  video ochentero y dos botones rosados centrados abajo.
- **YT Industries:** todo sobre casi negro con un solo acento. Fotos de acción
  teñidas a un solo tono, letras en casillas como de plantilla, palabras
  repetidas de fondo, una ilustración (cuervos) y frases con actitud («Choose
  your weapon»). La bici va de lado sobre oscuro, con el nombre del modelo en
  su propia letra debajo.

- **Tubolito** (2026-11-25), que sólo hace cámaras: la caja del producto va
  parada directo sobre la tierra de un sendero, con cielo detrás y el titular
  grande y espaciado arriba. Más abajo, la cámara y su válvula de cerca sobre
  blanco, con una palabra por ventaja.

Lo que se saca: de una marca que no es de ciclismo se toma la estructura (el
mosaico), nunca el tono. El primer mosaico de la rodillera, con blanco hueso,
azul y una serif cursiva, le pareció al dueño «publicidad de ropa o perfumes
más que cosas de MTB». El repertorio y qué usó cada publicación están en
[marca-y-tema](../paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24).

## Neumáticos y accesorios: qué hace la foto (2026-11-25)

Para mantenciones, cassette, neumáticos y accesorios se miraron nueve marcas
en dos tandas. En la primera se copió el motivo de cada sitio y el dueño
rechazó tres piezas seguidas; en la segunda se anotó qué hace la foto.

- **Park Tool:** tiñe sus herramientas de un solo color y parte la portada en
  palabras gigantes.
- **SRAM:** el cassette enorme y de muy cerca, cortado por el borde.
- **Schwalbe:** arma la categoría con hileras de dibujos de neumático.
  Llevado a tres bandas en diagonal vistas desde arriba, al dueño le pareció
  «weird as fuck».
- **Maxxis:** en la ficha de cada línea, los neumáticos van de pie y de
  frente sobre oscuro; llevado a tres neumáticos en fila con el título
  gigante detrás, «no me gustó tampoco». Su portada y sus categorías son otra
  cosa: fotos de carrera de verdad (un corredor con casco integral agachado
  sobre la bici, en encuadre cerrado y oscuro; otro bajando con la cordillera
  atrás), con una sola palabra centrada encima.
- **Vittoria:** abre con una foto en barrido. La bici llena el cuadro de lado
  a lado, el corredor queda cortado en la cabeza y el bosque sale corrido por
  la velocidad. Encima, tres líneas de texto y un botón blanco.
- **Lezyne:** cada categoría es un grupo de tres a cinco productos pegados,
  superpuestos y en distintos ángulos, chicos y sobre blanco. Su portada
  muestra la luz trasera puesta en la bici, de cerca.
- **Knog:** los juegos de luces van de a dos, una delante de la otra, sobre
  gris claro. Más abajo, un ciclista de espaldas en el tráfico con la luz
  roja encendida.
- **Kryptonite:** una bici amarrada de verdad a un estacionamiento en la
  calle, con el título en mayúsculas sobre la foto.
- **Topeak:** una mano abre la caja de herramientas sobre el asfalto, con el
  título en mayúsculas gruesas y un botón amarillo.

Lo que se saca: en neumáticos la foto vende velocidad con un encuadre
cerrado, y en accesorios muestra el producto puesto y en uso. Copiar sólo el
motivo (las hileras, los neumáticos de pie, los productos agrupados) dio las
tres piezas rechazadas
([marca-y-tema](../paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24)).

## Pirelli, Shimano y ABUS: un sistema para todo el carrusel (2026-11-26)

- **Pirelli (bici):** sus cuatro diapositivas comparten título centrado, una
  línea y un botón con borde. Cambia sólo la foto: el neumático como arco
  gigante que sube desde abajo en estudio oscuro, dos neumáticos cruzados en
  profundidad, el dibujo de cerca y unas manos con el manómetro. Lo que se
  saca: lo profesional es que el sistema no cambie entre diapositivas. Las
  nuestras cambiaban letra, botón, etiqueta y control en cada una.
- **Shimano:** el componente puesto en la bici, de muy cerca y con poca
  profundidad de campo, luz natural; título grueso a la izquierda y un botón.
- **ABUS:** una escena cotidiana real (una bici eléctrica estacionada frente a
  una casa) con un titular enorme, condensado e inclinado, y un botón chico
  con borde.

## woom, Tour de France y DT Swiss: una idea por pieza (2026-11-27)

- **woom:** una sola bici de estudio, grande, con sus ventajas señaladas; la
  talla se elige por edad.
- **Tour de France (página de etapa):** la fecha en una etiqueta amarilla,
  una fila de cifras y el perfil de la etapa relleno, con etiquetas y los
  kilómetros en la base.
- **DT Swiss:** un bloque negro con un corte bajo hacia el blanco y un
  titular grande; el rojo sólo marca lo activo.

Lo que se saca: de cada referencia, una sola cosa. Al juntar varias en la
misma pieza (las bicis en fila por edad con números gigantes, el perfil
relleno con cifras y kilómetros, el corte en diagonal con la horquilla
girada) el dueño rechazó las tres
([marca-y-tema](../paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24)).
Quedó una bici grande, el perfil en una línea y la horquilla de pie y sola.

## Fox: el producto y la palabra como capas (2026-11-27)

- **Fox (ridefox.com):** fondo oscuro; el producto va gigante, a un tono y
  casi transparente, cortado por el cuadro, y encima una palabra enorme y
  condensada que el borde de abajo corta.

Lo que se saca: una capa grande detrás del motivo le da profundidad sin
sumar objetos. En las nuestras esa capa es un dato en letra gigante
([marca-y-tema](../paginas/marca-y-tema.md#publicaciones-de-producto-2026-11-24)).
La página de Rapha que quise mirar ya no existe (404).

## Historias de producto en serie (2026-12-11)

Miradas en el Chrome del dueño, en las historias del día
(`instagram.com/stories/<cuenta>/`), para la serie de historias de Viñabike
([marca-y-tema](../paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11)).
Duran 24 horas: otro día muestran otra cosa.

- **Sherpa Life** (`sherpalife`, la que eligió el dueño). Publicó cuatro
  historias seguidas con la misma plantilla y cuatro productos distintos: un
  pack de limpieza, una visera, una chaqueta y una riñonera.
  - Arriba, el nombre de la tienda como etiqueta y debajo una palabra de
    serie, chica y espaciada.
  - Al centro, el producto de catálogo grande sobre negro, a veces cortado
    por el borde o con un brillo detrás.
  - Abajo, la marca (en su logotipo o en letras espaciadas), el nombre en
    mayúsculas gruesas y el precio dentro de un rectángulo rojo, el color de
    su marca.
  - Son videos con música y no llevan enlace.
- **Competitive Cyclist** (`competitivecyclist`): una serie con fecha («doce
  días de ofertas») como encabezado. Debajo, un grupo de productos de MTB
  sobre rojo, el sticker de enlace con su dominio y una franja clara con la
  oferta.
- **Santafixie** (`santafixie`): una foto de ciudad a todo el alto con el
  código de descuento en letra enorme, el porcentaje en una etiqueta roja
  chica y un sticker de enlace chico arriba.
- **Andesgear** (`andesgear`): el afiche de su evento (fechas, nombre,
  «hasta 50 %» y una fila de logos de marcas) sobre una foto de montaña, con
  el sticker de enlace a la vista.
- **Backcountry** (`backcountry`): episodios de su podcast en video y
  publicaciones de clientes compartidas. Ninguna de producto.

Lo que se saca: la serie de Sherpa se reconoce porque nada cambia salvo el
producto (el lugar de cada cosa, la letra, la placa del precio). Se tomó esa
estructura y no su negro ni su rojo. En la nuestra cambia también el color,
que sale de cada producto, y la placa del precio es además el enlace. Las
otras cuentas tenían ese día campañas y contenido, no series de producto.

## Lo más vendido en Tienda Ride (2026-12-11)

Para elegir qué productos de MKR van en la serie «Lo más buscado»
([marca-y-tema](../paginas/marca-y-tema.md#la-serie-de-historias-en-stock-2026-12-11)),
se leyó el orden «Más vendidos» de Tienda Ride (`/collections/all?sort_by=best-selling`,
cuatro páginas) contra su catálogo de 1.552 productos. En los primeros 110:

- consumibles de mantención: limpiadores, sellante tubeless, líquido de
  frenos, lubricantes y pastillas (Galfer y Hope, varias en los primeros 90);
- protección: rodilleras Fly (N.º 5), Leatt AirFlex Pro (N.º 24), coderas
  Leatt AirFlex (N.º 47) y rodilleras Leatt 3DF 5.0 (N.º 89);
- el medidor Topeak SmartGauge D2 (N.º 48), el aceite RockShox 0W-30 (N.º
  103) y la cadena SRAM PC-1031 (N.º 106).

De esos, MKR nos da las rodilleras Leatt, el medidor Topeak, el aceite
RockShox y la cadena SRAM, varios a menor precio que ahí ($68.990 contra
$92.990 la AirFlex Pro). Lo que se tomó para la serie: la rodillera 3DF 5.0,
la que tiene todas las tallas, y el medidor.

## Portadas que rotan (2026-11-01)

El dueño pidió «darle vida» al sitio mirando referentes con buen gusto, de
deporte y aventura (GoPro, DJI, Canyon, Fox, Cannondale, Commencal, RockShox,
SRAM) y talleres en esa línea. Se leyeron las portadas con `curl` y un script
de sólo lectura (títulos, banners, llamados y promesas); DJI, Padro Bikes,
Better Bike, Tienda Ride, Fanatik y Jenson no se dejaron leer (404, 429 o 403).

- **Marcas:** arriba va una sola historia o un lanzamiento que cambia con la
  temporada. Canyon tiene «La bicicleta de la semana» y «Ayúdame a decidir».
  Santa Cruz pone «Lo que nos encanta», elegido por su equipo. Fox lleva
  servicio y FOX Academy en la portada. GoPro vende por actividad y muestra
  fotos de su gente.
- **Talleres:** TF Tuned y Vorsprung (suspensiones) ponen «agenda tu servicio»
  y herramientas que resuelven. Bicycle Habitat cambia el titular con la
  temporada y tiene «Bike Repair» a la vista. Brick Lane Bikes abre con «Latest
  Arrivals».
- **Chile:** Oxford Store cambia el set completo de banners. En el Internet
  Archive del 2026-03-02 tenía 6, con «marzo» en el nombre; el 2026-11-01
  tenía 8 distintos, con versión de escritorio y de teléfono. RudolfBike tiene
  vitrinas automáticas (nuevos, más vendidos, tendencia). Las guías de Cycling
  Store usan imágenes de ChatGPT (el nombre del archivo lo dice) con tildes mal
  escritas dentro de la imagen.
- **Evidencia sobre carruseles:** en Notre Dame (2013) tocó el carrusel entre
  1 % y 9 % de las visitas, y de esos clics entre 55 % y 89 % fue a la primera
  diapositiva. Nielsen Norman Group y Baymard recomiendan pocas diapositivas,
  sin giro automático en el teléfono, y repetir abajo lo importante.

Lo que se tomó de cada una, y el plan, está en el documento
[«Darle vida a vinabike.cl»](https://claude.ai/artifact/3fn5NfDnTQSx4gkHgyZSkr).

## Vitrinas de productos en la portada (2026-11-30)

El dueño quería que «Productos Destacados» se moviera y cambiara en cada
visita. Pensó en dos filas, una de lo más visto o lo nuevo y otra de
bicicletas, o en una que se moviera hacia el lado. Se capturaron en vivo las
portadas de estas tiendas.

- **Specialized Chile** (`specialized.com/cl/es`), «Favoritos de los
  ciclistas»:
  - una sola fila que se desliza: cuatro tarjetas y la quinta asomando en el
    borde, que invita a pasar;
  - flechas abajo a la derecha;
  - la foto sobre un gris plano, el nombre en negrita y el precio chico;
  - bicis y zapatillas mezcladas en la misma fila.
- **Padrobikes** (`padrobikes.cl`): dos grillas apiladas, «Ofertas» y
  «Productos», cada una con «Ver todo» y la etiqueta «Oferta» sobre la foto.
  Son las dos filas que pensaba el dueño, y gastan el doble de alto.
- **Canyon** (`canyon.com`): lo que se capturó fue una categoría en grilla
  fija, con el aviso de cookies encima. No tenía una vitrina que rote.

**Lo que se tomó:**
- de Specialized, la fila única con la tarjeta siguiente asomando;
- en vez de una segunda fila, pestañas («Lo más visto», «Recién llegados»,
  «Bicicletas»), para no gastar dos altos;
- un sorteo con peso en cada visita;
- el avance solo con botón de pausa. Las pautas de accesibilidad (WCAG 2.2.2)
  piden poder detener lo que se mueve solo por más de 5 segundos, y el
  bloque se detiene también con el mouse encima, con el foco o tras un
  toque.

Está en el lienzo «Vitrina del inicio» (`GHfZV36KkiSijeGMBYX532`) y en
[el editor](../paginas/editor-del-sitio.md).

## Tienda Ride: vender sin stock (2026-11-12)

El dueño la dio como referencia por dos cosas: cómo vende lo que no tiene en la
tienda y cómo presenta el producto (varias fotos, video, tabla de componentes,
guía de tallas). Es de Viña del Mar y corre sobre Shopify.

- **Catálogo.** 1.556 productos; 185 sobre $500.000 (nosotros, 1 ese día), 144
  sobre $1.000.000 y 105 sobre $3.000.000.
- **«Preventa» es el botón de compra** cuando el stock es cero. De 121 productos
  caros que se pudieron leer, 60 se vendían así y 61 tenían stock. Se paga
  directo, también una bicicleta de $5.699.990, con cuotas sin interés.
- **Sus reglas de preventa están en `/pages/terminos-y-condiciones`,** la página
  que enlaza la casilla del carro, no en `/policies/terms-of-service`. Dicen que
  la fecha estimada va en la descripción de cada producto (la ficha que se miró
  no la traía), que puede moverse por fábrica, transporte o aduana, y que la
  preventa no se anula pasados 10 días de la compra. Es importación por lotes.
- **Cómo se lee su stock.** `/products.json?limit=250&page=N` entrega el
  catálogo y `/products/<handle>/?section_id=js_ppr` la cantidad por variante.

**Trampa.** Los términos de una tienda se leen en la página que su checkout
enlaza. Se leyó primero la ruta de políticas por defecto de Shopify y se
concluyó, mal, que no nombraban la preventa.
