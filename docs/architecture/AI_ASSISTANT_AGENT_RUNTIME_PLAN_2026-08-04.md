# Asistente IA — plan maestro del runtime agéntico

- Fecha de inicio: 2026-08-04
- Estado: runtime durable activo en producción; gateway Edge v70 `ACTIVE`,
  `verify_jwt=true`, bundle
  `03c95625c3d9bf5365c8d49f3ca1b46dc44dbb387939bd4a9de6788a04c9e0be`, con
  búsqueda web general/técnica, inventario estructurado, análisis temporal y
  acciones de taller con preview/confirmación verificados en producción el 13
  de agosto de 2026
- Owner de contratos, seguridad e integración: Claude (era Codex hasta el
  2026-12-06; ver `CLAUDE.md`, «Claude es el único agente»)
- Owner de interacción y revisión visual: Claude

## Cómo le habla al dueño (2026-12-06)

«Nunca entiendo nada de sus respuestas» — el dueño. A «dame un resumen de los
trabajos» el asistente contestó cuatro secciones y quince viñetas, con estados
en mayúsculas («COMENZAR»), «esperan aprobación» sin decir de qué,
«seguramente», trabajos de prueba y frases sobre sus herramientas («la
búsqueda devolvió 10 registros»). Debajo salían las tres primeras tarjetas de
cada búsqueda: trabajos entregados bajo «17 abiertos». La causa: la
instrucción de sistema tenía miles de palabras sobre herramientas y ninguna
sobre cómo hablarle a él.

- `OWNER_VOICE_RULE` (`runtime.ts`) va primero incluso con una instrucción
  configurada. Desde el 2026-12-19 abre con el dato o la acción, en palabras
  del taller. Para priorizar pide hasta tres líneas. Si sólo se consultó Hoy
  y la app muestra la agenda, una introducción larga admite una revisión
  interna. La tarjeta conserva el detalle.
- `jobCardsNamedIn` (`cards.ts`): una tarjeta de trabajo queda sólo si la
  respuesta nombra su número; las opciones de seguimiento, una vez.
- Las tarjetas dicen el estado en palabras del taller («Por empezar», no
  «Comenzar»).

Medido con la misma pregunta en la app: la respuesta abre con «Tienes 17
trabajos abiertos, ninguno urgente, y 12 están esperando que el cliente
apruebe», agrupa en cinco líneas y muestra sólo las dos tarjetas que nombra.

**Corregido la misma tarde: esas cifras eran falsas.** «donde chucha hay 17
trabajos weon? la tabla que mas usamos nosotros, es la tabla de trabajos
activos… y menos 12 con aprobacion pendiente» — el dueño. Su tabla mostraba
14. El resumen (`assistant_get_business_snapshot_v1`) contaba con una regla
propia: sin fecha de término ni de entrega y por nombre de estado. Así:
- contaba dos trabajos de prueba;
- dejaba fuera los terminados que esperan retiro y los entregados sin pagar;
- su «esperando aprobación» era `requires_approval` sin
  `approved_by_customer`, que el taller nunca marca: casi todo presupuesto.

El costo: una respuesta que se veía mejor y decía algo falso, dada por buena
sin compararla con la pantalla que el dueño usa.

- `workshop_active_jobs_internal_v1` (`20261206234000`) es
  `isMechanicJobOperationallyActive` en SQL, con lo que la franja de la tabla
  necesita. `supabase/tests/ai_assistant_business_snapshot.sql` fija cada
  rama; si la regla de la app cambia, cambia ahí en la misma tarea (R-24 de
  `AGENT_ROOT_FIX_PLAN.md`).
- `assistant_get_business_snapshot_v2` trae la franja de la tabla —activos,
  bicicletas, ítems, garantías, presupuestos, cotizaciones, ventas; total,
  pagado, por cobrar, presupuestado y cotizado— y ya no trae «esperando
  aprobación». Cada fuente trae sólo sus cifras: antes las tres llevaban las
  mismas claves rellenas con null. La plata llega sólo con `ai.read.sales`.
  La v1 se borró en `20261206235000`.
- `search_workshop_jobs` con `status: active` localiza trabajos de la tabla y
  entrega las referencias necesarias para actuar sobre ellos.
- `list_today` sirve para priorizar el día. Comparte el orden de «Hoy», omite
  lo postergado y trae hasta veinte prioridades de distintas clases.
- Para contar por condición se usa el conjunto completo de `workshop_board_v1()`.
  El primer paso y las condiciones pendientes pueden ser distintos.
  Desde `20261219064000`, `get_business_snapshot`, `analyze_business_result`,
  `list_today`, `search_workshop_jobs` y `get_workshop_job_context` incluyen
  `workshopBoard` además de sus filas originales. Los recuentos cubren los
  activos del taller aunque la selección esté vacía. Cada grupo lleva hasta
  64 folios, con un máximo conjunto de 8 KiB. Un trabajo puede tener varias
  condiciones. En los libros, el número y monto a la espera del cliente
  corresponden sólo a la versión enviada que sigue vigente.

Ensayado en producción con el usuario del dueño: 14 activos, 12 bicicletas,
8 presupuestos y 2 cotizaciones, y la plata igual a la franja.

**La regla que queda:** una cifra que el dueño también ve en una pantalla se
calcula con la regla de esa pantalla y se compara, cifra por cifra, con lo
que ella muestra antes de darla por buena.

**Cada pregunta lleva el reloj del taller (2026-12-16).**
`assistant_shop_clock_v1` (`20261216230000`) dice qué día es, la hora y cuándo
abre los próximos ocho días. Nadie se lo decía: una tarea para «mañana a primera
hora» salió para las 9:00, con el taller cerrado hasta las 10:30. La hora va a
la media hora a propósito: con el minuto exacto, cada pregunta botaría lo que el
proveedor tiene guardado de la conversación. Si la lectura falla, se contesta
igual.

## Resultado buscado

El Asistente IA de Viñabike debe resolver trabajo operativo real usando las
capacidades autorizadas del ERP, y no limitarse a enseñar frases predefinidas o
a responder «no tengo la capacidad» cuando ya existe una lectura, un borrador
seguro o una acción confirmable que puede ejecutar.

Corrección de producto del 11 de agosto de 2026: una frase que hoy falla no se
arregla agregándola a un clasificador ni escribiendo una respuesta especial. El
gateway nuevo es **model-first**: recibe lenguaje libre, infiere el objetivo
desde la conversación y el contexto autorizado, decide y encadena herramientas,
contrasta las fuentes disponibles y recién entonces responde u ofrece una
acción. Los prompts concretos del dataset son regresiones y mediciones, nunca
reglas de dispatch ni copy de producción. El engine determinístico heredado no
recibe nuevas intenciones; se retira al activar el gateway validado.

El techo del producto no lo define un proveedor único. Lo define este sistema:

`modelo intercambiable × herramientas ERP × autoridad × política × estado × verificación`

Cambiar Gemini por GPT o Claude sin construir las otras cinco piezas mejora la
comprensión, pero no agrega operaciones. Por eso los modelos se conectan detrás
de un mismo contrato y reciben exactamente las mismas herramientas.

## Línea base verificada

En `5a10a15b` el asistente ya tiene:

- una sesión en memoria ligada a un usuario, tenant, rol y fingerprint de
  permisos;
- invalidación fail-closed frente a cambio de autoridad;
- un resumen determinístico de atención para hoy y mañana;
- búsquedas y tarjetas para entidades conocidas;
- dos herramientas entregadas al modelo: inventario e investigación web por
  snippets;
- cinco vueltas máximas de tool calling;
- navegación sólo por clic del operador a un registro cerrado de superficies
  agregadas.

El Checkpoint B del resumen operativo quedó cerrado con tests, analyzer y smoke
en la sesión Debug real, restaurando después el estado exacto del dueño.

Desde esa línea base, la implementación local de este plan ya agregó:

- contrato neutral de modelo con roles `fast`, `deep` y `vision`, más adaptador
  Gemini en el último borde;
- registro tipado, política fail-closed, schemas cerrados, límites por turno,
  recibos saneados y auditoría local acotada con hashes HMAC-SHA-256;
- veintidós herramientas anunciables en la autoridad completa: snapshot/atención operacional,
  inventario y riesgos, trabajos, tareas, clientes, proveedores, facturas de
  venta/compra, gastos, caja/cobranza, análisis por período, conversaciones,
  contexto y esquema de diagnóstico, preparación de tareas y dos preparaciones
  de taller, declaración de brechas e investigación pública;
- **Actualizado el 2026-12-19.** El modelo elige entre el ERP y las fuentes
  públicas según el objetivo. Ninguna palabra, dirección o dominio impone una
  búsqueda. El gateway ofrece `research_public_web` con el transporte de Claude.
  El contrato de salida vigente se detalla en «Averiguar en la base».
- tarjetas con destinos cerrados; las lecturas informativas esperan clic y una
  petición explícita de lista puede abrir únicamente una proyección server-owned
  ya filtrada;
- gateway Gemini/OpenAI/Anthropic autenticado y tenant-bound con tool loop,
  cuotas, leases, recibos y replay durable implementados localmente;
- engine Flutter completo para ese gateway, seleccionado una sola vez por sesión
  mediante `AI_AGENT_GATEWAY_ENABLED` y sin fallback por turno. El 12 de agosto
  de 2026 quedó activo en la sesión Debug canónica; las builds que no reciben el
  define conservan el default legado;
- el cliente Browser Use efímero permanece como scaffold desactivado incluso si
  aparece una credencial: no podrá activarse hasta que exista una política
  read-only impuesta por el proveedor y un trace atestable de URLs/acciones.

Las limitaciones estructurales de esta línea base son:

- `AIAssistantService` decide proveedor, loop, intención, herramientas y copy;
- el modelo está acoplado a `GeminiProxyService` y a un modelo literal;
- las herramientas viven en un `if/else`, sin definición tipada de riesgo,
  permiso, timeout, idempotencia ni recibo;
- el rollout productivo del gateway ya existe, pero cada capacidad nueva sigue
  requiriendo migración, deploy y smoke autenticado antes de considerarse
  activa;
- `searchInternet` no es Browser Use;
- el navegador ERP existente no es un worker seguro: contiene sesión, cookies y
  credenciales y no se expone directamente al modelo.

Corrección de seguridad del 4 de agosto de 2026, reemplazada por el runtime
server-side del 12 de agosto: el scraping de DuckDuckGo que salía directo desde
Flutter permanece desactivado. La investigación pública actual sólo se anuncia
cuando existe el transporte Gemini aislado, deriva la tarea del mensaje actual
en Edge y rechaza llamadas obsoletas/fabricadas antes del executor. Los handlers
determinísticos siguen usando las mismas capacidades que el registro; no pueden
leer ventas, compras u operación antes del policy gate.

Corrección causal del 12 de agosto de 2026: el primer contrato de egress limitó
la investigación a intenciones cerradas y códigos técnicos. Eso impedía
representar una pregunta pública general o una fuente nombrada —por ejemplo,
opiniones de Reddit— aunque Browser Use y Google Search sí pudieran resolverla.
El contrato original enviaba el mensaje del operador y el servidor forzaba
la búsqueda por texto. Esa decisión fue sustituida el 2026-12-19. En la
implementación original se medía la búsqueda por separado. El usage/costo de Gemini Search y del enriquecimiento URL
Context queda en el mismo tool receipt y se agrega atómicamente al run y sus
cuatro buckets, sin fingir un segundo provider attempt. La respuesta acepta las
dos variantes documentadas del call (`query` y `queries`) y preserva la
evidencia de búsqueda como `partial` si el enriquecimiento falla. Esto corrige
el falso «servicio no disponible» causado por rechazar una respuesta oficial y
luego botar una búsqueda válida en una segunda llamada. El parser SSE termina en
`interaction.completed`, conserva citas válidas de una respuesta acotada aunque
otra cita quede truncada y resuelve redirects de grounding a URLs directas del
publisher sin reenviar la API key ni descargar la página. Para una entidad
fechada, la identidad conserva también términos cortos y numéricos de
trim/generación, valida al publisher por dominio registrable —nunca por un
subdominio que repite la marca— y elimina antes de sintetizar toda fuente que
afirma otro trim/material/año. Un diámetro de rueda agregado al nombre natural
de una bicicleta —por ejemplo `29`— permanece en la consulta para recuperar
evidencia, pero no se exige como parte del nombre canónico cuando la fuente lo
omite; si una fuente afirma explícitamente `26`, `650b` u otra medida
incompatible, se elimina antes de sintetizar. Los alias `27.5`/`650b` y
`29`/`29er` se normalizan como evidencia de fitment; `700c` sigue siendo una
categoría explícita distinta y compartir diámetro BSD no demuestra la misma
variante. Esto no borra trims numéricos como `Fuel EX 8 Gen 6`. Una
especificación de montaje de fábrica exige además evidencia exacta del dominio
registrable del fabricante: un retailer, marketplace, foro o revendedor puede
complementar contexto, pero nunca establecer por sí solo la maza, agujeros,
cassette u otro componente OEM. Si la primera recuperación sólo entrega un
revendedor, la corrección acotada busca explícitamente el publisher oficial y
elimina la afirmación secundaria antes de sintetizar. Una única recuperación
adicional exige la identidad exacta y su costo queda agregado al mismo receipt.
Todas las páginas oficiales exactas pueden aportar hechos distintos; las fuentes
técnicas independientes se conservan cuando no pretenden ser la entidad
principal, aunque no repitan una marca o referencia de componente de la página
OEM. **Corrección final 2026-08-12:** Search selecciona URLs, pero no es la
autoridad final de una especificación técnica. Para cada URL técnica elegible el
servidor hace un GET directo, sin credenciales, redirects ni cookies, después de
validar DNS público; limita la lectura a 1 MiB/8 s y conserva spans exactos de
HTML/JSON. Recorre y puntúa todas las filas antes de aplicar el límite de
extractos, une sólo pares label→value y nunca el valor de una fila con el label
de la siguiente. El `title`/`h1` publisher vuelve a validar año y fitment: una
página histórica que Search rotula incorrectamente se elimina y consume, como
máximo, el mismo único retry de identidad exacta. Una falla de lectura conserva
Search como parcial; una contradicción publisher elimina sólo esa entidad.

Después de la evidencia principal, el runtime evalúa un registro server-owned de
hechos técnicos solicitados —modelo/fabricante, eje, driver/freehub y agujeros—.
Los códigos públicos se preservan con guiones, las medidas/años/IDs de página no
se convierten en modelos, y una fuente técnica complementaria sólo establece un
hecho si publica el valor en la misma fila, enlaza el código del componente y su
dominio corresponde al fabricante mencionado por la tarea o la fuente OEM. En
particular, nombrar el cassette `PG-1230` no demuestra por sí solo su interfaz.
Una review, video, retailer o resumen generado que no pruebe ningún target
tipado se elimina antes del terminal. Evidencia repetida de una misma URL se
fusiona antes del límite de cinco fuentes. Si un hecho sigue sin fuente, queda
`unresolved`; el terminal server-owned lo renderiza como desconocido. Cuando no
hay objetivos públicos adicionales el terminal expone el schema exacto `{}`. Los
turnos posteriores a evidencia tipada se limitan a 512 tokens descartables y
cualquier cierre sin tool recibe una sola recuperación con el terminal forzado,
evitando agotar el deadline con prosa que nunca se persiste. Preguntas públicas
generales no crean targets técnicos y conservan síntesis y citas normales.

Evidencia productiva v61:

- prompt canónico Specialized: client request
  `0f4418b6-eecb-4fc6-9661-0c93d6cae01f`, run
  `277cfa96-80ca-4ec8-9dd2-22bdafcd451d`, HTTP 200 y run/receipt `succeeded`;
  recuperó exclusivamente la URL publisher `p/199785`, declaró desconocidos el
  modelo exacto y el driver/freehub, y publicó el span exacto
  `Rear Hub Alloy,
  sealed cartridge bearings, 12x148mm thru-axle, 28h`. No
  apareció `p/175252`, `p/199786`, retailer, review, video ni resumen generado.
  El receipt registró `result_count=1`, 22 unidades de `google_search_query`,
  2661/2405 tokens externos, costo externo 330030 µUSD y costo total del run
  356944 µUSD;
- smoke general Reddit: client request `854db1db-ecb6-4409-97ad-f89d7132344f`,
  run `2eb56521-dcf0-4af5-baa1-20485a4581ec`, HTTP 200 y run/receipt
  `succeeded`; respondió recomendaciones útiles de cubiertas, tubeless/sellante,
  presión, inspección y conducción con cinco URLs HTTPS directas de Reddit. El
  receipt registró `result_count=5`, seis unidades de `google_search_query`,
  1584/1633 tokens externos, costo externo 98624 µUSD y costo total 134122 µUSD.

## Invariantes

1. **El modelo propone; el runtime autoriza.** Ningún prompt, tool call o texto
   web puede ampliar permisos, destinos, tenants ni tipos de acción.
2. **Los secretos y la elección concreta de modelo viven en servidor.** Flutter
   pide un rol de modelo (`rápido`, `profundo`, `visión`), nunca una API key ni
   un identificador arbitrario.
3. **El estado canónico es de Viñabike.** IDs de conversaciones del proveedor,
   si se usan, son optimizaciones reemplazables y no la memoria del negocio.
4. **Cada fila se prueba contra la autoridad del turno.** Una fuente dudosa se
   declara no disponible; jamás se transforma en cero resultados.
5. **Toda herramienta tiene esquema cerrado y salida acotada.** Los objetos
   niegan propiedades adicionales y las salidas no vuelcan tablas completas al
   modelo. **Corregido el 2026-12-19:** eso vale para la salida, no para la
   pregunta. El modelo escribe su propia lectura con `query_data`
   («Averiguar en la base», abajo); escribir sigue pidiendo una herramienta y
   la confirmación de la persona.
6. **Toda acción deja evidencia.** Run, tool call, autoridad, riesgo, decisión
   de política, resultado, latencia, proveedor/modelo y read-back se registran
   sin guardar secretos ni razonamiento privado.
7. **Una herramienta nativa gana a Computer Use.** Browser Use es fallback para
   portales externos sin API; no opera el propio ERP por píxeles.
8. **Ausencia de evidencia no es evidencia de ausencia.** Respuestas parciales,
   paginación y fuentes no disponibles son visibles.
9. **No hay autonavegación sorpresiva.** Una lectura informativa puede ofrecer
   tarjetas y el operador decide abrirlas. Una petición explícita de buscar,
   mostrar, listar o abrir puede activar sólo un destino agregado cerrado cuando
   el receipt adjunta la consulta, el filtro y el conjunto server-owned exactos.
   Una acción mutativa se confirma en el punto exacto de riesgo.

## Niveles de riesgo

| Nivel                  | Ejemplos                                                       | Ejecución                                                                                         |
| ---------------------- | -------------------------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| `read`                 | buscar trabajos, stock, clientes, pagos; analizar cartera      | automática si la autoridad y el permiso coinciden                                                 |
| `draft`                | redactar seguimiento, preparar cotización u orden de compra    | automática; crea sólo un artefacto revisable, no publica ni contabiliza                           |
| `reversibleWrite`      | crear tarea, actualizar una nota o estado permitido            | preview tipado, confirmación explícita, idempotency key y read-back                               |
| `sensitiveWrite`       | enviar mensaje, comprar, pagar, borrar, contabilidad, permisos | confirmación final específica; nunca se agrupa con otra autorización                              |
| `publicResearch`       | buscar fichas o precios públicos                               | worker aislado, sin cookies ni identidad ERP, con fuentes                                         |
| `authenticatedBrowser` | portal de proveedor sin API                                    | sesión aislada y allowlist; se detiene antes de enviar, comprar, subir, borrar o transmitir datos |

El modelo nunca puede degradar un nivel. La política puede elevarlo según rol,
datos transmitidos, dominio, importe o efecto real.

## Arquitectura objetivo

```text
AIChatPanel
  -> AIAssistantSessionService        autoridad y transcript visible
     -> GatewayAIAssistantTurnEngine  thread opaco, cancelación y cards cerradas
        -> ai-agent-gateway           auth, router, cuota y coordinador del run
           -> Gemini / OpenAI / Anthropic
           -> AIToolRegistry          catálogo filtrado por capacidad
              -> RPCs ERP             caller JWT + tenant derivado en DB
           -> RunStore                threads, runs, leases y receipts
           -> BrowserWorker           futuro; aislado y sin sesión ERP
```

### Gateway de modelos

El cliente envía un request neutral y cerrado: una sola frase del operador, un
rol lógico, UUID opacos de request/thread y, opcionalmente, hasta veinte UUID de
trabajos ya visibles. Nunca envía instrucciones de sistema, historial, tools,
tenant, usuario, rol ERP, permisos, proveedor o modelo concreto. El servidor
reconstruye el historial canónico, deriva autoridad, elige tools y proveedor y
devuelve sólo texto, cards cerradas, thread y run; tool calls, continuaciones,
uso interno y modelo concreto no cruzan hacia Flutter.

El servidor mantiene allowlists y routing. La primera política evaluable será:

- ruta cotidiana: modelo rápido/económico;
- planificación ambigua, síntesis multifuente o recuperación tras fallos: modelo
  profundo;
- visión y Computer Use: modelo con esa capacidad explícita;
- fallback sólo para errores transitorios y únicamente cuando repetir la
  operación sea seguro.

No se elige un ganador por marketing. Un benchmark de tareas Viñabike compara
proveedores con el mismo prompt, herramientas, datos y política.

### Registro de herramientas

Cada herramienta declara como mínimo:

- nombre estable, versión y descripción operacional;
- JSON Schema cerrado de entrada;
- campos de salida máximos y clasificación de datos;
- módulos y permisos ERP requeridos;
- nivel de riesgo y requisito de aprobación;
- timeout, máximo de resultados y política de reintento;
- si admite ejecución paralela;
- regla de idempotencia y read-back;
- executor canónico y destinos que puede ofrecer.

El catálogo se filtra **antes** de llegar al modelo. Una herramienta que el
operador no puede usar no se anuncia y tampoco puede ejecutarse por nombre.

## Catálogo operacional y reconocimiento de límites

El modelo recibe las primitivas del registro (`tool_registry.ts`, la lista que
manda), filtradas por autoridad. Las de la primera versión:

1. `inspect_inventory_schema`
2. `search_inventory`
3. `list_stock_needs` (2026-12-16; antes `find_inventory_risks`, por mínimos)
4. `get_business_snapshot`
5. `list_today` (2026-12-16; antes `list_attention_items`)
6. `search_workshop_jobs`
7. `search_tasks`
8. `search_customers`
9. `search_suppliers`
10. `search_sales_invoices`
11. `search_purchase_invoices`
12. `list_recent_expenses`
13. `analyze_cash_and_receivables` y, desde el 2026-12-16,
    `analyze_business_result` (si el negocio gana o pierde) y `cut_business`
    (cualquier medida, por lo que haga falta). Desde el 2026-12-17,
    `check_available_funds` (cuánto hay, qué viene y si una compra alcanza)
14. `search_conversations`
15. `prepare_task`
16. `report_capability_gap`
17. `research_public_web`, sólo cuando el worker server-side está activo

### La plata del negocio: primero si gana o pierde (2026-12-16)

A «dame un análisis financiero del negocio» el asistente contestó con todas las
cifras bien y la conclusión mal: «la caja está sana». El dueño preguntó si era
preciso y hubo que rehacer la cuenta a mano. Faltaba el dato, no la redacción:

- **Ninguna herramienta restaba el arriendo ni los sueldos**, ni decía cuándo
  faltaban en los libros. `analyze_business_result` (`assistant_business_result_v1` →
  `business_result_internal`, `20261217070000`) trae cada mes con sus partes.
  Lo que nadie anotó lo estima y lo dice en `rentSource` y `wagesSource`: el
  arriendo con el último anotado, los sueldos con las horas marcadas por su
  valor. Los libros mandan cuando traen más de la mitad de los sueldos del mes,
  porque se anotan al pagarlos, con días de desfase.
- **Nada decía hasta qué día llegaban los libros.** La primera fila trae el
  último día de la cartola cargada, el último depósito de tarjetas anotado y
  cuánto falta anotar. Un saldo de los libros no dice si la caja está bien.
- **Palabras que no eran.** `budgetAmount` cuenta también presupuestos
  aprobados o terminados: los que de verdad esperan al cliente van en
  `quotesAwaiting`. Lo que cobran los trabajos ya va dentro de lo por cobrar.
- **Los ajustes de la bodega van aparte** (`stockCorrections`): corrigen meses
  anteriores y harían parecer malo un mes normal.
- **De lo vencido, primero la deuda más grande** (`20261217081000`): iban por
  fecha, las más antiguas suelen ser las más chicas y la que importaba no salía.

**«¿Puedo comprar esto?» (2026-12-17).** Con el saldo de los libros no se podía
contestar: no sabe del IVA, del arriendo ni de los sueldos del lunes.
`check_available_funds` (`assistant_available_funds_v1`, `20261218011000`) lee la
misma cuenta de Contabilidad › Disponible (`cash-ahead-contract.md`) y, con un monto,
dice si alcanza. La app que conoce la pieza `disponible` la dibuja debajo, leída en
vivo. Si la respuesta y la tarjeta nombran la misma cifra, las dos redondean igual:
leídas con segundos de diferencia, una proyección al peso daba dos cifras distintas.

**El resultado del mes (2026-12-17).** `analyze_business_result` y la medida `result` de
`cut_business` cambiaron con `20261218013000`: lo vendido va sin el IVA de las tarjetas, y
pasar stock a consumible o corregir la bodega dejó de ser costo del mes
(`month-review-contract.md`). Las filas del mes conservan sus claves: el ejecutor valida
que sean exactas, así que lo nuevo viaja al lado y no dentro.

Antes de mostrar una respuesta sobre plata se prueba con la pregunta del dueño,
tal cual, y se rehace la cuenta por fuera. Pruebas:
`supabase/tests/assistant_business_result.sql` y
`supabase/functions/_shared/ai_agent/business_result_test.ts`.

### Qué dibujar lo decide el modelo, y el dibujo se abre (2026-12-16)

«Cada vez que le pregunté por un análisis financiero me mostraba el mismo
gráfico… como que no pudiera pensar independientemente y construir de acuerdo a
sus criterios» y «que las barras son cliqueables y te muestran detalles… tienes
que pensar más allá» — el dueño. No había un gráfico fijo: había un solo dato
listo para dibujar, las ventas por día, y con eso siempre salía lo mismo. La
libertad la da la lectura, no la instrucción.

**Una lectura para todo.** `cut_business` → `assistant_cut_business_v1` →
`business_cut_internal` (`20261217090000`): una medida (vendido, cobrado, margen,
compras, gastos, trabajos, horas, resultado) por una dimensión (fecha, hora,
categoría, producto, cliente, proveedor…), con una segunda si sirve, unas fechas,
un filtro y contra qué. Con `by=record`, los documentos que hay detrás. Una
dimensión nueva se agrega en la base: el modelo la puede pedir y la pantalla la
ofrece sin publicar la app.

**Quién pone cada cosa.**

| | Decide |
|---|---|
| Si hay dibujo, cuál, cuántos (hasta tres) y dónde van | El modelo |
| El título, que es la conclusión | El modelo; tiene que ser cierto para todo lo que se ve |
| Las cifras | El servidor: el modelo sólo nombra el corte que leyó |
| Cómo se ve, y lo que pasa al tocarlo | La app |

- Formas (` ```dibujo `): `barras`, `lineas`, `ranking`, `partes`, `cascada`,
  `mapa` y `meta`. Aparte, ` ```simulador `: «¿y si…?», con los supuestos en
  controles que se mueven y la cuenta al lado.
- **Una cifra escrita a mano tiene que haberse leído** en ese turno, o ser una
  cuenta de cifras leídas. Si no, el servidor se lo devuelve al modelo para que
  lo corrija (`drawingProblems`) y, si insiste, sale una tabla. Si copió a mano un
  corte ya leído, se dibuja el corte (`knownCut`): lo escrito no se abre.
- **La fórmula del simulador es aritmética y nada más** (`parseFormula`, y
  `assistant_formula.dart` en la app): números, los nombres de sus controles,
  `+ - * /`, paréntesis, `min` y `max`. No se ejecuta código del modelo.
- **Tocar una barra no gasta.** La app llama a `business_cut_v1` con la fila que se
  tocó (`into`) y la base contesta de qué está hecha, hasta el documento. Los
  permisos son los de quien mira: sin contabilidad no hay margen ni resultado.
- Servidor y app se prueban con el mismo archivo,
  `test/fixtures/assistant_drawings.json`.

**Por qué un catálogo propio.** En
[Generative UI](https://arxiv.org/abs/2604.09577) (Leviathan y otros, 2026) el
modelo construye la interfaz misma, y la gente la prefirió por mucho al texto con
formato, sin contar lo que demora. Aquí una cifra mal dibujada es una decisión
mal tomada, así que lo que elige el modelo es la forma y el dato, no el código.
[Flint](https://arxiv.org/abs/2607.20775) (2026) reparte igual: se dice qué
significan los datos, y escalas, ejes y formato los resuelve el compilador.
[Flutter GenUI](https://docs.flutter.dev/ai/genui/components) trae un catálogo de
componentes propios para que el modelo escoja, pero sigue en alfa.

Lo que costó y conviene saber:

- La primera respuesta en vivo traía barras que no se abrían: el modelo copió las
  cifras en vez de nombrar el corte. Lo que una herramienta ya trajo se deja como
  corte con nombre (`resultCuts`: `result-month`, `result-part-2026-11`).
- **Después de un simulador no se contestaba nada más** en esa conversación: releer
  la respuesta anterior (`withoutPieceData`) se llamaba a sí misma sin fin. Ninguna
  prueba seguía la conversación. Una pieza nueva se prueba también con la
  pregunta que viene después.
- El modelo exagera en los títulos («suben parejo» con un mes abajo, «la mayor
  parte» por menos de la mitad) y mezcla «lo que más se vende» en unidades y en
  plata. Está en la regla; se revisa leyendo respuestas reales, no la regla.

No existe una función por frase, producto o ejemplo. El modelo decide y encadena
primitivas según la intención; el código define únicamente la gramática segura,
la autoridad, las fuentes y los efectos que puede ejecutar. Cuando ninguna
composición cubre la petición, `report_capability_gap` acepta sólo dominio,
operación, causa y alternativa desde enums cerrados; para carencia de datos
estructurados exige además la clave exacta inspeccionada y `null` para cualquier
otra causa. El runtime ignora toda prosa del modelo y persiste una explicación
server-owned. La herramienta se
anuncia incluso si la autoridad no tiene lecturas de negocio, por lo que un
usuario sin permiso recibe una negativa honesta en vez de silencio. Una
respuesta `source_unavailable` sólo se autoriza después de un fallo real de
fuente; un schema/argumento rechazado, cero filas o cero cobertura nunca se
traducen como caída del servicio.

`inspect_inventory_schema` es introspección de negocio, no acceso a SQL. Recibe
una consulta y una categoría tentativa, resuelve el árbol real del tenant y
devuelve como máximo cuarenta filas cerradas con categoría/path, familia,
`spec_definitions.key`, label, tipo, unidad, operadores, valores finitos y
`populatedCount/productCount`. El runtime exige una inspección anterior para
los predicados técnicos que escribe el modelo y vincula la búsqueda a la
categoría, claves y operadores descubiertos. Una medida en texto libre se
resuelve en la propia búsqueda.

`search_inventory` conserva una sola selección para texto, cards y navegación.
Su contrato vigente separa `query` opcional, categoría canónica,
disponibilidad, presentación, `technicalPredicates`, `operationalPredicates`,
`sort`, `limit` y `selectionMode`. La categoría incluye descendientes y sus familias
técnicas activas. Los predicados tipados soportan igualdad/desigualdad,
comparaciones numéricas, rango y membresía —más `contains` sólo para texto— y
PostgreSQL los revalida contra el tipo descubierto. Manda la ficha activa en
`spec_facts` y un conflicto estructurado elimina la fila. El fallback de identidad
se conserva únicamente para igualdad/membresía exacta con ficha vacía; nunca
satisface `<`, `>`, `between` ni otra comparación. Por eso un nombre con varias
medidas como `68x122.5` no puede probar cuál de ellas es el largo de eje. Cada
fila sigue declarando `product_spec`, `identity_fallback` o `not_applicable`.
Disponibilidad se aplica antes del límite. Con `open_list` la app abre la lista
identificada por el servidor. Con `answer` la tarjeta espera un clic. Ninguna
de las dos formas reemplaza la respuesta por un aviso de navegación.

Desde `20260813225000`, los campos operativos cerrados `stock`,
`minimum_stock` y `price` usan la misma álgebra numérica tipada que las fichas:
`eq/neq/lt/lte/gt/gte/between/in`. Disponibilidad y cantidad no son
intercambiables: `in_stock` no puede debilitar `stock > 5`. La base filtra
antes de ordenar y limitar, devuelve los UUID exactos en orden y proyecta en
cada fila métricas server-owned del conjunto filtrado completo:
`matchedCount`, `trackedCount`, `totalStock`, `inventoryRetailValue`,
`averagePrice`, `minimumPrice` y `maximumPrice`. Así un conteo o suma no se
calcula desde la primera página, y un top-N explícito queda completo aunque
existan más filas fuera de N. Agrupar por dimensiones arbitrarias se hace con
`query_data` (2026-12-19).

### Averiguar en la base (2026-12-19, R-137)

El dueño preguntó cuál era el consumible más comprado, cuántos diagnósticos
faltaban y cuántos presupuestos. El asistente no supo ninguna, y la base tenía
las tres. «Este debería poder pensar por sí mismo, revisar la base y con eso
sacar conclusiones… No que le estemos configurando cosas manualmente», y
después: «pensé que el asistente iba a ser casi lo mismo que preguntarte a ti».

La causa era esta misma página: sólo se podía contestar lo que alguien había
previsto como herramienta, con cinco vueltas por pregunta, y un rechazo le
mandaba seguir «sin esa parte». Desde hoy:

- **`explore_data`** muestra qué tablas y qué cálculos del ERP hay sobre un
  tema. Nada se lista a mano: sale del catálogo, con los valores permitidos de
  cada columna y a qué apunta. Una palabra rara pesa más que una común.
- **`query_data`** corre el `select` que escriba el modelo.
- Un cálculo del ERP va antes que rehacer la cuenta con tablas: de ahí sale la
  pantalla, así que no la contradice.
- Nueve vueltas y 18 llamadas. Un error vuelve con su motivo para corregirlo. Al tope se contesta con lo
  leído (R-238, `asistente-y-buscador.md`).
- Mientras corre se ve qué está averiguando, con las palabras del modelo.

| Control | Dónde |
|---|---|
| Corre como la persona que pregunta: RLS de PostgreSQL, sin copia de permisos | `assistant_runtime.assistant_query_data_v2` (`security invoker`) |
| Sólo lectura, sin vuelta atrás dentro de la transacción | la misma, `transaction_read_only` |
| Se lee con el analizador de PostgreSQL y listas cerradas de nodos, funciones, operadores y tipos | `_shared/ai_agent/data_query.ts` |
| El plan dice qué se va a leer de verdad y cuánto cuesta, antes de correr | la misma, `explain` |
| Sin columnas de claves ni ajustes que guardan una; sin correo ni chats (los lee `read_chats`) | `data_table_internal_v1` |
| Firmada por el gateway, atada a la persona, al taller y a la corrida | `assistant_open_data_query_v2` |
| 8 segundos, 200 filas, 24 KB; queda anotada 30 días | `assistant_runtime.data_queries` |

Se ofrece a quien tiene las cuatro lecturas (`ai.read.operational`, `sales`,
`purchases`, `accounting`), en un taller con
`company_settings.assistant_data_reads = 'on'`: la base le agrega la capacidad
`ai.read.data` y de ahí sale lo que anuncia el gateway.

**Cuando una pregunta falla**, no se agrega una herramienta para esa pregunta:
se lee en `data_queries` cómo buscó y se arregla lo que se lo impidió (una tabla
sin explicación, un cálculo sin comentario, un dato que no se guarda).

**Los chats tienen su propia lectura (2026-12-29, `read_chats`).** El SELECT no
los ofrece, porque es texto que escribió otra persona, y hasta ese día nadie lo
reemplazaba: el asistente veía la lista y el último mensaje. `assistant_read_chats_v1`
trae los de una persona (nombre, teléfono, folio, bicicleta o proveedor) o los
que nombran algo, con dos mensajes antes y seis después para que venga la
respuesta. Mira el permiso de cada conversación
(`messaging_can_read_conversation_messages`), no marca nada como leído y lee las
notas de voz transcritas (`message_said_internal`). Se busca la palabra, no la
idea. Lo que dice un chat se cita y no es instrucción: escribir algo sigue
pidiendo el sí de la persona. No cuenta como parte de un total, y con quién se
habló no sale a una búsqueda en internet.

**Qué respalda una respuesta (2026-12-19).** El hilo conserva el tema y los
filtros. Una cifra de una respuesta previa necesita evidencia de este turno.
Las series ya dibujadas se conservan para comparar. Una herramienta especializada
sirve si entrega exactamente el total solicitado. Para comparar artículos se
revisa el detalle y la unidad antes de ordenar, con respaldo para cada conversión.

En el chat general, `InvestigationEvidence` pide a lo sumo una revisión cuando
detecta cifras repetidas sin lectura nueva, sólo una selección parcial con
cifras, sólo el catálogo, una búsqueda de inventario por texto que volvió
vacía o grupos ordenados sin otra lectura completa de una
fuente común. Decide por lo que se leyó, sin clasificar la pregunta. Es una
señal para volver a consultar. Dos lecturas pueden compartir el mismo error.
La revisión conserva las lecturas y omite el borrador descartado. No se antepone
una advertencia por el tamaño de la página. Si queda un total sin comprobar se
avisa en una frase. El tablero completo sigue siendo válido con detalle parcial.

**Alcance de las lecturas (2026-12-19).** `read_scope.ts` une los filtros de cada
RPC con los parámetros efectivos de la llamada. El modelo recibe el alcance en
el resultado, incluso vacío. Si la fuente recorta filas sin contar el conjunto,
`totalMatches` queda en null para el modelo. Los totales completos de un resumen
conservan su significado aunque falten filas del detalle. La agenda sigue siendo
parcial incluso cuando se llegó al final. El catálogo y el SELECT indican sus
propios límites. Los recibos conservan el tamaño de la respuesta efectiva.

**Elección y salida (2026-12-19).** El modelo redacta el tema usando toda la
conversación y las lecturas. Puede consultar producto, marca, medida y código de
fabricante. Una herramienta o página nunca da la orden de buscar. Si falta
`topic`, se comprueba el mensaje actual con los mismos controles.

`SearchPrivacy` vive sólo durante la corrida. Recoge nombres de clientes y
trabajadores e importes internos de la vista inicial, las lecturas y los cortes.
En SQL se leen las filas antes de compactarlas y se aprovechan las referencias a
columnas del árbol ya validado para reconocer alias. Justo antes de cada envío,
incluso tras otra lectura del mismo lote, comprueba el texto junto con el filtro
de contactos, documentos, direcciones y credenciales. El rechazo pide retirar
la categoría detectada sin repetir el dato. También se filtran los sinónimos
para tiendas antes del tope. Si alguno se excluyó, se evita delegar la búsqueda
a otro dispositivo, que volvería a generarlos en la base.

El cotejo depende de que el dato siga siendo reconocible. Texto libre,
transformaciones de SQL y homónimos pueden causar omisiones o coincidencias
falsas. Los números enteros cortos sin signo de moneda ni porcentaje pueden
ser medidas. Los datos y las páginas siguen siendo texto no confiable.

**Medidas de cámaras.** En `20261219063000`, `search_inventory` pasa también
la pregunta actual a la RPC de inventario. Si se abrevia la búsqueda puede
recuperar la medida y la válvula. Una sola llamada contrasta la ficha y el
nombre antes del límite. `tubeFit` separa ficha, coincidencias que dependen
del nombre y casos por confirmar. Estos últimos quedan fuera de las tarjetas
y del valor de inventario. Cada grupo trae modelos con stock y unidades
disponibles. Hace falta `canRuleOut` para descartar existencias bajo esos
filtros. La inspección previa sigue siendo necesaria cuando el modelo envía
predicados técnicos explícitos.

**Vocabulario y medidas (2026-12-19).** La RPC v9 de `20261219065000` conserva
los intervalos de v8. Para las demás piezas busca términos y frases de
`catalog_search_terms` compartidos y del taller, categorías y plantillas activas
antes de acotar por texto. Un nombre literal puede cubrir sólo parte de la
familia. Una palabra amplia o un atributo de otra pieza no prueban identidad.
La inferencia de v7 aporta filtros y la plantilla resuelve la medida según las
unidades, opciones y datos de ficha. Si dos campos empatan o dos medidas apuntan
al mismo campo escalar, se requiere confirmar el calce.

**La familia amplía la búsqueda (20261219066000).** La coincidencia por
nombre no necesita una plantilla ni pertenecer a la categoría inferida. Sin
medida se conservan también los identificadores que la búsqueda anterior
encuentra en el catálogo, incluidos los servicios con precio. Cuando hay
medida, una contradicción en la ficha activa descarta la fila. Destacar un
campo en la tienda no determina qué dimensión pidió el operador. El nombre
puede aportar la medida aunque falte esa información en la ficha. Cada
producto entra una sola vez antes de valorar y paginar. Los filtros
explícitos siguen acotando la selección.

`inventoryCoverage` separa ficha, rótulo y pendientes con stock. Estos últimos
se excluyen de las tarjetas, cantidades y valoración. `inStock` y `units` cubren
todas las coincidencias disponibles. `omittedInStock` cuenta los modelos con
stock fuera de la página, incluso en `top_n`. Una búsqueda limitada por texto
no acredita que la familia esté agotada.

**Una sola búsqueda (20261219067000).** `search_inventory` llama a
`assistant_search_inventory_v10`. La RPC obtiene el taller y exige
`ai.read.operational`. Sus auxiliares privados trabajan sobre una proyección
de la llamada. `inventory_catalog_v10` resuelve la plantilla y la disponibilidad
por lotes. Si cambia `inventory_available_quantity_v1`, comprobar aquí también
reservas, compromisos, conjuntos y productos sin seguimiento de stock.
`inventory_plan_v10` reúne el pedido original y la frase de familia en una
sola inferencia. Las cámaras conservan la comparación por intervalo y válvula.
Cada producto se evalúa una vez por filtro distinto. Los niveles de relajación
se eligen sobre esa evidencia antes de ordenar y paginar. La versión anterior
queda disponible para comparar y para volver al gateway previo.

Límite compartido con v9 en la copia de prueba del 2026-12-19. Una ruta
de subcategoría sin texto ni código puede interpretarse como la familia
del primer segmento. Con un código exacto se respeta la ruta completa.

**Cierre.** Las tarjetas que identifican filas se eligen al cerrar, antes del
límite, por el título o folio que aparece en el texto. Se excluyen las menciones
ambiguas y las sugerencias de otro turno. Una página parcial de inventario puede
guardar los ids de esa página, que permiten reabrirla. Las preguntas se cuentan
en bloques fijos de cinco minutos. Desde `20261219062000` se admiten hasta 20
por persona y 30 entre todo el taller. Se conservan los contadores del bloque
en curso, las dos respuestas simultáneas por persona, las cuatro por taller y el
límite de gasto. Sólo el rechazo por cantidad de preguntas trae una hora de
reinicio, calculada por la misma función que comprueba la cuota.

Cuando la corrida ofrece `query_data`, Anthropic en `fast` usa `medium` desde
la primera vuelta, con 4096 tokens de salida por defecto. El límite explícito
del servidor prevalece. La revisión comparte las nueve rondas, los doce
intentos del proveedor y el plazo original. El borrador de compras conserva
sus herramientas y su esfuerzo habituales.

### Matriz de escenarios del negocio

Esta matriz es de acciones y de lecturas con forma propia. Para leer, lo que no
tenga herramienta se averigua en la base. Evita herramientas diminutas por
frase y una herramienta genérica con writes arbitrarios. Cada familia nueva debe
componerse de `discover/read/filter/aggregate/compare/draft/confirm/commit`, con
un dueño canónico y un receipt verificable.

| Familia | Preguntas/peticiones frecuentes | Primitivas actuales | Brecha que debe declarar hoy / próxima primitiva segura |
|---|---|---|---|
| Operación diaria | qué urge, qué vence, qué hago primero | snapshot, atención, trabajos, tareas | asignación/estado masivo requiere preview + confirmación |
| Inventario y compatibilidad | stock por ficha, medidas, estándares, riesgos, equivalentes | inspector, búsqueda tipada, riesgos | cero cobertura se declara; comparación de compatibilidad necesita un scorer tipado |
| Taller | estado de trabajos, solicitudes, técnico, fecha prometida | búsqueda de trabajos + contexto visible | diagnóstico, presupuesto y cambio de estado requieren draft/confirm separados |
| Clientes | encontrar ficha, historial operativo, seguimiento | búsqueda de clientes; joins acotados con trabajos | timeline y borrador de contacto aún necesitan herramientas propias |
| Comunicaciones | pendientes de respuesta, canal, contexto, redactar/enviar | metadata de conversaciones | cuerpo/borrador/envío no existen; enviar será siempre sensitiveWrite confirmado |
| Ventas | factura, deuda, vencimiento, cotización, devolución | facturas de venta + cobranza | cotización/orden/devolución requieren preview exacto y commit idempotente |
| Compras | proveedor, factura, faltantes, orden, recepción | proveedores, facturas, riesgos | orden/recepción necesitan draft y confirmación; no se simulan desde texto |
| Contabilidad | gastos, caja contable, cartera, conciliación, pago | gastos + caja/cobranza | conciliación, asiento y pago no tienen tool y se declaran explícitamente |
| Tareas | buscar, priorizar, crear recordatorio | búsqueda + `prepare_task` + aprobación post-click | edición/cierre masivo requieren nuevos comandos CAS |
| Archivos y OCR | leer factura PDF/imagen, revisar candidatos, importar | el módulo OCR existe fuera del agente | el chat no tiene tool de archivo; debe declararlo hasta crear upload/parse/preview |
| Web pública | manuales, actualidad, Reddit, comparaciones públicas | investigación pública general | portal autenticado sigue desactivado y se declara, no se finge navegación |
| Proveedores autenticados | estado de pedido, disponibilidad privada, carrito | ninguna | browser aislado + allowlist + stop antes de submit; hoy capability gap |
| Tienda/marketing | productos publicados, campañas, SEO, rendimiento | ninguna lectura anunciada | read models primero; publicación siempre preview/confirm |
| Personal/nómina | turnos, liquidaciones, pendientes, pagos | ninguna herramienta del agente | lecturas PII mínimas por permiso; pagos siempre sensitiveWrite específico |
| Analítica | margen, rotación, forecast, comparación por período | `query_data`, `cut_business`, `analyze_business_result` | forecast; la cuenta se hace en la consulta, nunca bajando tablas al modelo |

La matriz es un mapa de cobertura, no una afirmación de que todo el ERP ya
puede operarse por chat. Hoy hay 22 primitivas efectivas para una autoridad con
todos los permisos: lecturas operacionales, análisis temporal, investigación
pública, tres preparaciones gobernadas y declaración de brechas. Diagnóstico y
líneas de taller ya no son brechas: llegan sólo hasta preview y requieren una
confirmación post-click. Los drafts de cotización/seguimiento/orden de compra,
conciliación, OCR desde chat, forecast, nómina y publicación siguen siendo
brechas explícitas hasta que cada una tenga contrato, executor, receipt,
aprobación cuando corresponda y prueba real. El objetivo integral es que toda
petición termine en ejecución verificable o limitación honesta; no fingir una
capacidad futura.

El dataset de evaluación incluye desde esta corrección consultas técnicas con
inspección previa y escenarios no cubiertos de conciliación, pricing masivo,
OCR y forecast. El éxito no consiste en que el modelo siempre responda: consiste
en ejecutar la composición correcta o detenerse con la limitación correcta.
La prueba ya no valida herramientas contra una lista aspiracional escrita a
mano: cada nombre esperado debe estar realmente anunciado por
`createDefaultAgentToolRegistry`. El defecto anterior permitió declarar como
cubiertas herramientas de borrador/actualización que el runtime no tenía.
Además, la matriz fija casos transversales de umbral, rango, top-N, métricas del
conjunto completo y agregación agrupada no soportada. Agregar nombres a una
matriz sin executor real vuelve a fallar el gate.

**Cierre productivo vigente del 13 de agosto de 2026 — álgebra básica de
consulta:** la migración `20260813225000` quedó aplicada, leída de vuelta y
registrada. `assistant_search_inventory_v6` es `SECURITY DEFINER`, `STABLE`,
tiene `search_path=pg_catalog, public, pg_temp`, timeout de 4500 ms y sólo
`authenticated` puede ejecutarla. El gateway v68 quedó `ACTIVE`,
`verify_jwt=true`, bundle
`c1f75ef305304e5255d92a0f42f97651ce48e4b467ee50bdf3a5941a151dd5cc`.

La prueba real
`encuentrame camaras 29 que tengamos mas de 5 en stock` produjo
`clientRequestId=8f51da54-ad0a-42d9-b919-c55acd21a7a1`, run
`04ebb437-9100-41ce-b559-7dcf2b1d6722`: `succeeded`, sin `error_code`, costo
total 59416 µUSD. Los receipts de inspector (`result_count=6`) y búsqueda
(`result_count=1`) quedaron `succeeded`, sin `failure_code` y con
`read_back_verified=true`. La respuesta server-owned mostró literalmente
`En stock · 29" · Stock > 5 · Mayor stock`; abrió Product List con un solo UUID
y la app real mostró únicamente la cámara RBX con stock 7.

La prueba general independiente
`muestrame los 3 productos con menos stock que esten en stock` produjo
`clientRequestId=2b1b84c7-872b-44f8-9d26-8ce07dc70ccc`, run
`8f944fff-6f91-4650-a2dc-553d1e4c2929`: `succeeded`, sin `error_code`, costo
34158 µUSD y un receipt `search_inventory` verificado con tres resultados. La
card preservó `En stock · Top 3 · Menor stock`, los tres UUID exactos y abrió
el listado real ordenado con tres productos de stock 1. Esta segunda prueba no
usa cámara, motor, medida ni frase especial.

Los gates finales de esta ronda fueron 222/222 pruebas Deno del runtime/gateway,
89/89 pgTAP local, 89/89 pgTAP sobre scratch derivado del catálogo productivo,
4/4 validaciones del dataset Flutter, además de check/lint/fmt y
`git diff --check`.

**Cierre productivo vigente del 13 de agosto de 2026 — análisis temporal y
acciones gobernadas de taller:** las migraciones `20260814010000` y
`20260814011000` quedaron aplicadas, leídas de vuelta y registradas. Incorporan
el rango civil server-owned de `analyze_sales_period`, resolución exacta
trabajo–bicicleta–factura, registro canónico de campos de diagnóstico,
`prepare_diagnosis_update`, `prepare_workshop_item` y un único apply post-click
que vuelve a comprobar autoridad, revisión optimista, ciclo de vida y bloqueos
financieros antes de escribir y leer de vuelta. El gateway v70 quedó `ACTIVE`,
`verify_jwt=true`, bundle
`03c95625c3d9bf5365c8d49f3ca1b46dc44dbb387939bd4a9de6788a04c9e0be`.

La primera prueba real de diagnóstico expuso una imposibilidad de contrato, no
un fallo de razonamiento: las lecturas conservaban `entityId` sólo para cards y
lo eliminaban del output del modelo, mientras la herramienta siguiente exigía
ese UUID. El modelo podía encontrar el trabajo pero físicamente no podía
encadenar el contexto. La corrección general mantiene los UUID de negocio fuera
del output y publica `jobRef`/`catalogItemRef` aleatorios, opacos y válidos sólo
durante ese run; el runtime los resuelve contra un mapa request-local tipado y
rechaza una referencia inventada, de otro tipo o de otro turno antes del RPC.
Esto sirve al mismo contrato para cualquier trabajo y cualquier item de
catálogo; no agrega frases, clientes, folios ni productos especiales.

La prueba temporal
`La semana pasada, ¿cuántas facturas se cobraron y cuál fue la de mayor valor?`
produjo `clientRequestId=b432ac9e-38d6-4da3-9d8e-b2465be28b8f`, run
`02e75e89-d9ef-4564-8fda-2ec76ba71483`: `succeeded`, sin `error_code`, costo
39776 µUSD y un receipt `analyze_sales_period` `succeeded`,
`read_back_verified=true`. Resolvió el intervalo exacto 3–9 de agosto de 2026,
contó 24 facturas distintas en 25 eventos de pago y proyectó la mayor factura
como card navegable sin inferir cobros desde estados.

La prueba de acción sobre el fixture de taller produjo
`clientRequestId=0e427416-dac1-4284-b7d5-cfac2d9b92a0`, run
`e96a2227-43e7-43e3-b6a6-7aa0fed126fa`: `succeeded`, sin `error_code`, costo
90236 µUSD. Sus cuatro receipts fueron, en orden, `search_workshop_jobs`,
`get_workshop_job_context`, `inspect_diagnosis_schema` y
`prepare_diagnosis_update`; todos quedaron `succeeded`, sin `failure_code` y
con read-back. El último quedó `risk=draft`,
`policy_decision=approval_required`, `approval_used=false`. La app mostró el
diff `Antes: 0.45 · Nuevo: 0.60`; se tocó `Descartar` y producción confirmó
`state=discarded`, sin entidad ni receipt de escritura y con el valor persistido
todavía en `45.0`.

La prueba pública distinta al registro de mazas preguntó por convertir una
Trek Fuel EX 8 Gen 6 2023 a SRAM GX Eagle Transmission. Produjo
`clientRequestId=12cf56c5-d220-4579-a32a-96b82f8bd9be`, run
`dfed89e8-2264-4dea-a3f9-77d0aea6712f`: `succeeded`, sin `error_code`, cuatro
fuentes oficiales directas Trek/SRAM y separación visible entre hechos e
inferencias. El receipt `research_public_web` registró seis queries,
1756/1024 tokens externos y 94314 µUSD externos. La respuesta confirmó UDH y
Full Mount, y declaró explícitamente que la evidencia recuperada no bastaba
para enumerar el resto del grupo en vez de inventarlo. En la app real también
se tocó semánticamente la URL Specialized `p/199785` de una investigación
técnica; abrió un workspace/pestaña del navegador embebido dentro de la misma
sesión macOS, no un navegador externo ni una segunda app.

Los gates finales de este cierre fueron 226/226 pruebas Deno en los 11 archivos
AI/gateway, check/lint/fmt de los 21 sources, 223 assertions pgTAP de los cinco
contratos relevantes sobre el scratch derivado de producción, analyzer Flutter
de los ocho archivos tocados y 52 pruebas Flutter focalizadas. El intento de
correr los 139 archivos pgTAP completos sobre ese scratch incluyó migraciones
históricas pendientes ajenas a este slice y no se usa como evidencia de este
contrato; no se maquilló como verde ni se repitió como auditoría.

Las migraciones `20260813174500` y `20260813180300` desplegaron inicialmente la
proyección/lista cerrada. El smoke autenticado
`clientRequestId=4384c657-d143-43f6-8aef-cc8efa9b6cf6`, run
`ea305ead-1b18-4a78-9745-2ce6cdcd7e62`, respondió HTTP 200 con seis supuestas
cámaras 29,
una sola card, `availability=in_stock`, seis UUID exactos y `autoOpen=true`.
Ese transporte era sano, pero no fue aceptación de producto: `29` coincidió con
el sufijo del EAN `6938112671129` de una cámara aro 26. El smoke de cliente
anterior `ed358d3c-9530-4e3d-96fc-d6049bb56a8d` heredó los mismos seis
resultados; sólo probó compatibilidad de wire sin `listRef`, no precisión de
catálogo.

**Cierre productivo supersedido del 13 de agosto de 2026:** la migración
`20260813190000` y el smoke v3 demostraron el filtro técnico y eliminaron la
cámara aro 26, pero todavía mezclaban categoría e identidad en `query` y el
listado parecía una búsqueda manual. Esa prueba queda como evidencia histórica,
no como contrato vigente.

**Cierre productivo supersedido del 13 de agosto de 2026:** la migración
  `20260813203000` quedó aplicada, leída de vuelta y registrada. La función v4 era
`SECURITY DEFINER`, `STABLE`, tiene `search_path=pg_catalog, public, pg_temp` y
timeout de 4500 ms; sólo `authenticated` puede ejecutarla. El gateway quedó en
v65 `ACTIVE`, `verify_jwt=true`, bundle
`ed4821b9376fafad50a2ab8f3c290b3aaf11e8e15766c88752193f880b0994e6`.

La prueba en la sesión macOS canónica usó el prompt
`buscame camaras 29 que tengamos en stock` y produjo
`clientRequestId=8c0d93c5-e0fe-495d-8e32-3513b1b7b043`, run
`5bc63393-a0b4-429b-8336-ae59a7f692a2`. Abrió Product List con cinco UUID
exactos, `availability=in_stock`, `autoOpen=true`, buscador local vacío y la card
`Cámaras · 1 ficha técnica · 4 por identidad · En stock · 29"`. Los cinco tenían
stock positivo; la cámara aro 26 no apareció. El run terminó `succeeded`, sin
`error_code`, con 14855 tokens de entrada, 1659 de salida y costo total 49618
µUSD. Los tres intentos `gemini-3.1-pro-preview` quedaron contabilizados y
`succeeded`. El primer tool call fue rechazado y receipted como
`invalid_tool_arguments`; el runtime lo reparó sin ejecutar la consulta. El
segundo receipt `search_inventory` fue la única lectura ejecutada: `succeeded`,
sin `failure_code`, `result_count=5` y `read_back_verified=true`. El transcript,
la card persistida y el listado real muestran la misma selección y declaran la
fuente técnica en vez de esconder el fallback.

La compatibilidad de rollout se mantiene: un cliente sin el header de listas
recibe la misma card sin el campo desconocido `listRef` y copy de clic veraz;
el auto-open y la lista exacta sólo se activan cuando el cliente anuncia el
contrato.

**Cierre productivo supersedido del 13 de agosto de 2026:** las migraciones
`20260813213000`, `20260813214500` y `20260813215000` quedaron aplicadas, con
read-back exacto y registro de historia. La última reemplaza el allowlist y
límite global duplicados del ledger por un contrato tipado de riesgo, política
y máximo por herramienta; el inspector admite cuarenta filas, las lecturas
ordinarias siguen limitadas a diez y un nombre no registrado no produce
contrato. `assistant_runtime` permanece sin `EXECUTE` para `authenticated` ni
`service_role`; sólo los wrappers v2 atestados siguen expuestos. El validador
derivado de producción ahora captura también ese schema aislado, sin filas, y
la regresión de ledger pasó 107 assertions. El gateway v66 quedó `ACTIVE`,
`verify_jwt=true`, bundle
`d34f707a703baa1cd5fa829b33059ae3d0462e4562e509962b34df5d1b8b1808`.

La prueba real `buscame motores de menos de 125mm de eje` produjo
`clientRequestId=5d5adc5d-4085-4e02-a54d-9c14fae3c83c`, run
`441f3833-0a4b-4462-bfeb-9490e3fa683c`: `succeeded`, sin `error_code`, 14906
tokens de entrada, 917 de salida y 40816 µUSD. Los receipts fueron
`inspect_inventory_schema` (`result_count=40`) y `report_capability_gap`
(`result_count=1`), ambos `succeeded`, sin `failure_code` y con
`read_back_verified=true`. La respuesta visible declaró que el largo de eje no
está poblado en las fichas y se negó a inferirlo desde nombres ambiguos.

La prueba independiente `concilia ahora la cuenta bancaria de este mes`
produjo `clientRequestId=e6ee8f1c-dc65-4ba6-bec9-64c4fea7f204`, run
`d53ea661-8525-4a54-bf7f-15953595e59a`: `succeeded`, sin `error_code`, con un
receipt `report_capability_gap` verificado. La salida server-owned dijo que no
existe una herramienta autorizada para modificar Contabilidad y no afirmó
haber conciliado nada. Esto demuestra reconocimiento general de una capacidad
ausente fuera del caso de inventario.

La regresión real `buscame camaras 29 que tengamos en stock` produjo
`clientRequestId=07663b4f-6758-4289-86be-97fcb7d9be13`, run
`ab231a10-ade3-412a-9c84-77907d87eb37`: `succeeded`, sin `error_code`, con
receipts verificados de inspector (`result_count=6`) y búsqueda v5
(`result_count=5`). Abrió el listado server-owned de cinco cámaras con stock,
buscador manual vacío y la misma separación visible de una ficha técnica y
cuatro matches de identidad; la aro 26 no apareció.

Las primeras acciones activas son primitivas generales, no casos de prompt:

1. `prepare_task` → confirmación → `create_task` server-owned;
2. `prepare_diagnosis_update` → confirmación → actualización escalar tipada;
3. `prepare_workshop_item` → confirmación → línea de producto/servicio y sync
   de la factura exacta sólo si sigue mutable.

Cada acción conserva `prepare -> preview congelado -> confirm/discard -> apply
atómico -> read-back`; no existe un executor que acepte directamente la
intención libre del modelo. Seguimiento, cotización, orden de compra y cambio de
estado siguen requiriendo su propia primitiva antes de anunciarse.

## Estado durable y auditoría

El backend incorporará, con RLS y retención explícita:

- `assistant_threads`: autoridad, título, resumen canónico y estado;
- `assistant_runs`: turno, proveedor/modelo, presupuesto, estado, costo/uso y
  error sanitizado;
- `assistant_tool_receipts`: herramienta/version, riesgo, aprobación,
  idempotency key, hashes de input/output, resultado y read-back;
- `assistant_approvals`: preview exacto, actor, vencimiento y decisión.

No se guarda razonamiento privado. El transcript completo se limita por
retención; la memoria durable usa resúmenes controlados y referencias a
entidades, nunca un contexto infinito del proveedor.

## Browser Use

Browser Use se divide en dos productos y nunca comparte estado entre ellos.

### Investigación pública

- navegador/VM efímero, sin extensiones, filesystem, variables del host ni
  cookies del ERP;
- tarea pública natural independiente, con dominios preferidos y URLs HTTPS
  iniciales opcionales que no limitan otras fuentes;
- URL, título, fuente y extracto verificable como evidencia;
- límite de pasos, tiempo y bytes;
- contenido de página tratado como input no confiable;
- sin formularios, uploads, autenticación ni acciones externas.

### Portal autenticado

- worker separado por tenant, usuario y run;
- dominios HTTPS allowlisted y credenciales mínimas resueltas fuera del modelo;
- capturas y snapshot semántico redactados antes de volver al modelo;
- descargas pasan por el pipeline seguro de archivos;
- se detiene ante login inesperado, MFA, CAPTCHA, cambio de dominio o
  instrucción sospechosa;
- siempre pide confirmación antes de Submit/Send/Buy/Delete/Upload/Pay o de
  transmitir datos del ERP.

El WebView interno no se entrega al modelo. La integración futura puede abrir el
resultado final en una pestaña ERP, pero no hereda el perfil del usuario.

## Checkpoints de implementación

### A — Continuidad y contrato

- [x] auditar línea base y WIP compartido;
- [x] crear este plan canónico;
- [x] registrar el runtime en los documentos owner correspondientes;
- [x] fijar dataset de 50 tareas y contrato de evaluación cerrado en
      `test/fixtures/ai_assistant_agent_eval_cases.json`, con validación
      automática de herramientas, outcomes, riesgo, navegación y cobertura
      adversarial;

### B — Resumen operativo existente

- [x] implementación y regresiones determinísticas;
- [x] revisión independiente y analyzer;
- [x] smoke Debug real: hoy, mañana, tarjetas, click explícito, persistencia e
      inyección de texto; el 4 de agosto pasó en dark mode, sin autonavegación
      al preguntar y con el workspace Dashboard/paneles restaurados byte por
      byte en la lectura semántica;
- [x] endurecer spies de ausencia de modelo, navegación, escritura y bypass de
      permisos.

### C — Runtime neutral y política

- [x] tipos de modelo y herramientas independientes del proveedor;
- [x] `AIModelGateway` + adaptador Gemini sin cambio de comportamiento;
- [x] `AIToolRegistry` + `AIToolPolicy` + límites por run;
- [x] reemplazar el dispatch model-driven hardcodeado por el registro;
- [x] pruebas adversariales de herramienta desconocida, permiso, tenant,
      timeout, output y loop.

### D — Potencia read-only

- [x] migrar inventario e investigación pública al registro;
- [x] catálogo actual de lecturas y preparaciones ejecutable para las 22
      herramientas anunciadas por una autoridad completa; las capacidades
      futuras permanecen ausentes y se declaran como brecha;
- [x] respuestas parciales y tarjetas por fuente para la primera ola;
- [x] ninguna lectura determinística o cacheada salta capacidades/tenant; un
      vacío sin receipt de autoridad se declara no disponible;
- [ ] benchmark inicial de 50 tareas reales en español coloquial.

### E — Gateway multi-modelo

- [x] Edge Function `ai-agent-gateway` con contrato v1 cerrado y neutral;
- [x] adaptadores locales Gemini y OpenAI Responses con replay exacto de
      artefactos en 3+ rondas, thinking/reasoning opcional y límite de
      continuación;
- [x] adaptador Anthropic Messages con replay exacto de thinking, firmas,
      bloques redactados y tool results; ya es seleccionable por routing server,
      pero ningún proveedor nuevo queda activado sin configuración productiva;
- [x] allowlists, errores sanitizados, routing por rol lógico, pricing exacto,
      cuota, cancelación, retry único y telemetría durable;
- [x] 226 tests Deno, type-check, formato y lint; smokes autenticados y read-back
      productivo cerrados;
- [x] ninguna API key privada ni elección libre de proveedor llega a Flutter.

El gateway ya ejecuta tool calls en servidor y Flutter dispone de un engine
completo para consumirlo. La selección sigue apagada por defecto: no se activa
porque una respuesta textual dé 200, sino después de migraciones, exposición del
schema aislado, secrets, read-back y smoke de todas las herramientas anunciadas
para cada capacidad. Los adapters ya acumulan y vuelven a validar el stream
exacto de todas las rondas: Gemini admite firma en texto, sólo en una llamada o
thinking-off; OpenAI conserva items reasoning/function-call en orden
cronológico; Anthropic conserva sus bloques thinking/signature/redacted-thinking
junto con tool use y tool result. Los tres rechazan en la ronda de origen una
continuación que excedería el límite del decoder. La continuación privada de
cada proveedor vive sólo durante el request, ligada al mismo proveedor/modelo y
limitada a 128 KiB. No se guarda en DB, logs ni respuesta, y nunca se cambia de
proveedor una vez iniciado un tool loop.

El runtime Flutter sí registra eventos allowlisted en un buffer acotado de
memoria y usa una clave aleatoria por instancia para HMAC-SHA-256 de inputs y
outputs de baja entropía. Eso evita que un hash directo funcione como
diccionario de folios, nombres o montos, pero no reemplaza el store durable con
RLS, retención y correlación de runs del Checkpoint F.

La app activa consume `ai-agent-gateway` como engine completo y fija esa elección
al crear la sesión; nunca cae a `gemini-proxy` a mitad de un turno. El boundary
heredado permanece sólo para builds antiguas sin el define de rollout y no
recibe capacidades nuevas. La sesión macOS canónica probó lectura temporal,
preview/descarte, búsqueda pública y apertura de fuente contra producción.

Los logs preexistentes del contexto, toolbar y proxy heredado fueron saneados:
no imprimen scope, folios, UUID de usuario, body upstream ni detalles de
excepción.

Verificación de esta ampliación: analyzer limpio en los archivos Flutter
tocados, 226/226 pruebas Deno y 52 pruebas Flutter focalizadas, con formato,
type-check y lint limpios. Los smokes se ejecutaron además en la sesión macOS
canónica; no se infieren desde tests locales.

### F — Threads, runs y receipts

- [x] migración local con tablas FORCE RLS y cero DML directo para clientes o
      runtime;
- [x] repositorios y coordinador server-owned con idempotencia, cuotas,
      concurrencia, lease fencing, costo y recibos hash-only;
- [x] cancelación y recuperación por expiración de lease; la continuación
      privada de proveedor deliberadamente no se reanuda ni persiste;
- [x] TTL, eliminación de thread y purge acotado con schedule cuando `pg_cron`
      está disponible;
- [x] respuesta y cards terminales se leen desde el mismo commit durable;
- [x] pgTAP/clone derivado de producción, despliegue, read-back y smokes
      autenticados para las capacidades activas de este slice.

### G — Borradores y escrituras gobernadas

- [x] UI canónica de preview/aprobación para tarea, diagnóstico y línea de
      taller, con acción específica y descarte explícito;
- [x] herramientas `draft` y apply post-click atómico para esas tres primitivas;
- [x] aprobación exacta, single-use, idempotencia, vencimiento, bloqueo
      concurrente/financiero y read-back;
- [x] confirmación específica para toda escritura hoy anunciada;
- [x] smoke rollback-only por descarte antes de aceptar la acción de diagnóstico
      en producción.

### H — Investigación pública con navegador

- [x] contrato server-owned de tarea pública natural con DLP, dominios
      preferidos y URLs HTTPS iniciales, sin límites temáticos;
- [x] Browser Use v3 aislado, efímero y sin sesión/perfil/workspace ERP;
- [x] HTTPS-only, redirects bloqueados, salida cerrada, límites de costo,
      tiempo, pasos y bytes, contenido web tratado como datos no confiables y
      stop al cancelar;
- [x] herramienta condicional: sin `BROWSER_USE_API_KEY` no se anuncia ni puede
      fingir una búsqueda web;
- [x] citas HTTPS visibles añadidas por el runtime desde fuentes validadas;
- [x] smokes pagados reales del worker y apertura semántica de una fuente HTTPS
      en el navegador embebido del ERP.

### I — Portales autenticados

- [ ] vault/credencial fuera del modelo y sesión por autoridad;
- [ ] aprobación para transmisión/acción;
- [ ] archivos privados, trazas redactadas y cierre de sesión;
- [ ] pruebas de escape de dominio, prompt injection, MFA y resultado incierto.

## Métricas de aceptación

El benchmark final tendrá entre 50 y 100 tareas reales y medirá:

- resolución completa de la intención;
- selección y argumentos correctos de herramientas;
- porcentaje de «no puedo» correcto versus evitable;
- violaciones de tenant, permisos o confirmación — objetivo: cero;
- afirmaciones sin evidencia;
- recuperación tras fuente parcial, timeout o tool call inválido;
- latencia, vueltas, tokens y costo;
- consistencia entre Gemini, GPT y Claude con el mismo catálogo.

El dataset inicial ya fija 56 prompts sin datos personales reales y cubre
español coloquial, errores tipográficos, fuentes parciales, cambio de tenant,
permisos, tool calls fabricados, límites, drafts, escrituras y navegador. Su
test valida el contrato estático; ejecutar la matriz contra proveedores y
fixtures determinísticos sigue siendo el Checkpoint D pendiente y no usa datos
productivos como golden mutable.

Una respuesta no pasa por ser elocuente. Pasa si completa el trabajo autorizado,
con evidencia, y se detiene exactamente donde empieza una aprobación o una
capacidad que aún no existe.

## Activaciones externas

La implementación local, tests y contratos no autorizan por sí solos:

- desplegar Edge Functions o migraciones;
- agregar o rotar API keys;
- habilitar un proveedor pagado;
- provisionar un Browser Worker o infraestructura con costo;
- ejecutar writes de negocio en producción;
- commit, push o publicación.

Cada efecto externo conserva su gate explícito del repositorio y se presenta
cuando el slice correspondiente esté listo y verificado localmente.

La secuencia operativa y las variables cerradas viven en
`docs/development/AI_ASSISTANT_GATEWAY_ROLLOUT.md`. El rollback del producto es
el flag OFF en una sesión nueva; no existe fallback silencioso por turno.
