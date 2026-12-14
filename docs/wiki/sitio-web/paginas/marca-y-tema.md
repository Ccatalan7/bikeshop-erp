---
titulo: Marca, tema y aspecto
resumen: de dónde salen los colores, fuentes y logo del sitio, quién decide el aspecto y qué le gusta y qué no al dueño
fuentes: [repositorio, referentes, instagram-y-meta]
archivos: [scripts/dev/gpt_cut_out.mjs, scripts/dev/cut_out_product.swift, lib/public_store/theme/public_store_theme.dart, lib/public_store/theme/public_store_surface_theme.dart, packages/vinabike_public_core/lib/modules/website/models/website_font_registry.dart, packages/vinabike_public_core/lib/public_store/models/storefront_logo_source.dart, CLAUDE.md]
tablas: [website_settings, tenants]
revisado: 2026-12-14
---

# Marca, tema y aspecto

## Lo esencial

El aspecto del sitio sale del **tema del editor** (`Tema`, claves `theme_*` y
`header_*` de `website_settings`), nunca de literales en el código: el mismo
código sirve a otra empresa y el editor, la vista previa, la tienda y la página
instantánea leen los mismos valores `[Repo]`.

## El tema de Viñabike (2026-10-03)

| Clave | Valor |
|---|---|
| `theme_primary_color` | navy `#123F68` (desde el 2026-09-26; antes un verde guardado sin elegir el 2025-12-05) |
| `theme_accent_color` | naranjo `#FF6F00`: el valor de partida del editor, guardado sin elegir el 2025-12-05 junto con el verde, y además el `defaultAccentColor` de `website_resolved_theme.dart`. En la tienda pinta los botones llenos, la etiqueta «La más completa», el número del carrito y el foco `[Prod 2026-11-01]` |
| `theme_background_color` / `theme_text_color` | blanco / negro al 87 % |
| `theme_heading_font` / `theme_body_font` | Oswald / Barlow |
| `theme_heading_size` / `theme_body_size` | 48 / 16 |
| `theme_section_spacing` / `theme_container_padding` | 64 / 24 |
| `header_style`, `header_bg_color`, `header_color_mode` | `sticky`, blanco, `auto` |

Flutter dibuja Oswald, que es una fuente variable, en su instancia por
defecto: un título «bold» sale con los anchos de letra del 400 y el trazo
engordado por Skia. La tienda HTML lo imita (`400` y `-webkit-text-stroke`);
con un `700` real los títulos de la ficha cortaban una línea antes
`[Repo 2026-10-05]`.

Los colores se guardan como enteros ARGB (p. ej. `4279385960` = `#FF123F68`) y los
lee `parseWebsiteThemeColorValue`, el mismo lector para tema, tienda e instantánea
`[Prod]` `[Repo]`.

**Logo:** `logo_url` del sitio → `tenants.logo_url` → el logo empaquetado (sólo
en la tienda canónica). Hoy `logo_url` está vacío y se usa el siguiente
(`storefrontFirstLogoSource`, `StorefrontLogoResolution`) `[Prod]`.

## Quién decide el aspecto

- **Sitio público, desde el 2026-09-24:** el agente que hace el trabajo, sin pasar
  por Design ni esperar valores de una guía. **Todo el ERP, desde el 2026-09-27**
  `[Dueño]`. **Desde el 2026-12-06 no queda ninguna guía de UI**: el dueño mandó
  sacar todas las reglas antiguas de aspecto y el aspecto lo crea Claude, con la
  vara de sus apps Driver Earnings y LifeVault (`CLAUDE.md`, «El diseño del ERP:
  sin reglas de aspecto») `[Dueño]`.
- Lo que no cambia: la marca (colores, fuentes, logo) la pone el dueño en el
  editor; el agente decide composición, jerarquía y piezas con esos valores.

## El gusto del dueño

- Quiere un sitio **serio, profesional y con personalidad**; no aburrido.
- No quiere lo «AI'ish and childish»: saludos y lemas de relleno («sin
  fricción»), baldosas de métricas con ceros, la misma cifra dos veces, todo en
  cajas iguales (2026-09-24) `[Dueño]`.
- Aprobó «Sendero» para el portal (2026-09-26): la estética de las marcas MTB —
  contenedores rectos, títulos condensados en mayúsculas, un solo acento, líneas
  de 1 px, foto a sangre ([portal-de-clientes](portal-de-clientes.md)).
- Le gusta proponer en un lienzo de Claude Design antes de un cambio grande, con
  datos reales, y después construirlo.
- **Lo que la página ofrece, en la primera pantalla (2026-11-18):** la portada
  de /servicios medía 413 px a 1280 de ancho y la tabla de precios quedaba
  bajo el borde. El dueño: «there's a lot of fucking space between price table
  and the top of this page… make it way more compact and optimized». Es el
  mismo reclamo que hizo dos veces en el ERP («la lista manda»). Una portada de página interior es una
  franja baja, con título, texto y acción en una o dos líneas. La vara es que
  lo que la página vende (planes, productos, la lista) asome sin bajar en
  1280×720. Se mide con captura real, y también lo que va heredado encima
  ([catálogo](catalogo-y-fichas.md)) `[Dueño]`.
- **Que el sitio tenga vida (2026-11-01):** moderno, premium y aventurero, con un
  poco más de MTB sin cerrar la puerta a otras bicis. Sus referencias: GoPro,
  DJI, Canyon, Fox, Cannondale, Commencal, RockShox, SRAM y los talleres con ese
  gusto. Que la portada cambie y nunca prometa algo que no se hace `[Dueño]`.
  El plan quedó en el documento [«Darle vida a vinabike.cl»](https://claude.ai/artifact/3fn5NfDnTQSx4gkHgyZSkr).
- **Imágenes generadas, sí, «pero bien hechas» (2026-11-01):** el contraejemplo
  es una tienda de Viña que publicó portadas con bicis mal dibujadas `[Dueño]`.
- **Las referencias se miran, no se leen (2026-11-01):** la primera vista previa
  salió de los títulos y botones de esas páginas, bajados con un script y sin
  verlas, y el dueño la encontró «AI'ish», a años luz de ellas. La segunda (v3,
  mismo lienzo) partió de capturas a 1440 px y tomó lo que repiten todas: una
  foto a todo el ancho con 3 a 6 palabras enormes y uno o dos botones; blanco,
  negro y gris con un solo acento; titulares condensados en mayúscula; producto
  sobre un gris parejo; pocas secciones grandes; el taller como foto oscura con
  sus precios, como «Service» en SRAM y RockShox. De Better Bike (tienda
  chilena, referencia del dueño) tomó el buscador visible y la fila de marcas
  `[Dueño]`.

- **Partir de la base del sitio vivo (2026-11-01):** la versión 3 de la vista
  previa inventó su encabezado, un logo de texto, sus tarjetas y su pie, y el
  dueño la rechazó: «debiste haber partido por la base que ya estaba y eso
  modificarlo con lo que correspondiera, no hacer un diseño from scratch». La
  versión 4 copia el HTML y el CSS publicados (encabezado, menú de Componentes
  y Accesorios, tarjetas, categorías, marcas, reseñas, pie y botón del chat) y
  cambia sólo lo que el plan cambia `[Dueño]`.
- **Imágenes que no se notan de IA (2026-11-01):** el carrusel de Better Bike
  funciona porque sus imágenes son simples: fondos limpios y figuras que no
  intentan el detalle realista. La vara es la foto del sendero, con el ciclista
  de espaldas y lejos, «el desenfoque justo» y los bordes que se oscurecen.
  Rechazó las manos sucias en el centrador con herramientas detrás («se nota
  mucho que es IA») y la calle mojada «tipo Londres», que «intenta ser realista
  pero le sale a medias». Además, la imagen tiene que calzar con el tema: una
  bici urbana para hablar de tubeless es un error, porque el tubeless es de MTB
  `[Dueño]`.
- **La receta para que una foto generada pase piola (dueño, 2026-11-22):** «nos conviene generar con efectos como blur o fades… porque si intentamos hacer cosas muy detalladas y con efectos cinematográficos, ahí es cuando se ve más IA». Funcionó a la primera, en el destacado de Navidad con la vara de Fox Racing, describir un momento humano y no una escena posada:
  - quién y qué pasa: un papá suelta el asiento en la primera vuelta del niño;
  - cámara: f/2 y 85 mm, fondo deshecho en bokeh y movimiento leve en lo que no es el producto;
  - personas: la cara del niño medio girada y no del todo nítida, el adulto cortado por el cuadro;
  - acabado: colores naturales algo apagados, grano suave, luces que se funden; sin HDR, sin luz de contorno dramática, sin brillo plástico ni simetría perfecta.
  El producto va nítido y sale de su foto del catálogo. La Navidad de Chile es en verano: parque al atardecer, nada de nieve `[Dueño 2026-11-22]`.
- **Productos que destacan (2026-11-01):** como en la portada de GoPro, tonos
  de color, cambios de contraste, bloques, contraste de letra y productos
  puestos en primer plano. Son la lógica y no un molde («no te lo tomes tan
  literal»): las diapositivas no van todas oscuras con letra blanca. La versión
  5 mezcla tres clases. Una es foto, la del sendero. Otra es producto real
  recortado sobre un tono claro u oscuro, con su precio. La tercera es de
  precios en letra grande `[Dueño]`.
- **Sin tonos inventados, y premium (2026-11-01):** la versión 5 puso
  productos sobre un beige y un gris azulado escogidos a mano, y la guía en un
  bloque azul junto a uno beige. El dueño la vio como «la presentación de un
  niño de 5 años» y pidió dejar de elegir colores «horribles o hardcodeados».
  La versión 6 pone los productos sobre las fotos de cerro y de sendero que el
  sitio ya publica en su menú, desenfocadas y oscurecidas solo un poco, con una
  luz suave detrás de cada pieza. La guía tiene una franja que pasa sus piezas
  sola, se detiene al pasar el mouse y queda quieta si el sistema pide menos
  movimiento. Lo que lleva color sale del tema: el azul primario en las
  diapositivas de precios y el acento en los botones `[Dueño]`. **Corregido el
  mismo día:** «para hacer diseños vistosos o elegantes, los colores del tema no
  son los indicados». Lo que rechazó fue ese beige y ese gris azulado, no el
  color fuera del tema. Cada diapositiva lleva el color de su referencia o de su
  producto: negro como Fox y GoPro, rojo como RockShox, el cielo de DJI y el
  azul del empaque de OnGuard. El tema sigue mandando en el resto del sitio
  `[Dueño]`.
- **Imágenes nuevas, de MTB y con poco desenfoque (2026-11-01):** «lo más
  importante para darle vida a la página es ir generando imágenes nuevas
  constantemente», no reusar las fotos del menú. Tienen que ser de MTB:
  bosques, desierto como las carreras de California y Utah, cerros. El
  desenfoque es leve, como en una foto normal. Cuando pedí a Gemini «poca
  profundidad de campo» y «movimiento borroso», las imágenes salieron «todas
  pixeleadas», y encima les agregué desenfoque con CSS. Las dos cosas
  sobraron `[Dueño]`.
- **Sendero solo y luz normal (2026-11-01, más tarde):** detrás de los
  productos no va un ciclista: «puede ser un sendero de MTB nomás», bonito y
  de naturaleza. Tampoco va luz de película: los rayos de sol entre los
  árboles se ven «medio falsos». Pidió buscar fotos reales de senderos en
  Google Imágenes y hacer algo parecido. Esas fotos tienen día nublado o de
  mediodía, verdes y cafés apagados, y el sendero de tierra como la línea que
  guía la vista. También pidió más sombra en la mitad izquierda de la guía,
  para que las piezas de la franja «vayan desapareciendo» en ella. En la
  versión 8 la sombra va encima de la franja y debajo del texto, así las
  piezas se apagan al llegar en vez de cortarse en el borde `[Dueño]`.
- **Cada diapositiva, un diseño distinto (2026-11-01):** «no todos tienen
  que ser iguales… no todos con una letra gigante y botones naranjos…
  tampoco todos con fondo de naturaleza», y «básate en los diseños de las
  referencias que encontraste». La versión 10 usa una referencia por
  diapositiva:
  - Canyon: foto y título chico abajo;
  - RockShox: producto en primer plano y campo de color;
  - Fox: negro y una cifra enorme;
  - Cannondale: dos fotos, una en blanco y negro;
  - Better Bike: estudio claro con un sello redondo;
  - DJI: cielo, título fino y el producto al centro;
  - Commencal: título apilado sobre una foto oscura;
  - GoPro: las piezas juntas sobre negro;
  - SRAM: bloques de color en los bordes.

  Cada una lleva su letra, sus botones y su fondo, y hay una sola foto de
  naturaleza por mes. Además: «para de usar la imagen del mismo neumático
  siempre». Un producto no se repite entre diapositivas ni bloques `[Dueño]`.
- **Afirmar, no preguntar, y que cada diapositiva muestre algo (2026-11-02):**
  - «no abusemos de lo de usar preguntas para llamar la atención… ¿rueda
    chueca?… pregúntanos por WhatsApp… estás abusando de esos recursos».
    Las referencias titulan con afirmaciones («La nueva velocidad», «All-new
    LinearXL») y sus botones dicen «Ver…», «Comprar…» o «Saber más».
    WhatsApp va sólo donde es la acción misma.
  - Una diapositiva que es sólo «un fondo negro con un $4.000 gigante» no
    dice nada.
  - La del centrado de ruedas con la foto del centrador también le pareció
    «pésima»: el destacado promociona una categoría o una marca que llame la
    atención, como Maxxis.
  - La tabla «Precios del taller» va sólo en /servicios y no en la portada.

  `[Dueño]`
- **Planes como los de TradingView (2026-11-01):** los botones «Agendar por
  WhatsApp» quedaban a distinta altura, al final de listas de largo distinto,
  y el dueño lo encontró horrible. La respuesta fue una tabla: los cuatro
  planes en un solo bloque, con el botón bajo el precio y las mismas filas
  con ✓ o ✕ para compararlos. El texto de cada celda sale de la ficha
  publicada de esa mantención, sin agregar nada `[Dueño]`.

  **Corrección 2026-11-18:** esta entrada decía «ahora», pero la tabla
  existió sólo en el lienzo de la portada. El 2 de noviembre el dueño pidió
  sacarla de la portada y dejarla para /servicios. Se borró del lienzo y
  nunca se construyó en la tienda. Dieciséis días después volvió a ver los
  botones escalonados y preguntó si alguien lo había revertido. Se construyó
  ese día ([catalogo-y-fichas](catalogo-y-fichas.md)).

  Lo que se pide sobre un lienzo y cambia de página se anota como pendiente
  del sitio en ese momento ([estado](estado-y-pendientes.md)). Revertir el
  aspecto tampoco borra un arreglo: «vuelve el aspecto de antes del 24 de
  octubre» (`b9af0495`) deshizo también la marca «La más completa», que se
  salía de la tarjeta. Ese defecto siguió en vivo hasta que se publicó la
  tabla, el 2026-11-18.
- **Borde a borde, sin cajas flotando (2026-11-17):** al revisar el lienzo
  de las guías pidió identificar lo que hace que se vea hecho por IA: «no uses
  muchos floating blocks, me gustan el lenguaje visual que va edge to edge»,
  con «simetría y armonía» entre recuadros, secciones y chips. En ese lienzo
  lo delataban:
  - cajas redondeadas flotando sobre blanco, y cajas dentro de cajas;
  - el mismo radio y la misma sombra en todo;
  - chips de anchos distintos, números en círculos de color y etiquetas chicas
    en mayúscula sobre cada título;
  - una portada centrada con degradé, brillos y animaciones;
  - una sección oscura metida al medio para dar énfasis;
  - cifras gigantes y una lista para marcar con porcentaje.

  La versión 7 del lienzo pone en su lugar:
  - bandas a todo el ancho separadas por líneas de 1 px;
  - una sola grilla (dos mitades iguales o tercios), con los títulos en el
    mismo borde;
  - celdas que se tocan en vez de tarjetas;
  - controles como franjas de celdas iguales y tablas de líneas;
  - esquinas rectas y el acento sólo en los dibujos.

  Es lo mismo que ya había aprobado en «Sendero» y en la ficha de producto. Al
  2026-11-17 todavía no responde sobre la versión 7 `[Dueño]`.

## Imágenes generadas (2026-11-01)

Una imagen generada se revisa pieza por pieza al 100 % antes de subirla, y se
descarta si falla una: cadena en un solo lazo (plato, cassette y las dos
roldanas), cassette y cambio a la derecha, discos a la izquierda, dos bielas
opuestas, una maza y rayos parejos por rueda, una manilla por lado y un solo
cambio, manos de cinco dedos, ni una letra ni un logo inventado, y luz sin HDR.
El texto va encima, como texto del editor; un paisaje generado no dice que es
Viña. Lo que falló en la prueba del 2026-11-01, con Gemini: en 2 de 3 bicis
enteras vistas por el lado de la cadena, el disco delantero quedó de ese lado;
en el primer plano de la transmisión, la cadena dio una vuelta alrededor de
nada. Al pedir una corrección, Gemini sacó el disco pero inventó letras en los
neumáticos, y a la segunda devolvió el disco: cada versión se revisa de nuevo.
Salieron bien el sendero visto desde atrás, las manos en el centrador y una
bici urbana de noche ([el documento](https://claude.ai/artifact/3fn5NfDnTQSx4gkHgyZSkr)). **Corregido el mismo día:** de esas
tres queda sólo el sendero. Al verlas en la portada, el dueño rechazó las manos
y la calle mojada (ver «Imágenes que no se notan de IA», arriba). Cómo generarlas está en la
memoria del agente (Gemini en el Chrome del dueño, gratis; Codex sin cuota
hasta el 16-nov; la API de Google cobra de US$0,034 a US$0,134 por imagen)
`[Prod 2026-11-01]`. La API de imágenes de OpenAI también se paga por uso, sin
ChatGPT. Según sitios que no son de OpenAI, cuesta de US$0,006 a US$0,21 por
imagen de 1024 px, según la calidad. Necesita una llave del dueño con crédito
cargado `[Ref 2026-11-01]`. El dueño está probando Muse, de Meta, que es gratis
`[Dueño 2026-11-01]`.
**Un producto no se edita sobre una edición (2026-11-22).** Cada edición con la API de imágenes redibuja la imagen entera, también lo que se pide «dejar igual». Si la única referencia es la última salida, los defectos se acumulan como en una fotocopia de fotocopia. En el destacado de Navidad, tras cuatro ediciones seguidas (tercera a quinta versión y la foto sin interfaz), la biela y el plato de la Crown se derritieron, el disco y los rayos se desordenaron y la Freestyle perdió su «Royal». El dueño: «cada cambio se van distorsionando más… pareciera que hubiesen estado en Chernobyl». Desde entonces:
- En cada generación, cada producto se dibuja desde su foto del catálogo, que va otra vez como referencia, nunca desde la última salida.
- Lo que es interfaz (textos, encabezado, transición) se itera en HTML, no en la imagen.
- Cada vuelta se compara al 100 % contra la foto del catálogo, pieza por pieza, antes de mostrarla.
Una sola generación desde el catálogo (US$0,089) recuperó las bicis. Si hace falta el producto exacto, el recorte de la foto real (abajo) es la otra vía `[Dueño 2026-11-22]`.
**La escena con gente no es la base de una publicación (2026-11-24).** Tres publicaciones de producto seguidas salieron con un ciclista en un cerro, polvo y luz dorada, porque al dueño le había gustado una foto humana el 22-nov. Las vio y dijo que estaban «un poco exageradas y se nota demasiado que es IA». La causa: una persona en un paisaje es justo donde más se nota (piel, sudor, polvo a contraluz).
- Cada publicación elige su recurso según el producto: estudio, color plano, tipografía, detalle de una pieza, líneas técnicas o, a veces, una escena ([referentes](../fuentes/referentes.md)).
- Lo que salió a la primera: el casco solo sobre un fondo continuo de un color, con luz pareja, sombra de contacto y tres líneas técnicas, pidiendo «no person, no landscape… no dust, no light beams, no film grain».
- Un defecto chico se arregla en la misma imagen con `node scripts/dev/png_patch.mjs`, sin pagar otra generación, que además redibuja el producto. Copia una letra limpia sobre la deformada (`copy`), endereza una letra inclinada (`shear`) o quita un resto de color de una foto en blanco y negro (`mono`). Sirve para letras y restos de pocos píxeles, no para cambiar un objeto. El Mac no tiene PIL ni ImageMagick `[Dueño 2026-11-24]`.
Las fotos de producto que traen texto de AliExpress encima («1000 LUMEN»,
«Choice», medidas) van chicas, en grillas; en los bloques grandes de la portada
sólo van las limpias.
Cómo pedirlas para que salgan nítidas (2026-11-01). Funcionó escribir «shot
like a professional mountain bike photo at f/4 (o f/8 para paisaje): the rider
and the trail are in sharp focus, only the far background slightly soft; no
heavy blur, no motion blur, no grain». También el ciclista de lado o de
espaldas, chico en el cuadro y con ropa y bici lisas, sin letras, logos ni
números. Así salieron nítidos un sendero de noche con el haz de la luz
delantera y un cerro costero con el mar. **Corregido el mismo día:** un bosque
con rayos de sol y un ciclista, y un cañón al atardecer con un ciclista en
silueta, también salieron nítidos, pero el dueño rechazó el bosque por el
ciclista y la luz de película. El cañón tenía lo mismo y se cambió junto con él (ver «Sendero
solo y luz normal», arriba). Lo que salió bien al primer intento fue mirar
antes fotos reales en Google Imágenes y describir lo que muestran: «an empty
mountain bike singletrack trail…», «soft, even overcast daylight» o «bright
midday daylight», «natural muted colors, like an ordinary photo on a trail
guide website», «no people, no bikes, no sun rays, no fog, no sunset, no
dramatic or cinematic lighting», a f/8. Las fotos reales se buscan en el
Chrome del dueño, porque en el navegador de la app Google pide un reCAPTCHA
por «tráfico inusual». Si
Gemini contesta «Soy un modelo de lenguaje, así que no tengo esa capacidad», se
repite empezando con «Generate an image (16:9 photo):» y un texto más corto.
Un producto real se recorta de su foto con
`swift scripts/dev/cut_out_product.swift <foto> <salida.png>`, que usa Vision.
El 2026-11-01 salieron limpios 7 de 9: el neumático, el candado, dos luces,
el kit de tripas, el sellante y las válvulas. La luz con flechas dibujadas y el
bombín en su bolsa no sirvieron. Casi todas las fotos del catálogo miden entre
200 y 450 px, así que van a menos de 400 px de alto. La del Maxxis Rekon
(800 px) es la única que aguanta media diapositiva `[Prod 2026-11-01]`.
**Corregido el mismo día:** no era la única. Sólo había mirado neumáticos,
luces y candados. Con stock y foto limpia de 500 px o más también están:
- el cassette Shimano HG400 de 9 velocidades (1200 px);
- el neumático Kenda Moser 29 (1038 px);
- la cadena KMC X9 (748 px);
- el bombín de pie Billy (967 px de alto);
- el candado espiral OnGuard (500 px).

`[Prod 2026-11-01]`

## Publicaciones de producto (2026-11-24)

Diapositivas del destacado que venden un producto traído por la API del
proveedor. El dueño corrigió tres veces el mismo día, y las tres son la misma
regla: un «me gusta» aprueba esa pieza, no una plantilla.

- **Ni siempre persona al aire libre, ni siempre producto en estudio.** Cada
  publicación parte de otra referencia y cambia el recurso gráfico, la
  estructura (dónde va el texto y dónde el producto), el fondo y la letra.
- **El tono no cambia: MTB y aventura.** Tierra, polvo medido, curvas de
  nivel, cortes en diagonal, letra pesada, condensada o inclinada, negro y
  colores de tierra con un acento fuerte. Un fondo crema, una paleta suave o
  una serif de revista leen a moda.
- **Antes de cada una se mira una marca nueva** en su propio sitio y se anota
  en [referentes](../fuentes/referentes.md) lo que se vio.
- **El texto es de tienda, no de afiche (2026-11-25).** «Baja sin miedo.»,
  «Sube con calor. Baja tranquilo.» y «Que el cerro se ponga bravo.» le
  sonaron «cliché y AI»: «dale un tono más de tienda real». Una publicación
  dice qué es, de qué marcas, desde cuánto, si está en stock o cuándo llega,
  cómo se retira y la ayuda por WhatsApp, con cada dato comprobado en vivo.
  El «desde» es el precio más bajo que el sitio muestra. Una publicación de
  categoría no lista medidas («No incluyas tallas»).
- **El elástico de una cámara es negro y delgado (2026-11-25).** La imagen
  los trajo anchos y color caucho claro, y el dueño lo vio al tiro: «el
  elástico de las cámaras es siempre negro». Antes de dibujar un accesorio se
  mira en la foto del catálogo cómo viene de verdad.
- **Un objeto mal dibujado no se pinta encima: se vuelve a generar
  (2026-11-25).** Oscurecí los tres elásticos píxel a píxel y el dueño dijo
  «se ven super falsos… quedó super mal». La causa: lo malo no era sólo el
  color. Una banda ancha y plana pintada de negro sigue siendo ancha y plana,
  sin el relieve ni la sombra de un elástico delgado. Funcionó a la primera
  editar la imagen con «keep it exactly as it is… change only the rubber
  band», describiendo el elástico real y con las fotos del catálogo como
  referencia; las cajas no cambiaron ni una letra.
- **Lo que viene en caja se muestra con su caja (2026-11-25).** «Casi nunca
  he visto que marcas promocionen cámaras con las cámaras sueltas… son con su
  caja al lado». La caja sale de la foto del catálogo, que va como referencia,
  y sólo se nombran en el texto las marcas que el sitio muestra.
- **Varios productos no van en fila (2026-11-25).** «Estás haciendo mucho eso
  de poner un producto al lado de otro. Muchas tiendas o marcas los agrupan,
  los ponen juntos en diferentes ángulos». Tampoco sirvió amontonarlos sobre
  el mismo asfalto con una lista de precios al lado («no me gustaron.
  Ninguna»): se leía a volante de ofertas. Las marcas de accesorios los
  muestran puestos y en uso, o en juegos chicos y limpios.
- **La letra es seria (2026-11-25).** «No me están gustando las letras que
  estás usando a veces. Esa letra… está super infantil», por una redonda tipo
  VAG Rounded. Con la serif cursiva que leyó a moda, son dos familias fuera.
  Al generador se le nombran dos tipos concretos y se le prohíbe por nombre
  lo redondo y lo juguetón. Si la publicación es de una marca, su nombre va
  en su propio logotipo, con el logo de `product_brands.logo_url` como imagen
  de referencia. Cuando rechaza una letra se revisan las demás del tablero:
  la serif de bloque de las mantenciones también se cambió.
- **«Sutil y real» no es quieto (2026-11-25).** Para los neumáticos pidió
  «una publicación de Maxxis con algún rider… no la hagas tan exagerada… más
  sutil, que se vea cool, pero real». La primera respuesta fue un ciclista en
  polera, casi detenido, con el neumático gigante adelante: real y sin
  gracia. Lo exagerado son los efectos (polvo a contraluz, rayos, luz
  dorada). Lo que hace buena una foto de carrera es de verdad y se pide por
  su nombre: barrido con el fondo corrido, la bici llenando el cuadro,
  posición de ataque, casco integral y antiparras (sin cara hay menos que
  delate a la IA).
- **La pregunta antes de mostrar (2026-11-25):** ¿saldría esto en la portada
  de esa marca? Cumplir al pie de la letra la última frase del dueño dio tres
  rechazos seguidos, y cada uno le costó una vuelta. De un sitio de
  referencia se anota qué hace la foto, no sólo qué muestra
  ([referentes](../fuentes/referentes.md)).
- **Sin GPT y sin recortes: las publicaciones se hacen en Claude Design
  (2026-11-26).** Corrige lo de arriba sobre pedirle la diapositiva a GPT.
  El dueño, al ver la vuelta del 25-nov: «están demasiado IA, cosas deformes,
  que no tienen forma clara… el marco de la bicicleta se funde con la
  estructura del bike lock»; luego «evitar crear imágenes que tengan muchos
  detalles juntos», y al final «stop fucking using gpt, you do the designs on
  claude design». La causa: el generador redibuja el producto, y lo que tiene
  muchas piezas juntas sale deforme (bici con estacionamiento y candado, tacos
  de un neumático vistos de frente, el centro de un cassette, texto chico
  grabado). Una vuelta «simple» con un objeto por imagen mejoró las formas,
  pero el cassette todavía se volvía maraña al 100 % y el dueño ya había
  decidido. Cómo se hace ahora:
  - El tablero «Publicaciones hechas en Claude Design» del
    [lienzo](https://claude.ai/artifact/Pw8w5mWFtp3wLbgJzR3KKa) arma cada una
    en HTML, a 1440 × 750 y 390 × 750. El encabezado real se copia del
    tablero «Destacado de Navidad en HTML». Las letras son Oswald y Barlow,
    las del sitio, y los colores también son los del sitio.
  - Sólo fotos reales: catálogo o distribuidor (la de MKR del XS-1270 mide
    1500 px). **No se recorta el fondo:** al recortar a mano fotos de 200 a
    900 px quedaron bordes claros y blancos encerrados («you are cropping
    products background like shit»). La foto va entera con
    `mix-blend-mode: multiply` sobre un fondo claro, y su blanco desaparece.
    El color de marca va en un bloque aparte con el texto.
  - Con multiply, dos fotos se tiñen donde se cruzan: sólo se tocan por partes
    negras (el bombín sobre el cable del candado).
  - Sin foto real (el taller) no se inventa. La diapositiva es letra y
    precios, con curvas de nivel en vectores.
  - **El color sale del contexto de cada pieza, no del tema.** Con el azul y
    el naranjo del tema en las cuatro: «I don't know why you keep putting that
    fucking blue and orange every fucking where». En negro y blanco: «ponte un
    poco más creativo… elige los colores en base al contexto del diseño, de lo
    que estés publicando y de lo que quieras darle énfasis». El color va en lo
    que se lee primero (precio, etiqueta, botón). Quedaron así:
    - taller: grafito y amarillo de herramienta;
    - cassette: aluminio y el rojo SRAM de sus anillos;
    - Maxxis: tierra y polvo;
    - accesorios: el violeta y el neón del envase OnGuard Neon.

    El tema del sitio queda para el encabezado. El naranjo es el valor de
    fábrica del editor; ver «Trampas», abajo `[Dueño 2026-11-26]`.
  - **Una sola cosa por diapositiva (2026-11-27).** Tres nuevas salieron
    recargadas: cuatro bicis de niño en fila sobre un piso rojo, con las
    edades en números gigantes; el perfil de Lo Vásquez relleno de verde, con
    cifras, cinco etiquetas y kilómetros; y la Lyrik girada dentro de una
    banda en diagonal. El dueño las vio y dijo: «están horribles… ¿por qué no
    usaste Claude Design? son demasiado IA»; de la de niños, «la peor por
    lejos, del peor gusto que he visto en mi vida». Eran HTML con fotos
    reales: lo que se nota «IA» también es la composición recargada, no sólo
    el generador (lectura mía). Rehechas el mismo día:
    - un solo motivo, entero y grande, sobre un fondo tranquilo cuyo tono
      sale del motivo: salvia con la bici roja, asfalto para la ruta de
      noche, arena con la horquilla roja;
    - el texto es antetítulo, título, una línea, un botón y un enlace; la
      foto lleva un pie chico con modelo y precio;
    - sin filas de productos, pisos de color, bandas que corten el
      producto, objetos girados ni filas de cifras.
  - **Lo que abro en el chat, el dueño lo ve (2026-11-27).** Las pruebas
    locales que leo aparecen como imágenes en su conversación y las juzga
    como entrega. Como no estaban en el lienzo, además creyó que no eran de
    Claude Design. Una prueba se abre cuando ya está cerca, y lo que se
    presenta va al lienzo.
  - **Una foto de catálogo puede venir agrandada (2026-11-27).** La de la
    Lyrik de $589.990 mide 2000 px, pero es una chica estirada y se ve
    borrosa en grande. Se mira al 100 % antes de usarla. La de la Lyrik de
    $1.084.990 (1500 px) es nítida.
  - **Oswald en mayúsculas a dos líneas pide interlineado 1,05.** Con 0,95,
    la tilde de la Ñ o de la Á toca la línea de arriba, y la cola de la Q, la
    de abajo.
  - **Simple no es plano: capas y color (2026-11-27).** Sobre las tres
    rehechas: «vamos en buena dirección, por lo menos en la base… pero nos
    estamos quedando muy cortos en creatividad, colores, uso de capas y
    distintas combinaciones de capas. Me gusta el minimalismo y look moderno,
    pero hay diseños que pueden utilizar muchos más recursos visuales sin
    perder el minimalismo». Cada diapositiva apila un fondo, una capa gráfica
    grande, el motivo y una capa fina de detalle. La capa grande es un dato en
    letra gigante detrás del motivo: «2–11» (edades), «36 km» saliendo detrás
    de los cerros como el sol, «ROCK / SHOX» apilado como el sello de la
    horquilla.
  - **Lenguaje de MTB, no de multitienda (2026-11-27).** La primera vuelta
    con capas (una esfera de Navidad crema con la bici, la horquilla sobre
    arena con letra derecha) le pareció «retail, como ropa o perfumes en
    Macy's»: «dale más estilo… nuestro local tiene un enfoque más a lo que es
    MTB». Es la misma queja del mosaico de la Leatt del 24-nov. Lo que da el
    tono de vitrina: crema y pasteles, letra derecha y fina, sombras suaves,
    adornos de temporada. Lo que da el de MTB, y ahora es de todo el carrusel:
    - títulos inclinados 8° (`skewX`), como una placa de carrera;
    - grano encima de todo, con una baldosa de ruido de 256 px en `overlay`;
    - curvas de nivel en vectores, un campo distinto por diapositiva y en su
      color fuerte;
    - bloques cortados en diagonal con una franja de carrera;
    - la huella del neumático bajo las ruedas;
    - fondos oscuros o de tierra con un solo color fuerte.
  - **Si la queja es del diseño, el motivo se queda (2026-11-27).** Propuse
    cambiar la bici de paseo por la MTB infantil y contestó: «esa que pusiste
    de niño está bien, lo que no está bien es el contexto y diseño que la
    rodea».
  - **Recorte automático: sirve para lo macizo, no para lo calado.**
    `scripts/dev/cut_out_product.swift` deja limpia la horquilla, el casco y
    el neumático, y con eso van sobre negro o sobre color. En una bici deja el
    blanco entre los rayos y en el cassette, manchas blancas en los calados:
    esas dos siguen enteras con `multiply` dentro de un paño claro. Una foto
    en `multiply` sobre fondo oscuro mancha con su sombra de estudio.
    **Corregido el 2026-12-11:** sobre un fondo oscuro el recorte lo hace
    GPT, también el de un producto (ver «La serie de historias «En stock»»,
    abajo). Lo de Vision queda para un fondo claro o una prueba rápida.
  - **Fotos de fondo como capas, generadas o de internet (2026-11-27).**
    Corrige «sólo fotos reales» de arriba, que queda para el producto. El
    dueño, sobre la versión con lenguaje de MTB: «no está tan mal. Intenta
    iterar ahora agregando imágenes… como background de capas, variando con
    distintos efectos de shading, bluring, tonos… pueden ser sacadas de
    internet o generadas con IA (puedes generar senderos MTB y cosas bien
    limpias con prompts precisos)… hay que darles más vida». Cómo quedó:
    - el producto sigue siendo la foto real; lo generado es sólo el fondo, sin
      gente ni bicis: sendero de bosque, pista de tierra, cielo de noche,
      sendero rocoso, tierra con huellas y luces de calle desenfocadas;
    - cada fondo entra distinto: teñido del color del bloque (gris más una
      capa de color en `multiply`), en blanco y negro y oscurecido, aclarado
      detrás del producto, o en `screen` sobre el color;
    - la bici en `multiply` aguanta un fondo fotográfico si es muy claro: la
      pista se pidió sobreexpuesta, con la tierra sólo en el quinto de abajo,
      y la bici queda parada en ella con su sombra de catálogo;
    - el prompt dice para qué lugar es la foto (qué parte queda vacía, a qué
      altura va el piso), «overcast, no sun rays» y «no people, no bikes, no
      text»; las seis salieron bien a la primera, a US$0,041 cada una;
    - mantenciones queda sin foto: un taller inventado se nota, y no todas las
      diapositivas llevan fondo de naturaleza.
  - **El oscuro no es negro por defecto (2026-11-27).** Con tres diapositivas
    negras seguidas: «está todo muy negro, abre un poco el uso de colores,
    incluso aunque sean otros colores oscuros, u otra forma de generar capas
    oscuras, otras más claras y generar contrastes elegantes. Si vas a ocupar
    colores claros, que sean elegantes y modernos». La causa: «fondos oscuros
    o de tierra» se resolvió con negro en todas, otro color por defecto como
    antes el azul y naranjo. Las siete se miran juntas en una hoja antes de
    publicar: si dos vecinas comparten fondo, una cambia. Los claros que
    sirven son hueso, bruma y niebla; crema y pastel son lo que se leyó como
    multitienda. Cada diapositiva tiene su oscuro con color, sacado de su
    tema, y un claro que lo contrasta:
    - niños: verde bosque con bruma y tierra clara;
    - Lo Vásquez: ciruela y vino que aclaran a ámbar donde amanece;
    - horquillas: petróleo con rojo y hueso;
    - mantenciones: grafito, con la carta de precios sobre un paño hueso y
      los precios marcados en amarillo;
    - cassette: gris niebla; Maxxis: café tierra; accesorios: violeta.
  - **Detalles sobre lo aprobado (2026-11-27).** Con las siete en color:
    «están todas buenas, solo vamos a modificar algunos detalles» `[Dueño]`.
    - **Sin «mantenciones» en las publicaciones.** «No ocupes la palabra
      mantenciones, porque creo que formalmente no existe, y mantenimiento no
      me gusta… puede ser servicios». La diapositiva del taller se titula
      «Servicios» y sus planes son Básico, Semi y Full. El diccionario de la
      RAE sí la trae, como coloquial y poco usada (consultado el 2026-11-27),
      y en el taller es la palabra corriente: 37 pedidos la usan, contra 1
      de «mantenimiento» y 0 de «servicio» `[Prod 2026-11-27]`. `/servicios`
      la lleva en los nombres de los servicios, en la categoría y en el
      texto de Google. El sitio no se tocó: lo decide el dueño
      ([pendientes](estado-y-pendientes.md#depende-del-dueño)).
    - **El cassette va sin precio.** «En el cassette, no publiques el
      precio». Era una cifra calculada (neto de MKR con IVA y margen) de un
      producto que todavía no está publicado. El botón quedó en «Comprar»,
      sin cifra.
    - **Un mecánico de fondo en la del taller, generado.** «En el background
      de la izquierda pon una imagen de un mecánico de bicis trabajando en un
      stand o algo así». Corrige «mantenciones queda sin foto». Va en blanco
      y negro con tono pizarra, nítido donde está el mecánico, y con una
      copia desenfocada y oscurecida debajo del texto. El título no toca la
      cara.
      - Primero se puso una foto real de un banco libre (Unsplash), creyendo
        que una persona generada se notaría. El diseño le gustó, la persona
        no: «genera la imagen con IA, usa el API de GPT… ¿por qué no me gustó
        tanto esa? De una persona random que no conocemos… genera una persona
        que se ve bastante latina, bastante como de Chile, y haz que tenga un
        gorro puesto, un jockey» `[Dueño]`. **Una persona en una publicación
        se genera, con pinta de acá; no se saca de un banco de fotos.**
      - Ese primer mecánico generado iba de perfil, cerca y nítido:
        «hiciste que fuera demasiado protagonista dentro de la imagen y muy
        clara… se ve como un weón que nadie conoce ahí, de forma muy clara y
        muy directa». Lo que pide: «un fondo que se note un poco que está el
        taller y hay alguien por ahí trabajando», la persona sin mirar de
        frente («de otros perfiles, a veces hasta de espalda») y el taller
        más a la vista: «el stand mismo con la bici, el pegboard… una imagen
        muy limpia», sin exagerar `[Dueño]`.
      - La segunda vuelta lo apagó oscureciendo y escondiéndolo a medias
        detrás del paño de precios: «lo tapaste mucho… muestra harto más al
        mecánico». Lo que quería era el tratamiento de la versión con foto
        de banco: «más allá de oscurecerlo tanto a la izquierda, le diste un
        efecto blur más brusco a la izquierda… que fueras de un blur agresivo
        a un blur un poco más suave… que se note bien a través del blur que
        es una persona trabajando… un blur escalonado» `[Dueño]`. **Una
        persona de fondo se apaga con desenfoque, no tapándola ni
        oscureciéndola.**
      - Cómo quedó: escena amplia y ordenada (banco, pegboard con pocas
        herramientas, la bici colgada en el stand, piso de cemento), el
        mecánico entero y de espalda, en blanco y negro con tono pizarra. El
        desenfoque son tres copias de la misma imagen, con 13, 7 y 3 px,
        enmascaradas de izquierda a derecha: fuerte bajo el texto, suave
        donde está el mecánico. Con 1,5 px sobre él pidió más: «hace el
        blur un poco más agresivo en la parte del mecánico» `[Dueño]`.
      - Lo que sirvió en los prompts: decir el encuadre del espacio donde va
        (cuadrado para un paño casi cuadrado) y qué ocupa cada parte, qué
        queda tranquilo para el texto, que la persona «is not the subject of
        the photo», jockey sin logo, pocas herramientas en filas ordenadas,
        y «clean, simple and real: nothing staged, no clutter». La escena
        amplia salió bien a la primera.

| Publicación | Recurso y estructura | Parte de | Qué dijo el dueño |
|---|---|---|---|
| RockShox Lyrik, original | Foto de acción; texto en una franja de sombra abajo | Fox | «también me gustó» |
| Smith Forefront 2 | Producto solo en estudio, fondo claro, líneas técnicas; texto a la izquierda | POC | «una dirección mucho mejor» |
| RockShox Lyrik, alternativa | Número gigante en contorno detrás del producto, fondo oscuro | RockShox | sin comentario |
| Leatt 3DF 5.0, mosaico | Cuatro bloques de color ortogonales, macro de textura, serif cursiva | Apple | «parece publicidad de ropa o perfumes» |
| Leatt 3DF 5.0, en diagonal | Tres paneles cortados en diagonal: foto de acción a un tono, producto sobre naranja, texto sobre carbón con curvas de nivel | YT Industries | «muchísimo mejor» |
| Cámaras en general | Bodegón sobre la tierra de un sendero, sin persona, cada cámara con su caja al lado; texto centrado arriba en letra de rótulo de taller; texto de tienda y sin medidas | Tubolito | «me gustó mucho», y pidió las cajas: las marcas no muestran cámaras sueltas |
| Mantenciones del taller | Pared de herramientas teñida de azul, sin personas; tres columnas con los precios de /servicios | Park Tool | sin comentario; la serif de bloque se cambió por una industrial condensada |
| Cassette SRAM XS-1270 | Pieza gigante cortada por el borde, una línea del piñón de 10 al de 52, letra cuadrada | SRAM | sin comentario |
| Neumáticos, dibujos en diagonal | Tres bandas de dibujo vistas desde arriba | Schwalbe | «weird as fuck, look for better references» |
| Neumáticos, de pie en fila | Tres neumáticos de frente sobre oscuro, título gigante detrás | Maxxis (línea de producto) | «no me gustó tampoco»; pidió Maxxis con un rider |
| Neumáticos Maxxis, foto tranquila | Ciclista en polera en una curva, el neumático en primer plano, texto chico | Maxxis (fotos de carrera) | «no me gustaron. Ninguna» |
| Neumáticos Maxxis, en barrido | Foto de carrera en barrido, la bici llena el cuadro; «Maxxis» en su logotipo | Vittoria y Maxxis | sin respuesta al 2026-11-25 |
| Accesorios, en fila | Cuatro productos en fila vistos desde arriba, precios en cinta | Schwalbe y Knog | letra «super infantil»; «mucho eso de poner un producto al lado de otro» |
| Accesorios, agrupados | Un grupo en tres cuartos sobre el asfalto, lista de precios al lado | Lezyne | «no me gustaron. Ninguna» |
| Accesorios, en uso | Bici de ciudad amarrada en la calle con los cuatro productos puestos; cada precio unido a su producto por una línea | Kryptonite, Knog y Topeak | «el marco de la bicicleta se funde con la estructura del bike lock» |
| Mantenciones, en Claude Design | Carta de precios: los tres planes de /servicios en filas, curvas de nivel en vectores sobre grafito | Pirelli (un sistema para todo el carrusel) | «not too bad»; pidió color por contexto |
| Cassette XS-1270, en Claude Design | Foto de MKR entera sobre gris claro; el modelo como titular | Shimano y SRAM | «not too bad»; pidió color por contexto |
| Neumáticos Maxxis, en Claude Design | Foto del Assegai entera sobre claro; texto en un bloque tierra con corte en diagonal | Pirelli y YT Industries | «not too bad»; pidió color por contexto |
| Accesorios, en Claude Design | Tres productos con stock juntos sobre claro; texto en un bloque violeta | ABUS | «not too bad»; pidió color por contexto |
| Bicis de niño, en fila por edad | Cuatro bicis a la misma escala sobre un piso rojo; edades en números gigantes en escalera | woom | «la peor por lejos, del peor gusto que he visto en mi vida» |
| Lo Vásquez, perfil relleno | Perfil de la ruta relleno en verde de letrero; cifras, cinco etiquetas y kilómetros | Tour de France | «horribles… demasiado IA» (las tres) |
| Lyrik, en diagonal | Horquilla girada dentro de una banda clara en diagonal sobre negro; foto borrosa | DT Swiss | «horribles… demasiado IA» (las tres) |
| Bicicletas para niños, una bici | Freestyle 7 roja entera y grande sobre verde salvia; pie con modelo, edad y precio | woom | «buena dirección… en la base», pero corto en color y capas (las tres) |
| En bici a Lo Vásquez, una línea | Título y el perfil real de la guía en una línea, con cuatro etiquetas, sobre asfalto | Tour de France | ídem |
| Horquillas RockShox, de pie | Lyrik Ultimate entera y de pie sobre arena; texto de la categoría | RockShox | ídem |
| Bicicletas para niños, esfera de Navidad | La bici dentro de una esfera crema colgada, con dos esferas chicas, sobre verde | sin referencia | «retail, como ropa o perfumes en Macy's»; la bici «está bien» |
| Horquillas RockShox, nombre apilado sobre arena | «ROCK» rojo y «SHOX» negro detrás de la horquilla, letra derecha | Fox | ídem: le falta estilo de MTB |
| Bicicletas para niños, MTB | Bloque verde bosque en diagonal con franja roja; polvo con curvas de nivel, huella bajo las ruedas y «2–11» gigante detrás | Fox | «no está tan mal… me gustaron en general», pero «hay que darles más vida» con imágenes (las siete) |
| En bici a Lo Vásquez, MTB | «36 km» en ámbar saliendo detrás de los cerros, que son el perfil real con sus curvas de nivel | Fox | ídem |
| Horquillas RockShox, MTB | Negro con curvas de nivel rojas; «ROCK» rojo detrás de las barras negras y «SHOX» hueso detrás de las botellas rojas | Fox | ídem |
| Las siete, con fotos de fondo | Niños sobre una pista de tierra y bosque en el bloque; Lo Vásquez con cielo estrellado; horquillas sobre un sendero rocoso en blanco y negro; Maxxis con tierra y huellas; accesorios con luces desenfocadas; cassette con sus dientes gigantes; mantenciones sin foto | Fox | «vas cada vez mejor», pero «está todo muy negro» |
| Las siete, con su oscuro de color | Lo Vásquez en ciruela, vino y ámbar; horquillas en petróleo; mantenciones con los precios sobre un paño hueso; Maxxis en café tierra | sin referencia | «están todas buenas, solo vamos a modificar algunos detalles» |
| Servicios del taller, con mecánico | Foto real de un mecánico trabajando en el stand, en tono pizarra y desenfocada bajo el texto; título «Servicios»; el cassette, sin precio | sin referencia | «el nuevo diseño te quedó bastante bien, me gustó»; la persona no: «una persona random que no conocemos» |
| Servicios del taller, mecánico generado | El mismo diseño con un mecánico generado con la API de GPT: pinta chilena, jockey, guantes, ajustando un freno, de perfil y nítido | la foto anterior | «demasiado protagonista… y muy clara» |
| Servicios del taller, taller apagado | Escena amplia generada: bici en el stand y pegboard; el mecánico de espalda, oscurecido y medio tapado por el paño | la portada actual del sitio (mecánico sin cara) | «lo tapaste mucho… muestra harto más al mecánico» |
| Servicios del taller, desenfoque escalonado | La misma escena en blanco y negro pizarra, el mecánico entero y de espalda; desenfoque fuerte bajo el texto y suave sobre él | la versión con foto de banco | sin respuesta al 2026-11-27 |

Sin usar todavía: el producto en abanico de colores, una mano que lo
presenta, el mismo producto repetido en grilla, recortes en blanco y negro
sobre bloques de color, las manos trabajando la pieza, letras en casillas y
una ilustración. Falta pasar el texto de tienda a la Leatt, la Lyrik y el
Smith, cuyas frases van dibujadas en la imagen: se hace al armarlas en HTML. Las
imágenes están en el tablero «Publicaciones de producto» del
[lienzo](https://claude.ai/artifact/Pw8w5mWFtp3wLbgJzR3KKa) `[Dueño 2026-11-24]`.

### Del lienzo al sitio (2026-11-27)

Las siete aprobadas se publicaron en la portada ese día, en el orden que dio
el dueño. Lo que le gustó de paso fue el contador de los bosquejos («4 / 7»
con barras): «me gustó mucho más que el que tenemos ahora… cambia esos
controles» `[Dueño 2026-11-27]`; quedó como estilo del carrusel en el editor.
Un marco aprobado no se sube como afiche: se vuelve capas del editor, así
([editor](editor-del-sitio.md)):

1. El marco se dibuja solo, en HTML plano, con las fuentes del sitio y sin
   encabezado ni contador, en el ancho de su composición (1.440 y 390).
2. Se mide cada texto, botón, enlace, foto de producto y acento, y cada uno
   pasa a ser una capa con esa posición. Un texto se parte por línea y por
   estilo; el título se mide derecho y la capa lo inclina. La letra de
   títulos del sitio es Oswald 400 con trazo, no una negrita: se mide así o
   los anchos no calzan.
3. Con todo eso oculto se captura el fondo, sin texto ni producto, y va como
   tres capas de imagen: el centro al doble de resolución y una sangría a
   cada lado, que es el mismo fondo reflejado y desenfocado hasta un color
   plano, para que una pantalla más ancha que el diseño no vea un borde. En
   la sangría no se reflejan los números ni las formas que se leen como
   objeto.
4. El producto es su foto real recortada con transparencia, en un tamaño
   para escritorio y otro para teléfono cuando el peso lo pide.
5. Se compara el resultado en la tienda con el marco aprobado, captura
   contra captura, en los dos anchos.

Cada diapositiva dice además de qué color va el contador sobre ella, porque
depende de lo que tiene debajo. Los guiones con que se hizo, tal como
corrieron, y lo que costó tiempo están en
`scripts/website/campaigns/inicio_carrusel_2026_11_tools/README.md`
`[Repo 2026-11-27]`.

### Una publicación para Instagram desde el lienzo (2026-11-28)

La portada casi no trae visitas a un banner (unas 6 personas de Chile en dos
días, [medición](medicion.md#las-diapositivas-como-promociones-2026-11-28)),
así que la guía de Lo Vásquez se empuja por Instagram. El dueño pidió
«prepárame la publicación de lo vásquez para instagram» `[Dueño 2026-11-28]`.
Quedó en el tablero «Instagram: En bici a Lo Vásquez» del mismo lienzo
(versión 88), sin su veredicto todavía y sin publicar:

- **Formatos:** cuatro imágenes para deslizar de 1080 × 1350 (portada, la
  ruta, qué llevar, frenos al día) y una historia de 1080 × 1920. En la
  historia lo importante va entre los 270 px de arriba y los 340 de abajo,
  que tapa la aplicación; abajo queda oscuro para el adhesivo de enlace.
- **Mismo lenguaje del banner aprobado:** la noche vino, el amanecer ámbar,
  el cartel verde de la fecha y una cifra gigante que sale detrás de los
  cerros (36 km, 530 m, $4.000). Cada imagen, una sola cosa.
- **Los datos son los de la guía publicada:** el perfil se dibuja con el
  `profile` del bloque «Ruta» de la página, y los textos de la lista y del
  taller son los de sus bloques. El precio se leyó del catálogo ese día
  (Regulación de frenos, $4.000) `[Prod 2026-11-28]`.
- **Cómo se arma:** un guion genera el tablero y, con el mismo marcado, una
  página suelta por imagen; Chrome sin ventana la captura a 1× y ese PNG es
  el que se sube. Las fotos del lienzo (`/_blob/<id>`) se sirven desde la
  copia local que da `Artifact read` con el id.

Lo que costó una vuelta:

- **Las cifras de Oswald miden 0,79 de su tamaño de alto**, no 0,72: la
  primera versión tapaba la bajada del título. Dos cifras ocupan 0,87 de
  ancho; con eso se ubica la unidad («KM») sin probar a ojo.
- **El cielo estrellado trae un resplandor naranjo abajo a la derecha.** En
  el banner ancho cae detrás del amanecer; en un formato alto la máscara lo
  cortaba y quedaba una franja. La máscara ahora se apaga entre el 46 % y el
  88 % del alto de la foto.
- **Una etiqueta sobre la línea del cerro se monta con ella** cuando el cerro
  baja hacia ese punto («Santuario»): las etiquetas van dentro del cerro.

#### Con una foto del dueño de fondo (2026-11-29)

El dueño mandó su foto del santuario al amanecer, con la explanada llena de
bicis, para el fondo: «no utilices la imagen como plenamente esa, sino… como
el background de la capa más de abajo… con el tono ennegrecido… que se nota
un poquito nomás» `[Dueño 2026-11-29]`. Quedó como prueba **sólo en la
portada**, al lado de la original (versión 89 del lienzo), sin veredicto:

- **La foto entra recortada, sin su cielo**, encima de la noche, las
  estrellas y el amanecer del diseño, y debajo de la cifra, los cerros y el
  texto. Así la torre tapa las estrellas en vez de transparentarlas, y el
  título queda sobre el cielo limpio de siempre.
- **Toma el color de lo que tiene detrás** (`mix-blend-mode: luminosity`): la
  torre sale lavanda contra la noche y la gente, vino contra el amanecer, sin
  elegir un tinte a mano. La oscuridad se regula con `contrast()` bajo 1 y
  `brightness()`: un contraste sobre 1 en una imagen oscura manda las sombras
  a negro.
- **Un hueco alrededor del resplandor** (máscara radial) deja la cifra sobre
  la luz limpia; la gente aparece hacia los lados. La torre lleva la copia
  nítida y la gente una copia con 2,5 px de desenfoque; detrás de «KM» el muro
  baja al 60 %.
- Cuánto se nota, medido contra la portada sin foto: la torre 1,8 : 1 y la
  gente entre 1,1 y 1,4 : 1 (luminancia relativa). Con 7 px de desenfoque la
  gente era una mancha; con 2,5 se lee como gente.

Lo que costó tiempo:

- **El recorte de una foto lo hace GPT, no un umbral propio.** Saqué el cielo
  con reglas de color, en dos vueltas (el muro claro de la iglesia se
  confundía con el cielo y quedaban franjas celestes), y el dueño vio los
  borradores: «you fucking suck at striping background, ask gpt to do it»
  `[Dueño 2026-11-29]`. Es la segunda vez; la primera fue con los productos,
  el 2026-11-26. `images/edits` con `background=transparent` y
  `output_format=png` devolvió la torre, la cruz, las banderas y los árboles
  limpios y sin los cables, en 32 s y por unos US$0,06. Devuelve la foto
  redibujada, no sus pixeles: sirve para un fondo oscuro, no para mostrar un
  producto. **Corregido el 2026-12-11:** con la foto limpia del catálogo y un
  pedido que nombra cada letra impresa, el sillín y el manubrio salieron con
  sus letras y logos intactos, y el dueño pide así todo recorte sobre fondo
  oscuro. Igual se compara con la foto del catálogo al 100 %. **Y desde la
  tarde del mismo día** el producto ya no queda redibujado: la herramienta le
  devuelve los píxeles de la foto y de GPT deja sólo el borde (ver «GPT
  redibuja; la herramienta le devuelve la foto», en la serie «En stock»).
- **Pedirle un tamaño a medida colgó el pedido:** 1440×1920 no respondió en
  9 minutos, y no se sabe si se cobró. La foto se recortó a 2:3 y se pidió
  1024×1536, uno de los tamaños normales.
- **Lo opaco viene al 99 %** (252 o 253 de 255): se estira a 255 o lo de atrás
  se trasluce.
- **Un recurso nuevo se prueba en una pieza.** Partí preparándolo para las
  cinco y el dueño cortó: «hazlo ahora solamente en la principal… para
  hacerlo de prueba, no lo hagas en las 5 al tiro» `[Dueño 2026-11-29]`.
- **El generador del 28 se perdió**: quedó en la Papelera y se vació, así que
  hubo que rehacer el dibujador. Mientras la publicación no esté subida, las
  herramientas viven en `build/instagram-lo-vasquez/herramientas/` (git la
  ignora), con el tablero de antes y el de después.

**Segunda y tercera vuelta, el mismo día (versiones 90 y 91).** El dueño,
sobre la prueba: «ese número no llama mucho la atención, para la gente no
significa mucho»; de «Desde Viña del Mar, con 530 m de subida», «lo mismo…
datos técnicos que son como medio datos freak»; y de la foto, «lo único que
se ve es el santuario, pero casi ni se nota ninguna bicicleta, ningún
ciclista» `[Dueño 2026-11-29]`. Ofreció él mismo la salida: «hacer que ese sea
el CTA ahí al medio… un botón bonito, resaltado, así como con ese efecto de
amanecer». Como quedó (versión 91):

- **Sin cifras en la portada**: salieron el «36 km», los 530 m y el punto más
  alto. Va una frase para quien va («¿Vas este año? Ruta, qué llevar y bici
  lista.») y el botón con los colores del amanecer («Desliza y prepárate»),
  **centrado donde estaba la cifra**, sobre el resplandor. Las cifras siguen en
  la imagen de la ruta.
- **La foto, 120 px más arriba que en la primera prueba y nada más**: mismo
  tamaño, cerros en su lugar. Asoman ruedas a la izquierda y la gente a los
  dos lados del botón. La copia de la gente va apenas más clara
  (`brightness(.72)`) que la de la torre (`.63`).

**Lo que costó una vuelta entera (versión 90, rechazada):** leí «que se vean
más los ciclistas» como rehacer la portada alrededor de la foto. Achiqué la
foto para que cupiera la bici entera, bajé los cerros 90 px, puse el ciclista
al centro bien claro y corrí el botón a la izquierda para no taparlo. Tres
cambios que nadie pidió. Respuesta: «te fuiste al chancho… si era algo sutil,
era un poquito nomás… solo que antes se veía muy poco… siempre exageráis, te
vayas a los extremos… vuelve a subir los cerros… el botón tiene que reemplazar
lo que antes eran los números» `[Dueño 2026-11-29]`. «Un poco más» es un paso
desde donde estaba, con todo lo demás quieto; y lo que reemplaza a otra cosa
va en su mismo lugar.

También dijo «te estáis demorando mucho en todos los cambios»: un ajuste a una
pieza ya armada se dibuja, se mira una vez y se sube.

**Publicada el 2026-11-29, sólo la portada.** «Dejé Instagram abierto en
Chrome, así que lo vas a publicar. Y las otras imágenes no las vas a poner en
Instagram… haz que apunte hacia la guía» `[Dueño 2026-11-29]`. El botón pasó a
«Mira la guía en vinabike.cl» (versión 92 del lienzo), que es también el
enlace de la biografía de la cuenta, y la publicación quedó en
instagram.com/vina.bike/p/DgWBXfKgSKD/ con el texto preparado el 28. Cómo se
publica desde el Chrome del dueño: Crear › Publicación, el archivo se entrega
al campo oculto del diálogo, el recorte viene cuadrado y se cambia a 4:5, y
el texto se escribe por párrafos con Enter entre ellos. El compositor ofrece
una etiqueta «hecho con IA» para fotos realistas; quedó apagada, porque la
foto es del dueño y GPT sólo le sacó el cielo, y se le dijo. Las otras tres
imágenes van a la guía del sitio ([editor](editor-del-sitio.md#guías-del-taller-2026-10-09)).

**Era una historia, no una publicación (corrección del dueño, 2026-11-29).**
Al verla en el perfil: «la idea era que fuera una historia, no una
publicación, pero bueno, ya la publicaste, déjala nomás, pero para la próxima
van a seguir siendo sólo historias, sólo puntualmente te pediré que hagas
publicaciones» `[Dueño 2026-11-29]`. La publicación se queda. Desde ese día,
lo que se arma y se sube a Instagram es una **historia** (9:16, 1080 × 1920,
como la columna «Historia» del tablero); una publicación del feed sólo
cuando él la pide con esa palabra. «Lo vas a publicar» se leyó como
publicación del feed y costó una pieza subida donde no iba: ante un «súbelo a
Instagram» sin más, es historia, y si hay duda se pregunta antes de subir,
porque subir no tiene vuelta.

**La historia, publicada el mismo día desde Meta Business Suite.** «Ahora
modifica la que habías hecho para la historia, cambia el 36km por el botón, y
agrega los enlaces que sean necesarios al publicar» `[Dueño 2026-11-29]`. La
pieza (versión 93 del lienzo, 1080 × 1920): el botón de la portada publicada
donde iba el «36 km»; la frase de esa portada en vez de «con 530 m de
subida» y sin «Punto más alto 416 m», por lo mismo que en la portada (las
cifras técnicas no son el gancho); y sin la línea del pie, que le deja el
lugar al sticker de enlace, que es el enlace que un dedo sí puede abrir.

Cómo se sube una historia desde el computador `[IG 2026-11-29]`, observado:

- **Instagram en el computador no crea historias:** su menú Crear ofrece
  Publicación, Video en vivo y Anuncio. Se hace en Meta Business Suite
  (`business.facebook.com` › «Crear historia»), con la sesión de Facebook del
  dueño en su Chrome.
- «Compartir en» trae marcadas la página de Facebook y la cuenta de
  Instagram: se desmarca Facebook si la historia es sólo para Instagram.
- «Agregar foto/video» crea su campo de archivo al vuelo y abre el diálogo
  del sistema, que un agente no maneja. Antes de apretarlo se intercepta en
  la página el `click()` de los campos de archivo: el campo queda en el
  documento y se le entrega el archivo por su referencia.
- **El enlace de una historia de Instagram es un sticker,** no el botón
  «Agregar enlace» (ése es de Facebook): Editar › Más stickers › Enlace, con
  la dirección y un texto de hasta 25 letras. Uno por historia. Se arrastra
  en la vista previa; quedó sobre los cerros, bajo el botón dibujado.
- Los campos del sticker se enfocan por su referencia, no por coordenada:
  con el campo sin foco, el «?» de la dirección abrió la ayuda de atajos de
  Facebook, y el Escape que la cerró se llevó también el sticker.
- La dirección lleva sus etiquetas de campaña (`utm_source=instagram`,
  `utm_medium=social`, `utm_campaign=lo_vasquez_2026`,
  `utm_content=historia`) para contar en Analytics lo que llega de la
  historia. El enlace de la biografía ya trae las suyas, puestas por
  Instagram (`utm_content=link_in_bio`).
- Comprobado en `instagram.com/stories/vina.bike/`: el sticker «Ver la guía»
  ofrece «Visit link» hacia `/guias/en-bici-a-lo-vasquez`.

**El enlace de una historia no va suelto (2026-11-29).** Al ver esa historia:
«investiga un poco más el uso de enlaces en historias de insta y sus diseños y
formas de hacer que se vean bien. No vas a usar siempre ese link super plano
que usaste para la publicación de Lo Vásquez» `[Dueño 2026-11-29]`. La
pastilla blanca había quedado sola sobre los cerros, además de un botón
dibujado que no se podía tocar: dos llamados, y el que funcionaba era el feo.

**Un marco alrededor del sticker sigue siendo el sticker.** La primera
respuesta fue dibujar en la pieza un botón blanco más grande y meter la
pastilla adentro: su ícono y su letra quedaban como etiqueta del botón. Así
se publicó «Prepara tus regalos» (bicicletas para niños) desde el computador,
y el dueño: «pero broder, volviste a usar el mismo botón de enlace de mierda
que te dije que no ocuparas» `[Dueño 2026-11-29]`. Lo que él ve es la letra y
el ícono de Instagram; lo que tengan alrededor no los cambia. Costó una
historia publicada, borrada y vuelta a subir. «Que se vea bien» es que el
sticker **no se vea**.

**El botón es una imagen nuestra, puesta encima en la app del teléfono.** En
la app de Instagram se pone el sticker de enlace y, encima, el botón diseñado
como «sticker de foto». El de enlace queda tapado y sigue recibiendo el toque
`[IG 2026-11-29]`, observado: en la historia publicada, tocar el botón ofrece
«Visit Link» con la dirección puesta. El dueño enchufa su teléfono con
Instagram abierto y lo demás se hace por `adb`, sin publicar hasta su sí. El
paso a paso está en `docs/development/AGENT_MACOS_APP_CONTROL.md`, «Una
historia de Instagram con botón propio».

Medidas `[IG 2026-11-29]`, observadas en la app 457 con la pantalla a 1080 px
de ancho (1 px de pantalla es 1 px de la historia):

- **Dos imágenes:** la historia sin botón (`historia.html`, 1080 × 1920) y el
  botón (`boton.html`, 556 × 146). En la historia va sólo lo que asoma
  detrás: la placa roja, corrida 13 px a la derecha y 15 abajo.
- **El sticker de foto respeta la transparencia del PNG:** un botón con forma
  propia (inclinado, con sus esquinas) sale tal cual, sin caja alrededor. A
  una imagen opaca la app le redondea las esquinas con un radio del 9,33 % de
  su ancho (56 px a 600 de ancho), y así salió el botón blanco de «Prepara
  tus regalos», con la placa de la historia dibujada a ese radio. Entra a la
  mitad del ancho (540 px).
- **El sticker de enlace** «Ver bicicletas» mide 543 × 116. El botón lo tapa
  entero, esquinas incluidas: a 600 × 158 le sobran 30 px a cada lado y 21
  arriba y abajo. Su texto se escribe con sentido aunque no se vea: lo lee un
  lector de pantalla y define el ancho de la zona que se toca.
- **Un solo llamado:** lo que se toca es el único botón de la pieza. Si la
  historia ya traía uno dibujado, el sticker de foto es ese mismo botón,
  puesto exactamente encima.
- Zonas: nada que se toque o se lea en los 250 px de arriba ni bajo los
  1.580 px (la barra de respuesta); la imagen sí puede seguir hasta ~1.720.
- Los materiales de un slide del inicio (el bosque, la bici) salen del lienzo
  y del repositorio (`assets/images/campaigns/inicio-2026-11/`).

**Lo Vásquez, rehecha con su propio botón.** «Sí bro, rehazla, hazle un botón
ad hoc a esa historia» `[Dueño 2026-11-29]`. El botón de amanecer que la pieza
ya traía dibujado (el de la portada) pasó a ser el enlace: se dibujó solo, en
un PNG transparente (`boton.html`, 800 × 144), y se puso en la app encima del
dibujado, a su mismo tamaño; debajo, el sticker de enlace achicado al 80 %
para que cupiera entero. La anterior, con la pastilla blanca sobre los
cerros, se borró con su sí.

**Una historia publicada no se edita.** Para cambiarle el botón hay que
subirla de nuevo y borrar la anterior; la nueva parte de cero en vistas.
Después de las dos rehechas, el dueño: «¿por qué rehiciste ambas y borraste
las antiguas? ¿no se podía simplemente editar las originales?»
`[Dueño 2026-11-29]`. No se puede, y había que decírselo antes de proponer
rehacerlas, no después. Antes de borrar se leen los números de la historia
(«Activity» › «Stories Insights»), porque se van con ella: la de Lo Vásquez
anterior llevaba 98 personas, 129 vistas y 7 toques al enlace en cinco horas.

**Desde el computador (Meta Business Suite)** `[IG 2026-11-29]`, observado en
el editor sin publicar:

- El sticker de enlace es una pastilla blanca con letra con serifa, sin otros
  estilos. Acepta como texto caracteres en blanco (U+2800): queda la pastilla
  sola con su ícono.
- «Texto» ofrece ocho fuentes (Helvetica, Roboto, AvenyT, Cosmopolitan,
  Courier, Montserrat, Chalkboard, Arapey) y deja el texto por encima del
  sticker en la vista previa. No se publicó nada así: falta ver si la
  historia publicada respeta ese orden.
- «Más stickers» tiene el de enlace y emojis; una imagen propia encima no se
  puede. «Agregar enlace» es de Facebook.
- El editor ignora casi todo un arrastre hecho por la herramienta. Funciona
  mandarle a la página los eventos de puntero con pausas: presionar, esperar
  ~180 ms, mover en 24 pasos de 24 ms, soltar. La posición se lee del
  `margin-left` y `margin-top` del sticker.

Sirve para una historia sin enlace. Con enlace, va por el teléfono.

### La serie de historias «En stock» (2026-12-11)

El dueño pidió historias «que sigan una línea parecida» a las de Sherpa Life:
«solo toma las ideas generales, obviamente no hagas lo mismo»
`[Dueño 2026-12-11]`. Busca una serie que se reconozca de una historia a la
siguiente, no piezas sueltas. Qué hace Sherpa y qué se tomó está en
[referentes](../fuentes/referentes.md#historias-de-producto-en-serie-2026-12-11).
El tablero «Instagram: serie En stock» del
[lienzo](https://claude.ai/artifact/Pw8w5mWFtp3wLbgJzR3KKa) (versión 110) arma
tres historias de 1080 × 1920 con una misma plantilla. Sin veredicto sobre
la serie al cierre del día; sí sobre los recortes (abajo).

- **Lo fijo.** Arriba, el nombre de la serie, «EN STOCK», en Oswald inclinado
  8°, con el logo a la derecha. Al centro, el producto real grande. Abajo, la
  marca en mayúsculas espaciadas, el nombre en dos líneas y la placa del
  precio. Las medidas y lugares no cambian de una a otra.
- **La placa del precio es el único bloque de color fuerte, y es el botón.**
  En el teléfono va como sticker de foto encima del sticker de enlace a la
  ficha, como en «El enlace de una historia no va suelto», arriba.
- **Las capas, con el lenguaje del carrusel aprobado:**
  - el fondo, con el oscuro o el claro de la pieza;
  - la marca en letra gigante detrás del producto (la idea de Fox);
  - un corte en diagonal con franja de carrera bajo el producto;
  - curvas de nivel propias, un campo por pieza;
  - grano.
- **Lo que cambia es la foto y el color, sacado de cada producto:**
  - el cassette Shimano, en niebla con el azul de Shimano, como el rojo
    SRAM del XS-1270;
  - el sillín Revival, en musgo con el lima de su propio estampado;
  - el manubrio de carbono Toseek, en petróleo con hueso.
- **Los productos:** visibles en la tienda, con stock propio y foto de
  1000 px o más. Se listan con `get_public_products(<tenant>, null, null,
  null, null, 'product', true, null, 2000, 0)`, que deja fuera lo a pedido.
  `catalog_web_items_v1` responde `catalog_tenant_forbidden` desde
  `scripts/db/query.sh`, porque pide un lector con sesión.
- **La foto es el límite** `[Prod 2026-12-11]`. De 264 productos con stock,
  55 tienen foto de 1000 px o más por el lado largo, y de esos unos 15 sirven
  para una historia. El resto de las fotos son capturas de 200 a 600 px, que
  en grande se ven borrosas. Para que la serie dure hacen falta fotos mejores
  de lo que se vende.
- **Sobre fondo oscuro, el producto lo recorta GPT** `[Dueño 2026-12-11]`.
  La primera versión llevaba el sillín y el manubrio recortados con Vision
  (`scripts/dev/cut_out_product.swift`). El dueño: «tu eres una mierda
  recortando imágenes, te dije que para eso usaras el API de GPT, por lo menos
  cuando uses fondos más oscuros; si son fondos más claros, está bien que lo
  hagas tú». La causa (lectura mía): el borde de Vision guarda un filo claro
  del fondo blanco de estudio, que no se ve sobre un claro y sí sobre un
  oscuro. Rehechos con `images/edits` (`background=transparent`), nombrando
  en el pedido cada letra impresa: salieron con sus letras, logos y marcas de
  los rieles intactos, sin filo, y el fondo se ve por el canal del sillín.
  Unos 30 s y US$0,065 cada uno. Respuesta: «muchísimo mejor». Desde ese día
  lo hace `scripts/dev/gpt_cut_out.mjs` (lee la llave del llavero, sube el alfa
  de 252–253 a 255 y recorta el margen); el cassette, sobre claro, sigue entero
  con `multiply`.
- **Segunda vuelta, con lo que eligió el dueño** `[Dueño 2026-12-11]`: «de
  los productos que nosotros tenemos en stock… utilices el Shimano MT200, y
  ese nomás por el momento… que utilices las T-Wake» (las tee Wake: «tee» es
  la potencia), y «el resto van a ser productos traídos por la API» de MKR,
  «muy buscados en general por riders»; para Navidad, las bicicletas para
  niños. Quedaron tres tableros (versión 114): «En stock» con el MT200 y la
  tee Wake morada (con sus colores en stock), «Lo más buscado» con la
  rodillera Leatt 3DF 5.0 y el medidor Topeak SmartGauge D2, y «Navidad» con
  las tres Royal Baby que MKR tiene (Freestyle 7, Stargirl y Crown MTB JR),
  con la edad gigante detrás como en el slide de niños.
  - Lo que se vende a pedido no se llama «En stock»: la serie es otra («Lo más
    buscado») y bajo el nombre va «Despacho en 3 a 5 días hábiles», la frase
    de la tienda, nunca «a pedido».
  - «Muy buscados» salió de lo que más vende Tienda Ride ese día, no de
    Trends ([referentes](../fuentes/referentes.md#lo-más-vendido-en-tienda-ride-2026-12-11)).
  - El logo bajó junto a la placa del precio: arriba Instagram ya muestra la
    cuenta, y «LO MÁS BUSCADO» chocaba con el logo.
  - Las fotos de MKR vienen mejores en su lista (`supplier_catalog_feed_items.photo_urls`)
    que en la ficha: 1.500 px contra 368 del medidor Topeak. Su servidor
    rechaza la descarga sin un `User-Agent` de navegador.
- **Un producto que se ve raro va con la foto oficial de la marca**
  `[Dueño 2026-12-11]`: «el freno shimano se ve rarísimo weon, busca alguna
  foto en internet de ese freno, alguna oficial y recortalo con gpt api». La
  foto del catálogo mostraba el freno armado, con la manguera enrollada, los
  tornillos sueltos y el caliper chico a un lado. Se usaron las fotos de
  estudio de las páginas de producto de Shimano (palanca BL-MT200 de 3360 px y
  caliper BR-MT200 de 2694 px), cortadas a las proporciones de la API (3:2 y
  1:1) y recortadas con GPT, unos US$0,06 cada una. En la historia van las
  dos piezas: el caliper arriba, con su manguera saliendo por el borde, y la
  palanca grande abajo, pisando la franja (versión 116).
- **GPT redibuja; la herramienta le devuelve la foto** (2026-12-11). La
  palanca volvió con el «SHIMANO» en relieve del capuchón convertido en
  «SHIMANG» y el cuerpo mate moteado; el contorno, en cambio, venía limpio.
  Desde entonces `gpt_cut_out.mjs` busca el corrimiento y la escala con que
  la foto calza sobre lo redibujado (±6 px, ±1,5 %) y, a más de 2 px del
  borde del recorte y del producto de la foto, pone los píxeles de la foto,
  con 3 px de transición: de GPT queda sólo el borde, sin filo. En las dos
  piezas calzó sin corrimiento (la diferencia varía 11 y 14 de 255), y un
  par equivocado se rechaza solo (101). La foto se manda rellena de blanco
  a las proporciones de la API, para que los dos marcos coincidan, y
  `--restore` lo aplica a un recorte hecho antes sin pagar otro.
- **Mazas SRAM Boost, dos historias que son pareja** (2026-12-14, versión
  120, sin veredicto). El dueño pidió promocionar las mazas «que más sean
  buscadas por los clientes», no las más caras: la 716 delantera y la 746
  trasera, en la línea «Lo más buscado».
  - **Lo que decide la compra va en grande, detrás del producto:** la medida
    (15×110, 12×148), como la edad en las bicicletas de niño. Bajo «LO MÁS
    BUSCADO» se lee de corrido «lo más buscado, 15×110», y eso es lo cierto:
    se vende más la medida, no ese modelo. El producto tapa la cifra sólo en
    el borde, para que se lea entera.
  - Un producto negro va sobre un claro o medio: aluminio arriba y, abajo, un
    vino oscuro en vez de negro, con el rojo de SRAM en la franja y la placa.
  - Con «núcleo XD» en la segunda línea del nombre, la tilde de la Ú tocaba la
    línea de arriba aun con interlineado 1,05: quedó «746 Boost XD».
  - Una historia con varios productos no enlaza a la categoría, que muestra
    todo lo demás: va a una búsqueda que muestre sólo ésos
    (`/productos?q=sram%20boost`). Esa mañana «Mazas» además abría con 11 ejes
    y dejaba las SRAM en la página 2; quedó arreglado ese día
    ([catálogo](catalogo-y-fichas.md)).
  - SRAM no tiene ficha de esos modelos con fotos más grandes que las de
    1.000 px; a 732 y 960 px en la historia alcanzan.
- **Cómo se arma:** con el mismo marcado, un guion arma el tablero y cada
  historia suelta en tres formas: completa, sin la placa (la que se sube) y
  la placa sola, transparente (el sticker de foto). Las curvas de nivel salen
  de otro guion sin numpy: colinas gaussianas, marching squares,
  Douglas-Peucker y Chaikin, a unos 20–27 KB por pieza. Los dos viven en
  `build/instagram-historias-2026-12/herramientas/`, que git ignora.

## Trampas

- Un color o una fuente escrita en el código del sitio: rompe el multi-empresa y
  la paridad con el editor.
- `header_nav_links` (con URL `/tienda/...`) es una clave vieja que el código ya
  no lee; los menús son de `website_navigation`.
- Contraste: el texto sobre el primario navy tiene que ser claro; el editor usa
  `public_header_contrast.dart` para el encabezado.
- **Una clase de la tienda HTML es global**: cada página carga
  `storefront_css.dart`, así que una palabra corta ya tomada (`.sheet`,
  `.cart`, `.foot`, `.order`) le pega su regla a otra parte. Pasó cuatro veces,
  cada una costó una vuelta; la última, `.stock.order`, escondía «A pedido» en
  el teléfono (la fila «Ordenar por» es `.order` y se esconde ahí). Una clase
  nueva lleva el nombre de su dueño (`pt-`, `cart-page`, `on-order`,
  `srch-order`), y la prueba «no class is both a global rule and another
  part's modifier» (`services/storefront_html/test/storefront_handler_test.dart`)
  falla si una clase con regla propia aparece como modificador de otra
  (2026-11-03; encontró además `.pt-steps.sheet`, ahora `.pt-in-sheet`).
- Un lienzo de Claude Design se mira antes de entregarlo.
  `scripts/dev/design_board_shot.cjs` lo dibuja en local, con props, `--blob
  id=archivo` y `--mobile`. Lo que se revisa es la copia local, no el lienzo. El
  2026-11-01 no lo encontré, porque ninguna página lo nombraba, y armé otro
  igual.
- **El lienzo envuelve cada valor interpolado en `<span class="sc-interp">`
  (2026-11-20).** Una regla de la hoja real sobre un `span` descendiente le
  cae también a ese texto. Con `.stock span`, el punto verde de 6 px, la línea
  «Despacho en 3 a 5 días hábiles» salió en el teléfono del dueño una palabra
  por renglón y encima del resto. La herramienta de dibujo no envolvía los
  valores y no lo mostró; desde ese día los envuelve igual que el lienzo. En un
  tablero, el texto interpolado va en elementos con clase propia, y ninguna
  regla nueva apunta a un `span` suelto.
- **Una ficha «de marca grande» tiene un orden (2026-11-20).** El dueño pidió
  tomar como referencia páginas de bicicletas de prestigio internacional. La
  de Leatt y la de Specialized coinciden en el orden:
  1. marca, nombre y precio;
  2. el color como fotos chicas y la talla como botones, con las que faltan
     tachadas y la guía de tallas al lado;
  3. un solo recuadro de entrega y un botón fuerte;
  4. las garantías y los detalles plegados.

  Así quedó el tablero «Ficha con tallas y colores» del lienzo «Vinabike.cl
  con vida». La primera versión, la ficha de hoy con botones agregados, al
  dueño le pareció «un poco desordenada». La segunda: «muchísimo mejor… ahora
  casi no se nota que es IA». La diferencia fue ordenar sin borrar: lo secundario
  bajó de peso en vez de desaparecer. Sin quedar minimalista ni perder vida.
- En titulares condensados en mayúscula con interlineado bajo 0,95, el acento
  de Á, É, Í, Ó y Ú choca con la línea de arriba: en «PINCHAZOS / CÁMARA» la C
  pareció una Ç. La tilde de la Ñ se corta si el bloque tiene `overflow:hidden`.

## En el código y la base

- Tema: `public_store_theme.dart`, `public_store_surface_theme.dart`,
  `WebsiteResolvedTheme` / `WebsiteThemeBuilder` en el editor, fuentes en
  `website_font_registry.dart`.
- Claves: `theme_*`, `header_*`, `logo_url` en `website_settings`;
  `tenants.logo_url`.
- Recortes de producto para una pieza de Instagram o del carrusel: sobre un
  fondo oscuro, `scripts/dev/gpt_cut_out.mjs` (API de imágenes de OpenAI:
  el borde es de GPT y adentro van los píxeles de la foto);
  sobre uno claro, la foto entera con `multiply` o
  `scripts/dev/cut_out_product.swift` (Vision).
- Íconos: `web/favicon.png` (16 px) y `web/icons/Icon-192.png` (el «VB» con la
  llave), que Hosting sirve en la raíz. `web/index.html` los declara para la
  tienda Flutter y, desde el 2026-10-24, `sitePage` (`site_layout.dart`,
  `storeIconPath`) para cada página del servidor HTML; `/favicon.ico` responde
  301 al de 192 px. Antes las páginas HTML no declaraban ninguno y
  `/favicon.ico` daba 404 desde la migración: la pestaña salía sin marca y
  Google no tenía ícono para el resultado `[Prod 2026-10-24]`.
- Ícono de la pestaña: `web/favicon-32.png`, `-48` y `-64` (2026-11-13),
  sacados del maestro de 512 px con un recorte centrado en el lienzo (el
  logo ocupa el 82 % del ancho). El maestro trae el logo un poco arriba del
  centro, porque la llave pesa menos que las letras: la primera versión lo
  recentró por su caja y el dueño lo vio caído («no se ve centrado como
  antes»); un ícono se acerca, no se recompone.
  Chrome puntúa cada ícono declarado contra 16 y 32 px y descarga uno solo:
  con sólo el de 16 y el de 192 ganaba el de 16 por calce exacto (el de 192
  pierde por demasiado grande frente a 16) y una pantalla Retina lo mostraba
  estirado al doble, pixelado `[Dueño 2026-11-13]`. Con el de 32 declarado
  gana ése. Los declaran `web/index.html` y, para cada página del servidor
  HTML, `sitePage` (`site_layout.dart`), antes del de 16 `[Repo]`.
