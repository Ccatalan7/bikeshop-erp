# Registro del wiki de compatibilidad

Una línea por operación, la más nueva arriba: `fecha — operación — qué cambió`.
Operaciones: **ingesta**, **consulta archivada**, **revisión** (lint), **corrección**.

- 2027-01-01 — corrección — Revisamos las uniones de ruedas, transmisión, frenos, dirección y puestos de contacto y actualizamos el [mapa de campos](paginas/modelo-vinabike.md) con las 107 fichas.
- 2027-01-01 — corrección — [motor](paginas/pedalier.md): los conos cuadrados son tres (JIS, ISO y
  JIS de perfil bajo) y tienen el mismo ángulo; lo que cambia es la punta. Decía que ISO tenía otro
  ángulo. Con la página de Sheldon Brown abierta ese día.
- 2027-01-01 — ingesta — [modelo de Vinabike](paginas/modelo-vinabike.md): la ficha de la bici se llena
  sola con sus piezas, sus servicios, su aro y su modelo de fábrica.
- 2026-12-31 — corrección — [ruedas y neumáticos](paginas/ruedas-y-neumaticos.md): el 547 es de un
  24 × 1⅜ antiguo, no de un 26 × 1⅜, y entra el 540 (24 × 1⅜, sillas de ruedas), con Park Tool y
  Sheldon Brown abiertos ese día para la guía de medidas de la tienda.
- 2026-12-22 — corrección — [cadenas](paginas/cadenas.md): entre dos que sirven se ofrece primero la
  hecha para esos piñones; la HV408 es la económica de KMC.
- 2026-12-22 — corrección — [cadenas](paginas/cadenas.md) y [cámaras](paginas/camaras-y-valvulas.md):
  la cadena se ofrece por los piñones de la bici al resolver el diagnóstico; la cámara sigue por
  nombre, y qué ancho lleva cada aro en lo que ha puesto el taller.
- 2026-12-22 — ingesta — [cadenas](paginas/cadenas.md): qué pasa con una un paso más angosta, más
  ancha o de 1/8, con «6-speed … 11-speed?» y el glosario de Sheldon Brown, y lo que midió el motor nuevo.
- 2026-12-22 — ingesta — [cámaras y válvulas](paginas/camaras-y-valvulas.md): cuánto se estira una
  cámara, con «Inner Tubes» de Sheldon Brown, y lo que midió el motor nuevo con 95 cámaras puestas.
- 2026-12-22 — corrección — [modelo de Vinabike](paginas/modelo-vinabike.md): la memoria de la bici
  se calcula al leer, con la familia técnica de cada repuesto; lo que leyó la foto se confirma o se
  cambia a mano; y el motor nuevo parte por cámaras, con diez casos en el Master Schema §6.7.
- 2026-12-20 — ingesta — [modelo de Vinabike](paginas/modelo-vinabike.md) distingue las citas de la variante, la marca y el calce con lo que se repone.
- 2026-12-20 — ingesta — [modelo de Vinabike](paginas/modelo-vinabike.md) explica cómo Compras resume medidas compartidas y datos sin confirmar.
- 2026-12-15 — ingesta — [modelo de Vinabike](paginas/modelo-vinabike.md): la estatura
  recomendada y el reach de una talla viven en la ficha de cada variante y arman la guía de la
  tienda; el motor no las juzga, porque elegir talla no es que una parte calce.
- 2026-12-14 — consulta archivada — [cadenas](paginas/cadenas.md): la KMC HV408 en 6, 7 y 8
  piñones; la experiencia del taller y sus trabajos mandan sobre el aviso de una tienda.
- 2026-12-14 — ingesta — [mazas, ejes y espaciado](paginas/mazas-ejes-y-espaciado.md) y [K53]: la
  hoja de armado de SRAM (716 y 746, común y Boost) y las medidas de la e*thirteen Race, al publicar
  las mazas que el dueño pidió para la tienda. Trampa: el mismo nombre con otro ancho lleva otro
  largo de rayo, y el peso de la descripción era de otra variante.
- 2026-12-09 — corrección — [modelo de Vinabike](paginas/modelo-vinabike.md): un trabajo
  borrado deja de figurar en la memoria de la bici (intervenciones, parte instalada, estado de
  cada sistema; `20261209093000`); la ficha técnica que ya tomó lo instalado no cambia.
- 2026-11-16 — corrección — [palabras del taller](paginas/palabras-del-taller.md): «forro» pasó
  a neumático en el buscador; las velocidades de la bici (21 = 3 × 7) piden las del piñón;
  «V-brake» es un tipo de freno; una frase manda sobre sus palabras («gomas de freno» son
  patines); caramayola, velocímetro, aceite y repuestos son las palabras con que se busca en
  Google, y los verbos de los servicios medidos en los 628 pedidos del taller.
- 2026-11-16 — consulta archivada — [palabras del taller](paginas/palabras-del-taller.md):
  quien busca en Google dice «forro» por neumático («forro bicicleta aro 26», 15 apariciones en
  4 semanas), aunque los pedidos del taller no lo usan nunca. En la tienda, «forro» trae 11 fundas
  y ningún neumático: el vocabulario compartido lo tiene en funda.
- 2026-10-23 — corrección — [ruedas y neumáticos](paginas/ruedas-y-neumaticos.md):
  la tienda pública ofrece las cámaras que calzan con un neumático (mismo BSD,
  ancho dentro del rango de la cámara) y los neumáticos de una cámara.
- 2026-10-02 — corrección — la prueba de contrato encontró lo que el wiki no
  nombraba: 6 campos de la bici que el motor lee (`drivetrainPlatform`,
  `drivetrainPlatformFamily`, `shiftActuationFamily`, `largestCogTeeth`,
  `rearLargestCogTeeth`, `chainWidthFamily`) y 2 familias (fondo de llanta y kit
  de transmisión). Agregados al mapa, cadenas, cambios y ruedas. Nacen el hook
  `compat_wiki_router.py` y la prueba `compatibility_wiki_contract_test.dart`.
- 2026-10-02 — consulta archivada — probando el wiki con bicis reales: la bici
  guarda en `drivetrainSpeeds` las marchas totales (21 en 3×7) y el motor saca los
  piñones de `drivetrainConfig`; y `shimano_hg` no distingue el núcleo de 7 del de
  8-10 (un cassette de 7 queda *con condiciones*). Anotado en cadenas, cambios,
  núcleos y el mapa.
- 2026-10-02 — creación — el dueño pidió el wiki con Sheldon Brown y Park Tool
  como fuentes principales y una investigación a fondo de Bike Matrix. Se
  escribieron 22 páginas, 4 fichas de fuente, el esquema (README), la skill
  `.claude/skills/compatibilidad/` y el lint
  `scripts/knowledge/lint_compat_wiki.py`. Lecturas de producción usadas: 902
  definiciones de ficha; 480 bicis del taller, 473 sin año; 1.635 productos
  activos, 5 con EAN válido y ninguno con código de fabricante.
- 2026-10-02 — ingesta — Sheldon Brown: 15 páginas (crib sheets de neumáticos,
  espaciado, pedalier roscado y press-fit, BCD, manubrio, dirección; speeds, k7,
  mezcla de marcas, cadenas, cables, pedales, tire sizing).
- 2026-10-02 — ingesta — Park Tool: normas de pedalier y dirección, cadenas,
  cassette/rueda libre, neumáticos y tubeless, rotores, líquidos, fundas.
- 2026-10-02 — ingesta — Bike Matrix: sitio, FAQ, documentación del SDK, eventos,
  estados de la etiqueta, blog, repositorio de ejemplos y dos análisis de
  terceros.
- 2026-10-02 — mantenimiento — dirección y cockpit en la ficha de la bici
  (20261002170000): siete claves, filas sin rueda con décimas, la regla del tipo
  para la zona de mandos y `assessCockpitCompatibility`; datos reales: ninguna
  dirección del inventario dice su SHIS.
- 2026-10-02 — mantenimiento — la potencia sale de la relación de la ficha: con
  laina, una de 31,8 aprieta un manubrio de 25,4, y la regla «tiene que
  calzar» bloqueaba terminar ese trabajo. La revisa sólo la matriz de la app.
- 2026-10-24 — nueva página — [palabras del taller chileno](paginas/palabras-del-taller.md):
  cada parte como se pide en Chile, contada en los pedidos de los clientes del
  taller (motor 21 contra pedalier 1, piola 14 contra cable 0, patines 5
  contra zapatas 0). El dueño: «not a fucking single soul calls the bottom
  bracket that way, many people just say motor». El buscador del catálogo la
  usa como datos (`catalog_search_terms`).
- 2026-10-24 — [Palabras del taller](paginas/palabras-del-taller.md): la tienda
  agrega palabras desde «Búsquedas» del ERP, con lo que la gente buscó y no
  encontró; los grupos tienen nombre con tildes (`20261024080000`).
- 2026-10-25 — «Disco» solo es el rotor y «cassette 7v» lo dice también quien
  tiene piñón con rosca; el buscador descarta lo que contradice la medida
  pedida ([palabras del taller](paginas/palabras-del-taller.md)).
- 2026-11-14 — Un cassette o un piñón de rosca sólo va atrás: al terminar un
  trabajo, su driver se verifica en la rueda trasera aunque la línea haya
  quedado sin rueda (`20261115063000`,
  [núcleos y cassettes](paginas/nucleos-y-cassettes.md)).
- 2026-11-25 — La ficha ofrece las nueve llantas del taller y deja el resto de
  la tabla ISO tras «Otra medida…» o la búsqueda; consultar la ficha de la bici
  es `technical_profile -> 'values'`, no la raíz
  ([ruedas](paginas/ruedas-y-neumaticos.md),
  [modelo](paginas/modelo-vinabike.md)).
- 2026-11-27 — «Mantención» medida en los pedidos del taller: 37 contra 1 de
  «mantenimiento» y 0 de «servicio»; al dueño no le gusta para las
  publicaciones del sitio, donde va «Servicios»
  ([palabras del taller](paginas/palabras-del-taller.md)).
- 2026-11-30 — La compatibilidad se apagó en el taller por decisión del
  dueño: el cierre, las líneas de un trabajo terminado y «Configurar» ya no
  se detienen por la ficha, el buscador muestra todo y la línea no juzga si
  calza. Hay un interruptor en la base y otro en la app
  ([modelo](paginas/modelo-vinabike.md)).
- 2026-12-18 — Mínimo de desgaste del rotor por marca (SRAM 1,55/1,7; Shimano
  1,5) y la falla del motivo «Delgado», fijo en 1,55 mm, que no ve un HS2 gastado
  ([frenos de disco](paginas/frenos-de-disco.md)). Lo señaló GPT al revisar el
  presupuesto desde el diagnóstico.
- 2026-12-18 — Lo que pide el cliente al recibir la bici se lee con el vocabulario
  del taller (`job_request_asks_internal`): medido con todos los pedidos escritos
  ([palabras del taller](paginas/palabras-del-taller.md)).
- 2026-12-18 — «Pata de cambio» es el cambio trasero, no la postiza: medido con lo
  cobrado en los trabajos que la pidieron (10 de 13 llevaron un cambio trasero) y
  corregido en el buscador (`20261218191000`, R-123)
  ([palabras del taller](paginas/palabras-del-taller.md)).
- 2026-12-20 — La forma de la pastilla según el cáliper, con la guía de SRAM (Rev J), y
  «Lo que no puede faltar» agrupa por ella y no por la marca: juntaba Level, Guide y
  BB7 ([frenos de disco](paginas/frenos-de-disco.md)). Se completaron las fichas casi
  vacías de lo que se repone siempre.
- 2026-12-20 — Las letras de las pastillas Shimano con sus cálipers y la equivalencia de
  los códigos de DUST y ZTTO. El mismo número no es la misma pastilla: «Lo que no puede
  faltar» juntaba la 11 de una marca con la 11 de la otra y ahora manda la forma de la
  ficha ([frenos de disco](paginas/frenos-de-disco.md)). 21 fichas completadas desde la
  foto de cada producto.
- 2026-12-20 — Qué núcleo lleva cada cassette de 12 de MTB, con el soporte de SRAM: NX, SX
  y el XS-1270 van en HG de 8 a 10; GX y superiores, en XD; T-Type sólo con T-Type
  ([núcleos y cassettes](paginas/nucleos-y-cassettes.md), [K54]). El asistente del ERP
  contestó que todos los SRAM de 12 iban en HG: no tenía cómo leer este wiki.
- 2026-12-20 — El asistente puede consultar los capítulos técnicos desde
  `read_fitment_guide`. El vocabulario se publica sin recuentos internos.
  El [lector de publicaciones](paginas/modelo-vinabike.md) contrasta la
  medida elegida además de la ficha común. Una válvula igual en una cámara
  de otro aro había bastado para decir «Calza».
- 2026-12-22 — El catálogo de modelos (`bike_catalog`) aprende de cada bici fotografiada:
  ficha de fábrica por versión y año, con su página. Llena la ficha de una bici sólo como
  dato sin confirmar. En [modelo-vinabike](paginas/modelo-vinabike.md).
- 2026-12-22 — El pinchazo se marca al recibir la bici y pide la cámara de su aro, aparte del
  neumático. En [cámaras y válvulas](paginas/camaras-y-valvulas.md).
- 2026-12-23 — Qué servicio va con cada pieza, medido con lo cobrado: maza y llanta con su
  enrayado, eje con la mantención de maza. En
  [mazas, ejes y espaciado](paginas/mazas-ejes-y-espaciado.md).
- 2026-12-23 — Las páginas hablan en chileno (motor, tee, postiza) y la guía del asistente se
  generó de nuevo. Cada ficha de producto quedó corta y la llena Claude; el mapa está en
  [modelo-vinabike](paginas/modelo-vinabike.md). «Para apernar» es el cambio directo a la
  postiza, en [palabras del taller](paginas/palabras-del-taller.md).
- 2026-12-23 — SRAM ya no es sinónimo de DOT: Maven, Motive, DB4, DB6 y DB8 llevan aceite
  mineral. En [frenos hidráulicos](paginas/frenos-hidraulicos.md).
- 2026-12-23 — El disco de freno se llama disco y el núcleo, núcleo, en todas las páginas y en la guía del asistente.
  «Rotor» queda para la pieza de BMX que deja girar el manubrio. En
  [palabras del taller](paginas/palabras-del-taller.md).
- 2026-12-29 — «Lo que no puede faltar» deja de juntar piezas que no se reemplazan (maza con y
  sin disco, V-brake con tiro lateral, abrazaderas del cambio delantero, disco de 1,8 y 2,3 mm,
  punta de piola y tope de funda). La tabla está en
  [modelo-vinabike](paginas/modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).
- 2027-01-02 — Qué le sirve a una bici, registrada o contada: el ancho del neumático se compara
  además del diámetro, cada pieza declara su propia medida para coincidir y se pregunta el dato
  que más separa lo que hay. En
  [modelo-vinabike](paginas/modelo-vinabike.md#qué-le-sirve-a-una-bici-2027-01-02).
- 2027-01-02 — Lo normal en una bici así, medido con las fichas de fábrica, y ocho formas de
  pastilla que faltaban: la K de Shimano estaba junto con la G
  ([frenos de disco](paginas/frenos-de-disco.md),
  [modelo-vinabike](paginas/modelo-vinabike.md#qué-le-sirve-a-una-bici-2027-01-02)).
