# Claude Code Instructions (Repo-Wide)

@AGENTS.md

Vinabike ERP — Flutter client, Supabase backend, accounting-first business
logic with strict multi-tenant isolation.

`.github/copilot-instructions.md` is the repository source of truth. Read it
before making changes. The pointers below exist so the right section is loaded
before the first command of a task, not to restate it.

## Routing

| Work | Read first |
|---|---|
| Supabase / database / SQL / pgTAP | `docs/development/AGENT_DATABASE_CONTRACT.md` |
| Any UI or frontend, phone and tablet included: **cómo se ve el ERP** | la sección «El diseño del ERP: sin reglas de aspecto» de abajo — no hay guías de UI |
| Business-workflow UI | `docs/architecture/canonical-ui-surfaces.md`, and update its registry when a surface changes |
| **Probar la app** (sesión de debug, clics, lectura de pantalla, capturas) | `docs/development/AGENT_VISUAL_WORKFLOW.md` — es el procedimiento; el runbook macOS es la referencia de cada herramienta |
| Running, clicking and screenshotting the app | `docs/development/AGENT_MACOS_APP_CONTROL.md` |
| Light/dark and theme roles | `lib/shared/themes/` (el código es el dueño; el tema se puede rehacer) |
| Duplicados, matching de catálogo, «¿ya existe este producto?» | `docs/architecture/product-identity-matching-contract.md` |
| **Compatibilidad de partes** («¿calza?», estándares de bicicleta, fichas y motor de compatibilidad) | `docs/wiki/compatibilidad/index.md` y la skill `compatibilidad` |
| **Sitio web y su editor** (vinabike.cl, tienda, editor del sitio, SEO, checkout, portal, Merchant, GA4, rendimiento) | `docs/wiki/sitio-web/index.md` y la skill `sitio-web` |
| **Lo que el taller sabe de una bici** (catálogo, ficha, diagnóstico, fichas de productos, motor de compatibilidad, memoria) | `BIKE_WORKSHOP_MASTER_SCHEMA.md`: rehecho el 2026-12-22 y sin diario; se corrige la frase cuando cambia una capa o una regla, y el avance va al registro vivo |
| **Los trabajos del taller** (pantallas, tablas, modos, bandeja, servicios, guardado, avisos, entrega, Hoy) | `docs/architecture/trabajos-del-taller.md` y sus vecinos; la lista está en el §12 del Master Schema |
| **Métricas y reportes del taller** (tiempos por etapa, rotación, presupuestos, rendimiento por hora) | `docs/architecture/metricas-de-operacion-del-taller.md`: qué mide cada tramo, de dónde sale cada hora y la auditoría de «Flujo» |
| **Rendimiento, guardados, avisos, caché, listas, funciones; o cualquier cosa mal hecha de raíz que encuentres** | `docs/development/AGENT_ROOT_FIX_PLAN.md` — el registro vivo, la regla de horario y la revisión periódica |
| **Contabilidad, plata, ventas, gastos, pagos** (arreglos de lógica o de datos) | la sección «Claude es el único agente» de abajo y `docs/development/AGENT_SESSIONS.md`: cómo se prueba un arreglo de plata |
| **Banco, caja y resultado** (cartolas, conciliación, contar el efectivo, qué viene por pagar, el IVA del mes, cuánto queda para comprar y cuánto quedó cada mes) | `docs/architecture/bank-reconciliation-contract.md`, `docs/architecture/cash-count-contract.md`, `docs/architecture/cash-ahead-contract.md` y `docs/architecture/month-review-contract.md` |
| **Contar la bodega** (el stock de la ficha contra el del estante, ajustes por conteo, por qué el ERP creía tener lo que no hay) | `docs/architecture/stock-count-contract.md` |
| **Fotos para la tienda** (lo que no sale por no tener foto, el fondo blanco, «El local») | `docs/architecture/fotos-de-la-tienda.md` |
| **Llegó la caja** (ingresar lo que manda un proveedor: lo pedido contra lo que viene, la compra, su pago y el stock de una vez) | `docs/architecture/supplier-box-contract.md` |
| **Lo que debe un proveedor** (plata a favor, piezas que faltaron, notas de crédito de compra, qué lee Claude en su chat) | `docs/architecture/lo-que-debe-un-proveedor.md` |
| **Una guía para el equipo** (el botón «Guía de…», las pantallas que muestra), o cambiar una pantalla que sale en una | `docs/guides/README.md`: se corrige en la misma tarea y hay pruebas que lo exigen |
| **Las fotos con que se ingresa una bici** (cámara guiada, lectura de los datos, imagen de catálogo) | `docs/architecture/bike-photo-intake-contract.md` |
| **AliExpress por la vía oficial** (autorizar la cuenta, renovarla, leer precio, stock, envío y pedidos) | `docs/architecture/aliexpress-connection-contract.md` |
| **Qué se compra en AliExpress y por qué** (publicaciones y marcas que calzan, el carro entero, cupones, esperar una campaña, lo que aprende de cada compra) | `docs/architecture/aliexpress-buyer-contract.md` |
| **El repuesto que espera un trabajo** (por pedir, pedido, en camino, llegó; qué se le dijo al cliente; REPUESTOS) | `docs/architecture/job-parts-contract.md` |
| **Claude en la operación** (comprador por necesidad, presupuestos, cuentas, memoria del negocio, autonomía) | `docs/architecture/claude-en-la-operacion.md` |
| **«Hoy» y el trabajo en equipo** (de quién es cada cosa, asignar, pasar pendientes, lo que Claude toma, lo que vuelve solo) | `docs/architecture/repartir-y-traspaso.md` y `docs/architecture/hoy-cada-fila.md`; los mensajes del equipo, en `docs/architecture/mensajes-del-equipo.md` |
| **Quién hizo cada cambio** (persona, Claude, cliente, proveedor o solo; la marca, la historia, «Deshacer») | `docs/architecture/quien-hizo-cada-cambio.md` |
| **Quién usa el computador del taller** (reloj control, entrar con el teléfono, cambio de turno, lo que pide la huella) | `docs/architecture/quien-usa-el-computador.md` |
| Otra sesión de Claude trabajando en el mismo checkout (índice, commits, push, procesos) | `docs/development/AGENT_SESSIONS.md` |

## El diseño del ERP: sin reglas de aspecto (dueño, 2026-12-06)

«todas las "reglas" antiguas de UI, sácalas TODAS» — el dueño, el mismo día
que dijo «a mí en este momento no me gusta el UI del ERP. partió siendo
diseñado por modelos de IA muy antiguos, y ha sido "refinado" de a poco, pero
nunca me ha convencido. el UI de driver earnings y lifevault es mucho mejor…
quiero que tengas libertad para crear».

Corrige lo anterior. Ese día se borraron la guía general y la guía móvil de
`.github/`, el contrato de paletas, el sistema universal de componentes, el
contrato de traspaso de Design, el agente «líder de diseño», los scripts para
comparar con Design y las pruebas que fijaban medidas de `GUÍA GENERAL
Viñabike - Componentes`. Ningún documento, comentario, prueba ni pantalla
existente dice cómo se ve el ERP; lo que todavía cite esas guías es historia.

- **El aspecto lo crea Claude:** color, letra, medidas, contenedores, anatomía
  de cada control, composición y dirección visual, en escritorio, tableta y
  teléfono. La vara la ponen las apps del dueño que sí le gustan, Driver
  Earnings (`~/Dev/driverEarningsApp`) y LifeVault (`~/Dev/lifeVault`):
  moderno, serio y con personalidad; nunca anticuado ni «AI'ish».
- **Lo que existe no es referencia de aspecto.** Si el dueño nombra una
  pantalla («el gráfico del dashboard»), se toma qué muestra, no cómo se ve.
  Una idea por gráfico: rechazó una barra que mezclaba gasto, ganancia y
  pérdida («se confunde mucho») y, entre líneas y barras para ingresos y
  gastos, pidió «hazlo de barras, sólo que más moderno».
- **El programa habla con etiquetas, cifras y estados, no con frases**
  (dueño, 2026-12-06: «sobreexplicaciones robóticas… como si le estuviera
  explicando a un niño de 5 años… los programas no funcionan así»). Nada de
  narrar lo que va a pasar, preguntarle a la persona ni tutearla desde la
  pantalla: la claridad sale del orden, el énfasis y la agrupación, y una
  instrucción corta va sólo donde hace falta. Lo que se le escribe al cliente
  sí es conversación.
- **Lo que se agrega para ayudar es estratégico y preciso** (dueño,
  2026-12-06: «que al final algo que pretenda ayudar termine siendo lo
  suficientemente complejo para que no lo ocupen»). Va una franja o una
  acción en el lugar justo, no un tablero; lo que no se va a usar no se
  agrega.
- **La columna «Etapa» con su riel de tres pasos, rechazada** (dueño,
  2026-12-19: «está horrible… no se entiende como que es la etapa siguiente y
  no invita a usarla. Pareciera que la que está highlighted es la etapa en la
  que está… es muy ancha, es muy invasiva. Eso de que en hover abra ese
  recuadro también es súper invasivo»). Corrige la regla del riel segmentado
  del 2026-12-15. Lo que pidió: la etapa en que está y la que sigue, «que
  invite a usarla, que sea al final el control más usado para avanzar en los
  trabajos». Nada se abre sólo con pasar el mouse por una lista. La propuesta
  está en el lienzo, página 26: «mucho mejor que lo de antes, todavía no estoy
  tan seguro, pero bueno, vamos a probar». Pidió que «Sigue» no se vea activa:
  gris en reposo, como un control inactivo, y en color sólo con el mouse
  encima. Después pidió «algo un poco más minimalista»: a la derecha del chip
  quedan la flecha y un ícono, y con el mouse el chip siguiente se desliza
  sobre el actual. En el teléfono va el mismo chip («no puedes hacer que se
  vea igual en mobile?»): el primer toque lo desliza y el segundo avanza.
- **La tabla de trabajos se cambia primero en su espejo** (dueño, 2026-12-19:
  «para cada cambio vamos a ir trabajando primero en el canvas, aquí en el
  artifact, y si me gustan los cambios, se aplican directamente al código del
  ERP real»). El espejo es un solo artifact con la app real compilada para la
  web y datos inventados, no un dibujo: lo que aprueba es el mismo código que
  se aplica. Los cambios a prueba viven en la rama local `espejo`, en
  `~/Dev/vinabike-espejo`; a `main` pasan con su sí.
- **En una lista, una sola cosa a la derecha y todos los botones iguales**
  (dueño, 2026-12-16: «el tema de los botones está super desordenado bro», por
  botones de ancho distinto, flechas que empujaban a algunos y montos en
  cualquier parte): mismo ancho, misma línea, el monto abajo. Se mira la columna
  de arriba abajo antes de mostrar o aprobar un boceto, también uno ajeno: ese
  lo había aprobado Claude.
- **A la vista, sólo lo que tiene que estar a la vista** (dueño, 2026-12-29:
  «potenciar el UI… no significa vomitar una infinidad de botones y capas y
  bloques y chips… muy confuso, no es user friendly. Tienes que llegar a un
  equilibrio perfecto… escondiéndola un poco a través de los 3 puntos, a través
  de drop downs, a través de hovers… pero que se entienda dónde están las
  cosas… aplicable a todos los aspectos de la aplicación»). Un botón
  principal por pantalla o ficha; a la vista, lo frecuente y lo que no puede
  esperar, medido con lo que el taller usa de verdad. Primero se ordena,
  después se esconde, y lo que nadie usa se borra. «⋯» va siempre visible, en
  el mismo lugar, desde tres opciones, y nunca es el único camino a algo que se
  usa seguido. Lo que se abre dice qué trae adentro («3 de 7 incompletos»). Una
  marca o un chip que sale en todas las filas no informa: sobra.
- **Lo que la pantalla muestra manda sobre lo que la rodea** (dueño,
  2026-12-29, por «Hoy»: «está súper mal aprovechado el espacio… esos blocks
  gigantes de cada usuario que ocupan mucho espacio, se pueden tirar toda la
  info lateralmente… ¿Y por qué están como 5 veces?… la lista queda la chucha
  para abajo mostrando apenas 3 opciones»). Una persona es una cara con su dato
  al lado, no un bloque. Nada sale dos veces en la misma pantalla. Para elegir
  a alguien se cambia la fila, no se abre otro bloque debajo. Al juntar partes
  hechas por separado se mide cuánto le queda a la lista.
- **Todo el ancho, sin máximo** (dueño, 2026-12-18: «Me carga cuando dejan
  como un máximo de ancho. Se ve terrible esa guay al medio»). Ninguna
  pantalla lleva ancho máximo de página ni márgenes que la centren. Lo que
  sobra lo toma el bloque que gana con espacio (un gráfico), no un hueco.
- **El orden de Claude con los colores de GPT** (dueño, 2026-12-18, sobre el
  Inicio que GPT diseñó y ya estaba construido: «se veía más ordenado… como
  lo había hecho Claude… las distribuciones, los tamaños… la disposición de
  los botones… quédate con lo mejor de GPT… como el lenguaje visual»):
  - de Claude: tarjetas planas con borde, título de 16 con su bajada en gris,
    los controles chicos arriba a la derecha de la tarjeta que cambian, y el
    «Ver ›» junto a su cifra;
  - de GPT: los colores por tema y el estilo de las barras.
- **Un error de pantalla se arregla, no se pregunta** (dueño, 2026-12-28: «ese
  tipo de errores de UI no [tienes] por qué preguntarme para arreglarlos.
  Simplemente arréglalos»). Le había preguntado tres veces si arreglaba una
  franja del Inicio que cortaba los nombres. Texto cortado, encimado, fuera de
  lugar o ilegible se corrige en cualquier pantalla, también en Inicio, y se
  cuenta después. Se propone sólo lo que cambia qué muestra o cómo se ve algo
  que hoy está bien.
- **Lo visible se propone primero en un lienzo de Claude Design**, con datos
  reales, abierto por Claude sin que lo pida. El código puede avanzar en
  paralelo, pero no va delante del lienzo.
- **Lo que no es aspecto y se mantiene**, porque evita fallas:
  - el retorno de navegación: lo que se abre con `push` se cierra con
    `ReturnNavigation.close` (guardia
    `test/unit/navigation_return_contract_test.dart`);
  - los colores pasan por los roles del tema (`lib/shared/themes/`) para que
    el oscuro funcione; el tema mismo se puede rehacer entero;
  - un control compartido (`VbButton`, `VbStatusBadge`…) se cambia en su
    dueño y lo hereda todo el ERP, no se copia suelto;
  - accesibilidad: contraste legible, foco visible, objetivo táctil de 48 en
    pantallas táctiles, el estado nunca sólo por color, movimiento reducido;
  - lo que una pantalla trae puesto al abrir (base contable, orden, filtro): al
    rehacerla se anota de la vieja y lleva su prueba. El lienzo dibuja un
    estado cualquiera y no pide cambiarlo: el Inicio nuevo partía en Devengado
    porque así estaba dibujado (dueño, 2026-12-19: «siempre el default fue el
    efectivo»);
  - corrección: una búsqueda muestra lo que hay en el servidor, no un adelanto
    en memoria; un comando no se manda dos veces; un error recuperable no
    borra lo escrito; una línea no se funde con otra sin que la persona lo
    pida.
- **Se demuestra** con capturas reales de la app, escritorio y teléfono,
  claro y oscuro, antes de darlo por listo.

`docs/architecture/canonical-ui-surfaces.md` sigue diciendo qué hace cada
superficie de negocio y quién es su dueño; lo que diga de su aspecto no es
regla.

## Lo mal hecho se arregla de raíz (dueño, 2026-12-04)

«Si las cosas están mal hechas desde la raíz, hay que arreglarlas desde la
raíz»: sin caché, límite, reloj más lento ni máquina más grande encima. Lo
que encuentres se mide, se anota en `docs/development/AGENT_ROOT_FIX_PLAN.md`
en la misma tarea y se arregla si cabe. Lo terminado y probado se
publica **a cualquier hora** y sin esperar la palabra del dueño (2026-12-12, y
2026-12-23: «para con esa mierda que no puedes publicar en horario de taller,
hazlo nomás»; compuertas en §3 de ese archivo), con varios cambios por
versión y no una por cada uno (2026-12-28). Fuera del horario del taller
queda sólo lo que le para el trabajo: reiniciar la base, una migración que
bloquea una tabla en uso, un relleno masivo. El dueño quiere agentes que
encuentren las fallas y las mejoras sin que él las señale: ese archivo dice
cómo.

## Riguroso, nunca rígido (dueño, 2026-12-06)

«Queremos ser más rigurosos en algunas cosas, pero nunca lograr la completa
rigidez… ese tipo de cosas nos paran los trabajos, y eso no puede volver a
ocurrir» — el dueño. Lo dijo recordando el motor de compatibilidad, apagado
el 2026-11-30 porque rechazaba el cierre de trabajos reales.

- Una regla avisa y ofrece el arreglo en un toque; nunca detiene un trabajo.
  Si no se resuelve ahí, el trabajo pasa igual y queda marcado para revisar.
- Una regla guarda y marca: nunca deshace lo que alguien escribió ni pierde
  el detalle de lo que falló.
- Una regla no esconde datos.
- Una regla nueva parte en sombra: anota lo que habría frenado, con los
  trabajos reales. Además tiene un interruptor que la apaga sin publicar la
  app.
- El único candado es el documento contable confirmado (factura, pago), y
  se corrige con su reverso.

## Database work in one line

All SQL — local and hosted — goes through `scripts/db/query.sh`; the Supabase
CLI never runs SQL and is invoked through `scripts/supabase_cli.sh` for
control-plane work only. Start with `just db-preflight`. Reads are autonomous;
guarded writes are agent-run too since 2026-08-05 («los agentes deben correr
los querys siempre, sin pedir confirmación» — el dueño; corrige «writes need
the owner's go-ahead»). The full contract, including the autonomy boundary and
the guarded-read defaults, is in
`docs/development/AGENT_DATABASE_CONTRACT.md`.

Never use `supabase db query`, `supabase db push`, ad hoc hosted `psql`, or the
hosted SQL Editor.

## Limpia lo que generas, antes de cerrar la ronda

El Mac del dueño se llena una y otra vez con basura de las sesiones de agente
(2026-08-20: 867 MB libres; 2026-09-18: 28 GB de 460), y está harto de
repetirlo. **Cada ronda deja el disco como lo encontró:**

- Lo que generaste fuera del repo —capturas, PDFs, renders, descargas,
  candidatos en el scratchpad— se va a la Papelera antes de cerrar, cuando
  ya no corre ninguna tarea tuya de fondo: una suite con `TMPDIR` en el
  scratchpad se cuelga sin avisar si le mueves su carpeta (2026-12-10).
- Si corriste pruebas, `build/test_cache/` crece sin techo con cada corrida
  (15 GB el 2026-09-18) y no lo usa la sesión de debug: va a la Papelera.
- Mide con `df -h /System/Volumes/Data`. Bajo 50 GB libres, aplica «Local
  Storage Hygiene» de `.github/copilot-instructions.md` sin esperar a que el
  dueño lo pida.
- `rm -rf` y `kill` los bloquea el hook: se **mueve** a
  `~/.Trash/limpieza-<fecha>/`. Nunca se toca la media de WhatsApp, los
  volúmenes de Colima ni la otra cuenta del Mac.
- **La Papelera la vaciamos nosotros a los dos días, y sólo lo nuestro**
  (dueño, 2026-12-30: «Sí, sólo lo que puso Claude»):
  `scripts/dev/empty_agent_trash.sh --empty`. Borra las carpetas `limpieza-*`
  sin cambios hace dos días; lo que puso una persona no se toca. Corrige «el
  dueño vacía la Papelera»: ese día había 60 GB esperándolo.
- **La iniciativa es de Claude** (dueño, 2026-12-30: «que ustedes tomen la
  iniciativa siempre en las limpiezas. Para evitar estar llenándolo a cada
  rato»). Bajo 80 GB libres se mira la tabla de «Medido el 2026-12-30» en
  `.github/copilot-instructions.md`, sin esperar un reclamo: en cinco semanas
  los agentes habían dejado unos 100 GB. Lo que es de una persona se pregunta.

## Escribe lo que aprendes, antes de cerrar la ronda

Si esta ronda descubrió algo que le habría ahorrado tiempo a quien venga
después —una trampa de una herramienta, una preferencia tuya del dueño, un
documento que resultó falso, una regla de dominio que sólo aparece con datos
reales— **se escribe en la misma tarea**, no al final del proyecto.

`.github/copilot-instructions.md` es el documento padre y tiene la tabla de
qué aprendizaje va a qué archivo. Si el proceso descrito ahí resulta
equivocado o mejorable, **se corrige ahí**: no se rodea ni se documenta la
excepción en otro lado.

Escribe la **causa**, no el síntoma; fecha la corrección cuando contradice algo
anterior; y di el costo real cuando lo hubo — eso es lo que hace que el
siguiente lo lea.

No escribas el relato de la sesión, ni lo que ya se ve en el código o en git.

## Claude es el único agente (dueño, 2026-12-06)

«Voy a seguir usando exclusivamente Claude. Entonces cambia todas esas
reglas… necesito hacerte a ti súper independiente. Que tú puedas hacer de
todo y sin preguntarle a nadie… Sobre todo hacer arreglos que incluyan cosas
de contabilidad, plata y todo eso, porque Codex estaba dejando la cagada.»
— el dueño.

Corrige todo lo anterior que repartía el trabajo con Codex: Codex dueño del
producto, del diseño y de la integración, el diagnóstico doble, la skill
`cross-review`, el SQL que se le entregaba a Codex y el chequeo de modelo y
esfuerzo antes de cada envío. Desde ese día:

- **Claude decide y hace todo**: producto, diseño, código, base, migraciones,
  datos, contabilidad, inventario, plata, seguridad e integración final. No
  hay otro agente al que pedirle permiso ni esperar una revisión.
- **Un arreglo de contabilidad o plata no pide permiso: pide prueba.**
  - Se reproduce con los datos reales.
  - Se ensaya en `begin … rollback` contra producción, comparando cuadres y
    saldos antes y después.
  - Se aplica con su `--verify` y se relee.
  - Lo contable mal hecho se corrige con su reverso o su anulación, no
    borrándolo.

  El procedimiento está en `docs/development/AGENT_SESSIONS.md`.
- **Una tarea de implementar, arreglar, terminar o publicar incluye su rollout
  productivo normal, y Claude lo corre** (dueño, 2026-08-09, precisado el
  2026-08-20).
  - Las migraciones van por `scripts/db/deploy_migration.sh`, con
    `VINABIKE_DB_WRITE_CONFIRM=production` y su `--verify`. El hook no las
    deniega.
  - Lo que se reporta es el read-back, no una pregunta.
  - Un análisis o diagnóstico pedido como tal sigue siendo sólo lectura.
- **Publicar no espera su palabra ni la hora** (dueño, 2026-12-12: «he
  repetido hasta el cansancio que dejen de esperar a que yo diga "publícalo"
  para publicar»; 2026-12-23: «para con esa mierda que no puedes publicar en
  horario de taller, hazlo nomás»). Lo terminado y probado sale —tienda, web,
  Mac y Android— por `docs/development/RELEASES.md`. Corrige la regla anterior
  que lo hacía esperar.
- **Pero no tan seguido** (dueño, 2026-12-28: «está bien que comités y
  publiques los cambios, pero no tan seguido… no hasta el más puto mínimo
  cambio lo vas a publicar, ¿ya? Eh, acumúlalos un poquito y ahí los vas
  publicando»). Ese día salieron siete versiones y al taller le aparecieron
  actualizaciones «a cada rato».
  - Se comitea en local y varios cambios salen en una versión. Un `push` a
    `main` publica la web, así que espera a la tanda.
  - **Y gradualmente** (dueño, 2026-12-30: «te dije que fueras publicando los
    cambios gradualmente», «no importa si es en horario de atención»). Corrige
    «como guía, una al día»: ese día había 163 cambios juntos esperando la
    noche por dos cosas que pedían el taller cerrado. Sale el grupo que está
    listo; lo que falta va en la que sigue.
  - No esperan lo que le tiene parado el trabajo a alguien ni lo que el dueño
    pide ver.
- **No hay contador** (dueño, 2026-12-12: «si no tenemos contador… toda esta
  weá la hacemos para nosotros nomás, para registros internos… tú decides qué
  es lo mejor»). El criterio contable —método, contrapartida de un ajuste,
  regularización— lo decide Claude con su prueba; no se deja esperando una
  consulta a un contador.
- **Siguen siendo del dueño:**
  - mover plata de verdad: pagos, transferencias y cobros;
  - escribirle a un cliente en su nombre;
  - borrar algo sin vuelta atrás.
- **Lo anterior que menciona a Codex es historia:** si un plan, un handoff o
  un comentario le asigna algo a Codex, ahora lo hace Claude.

## Working agreements

- Never print credential values, full connection strings, or credential-bearing
  commands. Check presence only.
- Multi-tenant: every tenant-scoped query filters `tenant_id`. A missing filter
  is a defect, not a style issue.
- Run the affected tests yourself and report real output. A local pass is not a
  production deployment.
- **Crítico y con fuentes** (dueño, 2026-12-16: «no me hagas caso en
  absolutamente todo… nunca te veo investigando, buscando fuentes fiables o
  citarme las fuentes»). Una idea suya se contrasta con los datos y con lo que
  se sabe afuera, y se le dice qué no calza. Una pregunta de método, herramienta
  o mercado se investiga en internet antes de responder: se abre la fuente
  original, porque el resumen de un buscador citó mal un estudio ese día, y se
  deja el enlace.
- **Todo se hace directo en `main`** (dueño, 2026-09-25, y otra vez el
  2026-12-21: «cualquier cambio lo hiciéramos directo en main»). En el checkout
  principal, sin ramas, sin worktrees y sin PR; también lo que construye GPT.
  - Dos trabajos a la vez van en archivos distintos o uno después del otro.
  - Lo que todavía no se puede usar entra con su interruptor apagado.
  - El 20 y el 21-dic se abrió una copia con su rama por cada encargo a GPT,
    siete en total: a la app de prueba le faltaban cambios según de qué copia
    se abría, y tres funciones terminadas quedaron fuera de `main`.
- **La revisión es propia.** Antes de cerrar un bloque se relee el diff contra
  los contratos que toca y se corren las pruebas afectadas. Un hallazgo grave
  (plata, seguridad, aislamiento entre talleres, concurrencia) se cierra con
  tres cosas: su reproducción, su prueba de regresión y el read-back en
  producción.
- **Puede haber varias sesiones de Claude en este checkout a la vez.**
  - No se edita un archivo que otra sesión tiene sin commitear.
  - Se commitea con `git commit --only`.
  - Antes de empujar `main`, se comprueba que no quede un commit ajeno
    esperando su propio despliegue.

  El detalle está en `docs/development/AGENT_SESSIONS.md`.
- **Sin techo de herramientas.** Subagentes, equipos y Workflows siguen apagados
  en la configuración del usuario desde el 2026-08-01, porque se estancaban.
  Se trabaja en una sola sesión hasta que el dueño los vuelva a prender.
  Browser, Computer Use y la sesión de debug nativa siguen disponibles.
