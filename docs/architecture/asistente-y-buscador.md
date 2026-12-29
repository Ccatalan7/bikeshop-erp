# El asistente y su buscador

Cómo entiende una pregunta, qué puede cambiar, qué muestra para tocar y cuánto cuesta.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

## AI assistant workshop action boundary

The assistant may change workshop truth only through the same canonical owners
used by the job editor. Natural language never becomes a free-form database
patch.

The general action sequence is:

1. resolve an exact job from job number, customer, any linked bike, or linked
   sales invoice and expose only a random request-local `jobRef` to the model;
2. read the exact `mechanic_job_bikes` target, linked invoice, mutable state and
   optimistic revision;
3. inspect the server-owned diagnosis field registry or resolve an exact active
   catalog product/service through a request-local `catalogItemRef`;
4. create a frozen approval preview without changing business data;
5. after an explicit operator click, recheck authority, tenant, revision,
   lifecycle and financial locks, apply one transaction and read the result
back before success.

`jobRef` and `catalogItemRef` are typed opaque capabilities for one agent run,
not business UUIDs and not Flutter navigation references. Edge retains their
server-owned ID map, resolves it immediately before the fixed RPC, and rejects
unknown, cross-type or stale references. This allows arbitrary tool chaining
without disclosing business IDs to the model or accepting IDs it invented.

Diagnosis field paths use the persisted snake-case JSON keys under
`mechanic_job_bikes.diagnosis_sheet_data`, for example
`drivetrain.chain_wear_percent`; Dart property names such as
`chainWearPercent` are application projections, not database keys. The field
registry owns type, stored unit, accepted input units, allowed values and
bounds. A chain-gauge reading expressed as `0.6` with input unit
`display_fraction` is normalized to the canonical stored percentage `60`; it is
not stored as an ambiguous raw fraction.

Adding a product or service uses `products.id` as the frozen input. Name, SKU,
product/service classification and unit price are server-owned and revalidated
at confirmation. The action writes `mechanic_job_items`, preserves optional
`job_bike_id`, and invokes the existing job→invoice synchronization only when
the exact linked invoice is still mutable. A paid invoice, any live payment,
an altered price, a stale job, a delivered/completed job or an ambiguous bike
aborts the action; the assistant must never create a parallel invoice writer.

Current typed actions are deliberately narrow primitives, not prompt cases:
task creation, scalar diagnosis update, and catalog-backed workshop item
addition. An unsupported mutation must be reported as a missing capability
instead of being approximated through names, notes or UI automation.

## Registros citados en el mensaje (2026-12-22, 20261223010000 a 20261223050000)

La app manda `references: [{kind, id}]`, opcional y hasta ocho, aparte del texto.
Una app anterior no manda la clave y su pedido no cambia.

1. El gateway revisa sólo la forma (`parseRecordReferences`). De quién es el
   registro y quién lo puede ver lo decide la base, con las capacidades
   `ai.read.*` de ese momento.
2. `assistant_turn_references_v1` deja lo citado en
   `assistant_messages.record_refs`, le suma los números que la persona escribió
   sin elegir nada («#764», «PG-764») y devuelve cada registro con lo que dice
   hoy, más hasta cuatro citados antes en el hilo. Eso es lo que sostiene «¿y esa
   factura?».
3. `cited_records.ts` lo pone en el turno como contexto, sin ids. Un trabajo lleva
   su `jobRef` y un producto su `catalogItemRef`, registrados igual que los de una
   herramienta. Las demás clases llevan su número exacto y su detalle. La
   instrucción que lo explica va siempre, cite o no el mensaje: es parte del
   comienzo que Claude guarda por una hora, y puesta sólo a veces se pagaba dos
   veces.
4. Un registro que ya no existe o que esa persona no puede ver llega como
   `available: false`. Si la base no contesta en 5 segundos, la pregunta sigue y
   el modelo lo sabe, también cuando nadie eligió nada: pudo haber un número
   escrito o un «esa factura».

- **Las citas van en el mensaje y no en una tabla aparte:** vencen y se borran con
  él, y no agregan una tabla del taller a la política de respaldo.
- **Un número suelto es primero un trabajo.** Sólo si no hay uno con ese número se
  miran facturas, compras y lo demás. La palabra de adelante manda: «factura #12»
  no busca trabajos. La lista y el mensaje la leen con la misma función,
  `assistant_reference_noun_kind_internal_v1`: con dos criterios, Enter citaba el
  trabajo 12.
- **Lo citado no le lleva ids de la base al modelo**, tampoco los de un enlace
  dentro de una nota (`withoutRecordIds`, que también limpia la ruta de «Reportar
  un problema»). El folio de la
  factura de un trabajo es dato del trabajo: lo ve quien ve el trabajo; sus
  montos, sólo quien tiene `ai.read.sales`.
- **`global_search_v1` compara el texto y no el número:** «PG-764» no encontraba
  PG-00764. `assistant_document_key_internal_v1` los hace iguales, y
  `assistant_documents_numbered_internal_v1` es el único que busca por número
  exacto, para la lista y para el turno.
- **Las fechas salen con la hora del taller.** En lo citado las arma la base
  (`assistant_moment_internal_v1`). En las demás herramientas las pasa
  `shop_time.ts`, en un solo punto para el modelo y las tarjetas: una herramienta
  nueva no convierte nada. Un documento que sólo guarda el día queda a medianoche
  UTC: es ese día (`accounting_day_internal`), no la noche anterior.
- **Una cifra citada es de este turno.** `InvestigationEvidence` no la trata como
  una cifra vieja del hilo, y `SearchPrivacy` no deja salir a internet a la
  persona ni el saldo citados.

## Los documentos que nombra la respuesta (2026-12-29, 20261229235700)

El asistente avisó de dos fletes anotados dos veces y nombró sus cuatro gastos. Le pidieron «algún
acceso directo para revisar el caso» y contestó que no podía: las tarjetas salen de lo que lee cada
herramienta, y lo de una consulta propia no trae ninguna.

- **La app reconoce el número y la base dice si es de verdad un documento.**
  `AIAssistantDocumentLink` encuentra lo que lo parece («GTO-01171», «compra 13394»), y
  `AIAssistantDocumentIndex` pregunta todos juntos, una vez, con `assistant_named_documents_v1`. Sólo
  quedan como enlace los que existen, son de este taller y esa persona puede ver. Al tocar ya se sabe
  qué abrir.
- **«factura 583» puede ser la compra 583 o la boleta 583 anotada en un gasto.** Se busca en los dos, y
  con dos posibles no se toca: abrir uno sería adivinar.
- Un folio lleva sus cinco cifras: «PG-1230» es un piñón de SRAM y no un trabajo.
- Vale para las respuestas ya guardadas, en el texto y en las tablas. En una tabla abre la fila entera,
  y la tarjeta que repetía esa misma fila debajo no sale.
- El modelo lo sabe por la pieza `documentos` de `x-vinabike-ai-pieces`: sin ella no se le dice, porque
  prometería un toque que esa app no tiene.

## Al tope se contesta con lo que hay (2026-12-29, R-238)

Una respuesta tiene nueve vueltas y 18 consultas. Pedir una más botaba la respuesta entera.

- Lo que pide de más no se hace: cada llamada vuelve con `no_reads_left` y el paso siguiente va con
  `answerOnly`, que en Claude es `tool_choice: none`. Lo mismo si queda un solo intento de los doce que
  guarda la base, si quedan menos de 20 segundos o si lo leído ya no cabe.
- Con tres consultas o una vuelta por delante se le dice cuántas quedan.
- El Asistente de compras cierra de otra forma, con la necesidad preparada.
- **Una pregunta sin respuesta sigue en la conversación** (`20261229234000`): en la pantalla se ve igual y
  lo que se escribe después la completa. Va junto a la que sigue, porque entre las dos el asistente no
  dijo nada. Sólo se deja fuera la que el proveedor no aceptó.
- **Lo que ya leyó no se paga de nuevo en cada paso:** la última lectura lleva la marca de caché. La misma
  pregunta larga pasó de US$0,13–0,20 a cerca de US$0,02 por paso.
- **El asistente sabe lo que dice la base** (`comment on`). La primera respuesta completa decía que ese
  pago no existía: la descripción de los gastos no contaba que ahí se anotan las compras chicas, ni la
  de sus pagos que uno de cada tres está en el gasto mismo (`20261229235000`, `20261229235500`).

## El buscador traduce la frase del operador (2026-08-21)

El operador no escribe predicados: escribe «motores de caja BSA con ancho de
caja 68 y largo de eje 118». Esa frase entraba al buscador como texto libre, y
el filtro de texto exige que **cada** palabra esté en el nombre del producto:
ningún motor se llama «caja» ni «BSA», así que la respuesta era cero.

Con el vocabulario convertido en filas, el servidor traduce la frase él mismo
en `assistant_infer_technical_predicates_internal_v1`, en tres reglas de la más
fuerte a la más débil:

1. una palabra que aparece en un solo valor de todo el vocabulario nombra ese
   valor;
2. un número precedido —dentro de cuatro palabras— por una palabra que aparece
   en un solo rótulo del alcance se amarra a ese campo;
3. un número suelto se amarra si dentro del alcance hay un solo campo cuyos
   hechos reales lo contengan.

El alcance es el más angosto que la frase justifique: la plantilla que probó el
vocabulario, o —si no hubo— las plantillas de la categoría nombrada. Unirlos
ensancharía el alcance y volvería ambiguo un rótulo genérico como «Ancho», que
existe en llantas, neumáticos y cajas por igual.

Detalles que costaron una ronda cada uno:

- **El normalizador de búsqueda borra el punto decimal**: «122.5» se vuelve
  «122» y «5». Para leer una medida hay que tokenizar el texto crudo.
- **Las palabras de función del idioma no son evidencia.** «Con uña / claw» es
  un valor real de patilla trasera, así que «hola necesito ayuda con una
  boleta» inferían un filtro de patilla. Hay una lista de palabras vacías de
  español —no de bicicletas— y una palabra de tres letras sin dígitos nunca
  sobrevive como texto libre: «con» exigía «con» en cada nombre y devolvía cero.
- **Sobre un mismo campo manda el valor deducido, no el del modelo.** El
  modelo abrevia («BSA»); el registro tiene la etiqueta completa. Su
  abreviatura no resuelve y filtra a cero.
- **El validador del ejecutor tenía la invariante contraria.**
  `validateInventorySearch` exigía que sin `technicalPredicates` toda fila
  volviera con `technicalMatch = not_applicable`. Con traducción del lado del
  servidor esa invariante quedó falsa, y el ejecutor convertía los tres motores
  correctos en «fuente no disponible». Es el defecto que más caro salió: el
  síntoma lo redactaba el modelo en primera persona («no ejecuté la consulta»)
  mientras `pg_stat_statements` mostraba la RPC corriendo.

Verificado en la app contra la base, el 2026-08-21: «dame los motores de caja
BSA con ancho de caja 68 y largo de eje 118» → 3 productos; «necesito un motor
con largo de eje 122.5» → 7; «cuántos motores tengo de rodamiento sellado» →
12 modelos y 27 unidades. Los tres números coinciden con la consulta directa.

## Lo que la batería de preguntas obligó a corregir (2026-08-21)

Las tres primeras preguntas de prueba estaban hechas a la medida de lo
construido. Una batería más amplia encontró cuatro defectos reales:

- **Un valor de lista puede ser un número.** `rotor_diameter_mm` es una lista
  con valores `160`, `180`, `203`; el rodado es `29"`; los rayos son `36`. La
  inferencia sólo miraba palabras para el vocabulario y campos numéricos para
  las medidas, así que «discos de freno de 160» devolvía cero teniendo quince
  en bodega. Se compara contra el rótulo despojado de puntuación —el
  normalizador borra el punto decimal— y por igualdad, para que `160` no se
  lleve `160/140`.
- **La rama nombrada tiene que volver como filtro.** Las palabras que nombran
  una categoría se consumen del texto libre —si no, matan el filtro: ningún
  rotor se llama «discos»— pero antes no volvían como nada. «Discos de freno de
  160» calzaba 23 productos, de los cuales ocho eran bielas y cadenas con 160
  en el nombre. Ahora la inferencia devuelve las categorías y el buscador acota
  por ellas: 15, todas dentro de frenos.
- **La palabra de un rótulo no es evidencia de un valor.** «Caja» está en «Caja
  de motor» y en «Ancho caja motor», y por aparecer además dentro de un único
  valor hacía que «motor caja 73» amarrara BSA en silencio. Y cuando una
  palabra sí es de un valor pero vive en varios campos —«bsa» está en cuatro—,
  decide el catálogo: gana el campo que el taller realmente llena, y sólo si
  gana solo.
- **La negación es un filtro.** «Motores que no traen eje» devolvía cero
  habiendo cinco. Entre los campos *booleanos* del alcance, «eje» sí es
  distintivo, y eso alcanza sin inventarle sinónimos al idioma. Sólo se amarra
  la negación: afirmar es ambiguo —«con largo de eje 118» habla de la medida—
  y estrecharía de más.

**Límite que queda, y es del catálogo, no del motor.** La palabra del operador
tiene que ser una que el catálogo use. «Aros de 36 rayos» no resuelve porque
aquí esa categoría se llama **Llantas**; con «llantas de 36 rayos» funciona.
Poner una lista de sinónimos sería inventar vocabulario en vez de leerlo, que
es justo lo que esta arquitectura evita. Si el taller quiere que «aros»
funcione, el lugar de arreglarlo es el nombre o un alias de la categoría.

## Soltar el filtro más débil antes de rendirse (2026-08-21)

La frase del dueño —«Necesito un motor para una caja inglesa de 68 mm con eje
cuadrado de 118 mm. ¿Qué tengo en bodega?»— deducía **los cuatro filtros
correctos** y devolvía cero. El culpable era el cuarto:
`spindle_interface_accepted` tiene ficha cargada en cinco productos y ninguno
es un motor, así que exigirlo borraba el resultado entero.

Los predicados deducidos salen ordenados por cuánta ficha respalda a cada
campo, y el buscador suelta el último y reintenta —hasta tres veces— antes de
contestar que no hay nada. Un campo casi vacío es el primero en sobrar.

Con eso, esa frase devuelve un resultado y respeta el «¿qué tengo en bodega?»
como filtro de stock: el único de los tres motores que calzan y además tiene
existencias.

## Segunda batería: dos defectos más de la misma raíz (2026-08-21)

- **Nombrar una rama ya es haber dicho algo.** «Cuáles son los 5 motores más
  caros» devolvía cero teniendo treinta y cuatro. La frase no trae ningún
  filtro técnico, así que el texto libre se conservaba entero: el buscador
  acotaba a la rama de motores **y además** exigía la palabra «motores» dentro
  del nombre del producto. El texto se reemplaza por el residuo en cuanto la
  frase aportó algo, sea un filtro o el nombre de una rama.
- **Una marca no es ruido.** «Qué motores shimano tengo en stock» devolvía diez
  o más teniendo uno. «Shimano» se consumía por aparecer dentro del valor
  «Shimano HG» —de piñones— sin convertirse en ningún filtro, y la marca se
  perdía en silencio. Ahora sólo se consumen las palabras que **nombran un
  campo**; lo que no llegó a ser filtro vuelve al texto libre, donde todavía
  tiene que existir en algún producto de la rama para sobrevivir.

**Dos decisiones que NO son del taller, y por qué (corrección del dueño,
2026-08-21):** ambas se habían dejado como «decisión suya». No lo eran: la
lógica correcta la decide quien conoce el dominio y los datos.

- **«Bajo stock mínimo» incluye lo agotado.** Respondía 102 —los que aún tienen
  existencias por debajo del mínimo— y dejaba fuera los 114 que están en cero.
  Un producto en cero está *más* bajo su mínimo que uno que todavía tiene dos, y
  es el más urgente de reponer: esconderlo del conteo responde de menos. Desde
  el 2026-12-16 «qué me falta» y «qué hay que reponer» los contesta
  `list_stock_needs`, por necesidad y no por mínimos; los mínimos por código
  quedan como filtro de `search_inventory`.
- **El ranking por cliente se construyó.** `assistant_rank_sales_customers_v1`
  ordena los clientes de un período por cuánto compraron, reusando el mismo
  cálculo de período y la misma distinción `issued`/`collected` que
  `assistant_analyze_sales_period_v1` —para que dos preguntas del mismo día no
  puedan contradecirse— y contando el mostrador sin ficha como un cliente más.
  (Desde el 2026-12-05 la consulta es la v2, que trae también la otra base del
  período; la v1 se retiró ese día.)

## El ranking por cliente vive dentro de la herramienta de ventas (2026-08-21)

Se construyó primero como herramienta aparte, `rank_sales_customers`:
desplegada, alcanzable, registrada en el allowlist de recibos y anunciada al
modelo —que la nombraba sola al preguntarle qué herramientas de ventas tenía—.
Ante «quién fue mi mejor cliente este mes» igual declaraba una carencia y
**nunca la ejecutó**: cero llamadas en `pg_stat_statements` tras cuatro
correcciones por descripción, instrucción del sistema y contrato.

Los mismos datos, colgados de `analyze_sales_period` —la herramienta que el
modelo ya usa para toda pregunta de ventas del período— funcionaron a la
primera, y el modelo agregó por su cuenta la distinción que un operador quiere:
separar la boleta genérica del mostrador del mejor cliente individualizado.

El modelo no falla ejecutando, falla eligiendo. Cada herramienta nueva es una
decisión más de ruteo. La RPC `assistant_rank_sales_customers_v1` se conserva
para cablearla a una pantalla del ERP, donde no depende de ese criterio.

**Registrar una herramienta del asistente son cuatro lugares**, no dos: la RPC,
el contrato del ejecutor, el esquema del registry y
`assistant_runtime.assistant_tool_receipt_contract_internal_v1`. Si falta en ese
allowlist, la corrida muere con un 500 opaco sin llegar nunca a la base.

## Barrido de la superficie del asistente (2026-08-21)

Medido con `pg_stat_statements`: de las herramientas anunciadas, nueve no se
habían ejecutado **nunca**. Se probó una pregunta natural por cada una y se
corrigió lo que devolvía la respuesta automática de «no tengo una herramienta
autorizada». Dos causas, ninguna del modelo:

- **Un listado sin término de búsqueda era inexpresable.** `search_suppliers`,
  `search_customers` y `search_purchase_invoices` exigían un `query` de entre 1
  y 240 bytes, así que «qué proveedores tengo» no se podía formular y el modelo
  concluía que la herramienta no servía. Un query vacío ahora significa
  «lístamelos», acotado por `limit`.
- **Compras no tenía análisis por período.** El equivalente de
  `analyze_sales_period` no existía de ese lado: «qué le compré a mis
  proveedores este mes» declaraba una carencia y después mostraba facturas de
  julio. `search_purchase_invoices` recibió `relativePeriod` y devuelve
  `matchedCount`, `matchedTotal` y `matchedBalance` del conjunto completo del
  período —no de la página—, siguiendo el patrón de `search_inventory`.

El principio que gobierna las dos correcciones: **la capacidad se cuelga de la
herramienta que el modelo ya usa**, y el servidor entrega totales verificados
para que el modelo narre en vez de calcular.

## Dos huecos del lado de productos y fichas (2026-08-21)

Auditado el buscador con el mismo criterio que el resto de la superficie:

- **Podía filtrar por ficha pero no leerla.** Ante «qué mano de rosca tiene la
  cubeta NAKASAWA» el asistente sacaba las medidas del **nombre** del producto
  —funciona sólo porque el backfill llenó la ficha desde esos mismos nombres— y
  cuando el nombre no traía el dato se iba a buscarlo **a internet**, a un
  catálogo en Scribd, teniéndolo en su propia base. Ahora cada fila del
  buscador viaja con `technicalSpecs`: la ficha resuelta, rótulo y valor,
  leídos del registro.
- **Una pista numérica amarraba cualquier número.** «Cubeta NAKASAWA 10561»
  devolvía cero: «cubeta» es palabra del rótulo «Diámetro de rosca de cubeta»,
  así que la inferencia amarró el **SKU** como un diámetro de 10.561 mm —los
  reales rondan 34,8—. Un SKU, un año o un teléfono podían envenenar cualquier
  búsqueda en silencio. Ahora la pista sólo amarra un número dentro del rango
  que el catálogo tiene cargado para ese campo; lo que queda fuera vuelve al
  texto libre, donde un SKU encuentra su producto.

El segundo defecto lo introdujo la propia inferencia de esta jornada, y sólo
apareció al probar una interacción distinta —preguntar por un producto concreto
en vez de filtrar por medidas—. Vale como recordatorio: una capacidad nueva se
prueba en los usos que no la motivaron.

## Opciones clickeables en el chat: la mitad del servidor (2026-08-21)

Contactar a un cliente por WhatsApp tiene una regla que el operador no debería
tener que recordar: fuera de las 24 horas desde su último mensaje **entrante**,
Meta sólo acepta plantillas aprobadas. Hoy eso se descubre al intentar escribir.

Construido y desplegado:

- **`AgentCardOption`**: el contrato de tarjeta ahora admite opciones
  excluyentes y un `optionKind`. Elegir una NO ejecuta: abre la revisión de lo
  que se hará. Es el primitivo que faltaba para todas las acciones —agregar
  productos a una factura, actualizar un trabajo, contactar a un cliente—.
- **`assistant_prepare_customer_contact_v1`**: resuelve el cliente, su
  conversación y si la ventana está abierta. No envía nada. El teléfono no
  viaja: sólo si existe.
- **Las plantillas se movieron a `_shared/whatsapp_templates.ts`**, para que el
  gestor que las despliega en Meta y el asistente que las previsualiza lean el
  mismo texto. Duplicarlas era garantizar que un día dijeran cosas distintas.
- **La tarjeta trae el texto exacto** que recibiría el cliente, con su nombre y
  el del negocio ya sustituidos en el cuerpo aprobado.

**Un esquema compartido no sirve para una herramienta que exige su parámetro.**
La de contacto se registró con `boundedSearchSchema`, donde `query` admite
`null` desde este mismo día. El modelo mandaba `null`, la función lo rechazaba
y la corrida moría. Con un esquema propio y mínimo, la RPC se ejecutó a la
primera.

**Falta la mitad del cliente**: renderizar las opciones en el chat, abrir el
previsualizado al elegir una y enviar recién al confirmar.

## Cuánto cuesta el asistente, y con qué modelo (2026-08-21)

Medido en `assistant_runs` y `assistant_provider_attempts`, no estimado.

**El modelo quedó en `gemini-3.7-flash`**, el Flash estable más nuevo, que Google
describe para «agentic workflows and reliable multi-step execution» —exactamente
esta carga, donde el asistente encadena herramientas—. Antes era
`gemini-3.1-pro-preview`.

| | Pro preview | 3.7 Flash |
|---|---|---|
| nivel gratuito | **no tiene** | sí |
| precio entrada / salida por millón | $2,00 / $12,00 | $0,75 / $3,75 |
| costo por pregunta, medido | $0,067 | **$0,023** |
| 50 preguntas diarias, al mes | ~$112 | **~$35** |
| fallas en la misma ventana | 12 de 12 | 0 de 8 |

**Que el Pro preview no tenga nivel gratuito es la causa de los 429**, no una
caída de Google: se le estaba pidiendo a un modelo de sólo pago que respondiera
sin facturación habilitada.

**El catálogo de precios estaba mal.** `AI_AGENT_MODEL_PRICING_JSON` tarifaba a
los Flash a $1,50/$7,50 —los precios que rigen desde enero de 2027— así que todo
costo que el sistema informaba de un Flash venía al doble. Se corrigió con los
vigentes. El catálogo es de exigencia estricta: un modelo sin entrada hace
fallar la corrida entera con «AI routed model has no pricing entry» —correcto,
nunca gastar sin saber cuánto— pero hay que recordarlo al cambiar de modelo.

**2026-10-09: `gemini-3.7-flash` dado de baja, todo pasa a `gemini-3.8-flash`.**
Google avisó que 3.7 quedó obsoleto y que desvía sus llamadas a 3.8 al mismo
precio promocional ($0,75 / $3,75 por millón). Se dejó limpio en vez de vivir
del desvío: valores por defecto del código (`providers/gemini.ts` y
`ai-agent-gateway`) y, en producción, `AI_AGENT_GEMINI_DEEP_MODEL`,
`AI_AGENT_GEMINI_MODEL_ALLOWLIST` (3.8, 3.6, 3.1-pro-preview) y
`AI_AGENT_MODEL_PRICING_JSON` (3.8, 3.6 y 3.1-pro-preview; sin 3.7 ni la
entrada muerta de 3.5) **en una sola operación**, para que el modelo nunca
quede sin precio. Los secretos no se leen, pero `secrets list` muestra el
SHA-256 de cada valor: el catálogo anterior se reconstruyó y se confirmó
contra esa huella, y los tres nuevos se verificaron igual después. Una
pregunta real al asistente: 2 llamadas `deep` en 3.8, ambas exitosas,
~$0,023 en total, lo mismo que con 3.7. El despliegue (v222) subió además tres
cambios de `_shared` que estaban en el repositorio desde el 31-ago sin
desplegar: números decimales en la atestación (su migración
`20260829050000` ya estaba en producción), mensajes de error precisos de
`prepare_supply_request` y las plantillas nuevas de WhatsApp.

**Lo que sigue caro es el preámbulo.** Cada llamada manda **10.777 tokens antes
del texto del operador**, y una pregunta usa ~2 llamadas. De eso, ~7.200 son
descripciones de herramientas y ~1.700 el bloque de reglas: el 83% de la cuenta
no es la pregunta ni la respuesta. Se infló al escribir descripciones largas
para corregir el ruteo del modelo. Podarlo, y el caché de contexto —el preámbulo
es idéntico en cada llamada—, son las dos palancas que quedan.

## Qué se puede optimizar del preámbulo, medido (2026-08-21)

El catálogo de herramientas se puede serializar exactamente como se le manda al
modelo. Medido así, con el filtro real del runtime —`prepare_supply_request`
no se anuncia fuera del asistente de compras—:

| | caracteres | ≈ tokens |
|---|---|---|
| descripciones de herramientas | 8.307 → **6.768** | 2.077 → **1.692** |
| esquemas | 22.603 → **22.190** | 5.651 → **5.548** |
| **total por llamada** | 30.910 → **28.958** | 7.728 → **7.240** |

**Los esquemas pesan tres veces más que las descripciones**, al revés de lo que
parecía: el 77% del catálogo son las propiedades, sus tipos y sus enums, no la
prosa. Por eso podar texto rinde poco —bajó el costo por pregunta un 4%— y
conviene no seguir recortando reglas a cambio de tan poco.

**Los tokens por pregunta se triplicaron en diez días**: 9.804 el 12 de agosto,
26.470 hoy. Creció el catálogo, no la conversación.

**La palanca grande es el caché de contexto, y ni siquiera sabemos si ya está
actuando.** Unos 8.900 tokens por llamada —catálogo más reglas— son idénticos
en cada petición, y una pregunta hace ~2,2 llamadas: el 70% de la entrada es
prefijo repetido. Gemini informa `cachedContentTokenCount` en su metadata de
uso y **nuestro parser lo ignora**, así que el ledger cobra como nuevo lo que
Google quizá ya descuenta. El primer paso no es optimizar sino medir: registrar
ese contador, igual que se hizo con el estado HTTP de los fallos.

## El caché del proveedor no está actuando, y se midió (2026-08-21)

`assistant_provider_attempts.cached_input_tokens` registra cuántos tokens de
entrada sirvió Gemini desde su caché. Medido tras instrumentarlo: **0 en todos
los intentos**, con 13.400–16.100 tokens de entrada por llamada.

La razón es estructural, no un ajuste que falte: el bulto repetido —catálogo de
herramientas y bloque de reglas— viaja en `systemInstruction` y `tools`, campos
aparte de `contents`. El caché implícito de Gemini trabaja sobre el prefijo de
`contents`, y ahí lo primero que va es el mensaje del operador, distinto en cada
pregunta. Por eso nunca puede haber acierto: **hace falta caché explícito**
(`CachedContent`), que sí admite herramientas e instrucción de sistema.

Tamaño del premio: ~8.900 tokens por llamada × ~2,2 llamadas por pregunta = el
**70% de la entrada**.

**Cómo se instrumentó, que importa tanto como el dato:** el cuerpo del recibo se
valida con claves exactas y ese ledger es obligatorio —si falla, muere la
corrida—. Por eso la función de base acepta a propósito **las dos formas** del
cuerpo, con y sin `p_cached_input_tokens`, y así el orden de despliegue entre la
base y la función de borde deja de importar.

## Opciones clickeables en el chat, funcionando (2026-08-21)

«Contacta al cliente X» resuelve la ventana de servicio de 24 horas, ofrece las
plantillas aprobadas como controles, y al elegir una muestra **el texto exacto**
que recibirá el cliente con Cancelar y Enviar. Elegir no envía nunca.

- **La revisión es inline y se ve como el mensaje real.** Vive dentro de la
  misma tarjeta del chat —no en un diálogo del sistema— y usa la gramática de
  la ventana de conversación: burbuja propia sobre el rol `selectionContainer`,
  alineada a la derecha, cola abajo a la derecha y hora al pie. Lo único que el
  operador necesita juzgar antes de confirmar es **cómo le llegará al cliente**,
  y un texto plano dentro de un modal no permite juzgar eso.
- **Cada lado sustituye lo que le pertenece, y por eso la revisión no puede
  mentir.** El cuerpo va aprobado por Meta desde `_shared/whatsapp_templates.ts`
  —el mismo módulo que las despliega— con el nombre del negocio ya puesto, y el
  saludo lo resuelve en el cliente `resolveWhatsAppTemplateGreetingName`, la
  misma función que arma los parámetros del envío real.

  Esto surgió de una pregunta del dueño: «¿renderiza tal cual como se enviaría?
  Yo pedí que fuera sólo el nombre, sin apellido». No lo hacía: la primera
  versión rendía el nombre completo en el servidor y el mensaje salía con el
  nombre solo. La regla además no es «la primera palabra» —conserva compuestos
  como «José Luis»—, así que replicarla en TypeScript habría garantizado que
  algún día divergieran. Verificado: «Cirilo Marte» → «Hola Cirilo»;
  «Jose Luis Orquézar» → «Hola Jose Luis».
- El teléfono no viaja al modelo. El servidor informa sólo si existe; el cliente
  lo resuelve al confirmar.
- Las plantillas viven en `_shared/whatsapp_templates.ts`, compartidas con el
  gestor que las despliega en Meta.

**Una tarjeta nueva del asistente se registra en SEIS lugares**, y ninguno avisa
del otro. Encontrarlos costó una madrugada de despliegues a ciegas:

1. la RPC de la herramienta;
2. el contrato del ejecutor (`toolContracts`);
3. el esquema y la herramienta en el registry;
4. el allowlist de recibos, `assistant_tool_receipt_contract_internal_v1`;
5. `public.assistant_cards_valid_v1` en la base —claves, destino por tipo y
   pareja tipo/entidad—;
6. el cliente Dart: `validateStoredCards`, el mapa destino→tipo y la pareja
   `entityRef`/destino.

**La lección de método, que vale más que la feature:** los seis validan con
listas cerradas —correcto— pero **todos rechazaban en silencio**, con un código
genérico. Se instrumentaron dos: `AgentRuntimeError` conserva ahora un
discriminador seguro del error (`assistant_unavailable_complete_run_v2_...`,
`..._invalid_stored_card`) y el parser Dart nombra qué comprobación rechazó la
tarjeta. Con eso, los tres últimos obstáculos cayeron en una vuelta cada uno;
los tres primeros habían costado seis.

**Un discriminador tiene que caber donde se guarda.** `assistant_runs.error_code`
exige `^[a-z][a-z0-9_]{0,63}$`: lo distintivo va primero, porque con el prefijo
genérico por delante el corte se comía justo el nombre de la RPC.

## La bandeja archivaba algo distinto de lo enviado (2026-08-21)

Envío real al teléfono del dueño, con su autorización. Llegó
*«Hola Test, tu bicicleta **esta** lista para retiro en Viñabike»* —el cuerpo
aprobado por Meta, sin tildes— y la previsualización del asistente decía
exactamente eso. Pero la copia que el ERP archiva en la conversación decía
*«**está** lista»*: `WhatsAppService.renderPreview` tenía su propia redacción,
con tildes, distinta de los cuerpos publicados.

O sea que el historial del taller mostraba un texto que el cliente nunca
recibió. Las tres plantillas de cliente se alinearon literalmente con
`_shared/whatsapp_templates.ts`, que es el módulo que las despliega en Meta.

**El guardia importa más que el arreglo.** `whatsapp_customer_template_contract_test`
lee ese archivo TypeScript y compara cuerpo por cuerpo contra la copia de Dart;
se verificó que falla reintroduciendo una tilde. Sin él, la próxima redacción
«mejorada» vuelve a separarlos y nadie se entera hasta que un cliente pregunta
por qué el mensaje dice otra cosa.

## Corregir una plantilla aprobada tiene costo operativo (2026-08-21)

`deploy_defaults` sólo crea lo que falta y **salta** lo existente, así que un
cuerpo mal escrito se quedaba aprobado para siempre. Se agregó `sync_bodies` al
gestor: compara cada cuerpo vivo en Meta contra
`_shared/whatsapp_templates.ts` y edita las que difieren, con su botón en el
panel de plantillas del chat.

Se corrigieron las tildes de las tres de cliente y se agregó al módulo la de
primer contacto, con la redacción del dueño: *«Hola {{1}}, hablas con {{2}} de
Viñabike. Te escribo por el servicio de tu bicicleta.»* —dos parámetros,
cliente y quien escribe, porque así la manda `contactAndAgent`—.

**Editar manda la plantilla de vuelta a revisión, y mientras está PENDING el
envío falla con el error 132001 de Meta.** Se comprobó enviando: el mensaje se
registró en la conversación pero sin `external_message_id`. Es un corte real de
la capacidad de escribirle a un cliente fuera de la ventana de 24 horas, que
dura lo que Meta demore en aprobar.

Por eso el estado de revisión dejó de ser exclusivo de las plantillas de
proveedor: ahora **todas** exigen aprobación viva y el panel muestra «En
revisión», «Aprobada» o «Rechazada». Sin eso el taller sólo veía «no se pudo
enviar», sin saber por qué ni hasta cuándo.

## La previsualización la arma el cliente, con los parámetros del envío (2026-08-21)

El servidor rendía el texto y ponía el negocio en `{{2}}`. Sirve para tres de
las cuatro plantillas, pero **no para la de primer contacto**, donde ese
parámetro es quien escribe: la revisión decía «hablas con Viñabike de Viñabike».
Es el mismo error de ORDEN que el guardia de Dart ya vigilaba, cometido del lado
del servidor.

Ahora la tarjeta pide el texto resuelto al cliente, que lo arma con
`renderPreview` usando exactamente los valores del envío —cliente, negocio y
**quien tiene la sesión abierta**—. El orden de parámetros vive en un solo lugar,
`bodyParameters`, y el guardia lo pinea contra el cuerpo aprobado.

De paso apareció un segundo defecto, invisible en la previsualización anterior:
el envío del asistente **no pasaba `agentName`**, así que una plantilla que se
presenta por persona habría salido firmada «parte del equipo». Ahora firma con
el nombre del operador, igual que un envío hecho a mano desde el chat.

**Y quien escribe se presenta por su nombre, no por su nombre completo.** Se
aplica la misma `resolveWhatsAppTemplateGreetingName` que al cliente —conserva
compuestos como «José Luis» y deja fuera el apellido—, en `renderPreview` y en
`bodyParameters` a la vez, para que revisión y envío no puedan separarse. Queda
«hablas con Ofelia», no «hablas con Ofelia Marte». Cubierto por tres
pruebas: apellido fuera, compuesto entero, y firma neutra cuando no hay nombre
resuelto en vez de dejar el hueco en blanco.

## Precisión de ficha activa y configuración (2026-09-06)

El contexto del producto se resuelve por vínculo explícito o default de categoría; hechos retirados/fuera de la ficha se conservan y quedan fuera del juicio. Las nuevas restricciones de escritura directa de producto no cambian los sujetos `bike` y `job_bike`. El rótulo de rodado, la válvula instalada y el diámetro del rotor actual describen una configuración, no todas las configuraciones permitidas: diferencias aisladas requieren revisar interfaces y límites documentados. Véase K31 en `docs/architecture/bicycle-compatibility-knowledge.md`; no se declara cobertura global del taller con estas correcciones.

## 2026-09-06 — configuraciones técnicas indivisibles por fila

El contrato de producto admite observaciones tipadas en `spec_facts.value_json`
mediante esquema versionado en la definición. BSD/rango, posición/medida y sus
fuentes permanecen en una fila; no se genera producto cartesiano. Los hechos de
bike/job_bike retienen sus permisos por tenant y no se reflejan en productos.
El transporte `get_product_spec_typed_configurations_v1` entrega tipo y revisión
explícitos para las próximas evaluaciones de interfaces. No reemplaza todavía
el perfil de bicicleta ni declara compatibles montajes por lectura de una fila.
Referencia: `docs/architecture/product-technical-specifications-contract.md`.

**2026-09-08 — motor publicado de orden dimensional estricto.** Las filas v2
pueden declarar dos cotas del mismo cuerpo en orden estricto, conservando la
comparación inclusiva de los rangos. No heredan restricciones por tener nombres
iguales a campos escalares. La adopción inicial en direcciones separa ID/OD por
extremo; no aprueba SHIS ni altera sujetos o permisos del taller. El esquema
publicado y sus sobres permanecen inmutables sin una migración explícita.
Ver `docs/development/product-specs-research-2026-09-05/strict-row-order-readiness-2026-09-08.md`
para las pruebas y la publicación verificada `20260908185800`. El despliegue
conservó las 93 definiciones de filas existentes; no activó esquemas v2 ni
cambió productos. La adopción de las fichas y la distribución del cliente
compatible siguen pendientes.

**2026-09-14 — alcance del consumidor de kits (código local).** El despacho de
`drivetrain_kit` ya no usa el evaluador de bielas, ni su resultado general ni el
detallado. Una fila de contenido de cadena disparaba una descripción `1x · Mid`
tomada de la bicicleta y pedía una transmisión trasera sin que el kit la
incluyera. Ahora conserva cautela por las fichas de sus componentes y las
uniones del conjunto pendientes. Regresión reproducida antes del cambio,
83 pruebas de servicio y analizador aprobados; la prueba focal también pasó
con el sobre real de filas. Esto no implementa evaluación mecánica por miembro
ni demuestra ejecución/distribución del nuevo cliente. Continuidad y límite:
`docs/development/product-specs-research-2026-09-05/member-profiles-integration-2026-09-14.md`.


**2026-09-06 — requisitos de ficha, no aprobación mecánica.** Migración
`20260906200000`: las plantillas pueden declarar condiciones tipadas de
aplicabilidad/completitud y opciones locales, validadas en SQL y Dart. El motor
mecánico conserva su contrato de relaciones: que una pregunta aplique no
aprueba un montaje. El catálogo de 105 plantillas propuesto sigue en revisión y
no debe usarse como señal de cobertura completa. Ver el contrato de fichas y el
checkpoint global de saneamiento para estado aplicado y gates de llenado.

**2026-09-07 — lectura exacta de fichas.** La migración `20260907010000`
publica editor y referencias v2 con decimales escalares y límites como texto,
junto con la plantilla y revisión en una instantánea SQL. El editor conserva
las entradas exactas hasta el escritor agregado. Los lectores v1 y sujetos
`bike`/`job_bike` permanecen intactos; el taller debe adoptar su transporte
tipado antes de atribuir esta precisión a sus propias comparaciones.


**2026-09-07 — coherencia entre filas de ficha (0200 aplicado/verificado en producción).**
`form_contract.row_coherence` vincula por ID estable dos configuraciones dentro
la misma ficha. El DTO tipado conserva IDs y añade `row_labels` sólo como
presentación; el matcher no convierte etiquetas ni enlaces en prueba de ajuste.
`scalar_ordered_pairs` compara extremos exactos de igual unidad. Guardas
centrales y diferidas rechazan contradicción conocida, preservan el borrador
pendiente y la evidencia anterior de una lectura rechazada. El catálogo local
A/B actualizado y sus 55 casos no autorizan el llenado ni el ajuste mecánico.
Continuidad: `docs/development/product-specs-research-2026-09-05/row-coherence-integration-2026-09-07.md`.

**2026-09-07 — consumidor de frenos.** `fluid_type` ya no implica superficie
de disco ni entrada hidráulica: HY/RD y HS33 demuestran ambas separaciones.
`braking_surface` se compara sólo cuando ambos extremos la establecen; la
coincidencia deja pendientes montaje, accionamiento y modelo. Las declaraciones
schema2 aún necesitan proyección por extremo instalada/producto antes de
evaluarse aquí. Evidencia y límites en
`docs/development/product-specs-research-2026-09-05/brake-consumer-integration-2026-09-07.md`.

**2026-09-07 — requisitos dentro de cada configuración (2200 aplicado/verificado).**
`row_conditions` conserva la indivisibilidad de una fila al determinar qué
columnas aplican, cuáles faltan y qué opciones admite esa plantilla. Campos de
otra fila o escalares no satisfacen esos requisitos. No certifica montaje por
superar la captura. La publicación se serializa con hechos/referencias; se
comprobó la carrera de producto nuevo y referencia, y su rechazo en ambos
órdenes. La corrección no altera hechos `bike`/`job_bike`. El catálogo ampliado
sigue local, sin asignaciones ni llenado; su contexto global está en el
checkpoint de saneamiento y el contrato de fichas técnicas.

**2026-09-07 — rueda frente a receta de armado.** El consumidor de productos
conserva `bike.spokeCount` como agregado sin lado. No lo copia a
`frontSpokeHoles`/`rearSpokeHoles`, ni declara incompatible una maza o llanta
por ese conteo de la bicicleta. La diferencia exige identificar la contraparte
y el armado; coincidencia de agujeros tampoco aprueba el montaje. La revisión
del largo del rayo requiere la receta y geometría por lado. La calculadora de
armado y su búsqueda por tolerancia siguen siendo consumidores separados.

**2026-09-16 — las reglas de rueda leen los sucesores.** Las plantillas de
2026-09 retiraron `hub_spacing_mm`, `spoke_holes`, `wheel_size`, `valve_type`,
`freehub_type` y `wheel_position` a `legacy`, y el lector
`get_product_spec_contexts_v1` los excluye: el consumidor de productos recibía
vacío en cada producto reemplazado. Ahora lee `hub_old_mm`, `spoke_hole_count`,
`hub_package_position`, `hub_drive_receiver_kind`, `bead_seat_diameter_mm` y
`valve_standard` primero y el original de respaldo. Tres semánticas nuevas: un
BSD medido frente a un rótulo inequívoco de la bici (`29"`/`700c` = 622,
`27.5"` = 584) es veredicto y los rótulos ambiguos siguen en cautela con ambos
números; `Núcleo estriado de cassette` refuta una bici de rueda libre roscada y
deja el estriado (HG, Micro Spline, XD) sin resolver frente a una bici de
cassette; un juego delantera + trasera se revisa por pieza y no se lee como
maza delantera. 100 pruebas del servicio (9 nuevas) en
`test/unit/bike_product_compatibility_service_test.dart`; el mismo día entraron
878 lecturas de nombre en esos sucesores. Evidencia y lo que sigue
(transmisión, pedalier y freno, 30 claves `legacy` con cambio de forma) en
`docs/development/product-specs-research-2026-09-05/workshop-compatibility-wheel-successors-2026-09-16.md`.

**2026-09-16 — transmisión, pedalier y freno leen los sucesores.** Las 44
claves `legacy` restantes del consumidor de productos (`drivetrain_speeds`,
`freehub_type`, `rear_derailleur_max_teeth`, `shift_actuation_family`,
`front_chainring_count`, `spindle_interface`, `bb_shell_standard`,
`bb_shell_width_mm`, `spindle_interface_accepted`, `fluid_type`,
`rotor_diameter_mm`…) quedan de respaldo detrás de sus sucesores. Muchos
sucesores son **filas** (`json`) y el lector los entrega como texto JSON: el
servicio los decodifica (`_specRows`) y lee el veredicto de cada fila
(`status` / `declaration_result` / `verdict`); una negación del fabricante
(«Incompatible declarado», «No compatible declarado», «Excluido por la fuente»)
refuta aunque lo demás calce. Semánticas nuevas: `sprocket_count` y las filas de
`cog_sequence` son la velocidad de cassettes y ruedas libres; el spline S/M es el
cuerpo HG y L/L2 el ruta 11/12, y `HYPERGLIDE` a secas es HG/SIS; una
configuración documentada del cambio trasero que no calza con la bici (platos,
coronas, piñón mayor mín/máx) es cautela enumerada; «Velocidades» del mando vale
por lado (2–3 platos, 5–13 coronas) y dos filas de lados distintos hacen un par;
el pedalier requerido por la biela y los montajes de caja declarados del
pedalier se comparan por configuración (conflicto sólo si todas conflictúan; el
ancho calza si alguna lo cubre, intervalo incluido); una rosca o asiento medidos
en `bb_shell_ports` nombran la caja (1.37" × 24 tpi = BSA, 41 mm a presión =
BB86/92…); la receta de rotor del cáliper se compara con el rotor de esa rueda
y la cautela de freno describe la pieza con sus propios campos. La dirección no
cambia: la bici no registra dirección ni tubo. 124 pruebas del servicio (24
nuevas). Evidencia y lo que queda (los hechos `legacy` no migran solos) en
`docs/development/product-specs-research-2026-09-05/workshop-compatibility-drivetrain-bb-brake-successors-2026-09-16.md`.

**2026-09-16 — las observaciones retiradas de rueda se proyectan a sus
sucesores.** 406 hechos en 263 productos (`20260916200000`): rodado → diámetro
ISO 5775 (los rótulos ambiguos se deciden por la notación de ancho del nombre,
decimal o fraccionaria; `24 x 1 3/8` no se proyecta), pulgadas → mm, rodado +
anchos → una fila de `tube_fit_rows`, opción retirada → opción sucesora, con la
misma fuente y sin confirmar. Rotores y pedalieres quedan fuera (prohibición de
la adjudicación de frenos; filas con `source_url` obligatoria). La forma real de
una fila es `{id, values, sources}` con números como texto: el consumidor de
productos aplana `values`. Neumático con regla propia por ISO (584 frente a
29" es incompatible), cámara y cubre cámara por ISO y filas de ajuste; la tienda
muestra «29" / 700c (ISO 622)». 127 pruebas del servicio. Evidencia en
`docs/development/product-specs-research-2026-09-05/legacy-projections-2026-09-16.md`.
Evidencia: `docs/development/product-specs-research-2026-09-05/spoke-wheel-consumer-integration-2026-09-07.md`.
# Corrección del consumidor de compatibilidad — 2026-09-07

`BikeProductCompatibilityService` despacha por identidad antes de interpretar
campos compartidos. Un atributo de freno en una maza no debe omitir su interfaz
con el cuadro/horquilla. El único `brakeType` de `BikeProfile.technicalValues`
es agregado: no prueba el sistema de cada rueda ni el alcance del trabajo, por
lo que no rechaza una manilla delantera desde un contrapedal trasero. La ficha
de diagnóstico por rueda conserva desgaste/estado, pero no aporta un modelo o
tipo de freno que permita suplantar esa carencia. El consumidor mantiene
precaución hasta contar con las contrapartes y configuraciones necesarias.

Biela, caja del cuadro y pedalier tienen interfaces diferentes. El estándar
de caja sólo se compara con otro estándar de caja reconocido; etiquetas de eje
o construcción no lo sustituyen. Una medida escalar de ancho no es una lista
exhaustiva de configuraciones de un modelo. Las alternativas aceptadas de eje
siguen necesitando el montaje completo. Un mando sin lado o Universal no se
expande a ambos extremos; la familia de indexado trasera no rechaza un mando
izquierdo. Cambiar la cantidad de platos requiere definir y validar una
conversión, sin presumir posiciones sobrantes ni convertibilidad del cuadro.

Fuentes, adjudicación de Claude y 82 regresiones del consumidor:
[consumer-scope-integration-2026-09-07.md](../development/product-specs-research-2026-09-05/consumer-scope-integration-2026-09-07.md).
Persisten los gates globales de saneamiento, publicación de metadatos y llenado.
