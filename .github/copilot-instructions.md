# 🧠 Project Overview

This is a **MULTI-TENANT SaaS ERP** for managing bikeshops. Multiple independent businesses use the same app with **COMPLETE DATA ISOLATION**. It includes accounting, inventory, POS, customer management, maintenance tracking, HR, website builder, marketing, and analytics. Built in **Flutter/Dart**, targeting **Windows, Android, Web**, and optionally macOS/iOS.

The backend uses Supabase exclusively, with PostgreSQL as the relational database, Supabase Auth for authentication (including OAuth2 support like Google login), and Supabase Storage for file management. All business logic follows an accounting-first approach, with audit-ready data structures and strong relational integrity across modules.

---

# Este documento es el padre, y se mantiene vivo (CRITICAL)

`.github/copilot-instructions.md` es la fuente de verdad del repositorio. Todo
lo demás cuelga de acá. **Si un proceso descrito acá resulta equivocado o
mejorable, se corrige acá** — no se rodea, no se documenta la excepción en otro
archivo, no se deja "para después".

### Claude decide y hace todo (dueño, 2026-12-06)

«Voy a seguir usando exclusivamente Claude. Entonces cambia todas esas
reglas… necesito hacerte a ti súper independiente. Que tú puedas hacer de
todo y sin preguntarle a nadie… Sobre todo hacer arreglos que incluyan cosas
de contabilidad, plata y todo eso, porque Codex estaba dejando la cagada.»
— el dueño.

Corrige lo que este documento y sus hijos decían de Codex desde el 2026-07:

- Codex como dueño del producto, el diseño, la base, la contabilidad y la
  integración final;
- Claude como proponente o revisor «cuando se pide»;
- el diagnóstico doble y la revisión cruzada;
- la delegación del Master Schema «a Codex y Claude»;
- `PLANS.md` como plan que Codex controlaba.

Claude decide y hace todo, sin otro agente al que pedirle permiso. Lo que un
plan, handoff o comentario anterior le asigna a Codex, ahora lo hace Claude.
La regla completa está en dos lugares:

- `CLAUDE.md`, sección «Claude es el único agente»: qué sigue siendo del
  dueño;
- `docs/development/AGENT_SESSIONS.md`: cómo se prueba un arreglo de
  contabilidad o plata y cómo conviven varias sesiones en el mismo checkout.

**Cómo se decide producto (dueño, 2026-09-29; desde el 2026-12-06, Claude
solo).** Claude decide funcionalidades, flujo y uso de sistemas sin pedirle al
dueño que elija entre opciones técnicas o de experiencia de uso.

- Contrasta código, datos y operación, decide y deja el motivo en el documento
  dueño.
- La medida de una decisión es que el frontend, la navegación, las
  herramientas y las funciones visibles faciliten el trabajo de los
  empleados. También que hagan la experiencia del cliente simple y usable,
  para captar clientes, atenderlos mejor y vender más.
- La base de datos y sus relaciones pueden tener la complejidad necesaria para
  sostener esa sencillez con datos íntegros y procesos seguros. No se
  simplifica el modelo a costa del trabajo de las personas.
- Si la evidencia cambia, se corrige la decisión sin transferirle al dueño una
  disyuntiva que Claude puede resolver.

La matriz de compatibilidad es el backbone complejo de esta arquitectura y
puede necesitar muchas relaciones, fuentes y comprobaciones. La superficie
del taller y la del cliente traducen ese trabajo a la siguiente acción útil:
qué pieza calza, con qué bicicleta y evidencia, o qué dato concreto falta para
decidir. Una persona no debe tener que entender tablas, estados internos ni
rellenar de nuevo hechos ya confirmados para completar su trabajo. La interfaz
expone incertidumbre y conflictos de forma accionable, sin inventar certeza ni
ocultar las reglas de seguridad que sostienen la decisión.

**Resultados, no cadenas de sondas (2026-09-30).** El dueño corrigió dos
cosas que costaron días:

- una cadena de sondas y pruebas auxiliares estaba desplazando los resultados
  usables;
- hallazgos laterales que él no pidió se habían vuelto entregables (adjuntos →
  motor de restauración → migración de archivos).

Desde entonces:

- Antes de ampliar o repetir pruebas, se nombra el criterio pendiente o el
  defecto concreto que deciden, y por qué la evidencia existente no basta.
  Cuando basta, se integra y se avanza.
- Un hallazgo lateral se anota en `docs/development/AGENT_ROOT_FIX_PLAN.md` y
  se arregla si cabe, sin volverse por sí solo otro entregable.
- No se presentan como resultado entregado la documentación, los conteos
  repetidos ni los prototipos.
- La última instrucción directa del dueño manda sobre los resúmenes
  automáticos antiguos.

Desde el 2026-09-29, un cierre FINALIZADO/ENTREGADO con un repuesto marcado
incompatible o sin bici/rueda inequívoca se rechaza de forma atómica y señala
las líneas a corregir; el trabajador no debe ver un trabajo terminado con una
ficha silenciosamente incompleta. El diálogo de una línea bloqueada lleva a
Productos y Servicios del mismo trabajo; en compacto abre el espacio inline
y en un formulario abierto selecciona esa pestaña. En lote, los trabajos
fallidos quedan seleccionados y el diálogo abre el primero para corregirlo.
Un fallo transitorio
conserva la llave del comando para reintento seguro. El contrato concreto y su
estado de despliegue están en `BIKE_WORKSHOP_MASTER_SCHEMA.md`.
Para adjuntos internos de tareas, el plan de
`docs/development/VINABIKE_ASSETS_SECURITY_PLAN_2026-09-29.md` prevé destino
privado por taller y vínculo estable; una URL temporal se resuelve sólo al
mostrar o descargar. El arreglo de adjuntos se modifica con un comando
atómico/versionado para no perder altas concurrentes.
El retiro oculta primero el vínculo; un fallo posterior de Storage o del acuse
de limpieza se muestra como limpieza pendiente, sin volver a enseñar el archivo
como activo. La sesión reintenta el retiro físico desde la cola autorizada.
En un reintento de alta, la misma ruta y el mismo tamaño no bastan para
reutilizar bytes: el cliente coteja el contenido descargado antes de registrar
el vínculo. Un conflicto de contenido queda pendiente de nueva selección.

## Cada iteración que descubre algo, lo escribe

Cuando una ronda de trabajo produce un aprendizaje que le habría ahorrado
tiempo a quien venga después, **ese aprendizaje se escribe antes de cerrar la
ronda**. No al final del proyecto, no "cuando haya tiempo": en la misma tarea.

Cuenta como aprendizaje digno de escribirse:

- **Herramientas y funciones**: una trampa que costó una ronda, un flag que
  cambia el resultado, una forma más barata de hacer lo mismo, un bug del
  herramental propio.
- **Preferencias del dueño**: cómo quiere que se le hable, qué palabras
  rechaza, qué decisiones quiere tomar él y cuáles delega.
- **Contratos que resultaron falsos**: un documento que afirmaba algo que la
  realidad desmintió. Se corrige el documento **y se fecha la corrección**, para
  que nadie vuelva a confiar en la versión vieja.
- **Reglas de dominio** que sólo aparecen al chocar con datos reales.

NO cuenta, y ensucia: el relato de una sesión, un cambio ya visible en el
código o en git, o una conclusión que todavía no se verificó.

### Trabajar directamente en `main` (preferencia del dueño, 2026-09-24)

El dueño quiere que los agentes implementen en el checkout compartido de
`main`. No desarrollar en ramas ni worktrees locales, ni mover trabajo a una
rama porque el árbol esté sucio: identificar el dueño de cada archivo y
preservar sus cambios. En el diagnóstico del sitio se desarrolló la página
instantánea en una rama local separada de `main` y quedó sin integrar; eso
complicó el seguimiento y obligó al dueño a reiterar su preferencia.

**Corrección del dueño, 2026-09-25: tampoco en el remoto.** Sin ramas y sin
pull requests, ni para publicar: se comitea en `main` del checkout compartido
y se empuja con `git push origin main`. La versión anterior de este párrafo
(«resolver la publicación remota en la fase de release») dejó abierto el
camino de rama + PR + esperar checks + merge, y los agentes lo siguieron: el
portal de clientes pasó por los PR #55 y #56, el dueño tuvo que volver a
escribir para pedir el merge y terminó diciendo que no sabe qué es un PR ni lo
quiere. La cuenta del dueño es administradora y la protección de `main` tiene
`enforce_admins: false`, así que el push directo pasa (GitHub lo anota como
«bypassed rule violations»); no hay que tocar la configuración del repo.

Lo que no se pierde: cada workflow que despliega en un push a `main`
(`firebase-hosting-merge.yml`, `firebase-hosting-store.yml`, macOS, Windows)
corre `erp-integrity-gate.yml` antes de publicar, así que un commit roto no
llega a producción. Antes de empujar se corren localmente el analyzer y las
pruebas afectadas y, si el push toca pruebas o fixtures,
`scripts/dev/check_real_names_in_tests.sh` («El repositorio es público»);
después, se mira que el deploy termine y se verifica en vivo.

**2026-10-30 — cuando la app de escritorio abre la sesión en un worktree.**
La app puede arrancar a Claude en `.claude/worktrees/<nombre>` (rama
`claude/…`) aunque el trabajo vaya a `main`. Su hook bloquea Edit/Write sobre
el checkout compartido, `sync_with_base_branch` sólo trae `origin/main` (no
los commits locales sin empujar) y el hook del repo bloquea
`git restore --source`. Lo que funciona: `git merge --ff-only main` dentro del
worktree (lo avanza al `main` local), editar, probar y comitear ahí —el índice
del worktree es propio y no arrastra lo preparado por otras sesiones— y
aterrizar con `git -C <checkout compartido> merge --ff-only <rama>`, que se
niega antes de pisar cambios sin comitear de otro. Si `main` avanzó entretanto,
ese `--ff-only` también se niega: se rehace el commit sobre el `main` nuevo
(en el worktree, `git switch --detach main` y `git cherry-pick <commit>`) y se
aterriza ése. Costo: dos intentos bloqueados (Edit sobre el checkout y
`git restore --source`) antes de dar con el camino.

**2026-09-27 — contrato textual de instrucciones en el gate:** una prueba que
verificaba frases de `AGENTS.md` quedó con el texto inglés anterior a la
apertura del diseño y el gate bloqueó la publicación de `0961c23c`. Al cambiar
instrucciones, se corren las pruebas que leen esos archivos
(`grep -rl '<archivo>' test/`) antes del push, y no se restaura una regla
superada para satisfacer una coincidencia de texto. (Esa prueba de guías de
UI se borró el 2026-12-06, con las guías.)

**2026-10-07 — pruebas que leen el código fuente:** unas 20 pruebas de
contrato leen el texto de `lib/` (`readLibrarySource`, `readAsStringSync`) y
buscan una frase literal. Un cambio que conserva el contrato pero cambia la
frase las rompe y el gate bloquea la publicación: el pie del editor pasó de
`forAllAudiences(footerNavItems)` a proyectar el pie del borrador, y la web
del ERP y la tienda quedaron sin publicar cinco pushes seguidos (~2 h) sin
que se notara, porque no se miró el resultado de los deploys. Antes de
empujar un cambio en `lib/`: `grep -rl <archivo> test/` y correr esas pruebas,
o `flutter test test/unit` entero (~5 min, 6.500 pruebas). Después del push,
`gh run list` hasta ver los deploys en verde. Al arreglar la prueba se afirma
el contrato (una expresión sobre la forma que importa), no la frase vieja.
**Precisión 2026-10-30:** el gate (`scripts/run_flutter_test_gate.sh`) corre
`flutter test` sin carpeta, así que también entran `test/widget` y
`test/widgets`: ~9.500 pruebas, 12 min en el Mac del dueño. `test/unit` solo
deja fuera ~2.800 que igual bloquean la publicación.
**2026-11-04:** `test/unit/financial_projection_realtime_coordinator_test.dart`
espera con relojes reales de milisegundos (ventana de 2 ms, espera de 8 ms) y
falló un caso distinto en cada una de dos corridas completas con la app de
depuración abierta; sola pasó 7 de 7. **Corrección, mismo día, más tarde:**
sola también falla con la máquina cargada (2 de 3 justo después de una
corrida completa, con la app de depuración abierta), así que «pasa sola» no
basta para descartarla: se descarta por dependencias —sólo importa los dos
servicios de `financial_projection_*` y `tenant_service`— y, si amenaza la
publicación, se corre la suite con la app de depuración cerrada. Alargar sus
esperas no es inocuo: uno de sus casos prueba una ventana de duplicados de
100 ms.
**2026-11-24:** `test/widgets/dynamic_page_editor_aba_test.dart` («MOUNTED
Dynamic ABA: a late completion for the SAME fingerprint…») cayó en la parte 2
de 4 del gate de «Deploy to Firebase Hosting on merge» con `2d6d7d6c`. Ese
push sólo cambiaba el generador de snapshots, docs y una prueba que no la
alcanza, y la misma parte pasó en los otros dos flujos del mismo commit. Al
reintentar sólo lo que falló (`gh run rerun <run> --failed`) pasó, y la web
del ERP salió con ese commit (run 45557166765, segundo intento). El resumen del gate no trae la excepción («See exception
logs above»), así que se descarta por lo que toca el commit, no por el
mensaje. Lo único de reloj real en la prueba es un `runAsync` que carga la
biblioteca diferida del editor; sin la excepción no se pudo confirmar que la
causa sea esa.

### Inicio no se toca de paso (dueño, 2026-11-07)

La 1.0.50 («Correo que trabaja») puso un bloque «Correo de hoy» en Inicio,
cambió el degradado azul del saludo por el marino plano y los colores de
«Entrada por tipo». El dueño: «quien chucha te dijo que le hicieras cambios al
dashboard?». Causa: tomé como pedido una línea de mi propia propuesta («en
Inicio y en el celular») y estiré su «sin celeste» hasta el azul del saludo,
que él ya había hecho devolver una vez (`2c3b29bf`). Costó otra publicación de la
web sólo para dejar Inicio como estaba.

Inicio (`/dashboard`: el saludo y el tablero estratégico) es del dueño. El
trabajo de otro módulo no le agrega bloques ni le cambia colores o textos: lo
del módulo vive en el módulo y en su aviso. Si una propuesta quiere tocar
Inicio, lo pregunta aparte con esas palabras; una línea dentro del lienzo no
cuenta como pedido.

## Dónde va cada aprendizaje

| Lo que aprendiste | Documento |
|---|---|
| Proceso general, autonomía, definición de terminado | **este archivo** |
| Cómo se ve el ERP, en cualquier pantalla y tamaño: no hay guías de UI; una decisión del dueño sobre el aspecto se escribe en esa sección | `CLAUDE.md` «El diseño del ERP: sin reglas de aspecto» |
| Correr la app, clics, capturas, sesión nativa | `docs/development/AGENT_MACOS_APP_CONTROL.md` |
| SQL, lecturas, escrituras, verificación de datos | `docs/development/AGENT_DATABASE_CONTRACT.md` |
| Una superficie de negocio cambió | `docs/architecture/canonical-ui-surfaces.md` |
| Refinamiento integral de un módulo, incluyendo correcciones/reversas | `docs/architecture/APP_REFINEMENT_MASTER_PLAN.md` |
| Cargas asíncronas, caché, realtime y carreras de read models | `docs/architecture/async-data-loading-contract.md` |
| Que un guardado no se pierda: tiempos, reintentos, bandeja «Cambios sin guardar», borradores de formularios | `docs/architecture/write-durability-contract.md` |
| Cómo trabaja Claude (único agente), cómo se prueba un arreglo de plata, varias sesiones en el mismo checkout | `docs/development/AGENT_SESSIONS.md` |
| Identidad de producto, duplicados, matching de catálogo | `docs/architecture/product-identity-matching-contract.md` |
| Mecánica de bicicleta y compatibilidad de partes (oficio, normas, mapa al sistema) | `docs/wiki/compatibilidad/` (índice, páginas por tema, fuentes y `log.md`; método en su `README.md`) |
| Sitio público y editor del sitio: mapa de dueños, SEO, datos estructurados, Merchant, GA4, rendimiento, estado y pendientes | `docs/wiki/sitio-web/` (índice, páginas por tema, fuentes y `log.md`; método en su `README.md`) |
| Evidencia de un modelo concreto y sus límites (afirmaciones K) | `docs/architecture/bicycle-compatibility-knowledge.md` |
| Arquitectura de fichas, prerrequisitos y cobertura de familias | `docs/architecture/product-technical-specifications-contract.md` y `docs/architecture/product-spec-family-matrix.md` |
| Leer con IA un dato que no puede salir mal (código, folio, RUT, monto) desde una foto o un PDF | `docs/architecture/ai-document-reading.md` |
| Clima del resumen diario: fuentes, precisión medida en la costa, caché y contrato de la función | `docs/architecture/weather-briefing.md` |
| La IA del ERP no responde: qué significa cada estado del proveedor y dónde se confirma | **este archivo**, «Cuando la IA del ERP no responde» |
| La base o la tienda responden lento, Supabase avisa por correo (Disk IO, memoria, CPU) o suena el aviso «La base de datos está lenta»: qué mirar y en qué orden | `docs/development/AGENT_DATABASE_CONTRACT.md` «El aviso «Disk IO Budget» de Supabase es memoria, no disco» (`just db-machine`, `just db-logs`, y el registro de errores agrupado por mensaje) |
| Un aviso de WhatsApp (estado o mensaje entrante) que rebota: Meta lo reintenta siete días | `docs/architecture/whatsapp-outbox.md` «Lo que Meta nos avisa siempre queda guardado» |
| Algo mal hecho de raíz (en cualquier módulo), qué falta arreglar y en qué orden, cuándo se puede hacer un cambio brusco, la revisión periódica y lo que hace un modelo nuevo al llegar | `docs/development/AGENT_ROOT_FIX_PLAN.md` |
| Algo lento o caro en la base: se arregla en su dueño, no con un caché, un límite o una máquina más grande encima («hay que arreglarlas desde la raíz», el dueño, 2026-12-04); la lista medida de qué gasta la base, y las trampas de una función que lee mucho | `docs/development/AGENT_DATABASE_CONTRACT.md` «Lo que la base gasta de verdad» y «Cuatro trampas de una función que lee mucho» |
| Una lectura es rápida dentro de la base y lenta en la app: la espera está entre las dos. Casi toda es el viaje desde donde entra el pedido (un equipo o una función lejos de la región paga el triple), y una parte eran sesiones nuevas del programa que atiende a la app; se separa por puerta de entrada antes de culpar a algo | `docs/development/AGENT_DATABASE_CONTRACT.md` «Rápido en la base y lento en la app: sesiones nuevas», `scripts/db/log_queries/` y `scripts/db/data_api_pool.sh` |
| Un mismo cambio se avisa varias veces (una fila que una transacción escribe N veces), o una pantalla relee de más cuando llega un aviso: cómo se cuenta, la memoria que lo evita y qué debe hacer un aviso nuevo | `docs/development/AGENT_DATABASE_CONTRACT.md` «Un cambio, un aviso» y `supabase/manual_checks/diagnostics/notices_per_row.sql` |

**2026-09-06, alcance de fichas:** una categoría comercial puede mezclar clases
de objeto. Auditar tanto productos con ficha como productos sin ella; un conteo
de plantillas, reglas que pasan o coincidencias nominales no demuestra cobertura
mecánica. La asignación por producto y todos sus consumidores deben resolver la
misma identidad. La petición vigente exige saneamiento global antes del llenado;
el checkpoint está en `docs/development/product-specs-research-2026-09-05/global-audit-and-sanitation-2026-09-06.md`.

**2026-10-12, cifras de caja por día:** tres trampas medidas en producción
con el detalle de ingresos del panorama. (1) `sales_payments.deleted_at` es el
cobro anulado al revertir una factura: toda suma de cobros lo filtra; el
detalle y las dos series del gráfico no lo hacían (20261012120000). (2)
`DateTime(2026, 10, 1).toIso8601String()` viaja sin zona y Postgres lo lee en
UTC: el «día» empezaba a las 21:00 del anterior en Santiago. Un límite contra
una columna `timestamptz` se manda con `.toUtc()`; contra una columna `date`
(`journal_entries.entry_date`) se manda sin zona, o se pierde el primer día.
Al escribir pasa lo mismo (2026-10-29): `DateTime.now().toIso8601String()`
guarda la hora del equipo como UTC; ver «Un `timestamptz` sin zona…» en
`docs/development/AGENT_DATABASE_CONTRACT.md`.
(3) `col::date` con la sesión en UTC cambia de día a los cobros después de
las 21:00; el día del taller es `(col at time zone tenants.timezone)::date`.
**Resuelto el 2026-10-30 (`20261030020000`):** las series del gráfico
(`get_income_expense_*_internal`) agrupaban por día y mes UTC y un cobro de la
noche del último día del mes caía en el mes siguiente en la barra; ahora usan
el día y el mes del taller, y la barra calza con su detalle.

**2026-12-10, restar días del calendario:** `dia.subtract(Duration(days: n))`
resta horas, no días. En la zona del Mac (PST) cruzó el cambio de hora del
1 de noviembre y el lunes de hace ocho semanas quedó a la 01:00: la prueba de
la ventana de «Métricas del taller» pedía una fecha corrida. Los días se
restan con `DateTime(dia.year, dia.month, dia.day - n)`, que sigue en
medianoche aunque cambie la hora (en Chile cambia en abril y septiembre).

**2026-12-18, tres errores que ninguna prueba veía:** (1) una
`BoxDecoration` con `boxShadow` y sin `color` deja ver el desenfoque **por
dentro**: el panel del tramo y el detalle lateral del Inicio salieron grises
enteros, y el dueño preguntó por «ese color tan raro». La caja que lleva la
sombra lleva también el fondo. (2) Un `ColoredBox` sin hijo dentro de una
`Row` sin `crossAxisAlignment.stretch` mide cero de alto: la barra de
contribución y costo no se dibujaba y nada fallaba. (3) Un
`Semantics(button: true, label: …, excludeSemantics: true)` que envuelve un
`InkWell` le quita al hijo su acción de tocar: VoiceOver anuncia un botón que
no se puede activar, y `app_control.sh tap --label` responde «nada que
controlar». La semántica lleva el mismo `onTap`. Las tres tienen su prueba en
`test/widgets/home_screen_widgets_test.dart`; la tercera recorre el árbol de
accesibilidad y exige la acción en todo botón habilitado.

Si el aprendizaje no calza en ninguno, va acá — y si acá crece demasiado, se
extrae a un documento propio **con su puntero desde acá**.

## Cómo se escribe

- **La causa, no sólo el síntoma.** "`screen -ls` devuelve 1 aunque existan
  sesiones, y bajo `pipefail` eso mata el detector" sirve; "arreglado el hot
  reload" no le sirve a nadie.
- **Fechado cuando corrige algo anterior**, para que la contradicción sea
  legible en vez de confusa.
- **Con el costo real**, cuando lo hubo: "esto costó una ronda completa" es lo
  que hace que el siguiente lo lea.
- **Apuntando de vuelta acá** cuando toca el proceso general.

### El revisor Copilot de PR cae por el tamaño de este archivo (2026-09-15)

`Running Copilot Code Review` termina en rojo en cada PR con `Error: Prompt
too big after adding PR context` (`autofind.js`, `MaxPromptTokens=110000`)
**antes de leer el diff**: este archivo pesa ~423 KB / 7 500 líneas y el
revisor lo carga entero como instrucciones. No es un hallazgo sobre la PR ni
un check requerido de `main`; no se diagnostica el diff por eso, no se
reintenta y no se le pide al dueño que lo mire. Se vio en las dos corridas de
la PR #30 (runs `35029187965` y `35029312586`) con un diff de tres archivos.
La única salida es adelgazar este archivo moviendo secciones a sus documentos
dueños —decisión aparte, con su propia PR—; mientras tanto el rojo de Copilot
se ignora y se dice por qué.

### Flutter widget tests: verify clipboard writes at the platform channel

**2026-08-08 — one full test round was lost to this trap.** In a Flutter
widget test, calling `Clipboard.getData` to verify a preceding copy action can
wait indefinitely because the test binding does not provide a deterministic
system clipboard read-back. Intercept `SystemChannels.platform` with
`TestDefaultBinaryMessengerBinding`, capture the `Clipboard.setData` method
call and assert its payload instead. This verifies the actual app boundary
without depending on host clipboard state or adding an unbounded pump/wait.

### Business-day tests assert calendar boundaries (2026-09-07)

A live-clock attendance test assumed every business day lasts 24 elapsed hours
and failed the release gate at a daylight-saving transition. Assert the start
and end of the selected civil date in the business timezone. Keep fixed-date
transition cases beside the window model; do not replace calendar boundaries
with a fixed duration or weaken the production date range to satisfy a test.

**2026-11-04 — a fixed date read against `DateTime.now()` expires.**
`module_start_pages_test.dart` seeded the last backup at 9 Dec 2025 and
expected «hace 10 meses»; on 4 Nov 2026 the page said 11 and the suite went
red with no code change, which would have blocked every publication. A
fixture that a page compares with today is written relative to today
(`now.subtract(…)`); a fixed date stays only where the page prints the date
itself («9 dic 2025»).

### Una fecha con hora que viene de la base está en UTC (2026-12-03)

`DateTime.tryParse` de un `timestamptz` devuelve UTC. El formulario del
trabajo formateaba «Entrega comprometida» sin `.toLocal()` y mostró 13:00
para una entrega acordada a las 10:00. Llevaba así desde siempre sin que
nadie lo notara, porque el campo sólo mostraba el día: una fecha elegida en
el calendario es medianoche de Chile, que en UTC sigue siendo el mismo día.
Apareció el día en que una entrega trajo hora. Una fecha de la base se
muestra por un dueño que la pasa a local (`jobDeadlineLabel`, con su prueba),
y el `initialDate` de un selector también: al mostrar la hora, un `DateTime`
sin `.toLocal()` es un defecto aunque hoy se vea bien.

### HTTP mock responses: declare UTF-8 before testing byte limits

**2026-08-11 — one focused AI transport run exposed this trap.**
`package:http` encodes `MockClient` string responses as Latin-1 when the mock
omits a JSON/UTF-8 content type. A payload containing emoji can therefore fail
inside the mock before the application reads a single response byte, turning a
real `response_too_large` regression into an unrelated transport error. Tests
for raw UTF-8 limits must use `Response.bytes` or set
`content-type: application/json; charset=utf-8`; then assert the application
boundary rather than the mock encoder.

**2026-11-04 — the same default bites production code.** `http.Response.body`
decodes as Latin-1 whenever a response omits its charset, so a Spanish server
message arrives as «estÃ¡». Code that shows a server message reads
`utf8.decode(response.bodyBytes, allowMalformed: true)` (see
`UnsavedChangesJournal._textOf`); the journal test caught it only because its
scripted responses carry no content type.

### Una fixture copiada del validador no prueba nada (2026-08-24)

**Costo real: una prueba verde todo el día mientras la herramienta que
supuestamente guardaba fallaba el 100 % de las veces en producción.**

La fila de la fixture de `rank_purchase_suppliers` se había escrito copiando la
lista de campos del propio validador del ejecutor. Por construcción coincidían —
y era exactamente esa coincidencia lo que había que poner en duda: un validador
y su fuente son dos artefactos que se despliegan por separado (la RPC en una
migración, la lista en el Edge Function), así que el único riesgo real es que se
separen. Una fixture derivada de uno de los dos lados vuelve ese riesgo
indetectable. Es probar una traducción con el diccionario que se usó para
escribirla.

Dos consecuencias que valen para cualquier prueba de contrato, no sólo aquí:

- **La fixture se escribe como espejo de lo que publica la fuente**, leído de
  la fuente en producción, no de la estructura que el código espera.
- **Una prueba nueva se prueba.** Se rompe el código a propósito, se la ve
  roja, se restaura y se la ve verde. Cuesta dos comandos y es lo que separa
  una guardia de un adorno. Sin ese paso no se puede afirmar que algo «queda
  cubierto».

### La guardia afirma la proyección, no lo que entró (2026-08-25)

**Costo real: una fuga a otro módulo, viva en producción, con una prueba verde
escrita para taparla y cuyo propio comentario describía el defecto.**

En el Asistente de compras el runtime reescribía el argumento
`presentation` antes de ejecutar la herramienta, y la prueba afirmaba
exactamente eso: que el ejecutor había recibido `answer`. Pero la tarjeta que
llega al cliente se construía en otra línea, desde `call.arguments` —la llamada
cruda del modelo, que no se reasigna nunca—, así que seguía viajando con
`autoOpen: true` y un destino de módulo entero. El turno se partía en dos
mitades que se contradecían y la prueba miraba la mitad inocente.

La regla, que vale para cualquier contrato cliente-servidor:

- **Se afirma lo que sale hacia afuera** —la respuesta proyectada, la fila
  persistida, el archivo escrito—, no el argumento que se le pasó a una capa
  interna. Entre esos dos puntos cabe justo el defecto.
- **Cuando una reparación existe, hay que buscar la segunda lectura del dato
  reparado.** Un `let reparado = arreglar(crudo)` deja al crudo vivo y en
  alcance; el compilador no avisa de quién lo sigue leyendo.
- Y si el parámetro que decide el comportamiento tiene default, un sitio nuevo
  hereda el caso equivocado en silencio: **sin default**, y el build obliga a
  declararlo. Acá eso convirtió diez sitios de proyección en diez errores de
  compilación, que es exactamente lo que se quería.

### Una herramienta se elige por su descripción, no por su nombre (2026-08-23)

`analyze_cash_and_receivables` se describía como «analiza el saldo contable de
cuentas configuradas y facturas por cobrar en un horizonte cerrado». Es exacto y
no se parece a nada que el operador pregunte, así que ante «¿a quién le cobro
primero?» el modelo usaba `search_sales_invoices` —que sin término devuelve las
más recientes, **cobradas o no**— y la respuesta mezclaba cuentas vencidas con
facturas de saldo cero.

Arreglo: la descripción abre con las preguntas reales que contesta («cuánto me
deben», «a quién le cobro primero», «qué está vencido») y dice explícitamente
que no hace falta combinarla con la búsqueda genérica. Verificado en la app: la
llamada quedó en una sola herramienta y desaparecieron los saldos cero.

Al agregar o corregir una herramienta, la primera línea de su descripción son
**las palabras del operador**, no la definición técnica de lo que hace.

### Confirmar disponibilidad en el portal del proveedor (2026-08-23)

El historial dice A QUIÉN le compramos algo; no dice si HOY lo tiene. Esa
segunda respuesta ahora existe y **convive** con la primera, sin reemplazarla.

**Cómo está armado, y por qué así:**

- **La sonda de cada portal es DATO, no código** (`supplier_portal_probes`):
  cómo se busca, cómo se ve una sesión caída, cómo se lee precio y stock.
  El precedente de la casa es `aliexpress_invoice_content.js`, 5.863 líneas para
  UN proveedor; por ahí un cambio de HTML del proveedor es un despliegue.
- **Corre sin ventana y sin operador**, en un `HeadlessInAppWebView` que comparte
  cookies con la pestaña visible —en macOS el almacén es del proceso y la app no
  usa incógnito—. Medido: 12 productos de RBX en 31 segundos.
- **La sesión se conserva y se recupera por el mismo límite de credenciales.**
  Una consulta autenticada activa un GET liviano cada ocho minutos mientras la
  app y el mismo usuario sigan activos, evitando el timeout por inactividad de
  portales legacy. Si la cookie ya venció, el runner puede repetir una sola vez
  la pregunta después de cargar la ruta de login configurada como dato y pasar
  el preflight compartido: origen HTTPS exacto, una forma ordinaria, acción
  HTTPS y sin CAPTCHA/OTP/campos pendientes. Recién entonces pide el secreto al
  Vault. Un formulario inseguro o ambiguo no recibe bytes; queda
  `session_expired` y pide intervención visible.
- **Los cuatro estados no se mezclan nunca:** `available` · `out_of_stock` (un
  cero LEÍDO) · `not_found` (el portal no lo mostró) · `session_expired`. La
  base rechaza precio o cantidad en los tres últimos: un cero que nadie
  demostró no entra.

**Tres defectos que sólo aparecieron corriéndolo, y cómo se encontraron:**

1. **El portal de RBX es un frameset de siete marcos.** La sonda leía sólo el
   documento de arriba y devolvía un informe vacío con la página llena.
2. **`textContent` incluye el código de los `<script>`.** RBX imprime el precio
   con un script en la propia celda, así que la página se leía
   `... CHINA $document.write(formatear_numero("2240",0));2.240` y las doce
   consultas salieron «ilegible». **Se vio en la evidencia guardada, no en la
   pantalla** — por eso cada chequeo guarda un trozo del texto que leyó.
3. **El precio es la ÚLTIMA coincidencia.** Una ficha con descuento muestra
   «Antes $8.850» y «$6.195»; tomar la primera informa 43% de más.

Regla para agregar un proveedor: **reconocer primero, configurar después.** El
modo `discover` de la sonda corre dentro de la sesión y reporta qué buscadores
hay y qué se parece a un precio; con eso se escribe la fila. Configurar no es
autorizar: la sonda nace apagada.

### Buscar una necesidad técnica, no un SKU inventado (2026-08-28)

La consulta por SKU y la consulta por necesidad son dos rutas. La segunda no
vuelve a interpretar lenguaje natural dentro del portal: recibe el
`category_id` y los predicados tipados de la revisión, resuelve el
`SpecTemplate` autoritativo y conserva sus claves, tipos, unidades y valores.

- `supplier_portal_probes.need_search_adapter` es el único dueño de la
  taxonomía y anatomía del proveedor: término amplio, selects, aliases de
  columnas, vocabulario y capturas compuestas. El runner no compara hostname y
  el matcher no contiene una rama para «motor», «cámara» ni otra familia.
- El matcher compartido usa el extractor de identidad canónico y luego evalúa
  los operadores tipados. Primero elimina una contradicción; sólo llama
  `exact` cuando demuestra todos los campos pedidos; lo no publicado queda
  `possible` y jamás se rellena por IA o parecido.
- Un portal habilitado para código no queda habilitado automáticamente para
  necesidades. El adaptador puede declarar una ruta rica para una familia
  observada o, si el portal realmente publica un buscador por palabra para todo
  el catálogo, `generic_family_search`. Esa capacidad genérica exige categoría,
  familia técnica y una familia reconocida por la taxonomía canónica; pregunta
  primero por `familia + predicado de identidad compacto` y amplía a la familia
  sola únicamente si la primera consulta no entrega un candidato no
  contradictorio. Nunca usa nombre de producto ni SKU.
- Agregar otra ruta rica o proveedor requiere reconocimiento y configuración,
  no otro despliegue de Dart. Sin ruta de familia ni búsqueda genérica
  certificada, o ante configuración rota/de versión desconocida, falla cerrada.
  La UI ofrece la acción sólo si puede construir un plan completo con la ficha
  real.
- RBX expresa un resultado vacío mediante el `alert()` «No hay ningún producto
  que mostrar…». Dentro del workspace del origen RBX sólo esa frase exacta se
  confirma automáticamente y la búsqueda queda como `no_matches`; ningún otro
  diálogo JavaScript se silencia.

### «No encontrado» nunca significa «no lo vende» (2026-08-23)

Reconociendo el portal de MKR concluí que un código del catálogo del taller
«ya no existe en su portal». **Corrección del dueño:** «no necesariamente, a
veces es sólo que el producto está sin stock y por eso al buscarlo no se
encuentra». Verificado en el portal, con su sesión:

    ?q=N1010            → Sin resultados
    ?q=N1010&stock=1    → Cod: N1010 · Stock: 0 · No Disponible

El producto existe. Yo había agregado `&stock=1` a la sonda **por esa misma
razón** y aun así saqué la conclusión de la consulta sin él.

**La regla:** un listado que no muestra algo prueba que no lo mostró, y nada
más. Puede faltar por estar agotado, por un filtro por omisión, por un código
que cambió o por un buscador que no calza exacto. Son causas distintas, con
acciones distintas, y **sólo una** justifica dejar de pedirle ese producto a ese
proveedor.

Donde el portal permite incluir lo agotado, la sonda **debe** usarlo: es lo
único que separa «lo vende y está en cero» de «no lo mostró». Donde no lo
permite —RBX no publica cantidad—, el «no encontrado» es ambiguo y se informa
como ambiguo.

Es la misma familia que la quinta compuerta y que la sesión caída: **el estado
que parece un cero casi nunca es un cero.**

### La ficha está vacía: el nombre es la única evidencia que hay (2026-08-23)

Dato medido sobre producción, y explica media docena de síntomas:

| Cámaras activas | Con «29» en el nombre | **Con ficha poblada** |
|---|---|---|
| 128 | 25 | **4** |

Exigir `product_spec_values` para reconocer una medida deja fuera al **97%** del
catálogo real. El evaluador ya sabía leer la medida del nombre —devuelve
`identity_fallback`—, pero la escalera de estados dejaba que un criterio
`unresolved` ganara sobre uno ya establecido:

    CAMARA 29 X 1.75/2.35 V/AMERICANA → wheel_size identity_fallback
                                         valve_type unresolved      → unverified
    CAMARA 26 X 2.30/2.50             → ambos unresolved            → unverified

Las dos salían idénticas. La cámara que **dice 29 en su propio nombre** se
presentaba igual que una de 26, y el paso ofrecía 124 alternativas
indistinguibles donde el operador quería ver 25.

**Lo que sí se estableció gana sobre lo que no se sabe.** La escalera quedó:
`conflict` → `strong` (todo por ficha) → `weak` (algo establecido, nada
contradice) → `unverified` (nada establecido). `weak` ya se rotula «coincide por
el nombre, no por la ficha», que es exactamente lo que pasó, así que ninguna app
instalada ve un estado nuevo.

Es el mismo defecto que ya se corrigió en el ranking de proveedores: **un
criterio desconocido borraba la evidencia del que sí calzó.** Cuando aparezca
por tercera vez, buscarlo con ese nombre.

### La bodega tiene que contestar una descripción (2026-08-23)

El módulo promete «revisa primero la bodega y, si falta, encuentra dónde
comprarlo». Medido con «Cámaras 29 Schrader»: el paso **Stock interno** quedaba
**completamente vacío** teniendo el taller SIETE unidades de «CAMARA 29 X
1.75/2.35 V/AMERICANA 48mm» —americana es Schrader—, más una KENDA y una MAXXIS
de 29. El operador habría salido a comprar lo que ya tenía.

`get_supply_need_inventory_snapshot_v1` exige `product_id` confirmado y sin él
responde `identity_unresolved` con cero componentes. Y la necesidad se guarda
sin `category_id` porque el modelo nunca resuelve una referencia de categoría,
así que todo lo que cuelga de la categoría queda sin conjunto.

**La identidad exacta es un requisito para RESERVAR, no para MIRAR.**
`supply_need_stock_candidates_v1` resuelve la descripción con el mismo
resolvedor del ranking, sobre el catálogo completo, y muestra lo que hay con su
stock. Confirmar el producto sigue siendo del operador, y es lo que habilita
reservar y comparar por identidad exacta — sólo que ahora lo decide **con la
bodega a la vista**.

Regla general: cuando un paso exige un dato que el operador todavía no tiene,
pregúntate si lo exige para **escribir** o sólo para **leer**. Si es para leer,
no lo exijas.

### Una lista cuesta lecturas por línea, y hay DOS topes (2026-08-23)

Escribir «necesito pastillas de freno shimano, sellante tubeless y cámaras 29»
en el compositor del Asistente de compras gastaba las ocho llamadas del tope
—una búsqueda y una inspección por línea, más un reintento— y la corrida moría
antes de armar el borrador. El operador leía «no pude cerrar el análisis con
evidencia suficiente» y **perdía la lista entera**, sin que fallara una sola
herramienta: las ocho corrieron bien.

El tope de 8 está calibrado para UNA necesidad, y el Asistente de compras es
justo la superficie donde el taller escribe varias de una vez. Ahora vale 18 en
esa superficie: dos lecturas por cada una de las ocho líneas que el borrador
admite, más el borrador.

**El tope vive en DOS lugares y los dos tienen que decir lo mismo:** el guard de
`assistant_begin_run_v1` y la constante `MAX_TOOL_CALLS` del gateway. Subir sólo
el de la base no cambió nada —la corrida siguió muriendo, ahora a los 28 s— y
costó una ronda entera de diagnóstico creer que el arreglo no había servido.

### Una línea que no bloquea no puede traer preguntas (2026-08-23)

Con el presupuesto ya suficiente, `prepare_supply_request` se rechazó TRES veces
seguidas con `invalid_tool_arguments` y la lista se perdió igual. Ninguna de las
tres necesidades tenía nada malo: el contrato exige `clarificationPrompts: []`
cuando `clarificationRequired` es false, y el modelo deja las preguntas puestas
de todas formas.

Sobra: se vacía. Perder la petición por un campo que el propio contrato declaró
irrelevante es el mismo defecto de siempre — se repara la forma, no se rechaza
al operador.

### La QUINTA compuerta: el tope del recibo (2026-08-23)

Las cuatro compuertas conocidas hablan de la **forma** de la llamada. Hay una
quinta que habla del **tamaño del resultado**, se evalúa después de que la
herramienta ya corrió bien, y su desacuerdo no se parece a un límite: se parece
a que el asistente se cayó.

`assistant_tool_receipt_contract_internal_v1` anuncia `max_result_count` por
herramienta, y `assistant_record_tool_receipt_v1` rechaza con 22023 cualquier
recibo que lo pase. Medido: el contrato decía 4, el esquema de la herramienta
permite pedir 5, la llamada pidió 5 y la corrida entera murió con
`assistant_unavailable_record_tool_receipt_v2_rpc_invalid_response` **sin
registrar un solo recibo** — así que en la traza no había ninguna herramienta a
la cual culpar, y la pantalla sólo decía «no pude procesar esa solicitud».

**Al registrar una herramienta, el `max_result_count` del contrato de recibos y
el máximo de `limit` de su esquema tienen que ser el mismo número.**

### Tres preguntas iguales son una sola pregunta (2026-08-23)

Ante «necesito rayos 27.5, cámaras 29 y cadenas de 11v, ¿a quién le pido todo
eso?» el modelo llama la herramienta de una frase **una vez por línea**, aun
teniendo anunciada y descrita la de canasta. Medido dos veces en producción:

- la primera agotó el presupuesto del turno a los 38,7 s y la respuesta se
  perdió entera;
- la segunda alcanzó a contestar y concluyó «no hay un único proveedor que
  concentre los tres» **cuando sí lo había** —RBX cubre las tres—, porque tres
  respuestas por separado no contienen esa decisión: nadie las cruza.

La corrección no fue insistirle al modelo. Fue **fusionar las N llamadas en una
sola en el runtime**, y calcular la cobertura y el reparto donde están los
datos. Resultado: 3 llamadas → 1, 15,9 s → 10,4 s, y la respuesta correcta.

Es la misma disciplina que ya gobierna los argumentos —se repara la forma, no se
le pide al modelo que acierte—, aplicada a la ELECCIÓN de herramienta. Sólo se
fusiona lo idéntico en intención: misma herramienta, mismo turno, sin filtros
propios. Si cada llamada traía su marca o su categoría, querían cosas distintas
y se dejan como están.

### La respuesta baja un escalón; no se cae de golpe (2026-08-23)

Segunda ronda del Asistente de compras. Con la rigidez ya quitada, seguía
devolviendo cero ante frases normales del taller. Medido sobre producción:

| Frase del operador | Antes | Causa real |
|---|---|---|
| «aros 26» | 0 proveedores | el catálogo los llama **Llantas** |
| «llanta 26» | 0 proveedores | la rama SÍ resuelve, pero las llantas no traen `wheel_size` poblado |
| «platos» | 0 · «plato» sí | el **plural** decidía |
| «bielas» sí · «biela» | 0 | el **singular** decidía |
| «platos y bielas» | 0 | son dos cosas y ningún producto se llama las dos |

Ninguno es falta de datos. Todos son **nuestro vocabulario impuesto al
operador**: cómo bautizamos las categorías, qué campos poblamos, en qué número
quedó escrito un producto. Nada de eso lo puede saber quien pregunta.

La regla que quedó: **se sueltan filtros de a uno, del más frágil al más firme,
y la respuesta declara lo que soltó.**

1. todo tal cual;
2. sin el texto libre que no calzó (`droppedWords`);
3. sin la medida técnica sin cobertura (`droppedFilters`);
4. con UNA palabra suya, no todas.

La **rama nunca se suelta**: es lo que separa «te muestro Ruedas» de «te muestro
todo lo que compramos». Y ningún escalón corre si nada se resolvió, así que «qué
me falta comprar» sigue devolviendo cero — que ahí sí es la respuesta correcta.

Dos precisiones que costaron una medición cada una:

- **Palabra completa, no subcadena.** Por trozo, «race» de «ARDENT RACE»
  enganchaba dentro de «RaceLub» y el análisis devolvía un lubricante como si
  fuera un neumático.
- **Un resultado ensanchado se rotula distinto.** La tarjeta dice «le compramos
  **algo así**», no «esto», y nombra lo que soltó. Un resultado exacto por
  dentro y presentado como literal es la forma más silenciosa de mentir.

### El Asistente de compras: la rigidez era el defecto (2026-08-23)

Fallaba en el 38% de las corridas (15 de 39 medidas) y el dueño lo describió
como «puras trabas». No era el modelo: `prepare_supply_request` —la herramienta
con la que termina TODO el flujo— exigía **once campos por línea** para expresar
dos, qué y cuántos. Los otros nueve son formalidades con neutro evidente.

Y encima cinco compuertas discrepaban entre sí. Encontradas midiendo:

1. La traducción del runtime **descartaba `commercialTarget`** y el ejecutor lo
   exigía entre sus claves exactas: la herramienta no podía pasar nunca.
2. Al arreglar (1), el validador del RESULTADO tampoco lo conocía y rechazaba
   el borrador ya construido.
3. `gama` acepta exactamente `alta|media|economica`: «gama media» —con la
   palabra, que es como se habla— mataba la petición completa.
4. Un tope de costo en `0` —que un modelo escribe queriendo decir «sin tope»—
   la mataba también.
5. Un filtro técnico sin categoría resuelta la mataba, y ése es el caso típico
   del taller: «neumáticos 29 de gama media», donde el 29 ya va en la
   descripción.

**Corrección del dueño que gobierna el diseño:** mencionó «con buen margen» como
un ejemplo al pasar y quedó convertido en requisito obligatorio. La gama, el
margen y el objetivo comercial **se consideran, no se exigen**. Una línea con
una gama que no se entiende pierde la gama, no la necesidad; una pregunta que no
se puede mostrar se degrada a advertencia, no tumba la petición. Lo único que
sigue siendo rechazo es la contradicción: una duda bloqueante junto a un
producto exacto ya elegido.

Medido después: 3 de 3 borradores sin un solo rechazo, con las frases reales del
taller («necesito rayos 27.5», «faltan neumáticos 29 de gama media y alta»).

### Los argumentos pasan por TRES compuertas, y tienen que decir lo mismo (2026-08-23)

Una llamada del modelo se valida en **cuatro** lugares independientes:

1. el **esquema JSON** del registro (`tool_registry.ts`), que es lo único que el
   modelo puede leer;
2. el **ejecutor** (`validateRpcParameters` en `tool_executor.ts`);
3. el **guard de la RPC** en PostgreSQL, que lanza SQLSTATE 22023;
4. la **revalidación posterior** (`validateInventorySearch`,
   `validateInventoryOrder`, `inventoryOperationalPredicateMatches`), que
   comprueba el RESULTADO contra los argumentos y descarta la respuesta entera
   si no reconoce un campo.

**Corrección del 2026-08-23, el mismo día:** este apartado decía «tres» y por eso
al agregar `sold_recently` actualicé el esquema, el ejecutor y la base, y dejé
la cuarta afuera. La base respondía 10 filas correctas y el ejecutor las tiraba
con `tool_source_unavailable`. El modelo pidió exactamente lo que correspondía y
falló igual — que es la forma más cara de romper esto, porque parece que el
modelo no entiende cuando el defecto es nuestro. Un campo nuevo se busca con
`grep` por su nombre en TODO `tool_executor.ts`, no sólo donde uno se acuerda.

Cuando una compuerta es más estricta que la anterior, el modelo hace todo bien y
la llamada muere igual — y el recibo dice `tool_arguments_invalid`, que manda a
revisar justo lo que no estaba mal. Encontrados en un día:

- `sort` permitía `relevance` + `asc` en el esquema y el ejecutor lo rechazaba.
  Si una combinación no significa nada, se **normaliza**, no se castiga.
- `search_sales_invoices` declaraba `query` nullable con la descripción «usa
  null para pedir el listado sin filtrar», y su RPC exigía largo ≥ 1. Sus tres
  hermanas ya estaban corregidas; ésta quedó atrás.

Al tocar cualquiera de las tres, se revisan las otras dos. Y el read-back de una
migración que cambia un guard tiene que ejercitar **la forma que el esquema
promete**, no sólo la que ya funcionaba.

**Trampa de nombres:** el outcome `idempotency_conflict` de
`SupabaseUserDataError` NO es un choque de idempotencia — es el SQLSTATE 22023,
o sea la RPC rechazando argumentos. Perseguir el nombre en vez del código costó
una ronda entera.

### Una clave nueva en una tarjeta rompe las apps ya instaladas (2026-08-23)

El decodificador del cliente exige **claves exactas** en `listRef`, `entityRef`,
`approvalRef` y en la tarjeta misma. Agregar un campo al contrato de tarjetas y
desplegarlo hace que toda app ya instalada —macOS y Android publicados el
2026-08-22— **rechace la tarjeta entera**, no que ignore el campo.

Antes de agregar un campo, pregunta si el cliente lo necesita. Si sólo lo usa el
servidor —por ejemplo para redactar la frase final, que se arma antes de
proyectar— vive en el modelo interno y se **quita al proyectar**, en
`cardsForClient`. Ese embudo es único, así que un solo lugar lo garantiza para
todas las superficies.

Cuando el cliente sí lo necesite, el campo viaja sólo después de que haya una
versión publicada capaz de leerlo, y el servidor sigue soportando la forma
anterior mientras queden apps viejas en uso.

### Repara la forma, rechaza el vocabulario (2026-08-22)

**Medido en producción:** el 50% de las llamadas del modelo a `search_inventory`
se rechazaba por argumentos inválidos. Cada rechazo gasta una de las cinco
rondas del turno, así que el asistente moría en `agent_budget_exhausted` y el
operador leía «No pude procesar esa solicitud ahora. Intenta de nuevo en unos
segundos» — para una pregunta perfectamente respondible.

La causa no era el modelo: el esquema exige **nueve** campos obligatorios para
buscar un producto —el repo obliga a que toda propiedad sea `required`—, entre
ellos dos arreglos casi siempre vacíos y un objeto `sort` con dos subcampos.

El arreglo NO es aflojar el esquema. Es completar y reparar la **entrada** antes
de validar (`withMechanicalDefaults` en `tool_registry.ts`), con una línea
divisoria que conviene respetar:

- **Errores de forma se reparan**, porque tienen una sola lectura posible:
  `sort: "relevance"` → `{field, direction}`; `limit: "10"` → `10`;
  `{value: x}` → `{values: [x]}`; `values: "29"` → `["29"]`; `values: []` →
  se descarta el predicado; `query: ""` → `null`. Ninguna puede esconder un
  defecto: el valor resultante es el único que la frase admitía.
- **Errores de vocabulario se rechazan**: `availability: "stock"`,
  `operator: "like"`, `selectionMode: "all"`. Ahí adivinar sería inventar una
  intención que nadie expresó, y el esquema ya le dice al modelo los valores.

Y una combinación que el esquema ofrece no puede rechazarse más abajo: `sort`
permitía `relevance` + `asc` y el ejecutor lo botaba. Si no significa nada, se
normaliza; no se castiga.

Resultado medido tras el cambio: **0 rechazos** en 6 llamadas de 4 preguntas.

Cuando un rechazo sea legítimo, que **diga qué campo** (`schemaMismatch`
devuelve la ruta exacta). El código del recibo se mantiene estable
—`invalid_tool_arguments`— porque es lo que permite agruparlos; el detalle viaja
en el mensaje que recibe el modelo, que es quien tiene que corregirlo.

### Model-visible AI tools must close the durable receipt contract

**2026-08-16 — one real provider run was lost to this split contract.** Adding
an AI tool to the Edge registry and executor is not sufficient. In the same
change, add its exact risk, policy and result limit to
`assistant_runtime.assistant_tool_receipt_contract_internal_v1`, exercise the
receipt registration path, and read the installed contract back before calling
the tool available. Otherwise the model can select a valid advertised tool and
the gateway will reject its durable receipt after execution. Any server-owned
`entityId` emitted with that receipt must be the canonical navigable RFC 4122
UUID for the entity kind. Opaque hashes or transient candidate keys stay in
opaque references and must not be projected as entity identity.

**2026-12-13 — a third run was lost to it, with this rule already written
here; it is now enforced instead of remembered.**
`supabase/functions/_shared/ai_agent/tool_receipt_contract_test.ts` fails when
a tool the gateway can offer has no row in the latest migration that defines
the contract, a different risk or policy, or a ceiling below the `limit` its
own schema allows. `scripts/supabase_cli.sh functions deploy ai-agent-gateway`
runs `scripts/db/check_assistant_tool_receipts.sh` first and refuses the
deploy when the *installed* contract cannot record one of them. So the order
is: the migration with the row, `deploy_migration.sh`, then the gateway.

**2026-12-13, `deno fmt` on the gateway's big files.** `tool_executor.ts` and
`runtime.ts` carry lines the formatter wants to rewrite that are not part of
the change at hand, so `deno fmt <file>` leaves foreign hunks in the commit.
Format the new files; in the big ones, read `git diff` afterwards and put the
foreign lines back. `deno fmt --check -` and `deno lint -` over stdin answer
«ok» for a file that is not clean, so they cannot tell whether `HEAD` was.

### Un trabajo que sólo la app puede hacer viaja por el puente (2026-12-13)

El gateway corre lejos del taller: no tiene la sesión del portal de un
proveedor, no es un navegador y no sale desde Chile. Cuando una herramienta
del asistente necesita algo así, no se le inventa un camino: usa el puente de
`supabase/functions/_shared/ai_agent/client_tools.ts` y
`lib/modules/ai_assistant/models/ai_assistant_client_tool.dart`. Su primer
uso es el stock del proveedor por el navegador del ERP
(`docs/architecture/supplier-relationship-domain.md` §11.1). Cuatro reglas:

- **La app declara lo que sabe hacer** (`x-vinabike-ai-client-tools`). Una
  versión anterior y la web del ERP no declaran nada, y la herramienta tiene
  que contestar igual: dice que desde ese equipo no se pudo, nunca «no hay».
- **El resultado vuelve por la base**, con el `id` del pedido, y el gateway
  lo recoge con una función que filtra por taller y por persona. La app no
  necesita un segundo canal y una respuesta cortada no pierde lo leído.
- **El plazo es el de la respuesta.** La herramienta recibe `deadlineAt`,
  deja tiempo para contestar y dice lo que no alcanzó a llegar; no lo espera.
- **En una prueba del gateway, el turno del proveedor falso que llama una
  herramienta lleva `continuationToken`.** Sin él la corrida muere en
  `agent_budget_exhausted` y parece una falla del puente.
- **Un límite de la app es un contrato con el gateway, con su prueba
  cruzada** (2026-12-13). La app descarta entero, sin anotar nada, un pedido
  que no acepta; el gateway espera su plazo entero y el modelo dice «se está
  leyendo». Pasó con seis tiendas cuando la app acepta cinco: el arreglo de
  MKR de esa tarde subió la cuenta y las pruebas del servidor (pgTAP y Deno)
  no veían el tope de la app; lo vio la pregunta del dueño repetida en la
  app. Un número que comparten los dos lados se compara en una prueba que
  lee los dos archivos (`test/unit/supplier_browser_request_limit_test.dart`).
- **Para saber cómo le fue a un turno real, lee la base, no la lista del
  chat**: la semántica sólo trae los mensajes a la vista. `assistant_runs`
  dice si terminó y `assistant_tool_receipts` cuánto tardó cada herramienta
  y cuántos bytes devolvió. Una lectura del navegador que gastó los 40 s
  enteros y devolvió poco es un pedido que la app nunca corrió; las
  lecturas de verdad quedan en `supplier_store_readings`.

### Un precio leído viaja con de quién es (2026-12-13)

La 1.0.102 salió con el asistente leyendo la tienda de un proveedor en el
navegador del ERP. La probé en vivo, llegaron siete llantas con su precio y
la di por buena. El dueño la usó esa misma hora: «esas respuestas no son los
precios mayoristas porque no se pudo logear… al agente debió haberme
advertido eso». El taller compra ahí con cuenta, la página se leyó sin la
sesión y la respuesta mostró el precio público como si fuera el suyo.

Causa: comprobé que llegaba un precio, no que fuera el precio que le sirve a
quien pregunta. El dato estaba en la base (`supplier_credentials` dice con
quién tiene cuenta el taller) y nadie lo miró, ni el camino ni la prueba.
Costó una versión publicada con respuestas que engañaban, una hora para
corregir la base y el gateway, y otra versión de la app.

- Una cifra que va a una decisión de compra viaja con su base: de qué cuenta
  es, si es neta, de cuándo. Si el camino no la sabe, la respuesta lo dice
  antes de la cifra. Las reglas están en
  `docs/architecture/supplier-relationship-domain.md` §11.2.
- Antes de dar por buena una prueba en vivo, la pregunta es la del dueño:
  ¿con esto compraría? Leer la respuesta como la leería él, con lo que él
  sabe del proveedor, no como quien revisa que la herramienta contestó.

### Un camino con clave se prueba entrando de verdad (2026-12-13)

El dueño pidió que el asistente revisara el stock de sus proveedores usando
las claves guardadas en el ERP. Después de horas, la respuesta para el portal
donde más compra seguía siendo «inicia sesión y vuelve a preguntar», y él lo
dijo: «llevas horas trabajando en esta mierda y aun no funciona».

Causas, las dos mías. Dejé ese ingreso «para una persona» por una regla
anterior (nada desatendido manda la clave por HTTP) cuando él ya había
declarado ese transporte para ese portal: apliqué la regla sin mirar que lo
pedido era justo eso. Y di el ingreso automático por cubierto con una página
simulada, sin entrar nunca a un portal real. Entrando, aparecieron en una
hora cuatro fallas que ninguna prueba simulada mostraba (están en R-81 y en
§11.3 del documento de proveedores). Costó una noche y una versión.

- Lo que usa una clave guardada se prueba con un ingreso real antes de
  decir que está listo. La clave la pone la bóveda del ERP en la app de
  prueba; el agente no la ve ni la escribe. Se lee de vuelta la lectura
  guardada (`supplier_store_readings`: método, estado y sesión).
- «Sin probar en vivo» en un informe es una tarea pendiente, no un cierre.
- Una regla que impide lo pedido se revisa contra lo que el dueño ya
  decidió, y se le dice; no se entrega la mitad en silencio.
- **Cómo busca un portal se mide, no se supone.** El de RBX sólo encuentra
  el comienzo del nombre, sin plural ni tildes, espera las eñes en
  Windows-1252 y su «no hay» es una página de error. Eso es dato del portal
  y va en su sonda (`need_search_adapter.word_search`), no en el código.
- **Un contador de fallas seguidas cuenta sólo lo que dice contar.** El
  descanso del navegador sumaba «pide iniciar sesión» y miraba sólo el
  último estado: cuatro pedidos de sesión y una lectura ilegible dejaron al
  portal seis horas sin leerse.
- **Un «falló» que el sistema le dice al dueño se comprueba antes de
  publicarlo.** La primera prueba real en una tienda WooCommerce terminó en
  «la clave no entró: revisa el acceso con el proveedor», con una clave
  buena: el script enviaba el formulario sin su botón
  (`form.requestSubmit()` sin argumento no manda el nombre del botón) y la
  tienda lo ignoraba sin error. Publicado así, lo habría mandado a cambiar
  una clave que servía.
- **Una defensa se mide antes de dejarla.** Para esa misma falla agregué
  primero «pedir la página sin caché», por una sospecha. Medido con y sin
  ella, no hacía falta: se sacó. La causa era otra.
- Para probar una pieza que sólo vive dentro de la app sin pasar por el
  asistente: `scripts/dev/app_eval.mjs`
  (`docs/development/AGENT_MACOS_APP_CONTROL.md`, «Evaluar una expresión
  dentro de la app»).
- **Un lado de un puente se cambia leyendo el otro, el publicado (2026-12-13).**
  Cambié lo que el gateway le pide a la app (leer en el sitio de la cuenta
  del proveedor y no en el de su ficha) con las pruebas del gateway en verde.
  La app publicada acepta sólo el sitio de la ficha y ya hacía ese cambio
  sola: un proveedor quedó ilegible quince minutos en producción. Antes de
  cambiar lo que un lado manda, se lee qué acepta el otro en la versión
  publicada (para el stock de proveedores, `_readOne` en
  `ai_supplier_store_browser_tool.dart`) y se prueba contra esa app.
- **Una prueba en vivo usa la frase como la escribe quien pregunta.** Mi
  prueba directa buscó «camara 29» y pasó; el asistente escribió «cámara
  29» y el buscador de un proveedor contestó una página vacía. Se prueba
  con tildes, plurales y mayúsculas como las escriben una persona o el
  modelo, no como las teclea el agente.

### Un script que se inyecta en una página se prueba en Chrome (2026-12-13)

`assets/browser/supplier_store_reader.js` corre dentro de la página del
proveedor. Probarlo sólo en la app cuesta una compilación por intento (un
asset no entra por reload). `scripts/dev/try_supplier_store_reader.mjs` carga
el mismo archivo en una tienda real con el Chrome del sistema, sin ventana, y
muestra en segundos lo que la app leería. Así salieron siete fallas que un
HTML escrito a mano no muestra (la lista está en §11.1 del documento de
proveedores). Las tiendas se eligen por plataforma —WooCommerce, Shopify,
PrestaShop, Odoo, Magento, Wix—, no por proveedor. Una falla encontrada así
se vuelve caso en `test/scripts/supplier_store_reader_rules_test.mjs` si la
regla no mira la página, y en `supplier_store_reader_page_test.mjs` si la mira
(con la forma de la página real: la muestra de una lectura `unreadable` se
puede volver a armar como HTML y leerla con Chrome sin salir a la red). Una
tienda que sólo se ve con la cuenta del taller se prueba con
`scripts/dev/try_supplier_reader_live.mjs`, desde la app de prueba abierta. Las trampas:

- **Pocas consultas.** El 2026-12-13 una tienda empezó a rechazar las
  conexiones minutos después de una docena de cargas de prueba, desde este
  equipo y desde otra red, y la prueba siguiente no se pudo hacer. No se supo
  si fue por las consultas o por una mantención de la noche (eran las 04:00
  en Chile). Una búsqueda por vez; no se repite en fila contra el mismo
  sitio.
- **La herramienta que escribe archivos convierte `\u0300` en el carácter
  mismo**, también en este documento: esta línea hubo que escribirla con un
  script. Un rango de marcas combinantes pegado crudo en una expresión
  regular no se ve en el diff y ya no es el rango que decía. Lo ataja
  `test/unit/supplier_store_reader_asset_test.dart` (ASCII puro, que compile
  y que exponga lo que la app llama); a mano,
  `perl -ne 'print "$.\n" if /[^\x00-\x7F]/' <archivo>` no debe imprimir
  nada, y lo que imprima se reescribe como escape con un script.
- **Un heredoc de shell con JavaScript adentro es rechazado** por la revisión
  de comandos aunque no borre nada. El script se escribe como archivo en el
  scratchpad y se corre con `node` aparte.
- **Lo que no se ve no es lo que no está (2026-12-14).** Un tema puede esconder
  la página entera hasta que termina de cargar, y en una ventana que nadie mira
  eso tarda: un portal «sin formulario de ingreso» lo tenía, y una lista «sin
  página siguiente» también. Antes de concluir que algo falta, se mira si la
  página ya se mostró.
- **«Trajo productos» no es «trajo resultados» (2026-12-14).** El carro y la
  cabecera también son tarjetas con precio. Un «no tiene» pide que lo leído haya
  sido la lista pedida, y que se haya preguntado por cada nombre de la pieza.
- **Lo que ve otro equipo se pregunta, no se deduce (2026-12-14).** Dije «el ERP
  del taller ya se actualizó» porque se había reiniciado; la muestra de su página
  decía otra versión del lector. Cómo mirar lo que ve, sin publicar: §11.5 del
  documento de proveedores.

### Una imagen que nadie mira se compara con su original (2026-12-14)

La portada mostró tres días una bicicleta rota porque `package:image` lee mal la
transparencia de algunos WebP y no avisa (4.5.4 y 4.13.1). En la app, una foto
subida pasa por `readableImageBytes` antes de `img.decodeImage`; en un script, un
WebP lo lee `dwebp`. Y lo que una máquina escribe y se publica sin que nadie lo
vea se compara con su original, leído por otro programa, antes de guardarse.

- **Antes de culpar al navegador, mirar qué archivo pidió esa ventana.** Le dije
  al dueño «es la última versión de Chrome» porque en otra ventana se veía bien.
  El `srcset` sirve otra copia según el ancho: se lee `currentSrc` en la ventana
  que falla, a su mismo tamaño.

# Agent Autonomy And End-To-End Ownership (CRITICAL)

Agents own the complete technical outcome of an implementation. A finished task
is a working, verified result—not a set of commands, SQL snippets, dashboard
steps, or deployment chores left for the user.

## Default Operating Contract

- Before changing code or infrastructure, read this file and every
  task-specific canonical document named by `AGENTS.md`.
- Inspect the current implementation and live/runtime evidence, make the
  smallest coherent change, run the applicable tests, execute required
  migrations/deployments, and verify the resulting behavior end to end.
- Use repository scripts, CLIs, APIs, authenticated browser sessions, and
  provider automation directly when they can complete an in-scope step. Do not
  turn an automatable step into user instructions merely because a web
  dashboard also offers a manual path.
- Do not ask the user to run routine queries, paste SQL into an editor, execute
  tests, configure a known setting, deploy a reviewed change, or report results
  that the agent can obtain with available tooling.
- Treat setup and tooling failures as problems to diagnose. Check documented
  credential stores, installed CLIs, command help, repository scripts, service
  health, and supported APIs before declaring a step blocked.
- Preserve unrelated working-tree changes. Do not use autonomy as permission
  to commit, push, publish, delete data, rotate credentials, incur material
  cost, or expand scope unless the task or a repo runbook authorizes it.

### Mandatory Workspace And Branch Continuity

- Work directly in `/Users/Claudio/Dev/bikeshop-erp` on the established
  canonical branch: `main` once the cutover in
  `docs/runbooks/MAIN_BRANCH_CUTOVER.md` has landed, `smartpegas1.0` until
  then. The user runs and debugs that checkout and is not expected to
  understand or reconcile alternate Git environments.
- Do not create Git worktrees, temporary clones, alternate implementation
  branches, or switch the active branch unless the user has first received a
  plain-language explanation and explicitly authorized that exact action.
- Do not stash, reset, discard, or overwrite pending changes. Changes visible
  in Source Control are agent-produced project work: inspect, consolidate,
  verify, commit, and push them autonomously on the established branch.
- Never leave the user instructions to run `fetch`, `pull`, `stash`, `reset`,
  resolve conflicts, or synchronize a debug checkout. The agent owns that
  workflow end to end and must confirm that VS Code, the filesystem, `HEAD`,
  and the canonical `origin/<branch>` all refer to the consolidated version before
  claiming that a UI fix is visible.
- Before starting or restarting any debug server/session, verify the absolute
  checkout path, branch name, clean/intentional working-tree state, and exact
  commit. A test or screenshot from another checkout is not evidence for the
  user's active debug session.

An explicit request to implement, fix, ship, deploy, or "get it done" is
task-level authorization for the normal, non-destructive, backward-compatible
writes required to make that result active on the clearly identified target.
Do not interrupt that flow for a second confirmation already inherent in the
request. Analysis-only, diagnosis-only, local-only, ambiguous-target, data
deletion/repair, credential rotation, publication, and materially costly work
remain outside that implied authorization unless separately included.

> **Corrección del dueño, 2026-08-09 — una restricción temporal no se convierte
> en política permanente.** Un handoff o subtask marcado `local-only`, `draft`
> o `no production writes` limita sólo ese alcance mientras siga siendo la
> instrucción vigente. Si después el dueño pide implementar, arreglar, terminar
> o publicar el resultado, esa instrucción posterior vuelve a autorizar el
> rollout normal, no destructivo y ya revisado. No se hereda el bloqueo antiguo
> para pedir una confirmación redundante. El costo observado fue concreto: el
> Hub nuevo de Proveedores quedó corriendo contra el esquema productivo viejo,
> mostró 91 registros cargados pero cero en cada categoría, y se informó
> erróneamente como «listo». Una superficie dependiente de backend no se declara
> terminada ni se deja activa contra una etapa incompatible: se completa el
> rollout o se mantiene un fallback funcional y explícito.

### El repositorio es público (2026-09-23)

`Ccatalan7/bikeshop-erp` es **público**. Un commit, un PR o un comentario que
explica cómo se lee un dato ajeno es una guía para leerlo: la fuga se cierra
primero (migración reversible desplegada y verificada) y recién después se
empuja el texto que la describe. Si el cierre necesita un release de la app, el
PR se redacta sin el paso a paso hasta que esté cerrado. El 2026-09-23 se abrió
un PR que describía la lectura de costos por una cuenta de cliente antes de
desplegar el cierre; hubo que adelantar la migración.

**Una prueba, un fixture o un documento nunca lleva datos de un cliente real**
(2026-10-13): nombre, dirección, correo, teléfono, RUT ni notas, aunque la
prueba reproduzca su caso. Se reproduce la forma (montos, estados, largo del
texto) con datos inventados: lo que entra a un commit queda en el historial
público aunque el commit siguiente lo cambie, y sacarlo exige reescribir
`main`. **Tampoco el mensaje del commit ni un comentario del código**
(2026-11-30): un commit sin empujar de la pega nombraba a tres clientes en el
mensaje, en el «Por qué» de un contrato y en un comentario. Se rehízo antes del
push con `git reset --soft HEAD~1`, que el hook permite (sólo niega
`--hard`). Un caso se cuenta por su número de pega o sin nombre, y antes de
commitear se busca en `git diff --cached` y en el mensaje.

**Ni un proveedor, ni una cifra del negocio, ni en una migración (2026-12-18).**
Los comentarios del buscador nuevo citaban como ejemplo a la persona que cobra
el arriendo, su monto y el total pagado, y también la migración, que se aplicó
a producción antes de su primer commit. Se cambiaron por ejemplos inventados
antes de empujar —en la migración, sólo los comentarios, contra la regla de no
editar una migración aplicada—, y la copia que guarda `schema_migrations` quedó
con el texto real. Los ejemplos se escriben inventados desde el primer borrador
—ni un nombre, RUT, teléfono ni monto de las cuentas reales—, sobre todo en una
migración: antes de aplicarla se busca en ella lo mismo que en
`git diff --cached`.

**Antes de empujar pruebas o fixtures, `scripts/dev/check_real_names_in_tests.sh`
(2026-12-12).** Lee de producción, en el momento, los nombres de clientes,
trabajadores, cuentas del ERP, contactos de WhatsApp e Instagram, terceros y
titulares de las cartolas, y dice qué archivos de `test/`, `supabase/tests` y
las pruebas de los paquetes traen alguno. Imprime sólo rutas y conteos, nunca un
nombre, y sale con 1 si encuentra algo (2 si no pudo leer producción: la
revisión queda pendiente, no aprobada). Un nombre inventado también puede
coincidir con un cliente: se cambia igual, por otro que conserve lo que prueba
el caso (el orden en que lo imprime el banco, las tildes, el apodo).

Desde el 2026-09-25 no se abren PR (ver «Trabajar directamente en `main`»): el
texto que describe una fuga va en el mensaje del commit, así que el orden es el
mismo —primero se despliega el cierre, después se empuja el commit que lo
explica—. Si alguien más abre un PR, `strict: true` lo deja atrasado con cada
push a `main`.

## Definition Of Done For Implementations

Unless the user explicitly requests analysis-only or local-only work, the agent
must complete every applicable item below before reporting completion:

1. Implement the code, schema, configuration, and documentation required by the
   chosen design.
2. Run focused tests for the changed behavior and broader gates proportional to
   the risk and release boundary.
3. Apply required database migrations, backfills, Edge Function deployments,
   provider configuration, or other in-scope remote changes using the
   documented automated path.
4. Verify the actual target state after the write. A successful command exit is
   not enough when a read-back, health check, invariant query, or real workflow
   can prove the outcome.
5. Report what changed, which target was affected, what verification passed,
   and any residual risk or genuinely blocked item. Never describe an
   undeployed or unverified dependency as complete.

Tests and deployment checks must be relevant rather than ceremonial. Pure
documentation changes do not require application or database suites, while a
data-integrity change requires database contracts and live invariant checks.

## The Only Valid User Hand-Offs

Pause and ask the user only for something the agent genuinely cannot obtain or
perform safely, such as:

- an account owner completing identity verification, consent, billing, legal,
  hardware, CAPTCHA, or another provider-enforced human-only action;
- a credential or OAuth authorization that does not already exist in the
  documented OS credential store, protected CI environment, provider CLI, or
  authenticated session;
- a product/business decision whose alternatives materially change behavior;
- authorization for a destructive, irreversible, unexpectedly costly, or
  out-of-scope external mutation.

When blocked, ask for the minimum missing input—not for the entire procedure.
After the user supplies it, the agent resumes and completes the automated work.

**Un dato con buena evidencia no se le pide al dueño (2026-10-29).** Para
corregir dos facturas TeknoBike fechadas en 2014, le pedí que entrara al SII
con su clave para leer el día exacto. El pago, la cartola, el chat del
proveedor y lo que él recordaba ya ubicaban cada fecha dentro de su mes, que
es lo que cambia los libros. El dueño: «te estás complicando mucho, es cambiar
2 putas fechas y ya tenemos super buenas referencias». Cuando la evidencia ya
decide lo que importa (el mes, el período del IVA), el agente elige la fecha
mejor sustentada, la aplica y dice en qué se basó. Su sesión o su tiempo se
piden sólo si lo que falta cambia el resultado.

## External APIs, OAuth, And Durable Credentials

For Supabase, Meta, Google, Firebase, GitHub, payment providers, messaging, and
other integrations:

- Prefer the provider's supported API, CLI, service account, OAuth flow, or
  authenticated browser automation over instructions for manual dashboard
  clicks.
- Check existing authenticated tooling and documented secret locations first.
  Never ask for a key that is already safely available.
- If a credential is missing, ask once for the exact minimum credential or
  authorization required through an approved secure entry path, identify the
  provider and scopes, and prefer the provider's durable production credential
  model. If the user supplies a credential in conversation, never quote or echo
  it. Do not build a lasting integration around an expiring test token when a
  refreshable OAuth grant, service credential, webhook secret, or production
  API key is available.
- Store private server-side credentials immediately in the approved durable
  secret store (for example Supabase Edge Function secrets, an OS credential
  store for local agent tooling, or protected CI secrets). Never commit them,
  place them in Flutter/public web code, persist them in chat/docs, or echo them
  in terminal output.
- Configure every authorized consumer, record only the secret name/location and
  consumer mapping, and verify the integration from credential validation
  through the real application path. Credential rotation should update the
  secret store and consumers, not require an app rebuild.
- Use least-privilege scopes and separate development/test credentials from
  production credentials when the provider supports it. Never silently replace
  a production credential or revoke an existing one before mapping consumers
  and proving the replacement.

## Cuando la IA del ERP no responde (2026-11-14)

Toda la IA que corre en la app —la boleta del despacho, el asistente, el
borrador del correo, la conciliación, la lectura de fichas— pasa por
`supabase/functions/gemini-proxy` con una sola clave de Gemini. El proxy no
reenvía el mensaje de Google, sólo su estado, y la app lo recibe como
`GeminiProxyException` con ese estado en `statusCode`.

- **402 con `RESOURCE_EXHAUSTED` es la cuenta sin saldo prepagado.** Google lo
  responde con cualquier modelo hasta que alguien carga crédito. No es la
  cuota por minuto (429) ni la facturación de Supabase (ese 402 lo responde la
  función misma, sin cuerpo del proxy). También pasa sin haber gastado nada:
  Google cambió a prepago obligatorio una cuenta que pagaba a fin de mes, nadie
  lo configuró y desde el 2026-11-06 respondió 402 a todo.
- **Costo real:** ocho días con toda la IA detenida sin que nadie lo supiera.
  Cada pantalla decía otra cosa —el asistente «alta demanda, prueba en unos
  segundos», la conciliación «límite por minuto», el despacho la excepción
  cruda— y el correo y las fichas fallaban en silencio. Se supo cuando el dueño
  no pudo leer la boleta de un despacho real y mandó la captura.
- **Dónde se confirma:** Google AI Studio, con la cuenta dueña de la clave. En
  «Uso», el gráfico de errores separa 400, 402 y 429 por día; en «Facturación»
  aparece «Configurar prepago» o «Sin créditos». El gasto normal es de unos
  pocos miles de pesos al mes; un salto es una carga masiva de fichas.
- **Arreglarlo es plata, y es del dueño:** se le dice en una línea, con el
  enlace. Ningún cambio de código lo destraba y no hay nada que reintentar.
- **En la app, el texto tiene un solo dueño:** `GeminiProxyException.userMessage`
  (y `isOutOfCredit`). Una pantalla con IA muestra `userMessage`, nunca
  `toString()`, y no decide la causa con `contains('RESOURCE_EXHAUSTED')`: sin
  saldo y límite por minuto traen el mismo texto de Google y sólo el estado los
  distingue. `isTransient` excluye el 402; reintentarlo tres veces sólo hace
  esperar.

### Claude: los créditos de la API del plan del dueño (2026-12-02)

La revisión de chats (`supabase/functions/chat-review`) no pasa por Gemini: usa
`ANTHROPIC_API_KEY`, una clave del espacio de trabajo «ERP Viñabike» en la
Consola de Claude (platform.claude.com). Ese espacio tiene un tope de US$60 al
mes y gasta los créditos mensuales de API que trae el plan del dueño, que
antes se perdían casi enteros. La clave la crea y la guarda el dueño.

- **Dónde se ve una falla:** `chat_reviews.error_code`. `sin_saldo` es la API
  respondiendo 400 por saldo o 402; `tope_mensual` es el tope del mes
  alcanzado (2026-12-05: antes caía en `peticion_invalida` o `limite` y nadie
  sabía por qué). `clave_invalida` es 401, `limite` es 429 por minuto,
  `proveedor_caido` es 5xx. Con una falla, la conversación espera media hora y
  se reintenta. Que no haya saldo es plata y es del dueño, igual que con
  Gemini.
- **Dónde se confirma:** la Consola de Claude, en ese espacio de trabajo: uso,
  límites y facturación.
- **Opus 5.5 y Sonnet 5.5 responden 400 a `tool_choice` forzado** (`any` o
  `tool`). Para sacar datos con forma fija se usa salida estructurada:
  `output_config.format` con un `json_schema`, como hace `chat-review`.
  El proveedor Anthropic del asistente (`_shared/ai_agent/providers/anthropic.ts`)
  pide la herramienta exigida por instrucción, con `tool_choice: auto`
  (corregido el 2026-12-05: esta línea decía que la forzaba y que sólo
  admitía los modelos 5). Desde el 2026-12-05 la persona elige en el
  encabezado del panel entre cuatro roles: `frontier` (Fable 5.2), `deep`
  (Opus 5.5, el que viene elegido), `fast` (Sonnet 5.5) y `light` (Haiku 5.5),
  y desde el 2026-12-22 qué modelo hay detrás de cada uno lo dice la base
  (`claude_model_routes`), no un secreto: el ERP prueba solo los modelos nuevos
  y cambia el que pasa. **Nunca se escribe el nombre de un modelo en una
  función**: se lee con `loadClaudeModels`. Cómo se examina, se vuelve atrás y
  se corre a mano: `docs/architecture/claude-en-la-operacion.md`, «El modelo de
  cada función».
- **El historial de una respuesta sólo crece (2026-12-05).** Fable 5.2 (en toda
  cuenta) y Opus/Sonnet 5.5 (en las cuentas nuevas) atan su razonamiento a la
  conversación: si el `system`, las herramientas o un mensaje anterior cambian
  entre turnos, responden 400 «bound to a different conversation» y
  reintentar no lo arregla. La herramienta exigida se pide con un mensaje que
  queda en el historial (`runtime.ts`), nunca agregando un bloque al `system`
  a mitad de la respuesta, como se hacía hasta ese día.
- **El SDK oficial va fijado:** `npm:@anthropic-ai/sdk@1.16.0`. `deno check`
  sólo lo resuelve con `--node-modules-dir=none`, porque el `deno.json` de la
  raíz deja los paquetes npm en manos de `node_modules`.
- **Herramientas y salida estructurada van juntas en Opus 5.5 (probado en
  vivo, 2026-12-03).** La misma petición lleva `tools` (las cinco consultas,
  `strict: true`) y `output_config.format`: Claude consulta las veces que
  necesita y la última respuesta sale con el esquema. Es lo que reemplaza a
  forzar la herramienta. El ciclo es manual (`runChatReview`): cada vuelta
  devuelve el `content` **entero** del turno anterior, pensamiento incluido,
  y un `tool_result` puede llevar una imagen o un PDF además de texto; así
  lee un comprobante de transferencia.
- **Caché de una hora para lo que no cambia en el día.** Las instrucciones y
  las herramientas van con `cache_control {type: "ephemeral", ttl: "1h"}` y el
  contexto de cada conversación con el de 5 minutos, que va después: el de
  más duración tiene que ir primero. Las revisiones llegan con 5 minutos o
  más entre tandas, así que el de 5 minutos solo se vencía antes de la
  siguiente. La escritura de una hora cuesta el doble del input (US$8 por
  millón en Opus 5.5) y viene aparte, en
  `usage.cache_creation.ephemeral_1h_input_tokens`: un costo que no la separa
  queda subestimado.
- **Una sola lista de precios (2026-12-05):** `supabase/functions/_shared/claude_pricing.ts`,
  con las cinco tarifas de cada modelo (entrada, escritura de 5 min y de 1 h,
  lectura del caché, salida) leídas de la página oficial. Toda llamada a
  Claude del ERP se cobra con ella **llamada por llamada** (Haiku 5.5 sube de
  tarifa sobre 100.000 tokens de prompt en una llamada) y se anota: el
  asistente en `assistant_provider_attempts`, Claude en los chats en
  `chat_reviews.cost_usd` y el traductor `gemini-proxy` en `ai_usage_events`.
  Un llamador nuevo que no anota deja el medidor corto. El asistente cobraba
  todo como entrada nueva y salía inflado cerca del doble.
- **El saldo no lo da ninguna API.** Los créditos del plan vencen al final de
  cada ciclo sin acumularse y llegan poco después del pago (para el dueño, el
  25). El medidor del panel (`ai_credit_status_v1`) resta lo anotado del
  crédito del mes, o del saldo que el dueño anota de la Consola, y no ve lo
  que la misma organización gaste fuera del ERP.
- **El tope del espacio es del ERP entero (2026-12-05).** El espacio de la
  Consola que usa el ERP tiene su tope de gasto del mes (US$60): lo cuentan
  el asistente, los chats y las tareas juntos, y se reinicia el día 1 a las
  00:00 UTC (21:00 del último día en Chile, en verano). Claude se detiene en
  el primero de los dos, el crédito o el tope. Vive en un solo lugar,
  `ai_credit_settings.workspace_cap_microusd`, que quien administra cambia en
  el medidor; hasta ese día vivía en `chat_review_runtime.monthly_cap_usd` y
  la página de los chats lo comparaba sólo con lo de los chats, que lo hacía
  ver más holgado. Lo que se gasta por fuente sale de
  `private.ai_claude_spend`, para el medidor y para esa página.
- **Claude detenido por plata se dice con su nombre.** Un solo clasificador
  (`_shared/claude_stop.ts`): sin crédito es 400 «credit balance is too low»
  o 402; el tope es 400 «You have reached your specified (workspace) API
  usage limits» o 429 con `error.details.error_code =
  enforced_spend_limit_reached` (sin `retry-after`: el 429 del tope no se
  reintenta). El gateway devuelve `provider_credit_exhausted` o
  `provider_spend_limit_reached` (402), `gemini-proxy` igual (sin
  `upstreamStatus`, para que la app 1.0.73 no diga «sin saldo en Google») y
  los chats `sin_saldo` o `tope_mensual`. Venga de donde venga, la base deja
  un aviso «Claude se detuvo» para el dueño, también en su teléfono, una vez
  al día por motivo (`private.claude_stop_notify`).

- **Cambiar de proveedor no apaga funciones (dueño, 2026-12-05).** Al sacar
  Gemini del ERP (2026-12-04) se apagó la búsqueda en internet del asistente
  con una nota de «si vuelve a hacer falta, se construye sobre Claude». El
  dueño la encontró al día siguiente, con el asistente diciendo que no tenía
  herramienta: «la idea de hacer la transición es que no se perdiera ninguna
  función». Una migración de proveedor reemplaza cada función en la misma
  tarea y la prueba con una pregunta real antes de apagar la anterior; si una
  no tiene reemplazo, se le dice al dueño antes de apagarla, nunca después.
- **La búsqueda en internet del asistente es la búsqueda web de Claude
  (2026-12-05).** `createClaudeWebSearchPublicResearchClient`
  (`_shared/ai_agent/public_research.ts`) la activa la misma
  `ANTHROPIC_API_KEY`. Busca Haiku 5.5 (la función `assistant_research`)
  con `web_search_20250305`, hasta 5 búsquedas, y las fuentes salen sólo de
  sus citas. La respuesta final la escribe el modelo que eligió la persona.
  Cuesta US$10 por 1.000 búsquedas más los tokens; medido con preguntas
  reales: US$0,035 buscando con Haiku y US$0,19 con Sonnet, porque leer
  resultados es casi todo entrada. Ese costo va en el recibo de la
  herramienta (`external_provider = anthropic`, `web_search_request`) y
  `private.ai_claude_spend` lo suma al asistente. **Reddit no está a su
  alcance** (medido el mismo día): sin filtro no trae ni un hilo de Reddit, y
  `allowed_domains: ["reddit.com"]` hace que la API rechace el pedido entero
  (400 de dominio). El investigador busca esa conversación en otros foros y
  lo dice al principio. Un rechazo deja en el registro de la función sólo un
  motivo de vocabulario cerrado (`[PUBLIC-RESEARCH]`), nunca el texto.
  **El tema lo escribe el modelo** (`topic`, desde el 2026-12-05): buscar sólo
  el último mensaje hacía que «busca en internet» buscara esa frase, y el
  dueño lo sintió «super bumpy… no se siente como usar cualquier agente de
  IA». El tema pasa por el mismo filtro de datos sensibles que el mensaje
  (`validatePublicResearchArguments`), así que la protección contra sacar
  datos del taller sigue en el servidor y no en la buena voluntad del modelo.
- **La respuesta del asistente se ve mientras se arma (2026-12-05).** Con
  `x-vinabike-ai-stream: 1` el gateway contesta `text/event-stream`:
  `status` (qué está haciendo, texto fijo del servidor por herramienta en
  `_shared/ai_agent/run_events.ts`), `text` (trozos), `reset` y, al final,
  `result` (el mismo JSON de la forma entera) o `error` (el mismo código y
  estado). Sólo muestra: lo que se guarda y se cobra no cambia, y Claude se
  pide por partes (`stream: true`) sólo cuando alguien mira. Dos trampas:
  **el gateway se despliega antes que la app web**, porque el navegador
  pregunta por CORS si se acepta el encabezado nuevo y un gateway viejo lo
  rechaza: falla la pregunta entera, no sólo la forma por partes. Y **hasta
  que llega `result` lo mostrado es borrador**: el servidor puede agregar las
  fuentes al final o armar la respuesta él mismo (evidencia técnica de
  internet, una herramienta que falló); esos turnos no mandan texto.

### Un agente que propone necesita el registro que abriría una persona (2026-12-03)

La revisión de chats salió leyendo el chat y, de cada trabajo, cuatro campos:
estado, presupuesto, líneas y entrega. De sus 13 propuestas del primer día
**6 sobraban**: un pago registrado siete horas antes, tres «sí» de trabajos
que ya habían partido, un «avisar cuando esté lista» que el ERP manda solo y
un trabajo de prueba. El dueño lo vio en el primer vistazo: «¿cómo propones un
sistema de ayuda con un agente que no tiene acceso a data? es ridículo».
Costó una ronda entera rehacer el contexto, el prompt, la validación y las
pruebas. Con los mismos chats, la versión con datos deja 4 propuestas y
ninguna sobra.

Antes de construir un agente que propone o hace algo sobre un registro:

1. **Se le entrega lo que vería quien abre ese registro**: cobro con cada
   pago, historia con quién y cuándo, avisos automáticos. Un resumen de
   cuatro campos produce propuestas que el sistema ya resolvió.
2. **Tiene consultas de sólo lectura** para lo que no cabe en el contexto,
   atadas a su tarea en curso y a su taller, nunca a un argumento.
3. **Cada acción trae la prueba de que falta**: qué dato del sistema muestra
   que sigue pendiente. Sin eso, describe el chat en vez de comparar.
4. **La base lo comprueba igual** antes de guardar y antes de aplicar. El
   modelo se equivoca; la regla no depende de que no lo haga.
5. **Se evalúa contra lo que ya pasó**: los casos reales de ayer, contando
   cuántas propuestas sobran, antes de mostrárselo al dueño. Una sola
   propuesta redundante le quita la confianza a todas las demás.
6. **Cómo se trabaja de verdad se lee de los datos, no del esquema.** Aquí el
   sí del cliente se refleja moviendo el trabajo a COMENZAR, y mientras se
   trabaja el presupuesto sigue `pending` y `approved_by_customer` en falso.
   El primer diseño leyó ese falso como «falta registrar el sí».

El contrato completo de esta revisión está en
`BIKE_WORKSHOP_MASTER_SCHEMA.md`, «Claude en los chats: actúa solo y conoce el
ERP».

### Lo que recibe el cliente se arregla contando todos los caminos que lo mandan (2026-12-03)

El 2026-12-02 se rehízo el presupuesto por WhatsApp (dos toques, texto que
dice dónde está el PDF) sobre el aviso que sale solo al poner «Esperando
aprobación», y se dio por arreglado. El chat tenía **otro camino** para lo
mismo, «Aprobación de presupuesto», que mandaba una tarjeta con dos botones y
sin PDF, líneas ni total. Nadie lo miró. Al día siguiente un mecánico reclamó
que los clientes no podían abrir los presupuestos, y el dueño creía que ya
estaba resuelto. En las tres semanas anteriores habían salido 16 avisos con
PDF y 13 de esas tarjetas; en 4 de las 8 que llegaron el cliente escribió que
no podía leerlo, y dos aprobaron sin ver nada. Costó una ronda entera más.

Antes de tocar cómo le llega algo a un cliente (un presupuesto, un aviso, un
cobro, un documento):

1. **Se cuentan los caminos en producción, no en el código.** Los mensajes
   salientes de las últimas semanas, agrupados por tipo, plantilla y origen
   (`messages.type`, `metadata.template_name`, `metadata.source`,
   `metadata.action_type`). Un camino que el código casi no nombra puede ser
   la mitad de los envíos.
2. **Se lee lo que contestó el cliente** a cada camino. «No puedo leerlo»,
   «no me aparece ningún archivo» y un «aprobar» seguido de «rechazar» son la
   medida; el estado `delivered` no dice nada de eso.
3. **Queda un solo dueño.** Los demás caminos lo llaman; ninguno arma su
   propio mensaje. Aquí, `send_job_quote_v1` despacha el mismo aviso que el
   cambio de estado.
4. **El camino viejo se retira también en el servidor.** Las apps instaladas
   se actualizan cuando quieren: si sólo se cambia el botón, la versión
   anterior sigue mandando lo de antes. La función que lo recibía lo convierte
   en el camino nuevo o lo rechaza.
5. **Por qué la gente usaba el otro camino es parte del arreglo.** El aviso
   automático espera cinco minutos y en el chat no se ve nada mientras tanto:
   por eso mandaban la tarjeta encima. El envío a pedido sale al tiro.
6. **Lo que se le reporta al dueño dice a quién le llega.** «Construido» y
   «encendido sólo para tu número» no es lo mismo que «los clientes ya lo
   reciben»; ayer se reportó lo primero y él entendió lo segundo.

## Agent-Driven App Verification (macOS, iOS Simulator)

The fast verification loop is the **native macOS debug session**, not the
browser. An agent owns it end to end — start it, hot reload in 2-5 s, click and
type in the running app, and screenshot the exact rendered frame — with
versioned tooling:

- `scripts/dev/native_session.sh` — session lifecycle (`start`, `reload`,
  `restart`, `status`, `errors`, `stop`). One session at a time; it refuses to
  create a second and never pattern-kills Flutter/Dart.
- `scripts/dev/app_control.sh` — `shot` (the engine's own frame via the Dart VM
  service), `click`/`scroll`/`drag`/`type`/`key` in those same frame
  coordinates, `enter-text --key … --text …` for a keyed Flutter
  `EditableText`, `window`, `geometry`. On macOS, Computer Use/AX can report a
  value set successfully while changing only the accessibility proxy and
  leaving Flutter's controller empty; use `enter-text` for deterministic debug
  input and prove the rendered/controller result before submitting.
`docs/development/AGENT_MACOS_APP_CONTROL.md` is mandatory reading before using
them. It encodes the traps that each cost a full verification round: piping
`flutter run` into `tee` silently disables its single-key commands, `screen`
needs `-p 0` for keystrokes to land, targeting the app by process name drives an
installed old build instead of the debug one, and macOS requires **both**
Accessibility entries (`Claude` and the lowercase `claude` helper that actually
runs the agent shell). Phone layouts are verified in the iOS Simulator through
the same runbook.

How the ERP looks is Claude's to create: `CLAUDE.md` «El diseño del ERP: sin
reglas de aspecto» (2026-12-06). There are no UI rule documents.

The browser contract below still applies when the browser itself is the thing
under test, or for the public store.

## Browser Testing Contract (CRITICAL)

For local ERP journeys, use Claude's built-in browser pane by default. Use
Chrome (Claude in Chrome) only when the owner explicitly requests it or the
workflow requires his existing Chrome profile, login, or extension.

### One binding, one tab, one Flutter server

- Select one browser binding and reuse it for the task. Re-select only after an
  explicit disconnection; a stale tab is not evidence that the browser itself
  disconnected.
- Inspect existing tabs once and claim the matching ERP tab before creating a
  new one. Reuse one tab and close temporary, duplicate, blank, login, and error
  tabs as soon as they are no longer needed.
- Run exactly one Flutter web server from the intended worktree, commit, entry
  point, and backend target. Use fixed browser-test port `54330`; port `54321`
  belongs to the local Supabase API and must never host Flutter.
- Before starting Flutter, verify the listener on `54330`. Reuse the correct
  server or stop the stale server gracefully, then use a PID file for the
  replacement. Hot reload ordinary widget edits; hot restart routing/provider/
  initialization changes; cold restart dependency, plugin, entry-point, or
  `--dart-define` changes. Wait for terminal compilation confirmation before
  interacting with the page.
- Use `http://localhost:54330` as the canonical local smoke-test origin and do
  not alternate it with `127.0.0.1` during a run. Browser caches and service
  workers are origin-scoped: an older worker on `127.0.0.1` can display a stale
  ERP bundle even while the current Flutter process is compiling the intended
  checkout. Before accepting browser evidence, verify a UI marker introduced
  by the current change. If the marker is stale despite terminal compilation,
  stop the server, perform a cold rebuild only after that evidence, restart the
  same port, and reload on the canonical `localhost` origin. If that origin is
  still stale, close and recreate the single test tab or unregister its local
  service worker through supported browser tooling; do not accumulate fallback
  tabs. Never treat a screenshot from a demonstrably cached origin as release
  evidence.

### Efficient interaction

- Take one DOM snapshot after navigation, build stable locators, and reuse them
  until the DOM materially changes. Prefer semantic labels and stable
  attributes over coordinates.
- Confirm locator uniqueness, perform the action, then collect only the
  cheapest targeted state needed for the next decision. Use screenshots for
  visual/layout evidence, not after every click.
- Avoid fixed sleeps, repeated full screenshots/snapshots, redundant `goto` or
  reload calls, and console/network/terminal polling after every action.

### Un panel de navegador oculto no mide tiempos (2026-09-23)

El navegador integrado sigue funcionando con el panel oculto, pero la página
queda `document.visibilityState = "hidden"` y Chrome espacia sus temporizadores.
Una ficha de la tienda mostró un hueco de 29 s sin red entre la carga del sitio
y la del producto; en Chrome headless (visible) el mismo producto llegaba en
2,4–3,1 s. Antes de reportar lentitud, se lee `document.visibilityState`; si
dice `hidden`, los tiempos se miden en headless (Playwright con
`channel: 'chrome'`) o con el panel a la vista. Los eventos de GA4 salen en
lote: `view_item` llega a `/g/collect` unos 5 s después del evento.

### Un formulario de Flutter se lee antes de enviarlo (2026-09-23)

Con Playwright sobre la tienda, `fill` en los campos de la semántica de Flutter
a veces no queda: en una de tres corridas del checkout los cuatro campos
quedaron vacíos y el botón se presionó igual (no se creó nada porque la
validación lo frenó). Antes de un clic irreversible se leen los valores
(`inputValue`) y el estado de los radios, y el envío se aborta si no calzan.
Un pedido web de prueba por transferencia nace `confirmed` con una factura
`sent`, sin asientos ni movimiento de stock; se anula con
`transition_online_order_status(..., 'cancelled', ...)` como usuario del staff
(claims por `query.sh`), y pedido y factura quedan `cancelled`.
- After two failed locator attempts, refresh the snapshot once. If no stable
  hook exists, add a durable Flutter `Semantics` label or equivalent test
  contract instead of continuing coordinate retries.

### Mandatory cleanup

- Finish browser work with exactly one `browser.tabs.finalize({ keep })` call as
  the final browser action. Keep no tabs by default; keep exactly one
  `deliverable` tab only when the user needs the finished page open, or exactly
  one `handoff` tab when work is genuinely unfinished. Never preserve multiple
  handoff tabs and never make a browser call after finalization.
- Stop the Flutter server gracefully and confirm `54330` is no longer listening
  when testing is complete, unless continued browser use was explicitly
  requested. Close only duplicate ERP test tabs, never unrelated user tabs.

## Supabase Implementation Completion Gate

All Supabase/database work follows these two documents:

1. `docs/runbooks/STAGING_SUPABASE.md` is the authoritative environment,
   production-validation, and safety policy.
2. `docs/development/SUPABASE_WORKFLOW.md` is the executable daily command
   guide.

The durable rules are:

- Production `xzdvtzdqjeyqxnkqprtf` is the compatibility source of truth and
  the only hosted database: staging was deleted on 2026-10-30 and the tooling
  takes only `local` and `production`. Tests run on the local stack; checks
  that need real data run in production.
- Guarded repository wrappers are the canonical SQL and pgTAP path. Supabase
  CLI use is control-plane/metadata-only and goes through
  `scripts/supabase_cli.sh` on Bash/macOS/Linux.
- Reuse the prepared local database for focused pgTAP. Do not use
  `production_validation.sh` or any schema-only production clone as a
  compatibility/completion gate: it omits seeded rows, materialized state,
  effective history and provider-managed behavior. Pair local logic tests with
  guarded direct live read-only inspection, then authorized deploy and exact
  live read-back when the task includes production completion.
- Every schema change has one unique idempotent standalone forward migration;
  its remote history row is the stamp. `core_schema.sql` is optional historical
  context only.
- Agents perform routine preflight, tests, guarded queries, authorized
  deployment, registration, read-back, and health checks themselves. Hand off
  only for the human-only blockers listed in the policy.

---

# Product Language

## Canonical Sales Invoice UI

The repo-wide surface registry and implementation checklist live in
`docs/architecture/canonical-ui-surfaces.md` and are mandatory for business
workflow UI changes.

- `/sales/invoices/:id` and `/sales/invoices/:id/edit` are rendered by
  `lib/modules/sales/pages/invoice_form_page.dart`.
- Embedded and split-panel invoice views use
  `lib/modules/sales/widgets/sales_invoice_editor.dart`; the active list preview
  is implemented in `lib/modules/sales/pages/invoice_list_page.dart`.
- `/purchases/:id`, `/purchases/:id/detail`, and `/purchases/:id/edit` are
  rendered by `lib/modules/purchases/pages/purchase_invoice_form_page.dart`.
- Shared post-sale actions must be implemented in reusable widgets consumed by
  the full page, embedded editor, and list preview. Do not create a second
  invoice detail page or add behavior to an unrouted sales or purchase invoice
  presentation.

## Internal Accounting And Future SII Compatibility

- Viñabike currently uses invoices, credit notes, returns, IVA fields, payments,
  and journals for internal business control. The ERP is not connected to SII
  and must not present internal documents as electronically issued DTEs.
- Exact stock, cash, balances, reversals, and audit traces are the current
  acceptance criteria. Preserve clean document references and issuance-state
  fields so a future certified SII integration remains possible, but do not
  make SII connectivity a blocker or infer it as an active deliverable.

- User-facing workshop copy must call mechanic jobs `trabajo` / `trabajos`, not `pega` / `pegas`.
- User-facing HR copy must call staff `trabajador` / `trabajadores`, not `empleado` / `empleados`.
- Legacy route names, database enum values, table/function names, and historical file names may still contain `pegas`, `pega`, or `employee` for compatibility. Do not surface those legacy terms in labels, headings, empty states, toasts, PDFs, AI responses, or new documentation unless explicitly explaining the legacy internal identifier.

## Workshop Lifecycle Guardrail

- For mechanic jobs, `delivered_at` is a timestamp for the current delivered lifecycle state, not an independent archive flag. Jobs should be treated as delivered only when the current legacy/custom status resolves to `ENTREGADO`; moving a job back to `FINALIZADO`/`Terminado` or any non-delivered state must clear `delivered_at` so `Trabajos: Activos` only hides currently delivered and paid jobs.
- Any selector labelled as active workshop work must reuse the canonical
  `isMechanicJobOperationallyActive` policy used by `Trabajos: Activos`; a
  `deleted_at is null` query is only an archive filter and must never be
  presented as active-work eligibility.

## Workshop Job Mode Guardrail

- The canonical job-mode contract is orthogonal: `workflow_kind` owns
  service/quotation/warranty/sale behavior and `intake_kind` owns whether the
  shop actually received a bicycle, only a loose component, no object by
  design, or has not classified the intake yet.
  `job_type` remains a backwards-compatible facade; do not build new financial
  or bicycle-count logic from it alone.
- A component intake means the customer left only that component. It must not
  count as a received bicycle even if a related bike is retained as provenance.
- A quotation workflow is non-posting planning state. In the UI it has two
  explicit meanings: `Servicio · Presupuestar primero` when the shop already
  received a bicycle (`intake_kind = bike`), and `Cotización` when no physical
  object was received. Both may contain proposed `mechanic_job_items`, but
  neither may link an invoice or create stock, revenue, IVA, receivable, COGS,
  journal, or payment effects. A new bicycle service defaults to the first
  path; `Facturar ahora` preserves the established immediate-invoice path.
  For backwards compatibility the database may normalize the service-budget
  facade to `job_type = quotation`; canonical UI and financial guards must use
  `workflow_kind` plus `intake_kind`, never that facade alone.
- A workshop `sale/none` row is an operational collection wrapper for a real
  product sale where the customer left no bicycle or loose component. Its
  persisted legacy facade remains `job_type = service` for rollback safety.
  It must not expose diagnosis, enter bicycle/component counts, start a service
  warranty, or create a parallel payment schedule. Its linked sales invoice
  exclusively owns products, stock, revenue, IVA, receivable, partial payments,
  balance and accounting. A partially paid sale remains active; it leaves the
  active workshop list when the authoritative invoice is fully paid.
- Never infer that every product-only job without a bicycle is a sale. Resolve
  an ambiguous historical row through the audited
  `classify_mechanic_job_as_sale` command (or an exact one-row fingerprinted
  repair), preserving all existing invoice, payment, inventory and journal
  evidence byte-for-byte.
- Quotation decisions use `transition_mechanic_job_quotation`; approved quotes
  convert through `convert_mechanic_job_to_billable`. Billable document creation
  uses `create_billable_invoice_from_mechanic_job`. Do not restore client-side
  mode updates followed by a separate best-effort invoice call. The historical
  `create_invoice_from_mechanic_job` RPC is only a guarded compatibility alias;
  never expose or call its private `_internal` builder directly.
- Converting `Servicio · Presupuesto` reuses its complete persisted bicycle/ficha
  graph, preserves every line's existing `job_bike_id`, and keeps intentional
  `NULL` attribution as valid General job-wide scope; it never asks the worker
  to choose another object or performs a conversion-time graph upsert. Only a
  standalone `Cotización` keeps the explicit bicycle/component intake picker
  and may assign its previously unscoped lines inside the audited conversion
  RPC. Never bulk-backfill NULL attribution without row-specific human evidence.
  Both paths must atomically create exactly one invoice and leave one
  tenant-scoped strong relationship. Its canonical source of truth is
  `mechanic_jobs.invoice_id -> sales_invoices.id`; invoice-to-job navigation is
  the reverse lookup over that same foreign key. Do not add a second writable
  inverse pointer unless every legacy client, backup/restore path, hard-delete
  path and recovery script has first been migrated and proven, because two
  pointers can drift and are not stronger than one enforced relationship.
- New clients must never depend on direct quotation status/workflow writes.
  The database's narrowly bounded legacy bridge exists only to keep an older
  deployed client operational during rollout; it accepts no content drift,
  unapproved conversion, unresolved intake or expired approval without reason,
  and appends every accepted transition to the canonical event ledger.
- Operational job status changes use `transition_mechanic_job_status`; table,
  list, calendar and routed/embedded form surfaces must not update
  `mechanic_jobs.status`, `status_id` or lifecycle timestamps directly. The RPC
  derives the legacy mirror from the active tenant status, timestamps from the
  database clock and appends an immutable exact-key receipt. An ordinary job
  save omits those columns entirely so `UPDATE OF` triggers cannot run by
  accident.
- **Corrected 2026-08-24:** an acknowledged status command returns enough
  authority to replace that exact tenant/job row. Merge its snapshot
  surgically, retain derived projections only from the same job/tenant, and
  reconcile lifecycle metrics with a guarded single-job read; do not follow a
  successful State-chip change with a full Jobs `_loadData`. A rejected or
  unresolved outcome still invalidates and takes the full-load fallback.
- Public-store customer code is read-only for workshop status. Do not restore
  the removed direct approve/reject writers. A future customer approval flow
  requires its own ownership-validating server command and audit receipt; it
  must not reuse an employee RPC by weakening tenant authorization.
- An operation key replays only the exact same job, event type, and request
  payload. Reusing it for another transition must fail rather than returning an
  unrelated receipt.
- Historical intake classification must remain conservative. Use proven bike
  links, explicit component subjects, or the narrowly documented wheel-only
  backfill with explicit received/left/collection language; a product or repair
  description mentioning a wheel or tire is not enough. Otherwise preserve
  `mode_needs_review` instead of guessing.
- Resolve a flagged service/warranty row only through
  `classify_mechanic_job_intake`: a bicycle must be active and owned by the job
  customer/tenant; a loose component must use an active same-tenant subject or
  an explicit manual description. The command is idempotent and auditable and
  must never create or change invoices, payments, stock or journal entries.
- The initial job-mode backfill is permanently bounded by
  `mechanic_job_mode_backfill_eligible` at `2026-07-16 05:15:00+00`. Never move
  that cutoff forward: future schema reapplication must not classify newer
  operational rows as history.

---

# Platform Priority And Cross-Platform Usability

The primary product experience is **macOS desktop**. For every task, agents should prioritize macOS desktop usability first when deciding layout density, keyboard/mouse workflows, panel behavior, window sizing, shortcuts, native integrations, and performance expectations.

This does **not** mean other platforms are optional. Every implementation must still consider:

- Windows desktop usability, because the ERP is actively used on Windows.
- iOS and Android usability, especially for workflows that may be used on phones/tablets.
- ERP web usability, including browser constraints, responsive layout, and deploy behavior.
- Public store web usability, including mobile storefront behavior, SEO, performance, and clean routing.

## Cross-platform rule

- Provide phone and tablet behavior when the route or feature can be reached on
  iOS, Android, ERP web, or public store web.
- Avoid macOS-only assumptions in shared business logic, services, database
  flows, Supabase integrations, route handling, auth/OAuth, notifications,
  email/messaging, inventory/accounting logic, and data sync.
- Native platform code may diverge when necessary, but shared domain behavior
  must remain consistent across platforms.

## El diseño del ERP

Lo crea Claude, sin guías de UI: `CLAUDE.md` «El diseño del ERP: sin reglas de
aspecto» (dueño, 2026-12-06), con lo poco que se mantiene porque evita fallas.

## UI-led refinement is full product refinement

Every gradual UI migration or module redesign must follow
`docs/architecture/APP_REFINEMENT_MASTER_PLAN.md`. The visual surface is the
priority and discovery point, but the work is not a skin pass: the same task
audits UX, terminology, state transitions, domain logic, backend ownership,
authorization, concurrency, accounting, inventory, consumers and operational
evidence.

For every persistent mutation, map both directions before declaring the module
complete:

```text
Owner -> Control -> Operation -> Consumers
Source -> Forward effect -> Correction/Reversal -> Projections -> Evidence
```

A consequential transaction must have a formal correction path appropriate to
its domain — reversal, void, reopening, return, credit note or supersession.
Preserve the original, require a reason, append linked evidence, execute the
inverse accounting/stock/business effects exactly once through the canonical
owner, and recalculate every projection. Never expose a destructive hard delete
of posted evidence as the normal correction workflow. If the capability does
not exist, the module remains `partial`; a polished UI does not waive this gate.

## Verification Expectations

When a task changes UI, UX, integrations, build behavior, routing, auth, notifications, messaging, files, printing/PDFs, scanning, or platform-specific plugins:

1. Verify the macOS desktop path first when available, using the native
   session and app control described in
   `docs/development/AGENT_MACOS_APP_CONTROL.md` (hot reload, real clicks,
   frame screenshots) rather than a browser rebuild.
2. Identify which other supported surfaces are affected: Windows, iOS, Android, ERP web, public store web.
3. Run or document the relevant cross-platform checks for those surfaces.
4. If a platform cannot be tested in the current environment, say so explicitly and keep the implementation structured so that platform can be tested cleanly later.

For a business-workflow change that reaches the phone, use it for real at
phone width (taps, typing, saving); a screenshot alone is not completion
evidence.

Do not mark a feature complete just because it works on macOS if the same code path obviously affects Windows, mobile, ERP web, or public store web.

## Native WebViews And App Zoom

The ERP uses `WindowZoomScope` to implement browser-style app zoom. The default desktop scale is currently `0.8`, so native platform views are usually rendered inside a transformed Flutter tree.

Native WebViews do **not** automatically inherit Flutter's transformed coordinate space in a trustworthy way. If a `WebViewWidget`, `InAppWebView`, WebView2 surface, or similar native platform view is placed directly inside the zoomed tree, the content can look correct while hit testing is wrong. The symptom is classic: links/buttons work at 100% zoom but click targets are offset at 80%.

Required pattern for native WebViews inside the zoomed app:

- Read `WindowZoomService.scale` on desktop.
- Wrap the native WebView in a zoom boundary like `_NativeBrowserZoomBoundary`: lay the native view out at `constraints * appScale`, then apply `Transform.scale(scale: 1 / appScale, alignment: Alignment.topLeft)` inside a clipped, top-left aligned box.
- Also sync the web content zoom to the app scale when the WebView API supports it (`pageZoom`, `textZoom`, `initialScale`, or equivalent). For simple HTML mail/content WebViews, inject a CSS/JS content scale when no native page zoom API exists.
- Do not fix this class of bug by adding click-coordinate offsets, nearby-link guessing, enlarged invisible hit targets, or JS "rescue" clicks. Those are fragile and will break again at another scale or layout.
- Any feature that maps user selection rectangles, screenshots, overlays, or hit-test bounds over a native WebView must keep coordinates in one space. When building a global viewport rect, transform both corners with `localToGlobal`; do not combine a transformed origin with raw `box.size`, because that mixes scaled and unscaled coordinates at 80% zoom.
- Verify native WebView interactions at both `100%` and the default `80%` app zoom before calling the fix complete.

### El navegador integrado no puede hacer passkeys (2026-09-03)

WKWebView expone `PublicKeyCredential` y `navigator.credentials`, así que un
sitio cree que hay passkeys y manda el desafío (Google: «Use your passkey to
confirm it's really you»); dentro de una app el diálogo de Touch ID nunca
aparece y la página queda cargando. `browserPasskeyUnavailableUserScript()`
(`lib/shared/utils/browser_passkey_policy.dart`) borra esa superficie en
`AT_DOCUMENT_START`, en todos los frames, y va en la lista de scripts
iniciales de pestañas y popups; los sitios ofrecen contraseña. La lista es un
campo `final` del State: un hot reload no la cambia, hace falta hot restart.
Costó una sesión de login del dueño atascada.

Current reference implementations:

- Browser workspaces: `lib/shared/widgets/webview_module_page.dart`
- Mail reader WebView: `lib/modules/mail/widgets/email_detail_view_unified.dart`

### Una ventana de otro origen no se lee en Dart web (2026-10-07)

En el ERP web una vista de otro origen es un `<iframe>` (la vista HTML del
editor del sitio es un `data:`), y el navegador sólo deja escribirle
(`postMessage`) y compararla (`typeof`, `instanceof`, `== null`). dart2js
compila un `!` como una lectura (`source.toString`) y una conversión de tipo
como una lectura de propiedades, y las dos lanzan `SecurityError`. Pasó con
`event.source!` del mensaje «listo» de la página: el listener se cortaba, el
editor nunca le contestaba y la vista HTML perdió su barra, «Agregar aquí» y
la edición de textos sólo en la web (en macOS va por los handlers de la
vista nativa). La ventana se guarda tal como llega, envuelta en un tipo de
extensión propio sin `!` ni `as`, y sólo se le llama `postMessage`
(`website_html_draft_picks_web.dart`). Se comprueba compilando con
`dart compile js` y leyendo el listener compilado, porque las pruebas de la VM
no lo ven.

### macOS HTML-to-PDF needs an attached, ready WebKit document

**2026-08-17 — the fixed-delay renderer failed only on another Mac.** The
macOS implementation behind `Printing.convertHtml` 5.14.2 loaded HTML in a
detached, zero-sized `WKWebView`, slept one second and called `createPDF`.
WebKit sometimes returned `WKErrorUnknown` even though the same app and HTML
worked on the development Mac. Machine-local success is not evidence for this
class of renderer.

App-owned macOS HTML-to-PDF rendering must use a non-zero `WKWebView` attached
to an ordered off-screen `NSWindow`, wait for `WKNavigationDelegate.didFinish`,
then poll the document's explicit readiness contract: `readyState`, fonts,
images, required root content and the renderer-owned ready flag. Only then call
`createPDF`; validate the `%PDF-` header and at least one `PDFDocument` page,
bound the whole operation with a timeout, and always tear down the window and
WebView. A regression must execute the native renderer with delayed JavaScript
content; a Dart mock or source-string assertion alone cannot prove the WebKit
lifecycle.

Email body `http` / `https` links should open in the ERP browser workspace (`/tools/web?url=...`) instead of the OS browser. Keep users inside the app unless the URL scheme is not a web page (`mailto:`, `tel:`, etc.) or the embedded site refuses to load and the browser workspace itself offers an external-open fallback.

## Browser Workspace Engine Strategy

The current ERP browser workspace uses `flutter_inappwebview`, which maps to native WebView engines: WKWebView on macOS/iOS, Android WebView on Android, and WebView2 on Windows. It is not the user's installed Google Chrome app, even when a Chromium-based engine is used.

Do not promise that an embedded browser can reuse the user's real Chrome profile, Chrome extensions, saved Chrome passwords, or Google Chrome Sync. Those belong to the Chrome app/profile and are not safely or normally embeddable inside the ERP. Browser-like memory must be implemented through the embedded engine's own profile/cache/cookies plus app-owned history, bookmarks, downloads, and file storage.

CEF/Chromium is a valid future desktop-browser engine experiment, but treat it as a separate prototype before replacing the current browser. It increases bundle size, native setup complexity, release risk, and maintenance ownership. Before making CEF the default, verify at least: app zoom hit testing at 80% and 100%, keyboard/input behavior, Google login persistence, cookies/cache across restarts, downloads, popups/new windows, internal workspace routing, memory use, macOS and Windows packaging, and fallback behavior for sites that block embedded browsers.

Android popup/OAuth contract (validated on a physical Samsung, 2026-08-08):

- Preserve the `CreateWindowAction.windowId` and host the corresponding child `InAppWebView`; never recreate an Android popup as an `InAppBrowser`, tab, or independent URL load. Android derives `CreateWindowAction.request.url` from the hit test under the pointer, so it can be an image and is not a trustworthy popup destination.
- If a provider leaves the attached child at `about:blank`, capture `window.open` at document start in a bounded, in-memory FIFO. Keep the full destination out of JavaScript handlers, storage, console, and diagnostics. Attach the native child first, allow Chromium's pending navigation to resume, then use the capture exactly once only after a bounded runtime probe still reports a real `about:blank`. An unconditional `loadUrl` races the pending navigation and can replay or invalidate OAuth state.
- Apply the same capture and `onCloseWindow` ownership to nested children. Closure is complete only when the provider returns to the opener, the Flutter popup route closes, and the parent observes the authenticated state.
- Debug logging is part of the security boundary. Keep the plugin's Dart debug logger disabled for browser WebViews, never log callback URLs/errors verbatim, and retain the pinned Android bridge patch under `packages/flutter_inappwebview_android`: `onConsoleMessage` must return `true` so Chromium does not mirror console source URLs (which can contain OAuth query data) into logcat.
- The minimum release gate is a focused source/test check plus a real physical-device flow: non-blank provider UI, successful return/close, authenticated parent after reload, and zero raw OAuth query markers in app/plugin/Chromium diagnostics.

---

# Build And Dependency Hygiene

This repo is used from multiple machines: macOS laptops/desktops and Windows laptops. Build behavior must be deterministic across those machines.

## Never Commit Installed Dependencies Or Build Caches

Do **not** commit installed/generated folders:

- `node_modules/` or `**/node_modules/`
- `.dart_tool/` or `**/.dart_tool/`
- `build/` or `**/build/`
- `Pods/` or `**/Pods/`
- Flutter/Xcode ephemeral caches such as `macos/Flutter/ephemeral/` and `ios/Flutter/ephemeral/`
- tool caches such as `.firebase/`

Commit the manifests and lockfiles instead:

- `pubspec.yaml` + `pubspec.lock`
- root `package.json` + `package-lock.json`
- `cloudflare-worker/package.json` + `cloudflare-worker/package-lock.json`
- `ios/Podfile` + `ios/Podfile.lock`
- `macos/Podfile` + `macos/Podfile.lock`

If a dependency folder is accidentally tracked, remove it from git tracking with `git rm --cached` and keep the local folder on disk. Do not delete another developer's local dependency/cache folder unless they explicitly ask for a clean rebuild.

## Pull / Build Baseline

After pulling changes on any machine:

1. Run `flutter pub get` at the repo root.
2. If working on the mobile scanner app, run `flutter pub get` in `mobile_scanner_app/`.
3. If root Node scripts are needed, run `npm ci` at the repo root.
4. If Cloudflare Worker scripts are needed, run `npm ci` in `cloudflare-worker/`.
5. For macOS/iOS native dependency changes, let Flutter run CocoaPods or run `pod install` in the relevant `macos/` or `ios/` folder.

Use lockfiles for repeatability. Do not use `npm install`, `flutter pub upgrade`, or broad package upgrades as a default fix for machine-specific build problems.

## Local Storage Hygiene And Build Cache Balance

This project is developed across multiple machines, including macOS laptops/desktops such as the MacBook Pro and Mac mini in Chile, plus a Windows laptop. Keep every machine clean enough to avoid emergency disk pressure, but do **not** routinely wipe all caches just because they are rebuildable. Many "junk" folders exist to keep Flutter, Xcode, Android, Gradle, CocoaPods, npm, and Supabase workflows fast.

The target balance is:

- Active development machines should keep enough warm caches for decent build times.
- Low-space machines should aggressively remove stale generated output and duplicate platform images.
- Cleanup must never delete source code, lockfiles, local database volumes, secrets, personal files, or another developer's local state unless explicitly requested.
- Agents should explain the first-build cost after cache cleanup: the next build may re-download dependencies, recreate Pods, rebuild Xcode DerivedData, re-pull Docker images, or cold-boot/download emulators.

### Safe Repo Cleanup Targets

These are safe to remove when disk space is low because they are regenerated from committed manifests, lockfiles, or tool state:

- root `build/` and `mobile_scanner_app/build/`
- **`build/test_cache/` above all** — `flutter test` adds compiled test dills
  on every run and never prunes them: it was **15 GB** of the 24 GB in
  `build/` on 2026-09-18. The debug app does not use it, so it can go even with
  a live canonical session, unless a `flutter test` is running right now. The
  same day `build/app/` (Android output, 3.7 GB) was the other big piece.
  **Check before moving, and check which folder the test belongs to**
  (2026-11-21). A `flutter_tester` can come from a copy of a commit under
  another session's scratchpad (`…/scratchpad/rel`), which compiles into
  its own `build/`. `lsof -a -p <pid> -d cwd -Fn` shows its folder. Only a
  test running in this checkout uses this `build/test_cache/`.
- root `.dart_tool/` and `mobile_scanner_app/.dart_tool/`
- **`.tmp/db/` se limpia por nombre, nunca por fecha** (2026-11-05). Ahí
  conviven los probes sueltos de cada ronda (`*.sql`, `production-shape-*.log`)
  con el estado de las herramientas, que también cambia a diario:
  `journal.jsonl` es la bitácora de auditoría de `scripts/db/query.sh` (una
  línea por llamada), `core-schema-inputs.sha256` lo usa `ensure_local.sh` para
  saber si reconstruir la base local y `preflight_projects.json` lo escribe
  `preflight.sh`. Un `find -newermt` mandó los tres a la Papelera junto con 53
  probes; se devolvieron con su fecha intacta. **Tampoco el registro de una
  prueba que sigue corriendo** (2026-12-07): `production-shape-<hora>.log` lo
  escribe `test_production_shape.sh` mientras dura, y moverlo a la Papelera
  le quitó la cuenta de errores de la restauración a una corrida en curso
  («pg_restore errors: ,»). Antes de mover, `pgrep -f test_production_shape`
  y `pgrep -f "supabase_cli.sh test"`; si hay una, se deja el más nuevo.
- **`.dart_tool/flutter_build/` grows like `build/test_cache/`** (2026-10-07):
  one hashed folder per build configuration ever compiled (web, macOS
  debug, release, test…), never pruned — 58 folders, 7.6 GB, of which two
  were in use. Move the folders untouched for more than two days
  (`find .dart_tool/flutter_build -mindepth 1 -maxdepth 1 -type d -mtime +2`)
  and keep `package_config.json`; a folder moved by mistake is only
  rebuilt on the next compile.
- Android Gradle intermediates such as `android/.gradle/` and `mobile_scanner_app/android/.gradle/`
- Flutter ephemeral folders such as `macos/Flutter/ephemeral/`, `ios/Flutter/ephemeral/`, and their `mobile_scanner_app/` equivalents
- local dependency installs such as root `node_modules/`, `cloudflare-worker/node_modules/`, `ios/Pods/`, `macos/Pods/`, and mobile scanner Pods when the relevant lockfiles are present

Check for a live canonical Flutter session before removing root `build/` or
`.dart_tool/`: `pgrep -f "flutter run|vinabike_erp.app"` (PIDs only). The running app
binary lives under `build/macos/Build/Products/Debug/`, and the incremental
compiler holds `.dart_tool/package_config.json` and its dill cache, so deleting
either kills a session another agent or the owner may be mid-round on. Report
the live session and skip those two targets instead — they are only safe on an
idle checkout.

Never add `-l` to that check (corrected 2026-10-04). The canonical session's
`flutter run` and its `screen` wrapper carry the Supabase key as a
`--dart-define` in their arguments, so `pgrep -fl` prints it into the
transcript; it happened once while following this paragraph. `pgrep -fl
vinabike_erp`, which only matches the app binaries, is still how to tell the
Debug and installed apps apart.

Do **not** use broad recursive cleanup such as deleting every folder named `build` anywhere under the repo. Some vendored or tracked dependency trees may legitimately contain a directory named `build`. Prefer explicit known generated paths, and check `git status --short` after cleanup. If tracked files were removed by mistake, restore only those files.

### Safe Machine-Level Cleanup Targets

On macOS, it is generally safe to clear these when space is tight, with the tradeoff that the next build may be slower:

- Xcode DerivedData: `~/Library/Developer/Xcode/DerivedData`
- old iOS DeviceSupport symbols: `~/Library/Developer/Xcode/iOS DeviceSupport`
- unavailable or erased simulator data through `xcrun simctl delete unavailable` or `xcrun simctl erase all`
- CocoaPods, Homebrew, npm, pub, pip, and Gradle caches
- editor workspace caches such as VS Code/Cursor/Antigravity `workspaceStorage`, `CachedData`, `Cache`, `Code Cache`, old logs, and crash reports
- `~/Library/Caches/Codex`, the Codex app's browser cache: the owner uses only Claude since 2026-12-06 (1.2 GB that day). The `ChatGPT for Chrome` host that runs from `~/.codex/plugins` is a separate Chrome extension; leave it.
- downloaded installers in `~/Downloads` such as old `.dmg`, `.pkg`, `.zip`, and app installer files
- unused Docker images through normal prune commands
- agent probe artifacts in `/private/tmp`, especially `vinabike-*` PDFs, build
  folders and `*-readback.*` temp dirs left by print/PDF/release probes

#### Probes write to `/private/tmp` and nobody deletes them (2026-08-20)

A single print probe left `/private/tmp/vinabike-print-operation-probe.pdf` at
**33 GB** and took the machine to 867 MB free — WhatsApp and the browser would
not start. The file was not produced by any versioned script: it came from an
ad-hoc probe command in an agent session on 2026-08-17.

The cause is structural, not a one-off: PDF/print probes render into
`/private/tmp` with no size cap, a bad layout loop can grow the output without
bound, and macOS only prunes `/private/tmp` on reboot for files older than three
days — on a machine that is rarely rebooted, nothing ever reclaims them.

Therefore:

- A probe that renders a document writes to the session scratchpad, not to a
  bare `/private/tmp/<name>.pdf`, and the session deletes it in the same round.
- Check the output size before opening or keeping it. A page-count probe that
  produces gigabytes is a runaway render, not a result — the finding is the bug,
  and the file is deleted rather than inspected.
- When disk pressure is reported, measure `/private/tmp` before any cache:
  `du -sh -- /private/tmp/* | sort -hr | head`. It is not covered by
  `flutter clean`, by editor cache clearing, or by any repo-level target, so it
  is invisible to every other cleanup path in this document.
- **El scratchpad se limpia cuando terminaron tus tareas de fondo**
  (2026-12-10). Una suite corrida con `TMPDIR` en el scratchpad guarda ahí,
  mientras dura, la carpeta de trabajo de `flutter test` (`flutter_tools.*`)
  y los registros del gate (`vinabike-flutter-test*`). Una limpieza los movió
  a la Papelera a los 3 minutos de partir. La suite que cargaba se cortó por
  tiempo a los 12 minutos, las 824 que faltaban cayeron con «Creation of
  temporary directory failed», y el flutter tool quedó quieto al 0 % de CPU
  2 h 30 min, hasta que otra sesión lo vio con `ps`. El gate escribe recién
  al terminar, así que su log no mostraba nada. Antes de mover el
  scratchpad, que no quede una tarea tuya corriendo; si queda, esas carpetas
  se dejan.

#### Medido el 2026-12-12 (32 GB libres de 460)

Lo de la sesión fue 0,9 GB a la Papelera: clones de publicación en el
scratchpad, capturas y `build/test_cache` (53 MB esta vez). La Papelera quedó
en ~8 GB. Lo grande fueron dos historiales de sesiones de Claude de este
proyecto, de 5,4 y 5,3 GB cada uno
(`~/.claude/projects/-Users-Claudio-Dev-bikeshop-erp/<sesión>.jsonl`). En el
de la sesión que lo midió, abierta desde el 6 de diciembre, 3,3 de los 5,4 GB
son líneas con imágenes: cada captura que el agente mira queda guardada en
el historial y no se borra al cerrar la ronda. Por eso la pantalla se lee
por semántica o texto (`AGENT_VISUAL_WORKFLOW.md`) y se captura sólo lo que
se va a mostrar o comparar. Borrar un historial es del dueño: no tiene
vuelta atrás.

#### Medido el 2026-12-10 (36 GB libres de 460)

Las sesiones dejaron poco: los restos del scratchpad (unos 3 MB) y 71 MB en
`.dart_tool/flutter_build`; `build/test_cache` no existía. `build/` (1,8 GB)
se quedó porque tiene la app de debug viva. Lo grande sigue siendo del
dueño: 7,1 GB de historiales de la app, la Papelera (4,3 GB) y lo de
Android y los simuladores.

En la tarde del mismo día quedaban 28 GB. Lo de la sesión fueron 94 MB
(scratchpad y `build/test_cache` del worktree). La Papelera había llegado a
7,9 GB, y lo que se mueve ahí no libera nada hasta que el dueño la vacía:
con poco espacio, lo primero que se le dice es su tamaño. La app de Claude
ocupaba 10,8 GB, 7,3 de ellos historiales.

**`du` cuenta mal los worktrees.** Sumando `du` de cada carpeta de
`.claude/worktrees`, 12 worktrees daban 11,5 GB. `get_storage_usage` dice
3,1 GB, porque APFS comparte entre copias los bloques que no cambiaron y `du`
los cuenta en cada una. El peso de los worktrees sale de
`get_storage_usage`, no de `du`.

#### Medido el 2026-12-09 (40 GB libres de 460)

Lo de las sesiones fue poco: 0,7 GB a la Papelera. Eran los restos del
scratchpad, la caché de pruebas y las cachés de VS Code, Cursor y
Antigravity, que estaban cerrados. Lo grande sigue siendo del dueño, y ya no
hay que recorrer carpetas para medirlo:

- **La app de Claude:** la herramienta `get_storage_usage` (`ccd_host`) da en
  una llamada lo mismo que Ajustes › Sistema › Almacenamiento: 13,4 GB, de
  ellos 7,0 de historiales y 6,4 de los siete worktrees de
  `.claude/worktrees`. Su limpieza (`clean_up_worktrees`) muestra una tarjeta
  que aprueba el dueño.
- **Tres worktrees de Codex** en `~/.codex/worktrees` (0,6 GB), con cambios
  sin commitear de agosto: no se mueven sin su palabra.
- **Android:** el SDK (10 GB) y el emulador (4,8 GB), en uso.
- **Navegadores:** las cachés de Edge (1,9 GB) y Chrome (1,5 GB), con los
  navegadores abiertos.
- **Simuladores y Papelera:** los simuladores iOS (8,1 GB) y la Papelera
  (3,0 GB).

Una medición con variables en las rutas (`b=~/…; du "$b/…"`) la frenó el
control de borrados de Claude Code, aunque no borraba nada: se escribe con
rutas literales.

#### Medido el 2026-12-02 (22 GB libres de 460)

**Corrige lo del 2026-11-30:** Gradle 8.14 sí se usa. Es de otros proyectos
del dueño en `~/Dev` (`stocksAPP` y `lifeVault` piden `gradle-8.14-all`). Dos
días después de moverla ya estaba de vuelta (3,0 GB más la distribución), con
cambios de ese mismo día. El emulador Android también cambió ese día
(`userdata-qemu.img.qcow2`, 1 GB). No se mueven: los ocupa otro trabajo, y
moverlos sólo obliga a bajar todo de nuevo. Antes de declarar ajena una caché,
se busca quién la pide en `~/Dev/*/android/gradle/wrapper/` y se mira su
fecha (`stat`).

Del repo no había nada grande. `.dart_tool/flutter_build` pesaba 28 KB, la
caché de pruebas 62 MB y la Papelera 64 MB (el dueño la había vaciado). Lo
grande sigue siendo del dueño: los simuladores iOS (8,1 GB) y los worktrees de
`.claude/worktrees` (6,4 GB).

#### Medido el 2026-11-30 (16 GB libres de 460)

La Papelera ya tenía 10 GB sin vaciar de rondas anteriores. Moverle más no
cambió el disco (16 GB antes y después).

**Fueron a la Papelera (21 GB en total):**
- DerivedData (2,3 GB);
- la caché de Gradle 8.14 y su distribución (3,2 GB más la distribución):
  `android/gradle/wrapper` pide 8.11.1, así que la 8.14 no es de este repo;
- los datos del emulador Android, otra vez (4,5 GB);
- la caché de pruebas (0,2 GB).

Una sesión de la app estaba viva, por eso `build/` (1,9 GB) quedó.

**Lo que queda es del dueño:**
- vaciar la Papelera;
- los simuladores iOS (8,1 GB, `simctl erase` no pasa por la Papelera);
- los worktrees de `.claude/worktrees` (6,4 GB);
- los historiales de sesiones de Claude y Codex.

#### Medido el 2026-11-24 (35 GB libres de 460)

Del repo había poco: `build/` tenía 2 GB, con una sesión de la app viva; la
caché de pruebas, 0,2 GB; y `/private/tmp`, 11 MB. Lo grande estaba fuera:

- **El emulador Android volvió a 4,4 GB** doce días después de mover sus
  datos. Eran 2,3 GB de `userdata-qemu.img.qcow2` y 2,1 GB de
  `snapshots/default_boot`, el arranque rápido que guarda solo al cerrarse.
  La guía de `AGENT_MACOS_APP_CONTROL.md` lo arrancaba sin
  `-no-snapshot-save`; ya lo lleva. Los dos fueron a la Papelera.
- **Tres simuladores iOS apagados suman 8,1 GB.** `xcrun simctl erase` borra
  sin pasar por la Papelera y se lleva la app instalada, así que decide el
  dueño.
- **Siete worktrees en `.claude/worktrees/` suman 6,5 GB.** Cinco son del
  29 y 30-oct, y `clean_up_worktrees` los saca recién a los 30 días sin
  actividad. Uno tiene un cambio sin commit.
- **Lo que decide el dueño:** el historial de `~/.codex/sessions` (6,1 GB) y
  de `~/.claude/projects` (5,5 GB), y las cachés de Edge (1,9 GB) y Chrome
  (1,7 GB), que se vacían desde cada navegador.

#### Medido el 2026-11-12 (7,6 GB libres de 460)

Quién tenía el espacio: WhatsApp (82 GB, del dueño), `~/Library/Application
Support` (30 GB) y las cachés de desarrollo: datos del emulador Android
(`~/.android/avd/*/userdata-qemu.img.qcow2`, 8,5 GB), simuladores iOS (7,9 GB),
DerivedData (7,6 GB), Gradle (6,2 GB), `~/.codex/sessions` (6,1 GB), el NDK
(5,2 GB en dos versiones; Flutter usa una sola, la de `FlutterExtension.kt`),
el historial de Claude (4,6 GB), cinco worktrees de sesiones de Claude (4,5 GB;
`clean_up_worktrees` sólo saca los de sesiones sin actividad en 30 días) y
20 GB de swap. Del repo: `build/` 2,1 GB y `.tmp/` 3 GB. Fueron a la Papelera
26 GB: DerivedData, Gradle, los datos del emulador, el NDK 27, CocoaPods y la
caché de pruebas.

- **Mover a la Papelera no libera nada hasta que el dueño la vacía.** El
  reporte lo dice con la cifra; si no, la limpieza «hecha» deja el disco igual.
- **Lo que Docker ya no usa ocupa el Mac hasta que se recorta (2026-12-11).**
  El disco de Colima crece con cada base de prueba y no se achica solo, aunque
  la base se borre. `colima ssh -- sudo fstrim -av` devolvió 6 GB en un
  segundo, sin Papelera y sin tocar ningún volumen (`ls -ls
  ~/.colima/_lima/_disks/colima/datadisk`, antes y después). Va primero
  `bash scripts/db/production_validation.sh cleanup --all --include-templates`:
  ese día borró 95 bases `vpv_*` (3,8 GB) que la validación vieja había dejado
  y que nadie encontraba porque su carpeta ya no estaba.
- **Una compilación local de Android no cabe con el disco justo.**
  `./gradlew :app:compileDebugKotlin` con 11 GB libres bajó la distribución de
  Gradle, rehízo `caches/<versión>` (2,4 GB) y, sumado el swap, dejó el disco
  en 6 GB en diez minutos sin salir de la configuración. Bajo unos 20 GB
  libres no se corre Gradle en este Mac: las versiones se compilan en CI.
- **El Kotlin de la app se revisa sin Gradle** mientras exista la caché de
  módulos: `kotlin-compiler-embeddable` y `kotlin-stdlib` de
  `~/.gradle/caches/modules-2`, con el `android.jar` de la plataforma, el
  `flutter_embedding_*.jar` y los `classes.jar` de `androidx.core` y
  `lifecycle-common`, corren en un minuto con el JDK 17 (con el JDK 25 el
  compilador 2.0 falla al leer la versión de Java). Los errores que queden en
  archivos que piden librerías fuera de ese classpath (media3, clases Java
  propias) no cuentan: lo que se mira es que los archivos tocados salgan sin
  errores. Sin esa caché, la comprobación es la compilación de CI.
- `.tmp/db/production-validation` y `.tmp/releases/checkpoint-20260907*` están
  citados por documentos y scripts, y `.tmp/product-spec-catalog` lo leen las
  pruebas de `scripts/inventory/`: no se mueven sin leer quién los usa.

#### Measured on 2026-09-18 (28 GB free of 460)

`/private/tmp` was only 0.7 GB this time. What held the space, in order:
WhatsApp media in `~/Library/Group Containers/group.net.whatsapp.*` (**52 GB**,
the owner's — cleared only from WhatsApp › Storage, never by an agent), repo
`build/` (24 GB, 15 of them `build/test_cache/`), Codex session history in
`~/.codex/sessions` (11 GB, the owner decides), the Android emulator AVD
(7.5 GB), Gradle caches (7.9 GB) and the second account
`/Users/katalinplummer` (unreadable, needs the owner's admin password). Two
`flutter_tester` processes orphaned 9 and 29 days earlier were still alive
under `launchd`; the hook blocks `kill`, so they are reported, not signalled.

**«System Data» on this Mac is not the usual suspect.** There were no Time
Machine local snapshots (`tmutil listlocalsnapshots /`). The simulator runtime
looks like 22 GB in `/Library/Developer/CoreSimulator/Volumes`, but that is the
*mounted* image; the real cost is its 9.9 GB image in
`/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime` plus 3 GB of
dyld cache, and it is the only runtime (keep it).
`/private/var/folders/*/X/com.google.Chrome.code_sign_clone` and the Edge
equivalent are a copy of the browser that Chrome/Edge create **at launch and
remove on a normal quit**. **Correction, same day:** the 3 GB found here were
not a pile-up — one clone per browser that was open at the time (Edge's 1.6 GB
is exactly `Microsoft Edge.app`), after 36 days of uptime, and the folder was
empty once both were closed. Clones only accumulate when the browser is
**killed instead of quit** (crash, force-quit, automation that ends Chromium
without `browser.close()`) — the Codex and Playwright trackers report 50–62 GB
that way. So: count clones, not bytes; one per open browser is normal, several
per browser is the leak. A restart clears any leftover, together with orphaned
`flutter_tester` processes.

**Measured again on 2026-10-06 (31 GB free):** 18 clones, 25 GB by `du`,
all from one night of Playwright measurements that launch the installed
Chrome (`executablePath`) — every script that threw before
`browser.close()` (a navigation that destroyed the context, a timeout) left
one. Wrap the browser in `try { … } finally { await browser.close(); }`, and
before moving leftovers to the Trash ask **in a command of its own** who has
each one open: `lsof +D <clone>`, and move only those that nobody has.
(Corrected 2026-12-11: a date does not tell. A Chrome that updates itself
while open makes itself another clone, so the owner's Chrome, open since 12-06,
was running from one of 12-09, and a system service had another; both were
moved and put back at once.) Moving clones does not free space until the
Trash is emptied, and APFS may share their blocks with `Google Chrome.app`.

**Otra vez el 2026-11-20 (18 GB libres), esta vez con la causa a la vista:**
21 clones, unos 32 GB según `du`. `scripts/dev/design_board_shot.cjs` cerraba
Chrome sólo si el tablero salía bien: un tablero que tira error dejaba un clon
por corrida (reproducido, de 1 a 2). Desde ese día lo cierra en un `finally`, y
tres corridas con un tablero roto no dejaron ninguno. La suma de `du` no es lo
que se libera: los clones de una misma versión comparten bloques entre sí y con
la app de esa versión, así que cuenta cerca de un paquete (1,5–2 GB) por versión
que ya no está instalada ni abierta — `defaults read
<clon>/*.app.bundle/Contents/Info CFBundleShortVersionString` la dice; ese día
eran tres versiones viejas, unos 5 GB estimados. El swap pesaba más: 18 GB de
archivos de intercambio en el mismo disco (`sysctl vm.swapusage`), y sólo un
reinicio los devuelve.

**Again on 2026-10-25 (46 GB free):** 25 Chrome clones and one Edge clone,
40 GB by `du`; besides the 6–7 Oct batch, five came from the 24–25 Oct
storefront rounds (Playwright header and search checks). So a round that
launches the installed Chrome from a script counts the clones before it
closes, not only when the disk is low.

**On 2026-11-03 (46 GB free) the agent's share was already small:** repo
`build/` 2 GB (the live debug app), `build/test_cache/` 0.1 GB,
`.dart_tool/flutter_build/` 0.2 GB, `/private/tmp` and `$TMPDIR` under
0.4 GB, and one leftover Chrome clone (1.4 GB, from a Chrome started on 11-01
that was no longer running). That is under 2 GB in all, so the Mac cannot get
back above 50 GB through agent cleanup. The rest belongs to the owner:
WhatsApp, `~/.codex/sessions` (6.4 GB) and the Android AVD (8.6 GB). Once the
agent's share is moved, report those three with their sizes instead of
hunting for more.

**On 2026-11-09 the drop had no files behind it (15 GB free, 38 the evening
before).** `du` found nothing new in the repo, `/private/tmp`, `$TMPDIR` or
the Trash. 18 GB were swap: `sysctl vm.swapusage` showed 18 GB of swapfiles,
which live in `/System/Volumes/VM`. That volume shares the APFS container with
the data volume, so swap comes out of the free space `df` reports while no
`du` under the home sees it. It shrinks when memory pressure drops and goes
away on a restart (the Mac had been up 45 days). The other 5 GB were a fresh
iOS simulator build of another project in `~/Library/Developer/Xcode/DerivedData`
(the folder's `info.plist` names its `WorkspacePath`), in use that night, so it
stayed. When `df` falls by many gigabytes within hours, read `vm.swapusage`
before hunting caches.

**El 2026-11-21 (28 GB libres), lo grande de `/private/tmp` era el scratchpad
de una sesión de otro proyecto.** `/private/tmp/claude-502` pesaba 3,2 GB, casi
todo el scratchpad de una sesión de `lifeVault` (9.680 archivos, ninguno
escrito en dos días). Se fue a la Papelera: un scratchpad es temporal por
definición. Las carpetas de sesión se llaman `-Users-Claudio-Dev-<proyecto>`,
y `du -sh */*` toma ese nombre por una opción: con `2>/dev/null` no imprime
nada y parece que no hay nada. Se mide con `du -sh -- ./*/*`. Lo de los agentes
dejó 7,9 GB en la Papelera. Lo demás era del dueño o de nadie en particular:
WhatsApp 82 GB, swap 13 GB, simuladores iOS 8,1 GB, Gradle 6,2 GB,
`~/.codex/sessions` 6,1 GB y el AVD 4,4 GB.

#### Headless Chrome profiles in `$TMPDIR` (2026-09-24)

A load-time harness that starts headless Chrome with
`--user-data-dir=$(mktemp -d)` leaves a ~33 MB profile per load in
`$TMPDIR` (`/var/folders/<xx>/<hash>/T/`), not in `/private/tmp`: one
afternoon of storefront measurements left 26 of them, **852 MB**, invisible
to the `/private/tmp` check above. A measurement script moves its own profile
to `~/.Trash/limpieza-<date>/` when Chrome exits; when disk pressure is
reported, also run `du -sh "$TMPDIR"`.

**How to clean here:** the repo hook blocks `rm -rf`, `find -delete` and
`kill`. Move targets with `mv` into one dated folder, `~/.Trash/limpieza-<date>/`
(same APFS volume, so it is an instant rename), report the size, and let the
owner empty the Trash. That keeps every step recoverable and one command away
from undone.


On Windows, the equivalent cleanup targets are usually:

- repo `build\`, `.dart_tool\`, `android\.gradle\`, `node_modules\`, and generated Windows build folders
- Gradle cache under `%USERPROFILE%\.gradle\caches`
- Flutter/Dart pub cache under `%LOCALAPPDATA%\Pub\Cache`
- npm cache under `%LOCALAPPDATA%\npm-cache`
- Android SDK and emulator images under `%LOCALAPPDATA%\Android\Sdk` and AVD data under `%USERPROFILE%\.android\avd`
- VS Code/Cursor workspace storage under `%APPDATA%\Code\User\workspaceStorage` or the equivalent editor profile folder
- old installers in Downloads

### Keep These For Decent Build Times

Do not wipe these routinely on active machines:

- the Android SDK platform/build-tools versions currently used by the repo
- the Android NDK version expected by Flutter's current `flutter.ndkVersion`; check the local Flutter tool before deleting duplicate NDK folders
- at least one Android emulator system image if Android emulator testing is done frequently on that machine
- the iOS simulator devices/runtimes actually used on macOS machines
- Gradle, pub, npm, CocoaPods, and Xcode caches on machines with comfortable free space
- Docker images for actively used local services when avoiding re-pulls matters

For remote or slower-network machines, especially the Mac mini in Chile, prefer keeping one warmed set of Android/iOS/Flutter caches unless free space is already becoming a problem.

### Never Delete Without Explicit Approval

These can contain important local state and must not be removed during routine cleanup:

- Supabase/Postgres Docker volumes or bind-mounted data
- Colima/Docker Desktop VM disks
- Docker volumes, especially when local databases may live there
- `.env` files, secrets, credentials, certificates, keystores, signing keys, and provisioning profiles
- user documents, photos, messages, mail, browser profiles, password stores, and app profile data
- Git history or working-tree changes
- local database dumps unless the user explicitly identifies them as disposable

Avoid `docker system prune --volumes` unless the user explicitly wants to delete local Docker volumes and understands that local database data may be lost.

### Recommended Cleanup Rhythm

- Normal day-to-day work: keep caches warm; do not run full cleans unless a build is broken or disk is low.
- When free space drops below roughly 30-50 GB: remove repo build outputs, stale editor workspace caches, old installers, and stale platform caches first.
- Monthly or before travel/remote work: clean old Android emulator images, old iOS DeviceSupport, old Xcode DerivedData, and duplicate NDK/system images, while keeping one current working set.
- After a major Flutter/Xcode/Android Studio upgrade: remove old platform versions and stale generated outputs once the new toolchain is confirmed working.

After any large cleanup, document the expected rebuild cost and run or request the minimal dependency warmup needed for the next task: `flutter pub get`, `npm ci`, `pod install`, Android SDK image download, or a first local build.

## Native Build Slowness Triage

When a build suddenly gets slower after recent commits, inspect dependency/platform changes first:

- `pubspec.yaml` / `pubspec.lock`
- `macos/Podfile.lock`
- `ios/Podfile.lock`
- `windows/flutter/generated_plugins.cmake`
- platform project files under `macos/`, `ios/`, `windows/`, and `android/`

Native plugins such as Firebase, in-app web views, ML Kit, WebView, Bluetooth, and notification plugins can make the first build after pull slower because Xcode/MSBuild/CocoaPods recompiles native code. Document this when introducing or upgrading them.

For cross-device inconsistency, compare toolchain versions before changing app code:

- `flutter --version`
- `dart --version`
- `xcodebuild -version` on macOS
- `pod --version` on macOS/iOS work
- `node --version` and `npm --version` for JS/Cloudflare work

## macOS `MallocStackLogging` Warning

The terminal warning:

```text
MallocStackLogging: can't turn off malloc stack logging because it was not enabled.
```

is a macOS allocator/debug-environment warning from the local shell/tool process. It is not, by itself, a Flutter build failure if the build already says `Built ... .app`.

When this appears:

- First confirm whether the build succeeded.
- Check local shell/Xcode environment variables such as `MallocStackLogging`, `MallocStackLoggingNoCompact`, `MallocScribble`, and `MallocGuardEdges`.
- Treat it as machine-local unless the repo explicitly sets those variables.
- Do not add repo code workarounds for this warning without evidence that it affects the app binary or causes a real build failure.

## Desktop Auto-Update Runbooks

The ERP desktop app has app-owned update paths for non-technical coworker
installs on Windows and macOS. They share the Flutter prompt and guarded GitHub
publication model, but their installers are platform-specific. Do not assume
either path applies to web, Android, iOS, or Flutter debug runs.

### macOS Internal Update Architecture

macOS internal releases intentionally avoid a paid Apple Developer dependency.
They are not Developer ID signed or Apple-notarized. Instead, the operator opts
into the internal channel once, and every update is verified against a dedicated
Ed25519 release key before the bundle-specific quarantine attribute is removed.
Never disable Gatekeeper globally, never use `spctl --master-disable`, and never
remove quarantine from an unverified download or a broad directory.

Primary files:

- `.github/workflows/macos-release.yml` builds, validates, packages, and retains
  the artifact. Only an explicit `publish_release=true` dispatch enters the
  protected `Production` job, signs the manifest, and publishes a coworker
  update.
- `scripts/install_vinabike_erp_macos.sh` is the one-time installer and the
  per-user background prepare/apply/rollback worker.
- `scripts/macos/macos_update_allowed_signers` contains only the public update
  signing key. The private key belongs in the GitHub Actions secret
  `MACOS_UPDATE_SIGNING_KEY` scoped to the protected `Production` environment
  and the approved local credential store, never Git or a repository-level
  secret available to artifact-only builds.
- `scripts/publish_macos_update.sh` is the developer publish helper used by the
  `Publish macOS Update (all changes)` VS Code task.
- `scripts/releases/prepare_erp_update.sh` owns the one shared stage, commit,
  push, and exact-SHA handoff for the top-level
  `Publish ERP Update (macOS + Android)` VS Code task.
  `Cmd+Shift+B` resolves that combined task as the macOS-only default. When an
  agent branch is not Production-authorized, preparation may switch to
  the canonical branch (`main`) only if both names identify the exact live
  canonical commit;
  any other history remains a fail-closed review boundary.
- `scripts/releases/qualify_erp_update.mjs` waits for the push-triggered
  exact-SHA ERP Integrity Gate, dispatches that gate once when path filters did
  not create a run, and upgrades the private handoff with successful live proof.
- `scripts/releases/erp_update_state.sh` validates that short-lived handoff
  from inside `.git`; platform publishers may read it but must never use it to
  share or relocate signing credentials.
- `scripts/run_flutter_test_gate.sh` is the shared machine-readable Flutter
  test gate. It prints the exact failed test, file, expectation, and stack
  location without burying the failure beneath widget debug output. For the
  generic widget-test error, it extracts only the bounded Flutter framework
  exception tied to that same test ID.
- `docs/MACOS_DESKTOP_DISTRIBUTION.md` is the coworker and operator runbook.

The normal macOS publish task intentionally mirrors the Windows developer flow:
check Production branch permission, stage and commit all Source Control changes,
push the current branch, reuse or dispatch the exact-SHA guarded publish run,
wait with concise status/failure diagnostics, and verify that `macos-latest` plus
the immutable release identify the same commit and run. Do not reintroduce a
mandatory local npm/Flutter/analyzer/test/web-build preflight into this task.
GitHub Actions owns the complete integrity gate and clean native build; the
developer helper owns dispatch, observation, and exact publication evidence.

2026-09-04 correction: the AliExpress files in `assets/browser/` are packaged
mirrors, not independent sources. The originals are `content.js`, `invoice.js`,
and `invoice.css` under `tools/chrome-extensions/aliexpress-invoice-generator/`;
keep each matching `aliexpress_invoice*` asset byte-identical. Editing only the
packaged invoice passed the renderer/browser focused tests but cost a full CI
round when the mirror guard failed. For changes to either copy, include
`fvm flutter test --no-pub test/unit/aliexpress_asset_mirror_test.dart` in the
focused checks before preparation. Do not remove the guard or package `tools/`
directly: the separate asset location preserves macOS DevFS hot reload.

The paired ERP update tasks are deliberately one user action with two separate
platform publishers:

- macOS: `Publish ERP Update (macOS + Android)`
- Windows: `Publish ERP Update (Windows + Android)`

Each preparation dependency checks its desktop Production branch boundary,
safely fast-forwards a behind branch only when Git can preserve all local work,
and normalizes the pinned Flutter dependencies before staging. Diverged history
or overlapping local changes must stop before publication. Preparation creates
at most one new commit, resolves the shared release-note base, pushes that
commit once, and writes a private
schema-v2 exact-SHA state file under the current Git directory. Only after
preparation succeeds, a single qualifier waits a bounded time for the
push-triggered exact-SHA `ERP Integrity Gate`. If path filters did not create
one, it rechecks for queued/in-progress evidence and dispatches the gate once
with `expected_commit`. A successful live run upgrades schema v2 to schema v3
with repository, workflow, run, attempt, branch, and commit proof. Only then
does VS Code launch the selected desktop GitHub Actions publisher and the
protected Android GitHub Actions publisher in parallel, each in its own
dedicated terminal pane. Both children must revalidate the state age,
repository, clean worktree, branch, local `HEAD`, live remote branch,
release-note base, and qualification binding. The legacy candidate fields stay
empty for schema compatibility and are not consumed by the standard workflows. Each
platform workflow then queries GitHub Actions independently and accepts that
proof only when the canonical integrity workflow completed successfully for
the exact repository, branch, commit, and attempt.

The paired release-note base must cover both installed channels, not merely the
desktop channel that launched the task. Resolve the latest applicable desktop
release and the latest prior successful Android publication artifact, then use
the older ancestor or their one unique safe merge base. Missing, expired,
non-ancestral, or ambiguous Android evidence fails closed before publication.
On a same-commit retry, Android evidence must match the exact prepared
`from_commit`; a well-formed manifest from another range is not idempotent
success. A schema-v3 state is the qualified form of the same schema-v2 handoff,
so exact-SHA/base validation must accept both forms.

2026-09-04 correction: an older Android manifest may still carry the legacy
plain-text `release_notes` value. Never index `.release_notes.from_commit`
before checking that `release_notes` is an object: `jq` otherwise aborts before
the workflow can print the actual compatibility failure. A legacy same-commit
manifest cannot satisfy the current structured evidence contract and must be
replaced by a higher forward build with structured notes; do not rewrite its
immutable versioned manifest in place.

2026-07-31 correction: a paired release must not call the complete integrity
workflow once per platform in addition to the push gate. The only valid order
is Prepare -> Qualify once -> parallel platform publishers. A completed
same-SHA application-test failure is cached and diagnosed immediately on the
next attempt; never spend another full run proving the identical failure.
Cancellation, timeout, stale, or startup failure may rerun the same workflow
run once, but must not dispatch an unbounded replacement. Standalone macOS or
Windows workflow dispatches carry no qualification proof and therefore retain
their own complete integrity fallback.

2026-09-04 clarification: `qualify_erp_update.mjs --dispatch-only` can bind the
prepared SHA to the one live integrity run and let both platform builds start
while it runs. This does not qualify a failed or unfinished source for
publication: each platform waits for that exact run and attempt and refuses
publication unless it succeeds. Use this supported path to overlap compilation;
never dispatch a second integrity gate per platform or bypass its final result.

2026-07-31 correction: qualification mode deliberately leaves the workflow's
internal integrity fallback job skipped. A protected desktop publish job after
the build must therefore use `always() && !cancelled()`, require
`needs.build.result == 'success'`, and then evaluate the explicit publish
request. Without that transitive-skip guard, GitHub can report the workflow as
successful after packaging while silently skipping the Production publication
job. Keep this contract frozen for both macOS and Windows.

2026-08-24 correction: release preparation no longer invokes local Codex or
accepts `--notes-candidate`. That path depended on an interactive account and
repeatedly produced no `Novedades` when its quota or session failed. The
preparers now bind only the exact range; protected CI generates notes with
Gemini Flash. This also removes the optional-array failure that affected
Apple's Bash 3.2. Do not restore a workstation model as the default producer.

Do not collapse the platform security boundaries merely because their tasks run
together. `MACOS_UPDATE_SIGNING_KEY`, the Android JKS/passwords, and
`SUPABASE_RELEASE_SECRET` remain available only to their protected GitHub
Production publication jobs; neither developer workstation receives protected
Android material. Each platform reports its own result; one successful
publication is never automatically rolled back because the other failed. A
retry must accept an already-published exact commit as success instead of
creating a duplicate release, and Android must retain a bounded exact-manifest
Actions artifact for local read-back verification.

The stable app path is `~/Applications/Vinabike ERP.app`; never pin a bundle
under `build/macos/...` to the Dock. The sandboxed Flutter app writes prepare
and apply requests in its container. A per-user LaunchAgent verifies the signed
manifest, archive SHA-256, bundle ID, bundle versions, and macOS code seal before
performing an atomic swap. It preserves the last app as a rollback candidate and
relaunches only after the swap.

Published version tags match `macos-v*`. A prerelease alias named
`macos-latest` exposes only the current signed manifest, its SSH signature, and
the verified installer script at stable URLs. Cleanup may target old
`macos-v*` releases only; it must never delete `macos-latest`, Windows releases,
or unrelated tags.

The installed app is gated by `!kDebugMode && Platform.isMacOS`, so debug runs
never request or apply coworker updates. A future paid Developer ID migration
may replace the internal trust bootstrap with notarization, but it must preserve
the stable install path, signed release evidence, rollback, and no-VS-Code user
experience.

### Desktop Release Notes Contract (corrected 2026-10-01)

The visible release version advances for each new source publication:
`1.0.3` -> `1.0.4` -> `1.0.5`. The shared preparation step reads independently
verified desktop and Android publication manifests, increments the patch in
`pubspec.yaml` when necessary, and preserves an intentionally higher minor or
major version. Clean same-commit retries reuse the published visible version.
Native macOS bundle and Android APK counters remain monotonic installation
metadata; incrementing only those counters is not a new visible version.
Protected publishers reject a new source commit with an already-published
visible version. Do not rename or alter old immutable release artifacts.

Release notes are authored with the implementation, not guessed from changed
filenames. Before committing a change that will ship, the implementing agent
writes a reviewed record under `docs/releases/changes/` according to
`docs/development/RELEASES.md`. It describes concrete verified before/after
behavior in plain Chilean Spanish, declares actual platforms and
Release/Debug/internal scope, and binds exact changed source files with SHA-256.
Debug/internal records have no advertised benefit. Tests and documentation
alone do not establish shipped behavior.

**Cause of the 2026-10-01 correction:** Gemini received module labels and file
counts without actual behavior. Valid paths, ranges and vocabulary still let
it invent workshop, navigation and performance benefits for a Debug-only
change. Schema validation is not semantic review. The standard publication
CLI now assembles committed reviewed text verbatim, with no provider call,
credentials, rewrite or speculative fallback. AI authoring still occurs with
the implementation; `source: ai` retains compatibility with installed clients,
and logs identify `provider: reviewed-change-records`, never a Gemini call.

Preparation validates staged records before creating a commit. Protected CI
independently reconstructs the exact source range, checks evidence hashes,
coverage, platform, scope, immutable records, canonical module ownership,
plain text and size limits. Missing or stale review blocks publication. When
only Debug/internal changes apply to a platform, notes state honestly that
there are no visible functional changes. No item is silently dropped to fit.
Legacy metadata-only model utilities are historical diagnostics, not a
publication path. Do not restore them to make a missing review pass.

The protected `Production` job remains the authority that binds and signs
notes. Merge macOS notes before signing the release manifest, then persist the
exact manifest only after the LaunchAgent verifies its signature. Windows
requires selected tag, commit, manifest archive and prepared archive to agree.
`Reiniciar` stays primary; `Novedades` is optional and hidden for absent or
invalid notes. The app renders validated plain text, never Markdown or HTML.

The generated Univer spreadsheet bundles are tracked release assets. The integrity,
Windows release, and macOS release jobs must each run `npm ci` and
`npm run build:spreadsheet-engine` in their own clean runner before invoking a
Flutter build; the integrity job must fail if regeneration changes the committed
copies, and output from one job is not implicitly available to another.

Release-readiness is an agent-owned requirement. Any agent that changes
`lib/`, `test/`, or a desktop release contract must run the complete shared
Flutter gate before handing back or committing release-intended work:

```bash
bash scripts/run_flutter_test_gate.sh "$(command -v flutter)"
```

The VS Code Problems count and `flutter analyze` do not execute the test suite
and are not release evidence. New or edited source-reading contract tests must
assert behavior or normalize irrelevant whitespace; never make a release gate
depend on formatter-specific line breaks or indentation.
Do not commit an explicitly known-red application test baseline as
release-ready: the paired qualifier correctly treats that exact-SHA failure as
terminal until a new repair commit exists.

### Windows Current Architecture

2026-08-31 correction: source parity and release parity are separate gates.
A Windows installation stayed on July's build after a newer macOS/Android
publication because Windows had not been published. Bind the Windows manifest
to the requested live branch head before handing over its command. The Windows
build also needs the explicit production AI gateway/public-key defines; source
inclusion does not override a disabled compile-time runtime. Both Windows
release readers paginate with a ten-page/100-entry bound, since other platform
releases can displace Windows beyond the first page. Use the immutable
installer attached to the verified release when handing over a specific build;
do not assume the older bootstrap on another branch contains the same fixes.
For PowerShell REST pages, assign the response first and normalize the variable,
not the invocation. Invoke-RestMethod emits its JSON array as one pipeline
object; wrapping that call directly changes a real 100-entry page into an outer
array of length one. Discovery fixtures must preserve that transport boundary.

Primary files:

- `.github/workflows/windows-release.yml` always builds, validates, packages,
  checksums, and retains a Windows artifact. It publishes the coworker update
  only when a manual dispatch explicitly sets `publish_release=true`.
- `scripts/install_vinabike_erp.ps1` installs, prepares, applies, verifies, logs, and relaunches the Windows app.
- `scripts/publish_windows_update.ps1` is the developer publish helper used by the VS Code task.
- `.vscode/tasks.json` exposes `Publish Windows Update (all changes)` as a selectable build task.
- `lib/shared/services/desktop_update_service.dart` conditionally exports the desktop updater service.
- `lib/shared/services/desktop_update_service_io.dart` contains the Windows and
  macOS desktop updater coordination.
- `lib/shared/services/desktop_update_service_stub.dart` keeps non-IO targets
  inert.
- `lib/shared/widgets/desktop_update_prompt.dart` shows the in-app update prompt and progress states.
- `lib/main.dart` registers `DesktopUpdateService` and overlays `DesktopUpdatePrompt`.

The Windows updater path is intentionally gated to installed Windows release builds:

```dart
!kDebugMode && Platform.isWindows
```

That means:

- `flutter run` / debug builds do not show update prompts.
- macOS does not show Windows update prompts.
- Web/mobile do not show Windows update prompts.
- Test the updater from the installed app under `%LOCALAPPDATA%\VinabikeERP\app\vinabike_erp.exe`, not from VS Code debug mode.

### Release Artifacts

The GitHub Actions workflow publishes releases named like:

```text
windows-v1.0.1_3-17
```

Each Windows release must include:

- `vinabike_erp_windows_<version>-<run>.zip`
- `vinabike_erp_windows_<version>-<run>.zip.sha256`
- `windows-release-manifest.json`
- `install_vinabike_erp.ps1`

The app queries GitHub Releases, finds the latest non-draft/non-prerelease
release whose exact-SHA manifest agrees with the Windows zip and matching
`.sha256`, downloads the installer script, and uses that script to prepare/apply
the update. Do not send or install only the `.exe`; the full release folder and
Flutter DLL/data assets are required.

### Developer Publish Flow

Use the VS Code task when the user wants to publish a Windows update:

```text
Ctrl+Shift+B -> Publish Windows Update (all changes)
```

The task runs `scripts/publish_windows_update.ps1`. Its current behavior is intentionally low-friction:

1. Verifies that the current branch is authorized by the GitHub `Production` environment before staging, pushing, or spending time on the integrity gate.
2. Stages every Source Control change with `git add -A`.
3. If staged changes exist, creates a commit automatically. If no message is passed, it generates a timestamped Windows update commit message.
4. If no staged changes exist, skips the commit and publishes the current branch `HEAD`. This supports the Mac-to-Windows flow where changes were already committed or synced before running the task.
5. Pushes the current branch.
6. Triggers `.github/workflows/windows-release.yml` with
   `publish_release=true`. A dispatch without that explicit input is a safe
   artifact-only gate and cannot create a tag or GitHub Release.
7. Waits for the GitHub Actions run.
8. Prints elapsed build time on each poll and check-run annotations when a job fails before producing normal logs.
9. Prints the latest releases after success.
10. Prunes old `windows-v*` GitHub releases after a successful publish, keeping the latest 10 by default.

Important consequences:

- Anything visible in Source Control will be included. Clean or intentionally keep unrelated changes before running the task.
- The `Production` environment uses explicit custom branch policies for `main` and `smartpegas1.0`; keep both until `smartpegas1.0` is retired at the end of the observation period in `docs/runbooks/MAIN_BRANCH_CUTOVER.md`, then remove `smartpegas1.0` from that policy. Windows updates are published from the canonical branch (`main` after the cutover).
- Pushes and default manual dispatches run the full integrity/build/package
  pipeline but remain artifact-only. They use read-only repository permission
  and never expose an update to installed coworker apps.
- Only the separate `publish` job has `contents: write`, enters the GitHub
  `Production` environment, verifies the downloaded zip checksum again, and
  creates or updates the release. Its guard requires both
  `workflow_dispatch` and boolean `publish_release=true`.
- A clean Source Control state is valid. In that case, the task publishes the already-committed branch head instead of failing.
- The task does not need manual staging, manual commit, or a `YES` confirmation in the normal path.
- The task is selectable, not default, so Firebase deploy tasks remain available from the same build-task menu.
- GitHub Windows release builds are slow because they compile/package Flutter on a Windows runner. Small Dart/UI changes can still take 10+ minutes to publish.
- Workflow artifacts are short-lived; `.github/workflows/windows-release.yml` keeps the redundant Actions artifact for 7 days, while the GitHub Release asset remains the actual update source.
- Release cleanup only targets tags/releases matching `windows-v*`. It must not delete non-Windows releases or any Supabase/Firebase data.

### Installed App Behavior

The installed Windows app:

1. Checks for updates after startup.
2. Polls again while the app remains open, currently about once per minute.
3. Keeps background polling/checking/downloading silent. Do not show a visible "checking" card every poll; periodic flicker is bad UX.
4. Downloads/prepares updates in the background.
5. Shows a small actionable prompt only when an update is ready, while restarting, or when preparation failed.
6. Collapses a dismissed ready-update prompt into a compact `Actualizar` control, so the user can reopen `Reiniciar` without restarting the app.
7. Shows `Novedades` only for validated, matching release-note metadata and
   presents a compact plain-language surface grouped by business module. Choose
   dialog, popover, sheet, or inline disclosure from the host and amount of
   content; the update must not interrupt unrelated work without cause.
8. Applies a prepared update only after the user clicks `Reiniciar`.
9. Starts a hidden handoff process through `wscript.exe` so no terminal window should appear.
10. Relaunches the app after the installer finishes.
11. Clears temporary downloaded zip/checksum/extract files from `%LOCALAPPDATA%\VinabikeERP\downloads`.

The installer writes local state under:

```text
%LOCALAPPDATA%\VinabikeERP
```

Useful files during debugging:

- `current-release.json` = installed release tag.
- `prepared-release.json` = prepared release tag waiting to be applied.
- `updater.log` = installer/prepare/apply log.
- `updater-bootstrap.log` = app-to-installer handoff log.
- `app\vinabike_erp.exe` = installed app.
- `prepared\app\vinabike_erp.exe` = staged app waiting to apply.
- `app.previous\` = one local rollback backup from the previous installed app.

If the app appears stale, compare:

```powershell
Get-Content "$env:LOCALAPPDATA\VinabikeERP\current-release.json"
Get-Content "$env:LOCALAPPDATA\VinabikeERP\prepared-release.json"
gh release list --repo Ccatalan7/bikeshop-erp --limit 5
```

### Updater Safety Rules

- Keep update application hidden. Do not reintroduce visible PowerShell/cmd windows for normal app updates.
- Keep `scripts/install_vinabike_erp.ps1` serialized with the update mutex. Multiple prepare/apply processes previously raced and corrupted prepared state.
- Keep checksum verification. Do not apply a zip without validating the `.sha256` asset.
- Keep current/prepared release state files accurate. The in-app prompt depends on tag matching.
- Keep fallback behavior conservative: if applying a prepared update fails, reopen the existing installed app rather than leaving the user stranded.
- When changing updater behavior, remember that installed users only get the improved updater **after** one successful update containing the fix.
- Do not claim a new updater behavior is available to already-installed apps until the release containing that updater code has been installed.

### Windows Update Verification Checklist

For updater changes, verify as much of this as the environment allows:

1. `dart analyze` the updater service/widget files.
2. `PowerShell` parse `scripts/install_vinabike_erp.ps1` and `scripts/publish_windows_update.ps1`.
3. Dispatch `Build Windows Desktop Release` with the default
   `publish_release=false`; confirm the exact-SHA artifact-only gate succeeds
   and inspect its zip, checksum, installer, and manifest.
4. Publish through the VS Code task or `scripts/publish_windows_update.ps1`;
   those paths explicitly pass `publish_release=true`.
5. Confirm GitHub Actions succeeds and the publish run's `headSha` equals the
   intended source commit.
6. Confirm `gh release list --repo Ccatalan7/bikeshop-erp --limit 3` shows the new latest release targeting that commit.
7. Launch the installed Windows app, not a debug build.
8. Confirm the app detects the update without a visible one-minute checking flicker, prepares it silently, shows `Actualizacion lista`, restarts, and displays the changed app behavior.
9. Inspect `%LOCALAPPDATA%\VinabikeERP\current-release.json` after restart to confirm the installed tag advanced.

Do not process-launch the release executable inside GitHub Actions merely as a
startup smoke. `lib/main.dart` initializes the production Supabase fallback and
notification services before login, so that launch would contact production.
The safe CI substitute checks the complete native runtime bundle without
executing it; functional launch validation belongs on an installed canary after
the artifact-only gate.

### macOS Platform Boundary

macOS updates are implemented beside the Windows updater, not by reusing its
PowerShell, `.exe`, `%LOCALAPPDATA%`, shortcut, or process-handoff assumptions.
Keep the macOS `.app` packaging, sandbox entitlements, arm64/code-seal checks,
Ed25519 manifest signature, app-support state, stable install path, LaunchAgent
handoff, and rollback behavior platform-specific. Operational parity means both
developer publish tasks commit, push, and delegate one guarded exact-SHA build
to GitHub; it does not mean weakening either platform's native verification.

---

# 🚴 CRITICAL: BIKE WORKSHOP MASTER SCHEMA (ALWAYS UPDATE)

**Canonical living document:** `BIKE_WORKSHOP_MASTER_SCHEMA.md`

**Compatibility concepts companion:** `BIKE_WORKSHOP_COMPATIBILITY_CONCEPTS.md`

For ANY substantive work on the bike workshop architecture, agents MUST read `BIKE_WORKSHOP_MASTER_SCHEMA.md` first.

For ANY substantive work on compatibility semantics, product ficha meaning, canonical compatibility vocabularies, or the compatibility engine, agents MUST read `BIKE_WORKSHOP_COMPATIBILITY_CONCEPTS.md` immediately after the master schema and update it in the same task when the technical doctrine changes.

This includes changes to:
- bike encyclopedia / `bike_catalog`
- bike form dialog / bike creation flow
- bike creation wizard / intake wizard as the upstream data-entry layer
- `bike_profiles`
- `mechanic_job_bikes`
- diagnosis sheet templates or fields
- `mechanic_job_items` target metadata
- service wizard profiles/questions/mappings
- bike memory sync or derived kernel tables
- bike record / technical history UI

**Contrato de «Configurar» (2026-09-27).** Cada pregunta de servicio tiene un
solo destino en `lib/modules/bikeshop/config/service_question_contract.dart`:
la rueda de la línea, la ficha, el diagnóstico o la propia ejecución del
servicio. El test `service_question_contract_test.dart` falla ante una pregunta
viva sin destino. Si un perfil nuevo o cambiado aparece en producción, se
relee el fixture y se clasifica antes de tocar el wizard. El dueño adelantó
este contrato a todo el resto de la cola: el rediseño de las filas del trabajo
espera a que se cierre.

## The Backbone Starts Upstream

The bike workshop architecture does **NOT** start at diagnosis or service wizard questions.

The bike creation/edit wizard is part of the backbone.

It is the upstream intake layer that writes the first canonical bike and bike-profile truth, not a disconnected convenience UI.

It starts here:

1. `bikes.id` = durable tenant bike identity
2. bike creation/edit wizard = upstream intake UI that must populate canonical bike truth
3. `bike_profiles.catalog_bike_id` = link from that real bike to the shared encyclopedia model in `bike_catalog`
4. `bike_profiles.technical_profile.values` = confirmed technical truth for that bike
5. `mechanic_job_bikes.diagnosis_sheet_data` = visit-specific structured findings
6. `mechanic_job_items` = executed actions and target metadata
7. bike memory kernel tables = cross-visit derived outputs

**This is the non-negotiable rule:** downstream diagnosis and service UI must consume upstream bike profile truth instead of repeatedly asking for the same technical facts.

Examples:
- If bike profile already knows brake type, wizard should not ask brake type again unless explicitly confirming/correcting it.
- If the service row already knows Del./Tras., the wizard should not ask wheel/position again, and if the bike profile already resolves rotor size or rim-brake status for that target, the wizard should consume that upstream truth instead of re-asking it.
- If the bike is rim-brake, rotor thickness fields should not appear in diagnosis.
- If the bike is a known model like `Marlin 5 2025`, centralized profile data should irrigate downstream diagnosis and service flows.

This rule is universal across workshop systems, not a brake-only exception.

If a durable technical spec becomes important for products, services, diagnosis gating, or compatibility, that spec must grow through the same upstream backbone:

- shared suggestion truth in `bike_catalog` when known globally
- confirmed tenant-bike truth in `bike_profiles.technical_profile.values`
- future component-backed truth may be mixed-source: some installed parts may map to sellable `products`, while others may be OEM/reference components that are not inventory sale rows
- the same canonical compatibility key reused by products and services when matching depends on it
- downstream diagnosis and service wizard behavior that consumes that truth instead of becoming the first place where it is stored

Do not trap new durable specs in wizard-answer JSON, service-row notes, or diagnosis-only hacks.

Do not force every installed bike component into inventory just to make the bike technically representable. During the transition toward richer component-backed bikes, the current bike/profile kernel remains the active upstream bridge, and future component identity must stay open to both inventory products and non-sellable reference/OEM parts.

This applies to all systems: brakes, drivetrain, wheels, hubs, suspension, steering, tires, frame interfaces, e-bike systems, and future component families.

The v1 kernel may stay intentionally small, but when richer detail is added later, bike profile truth, product compatibility, and service taxonomy must grow together through the same backbone.

Diagnosis and service customization must follow the same backbone:
- diagnosis is the shared visit-truth layer for component state
- visit narrative may be AI-assisted, but only as an editable human-readable projection of the already-defined structured diagnosis for that visit; it must not become a parallel diagnosis truth store and it must omit undefined fields instead of narrating placeholders
- narrative-only writes may update `mechanic_job_bikes.diagnosis`, but they must not send empty `diagnosis_sheet_*` fields; partial updates without meaningful structured diagnosis data must omit `diagnosis_sheet_key`, `diagnosis_sheet_data`, and `diagnosis_sheet_updated_at`, and full job-form saves must preserve the persisted structured sheet when the current tab only carries narrative/details state
- service wizards should be service-aware views over that same diagnosis target, plus a narrow set of service-execution-only fields
- service-execution-only structured answers must persist on `mechanic_job_items.service_configuration_data`; do not strand them only in row notes or transient UI state
- user-customized fields may propagate across wizards, product suggestions, bike profile promotion, or bike timeline automation only when mapped to a known semantic role from a controlled catalog
- arbitrary local custom fields must remain diagnosis-only and must not silently affect the rest of the workflow
- diagnosis-linked fields are not allowed to use vague, action-oriented, or history-oriented answer values as technical truth; answer options must describe present component state, a measured condition, or a directly observed symptom
- labels or values such as `ok`, `correcto`, `normal`, `replace`, `ya_reemplazados`, `ajustado`, or `lubricado` are not valid diagnosis truth by themselves unless a shared canonical field definition explicitly anchors their semantics
- diagnosis-linked wizard questions must reuse one centralized field-definition layer for canonical key, labels, allowed values, render type, and diagnosis-mapping policy; if a live profile only has weak or execution/history-oriented options, keep that question execution-only until the profile is normalized
- coarse wizard buckets must not silently degrade a more precise structured measurement when round-tripping between wizard answers and diagnosis truth

Service taxonomy must follow the same backbone too:
- structured services should not be modeled only as flat billable product names
- use a small top-level system taxonomy first, then component slot, then service profile / operation
- reuse the same canonical targeting vocabulary across services, diagnosis, products, and bike memory instead of inventing a second category model
- treat weak product display categories like `category_name` as presentation/catalog metadata, not as the technical source of truth for workshop workflow
- the service creation/edit form must treat `service_product_profile_mappings` as the primary workshop linkage for service rows; regular product categories may remain optional display metadata, but they must not be the main control that decides service semantics
- when a service is linked to a `service_profile`, the form should expose that backbone explicitly at creation time: profile, target family / position mode, and concise client-facing summary guidance should be visible instead of staying hidden behind opaque mappings

## Mandatory Base Kernel First

Bike workshop compatibility must be implemented in two layers:

1. a **small mandatory base kernel** that unlocks common workshop decisions immediately
2. a **larger extended detail layer** that can grow progressively over time

Do **not** try to model the full component universe in the first pass.

Do **not** create a second "simple" compatibility system beside the backbone.

The mandatory base kernel is the set of upstream facts that bike creation/edit flow should actively fill, confirm, or explicitly leave unknown:

- `bikes.bike_type`
- `bikes.wheel_size`
- `bikes.front_hub_spacing_mm`
- `bikes.rear_hub_spacing_mm`
- `bike_profiles.technical_profile.values.brakeType`
- `bike_profiles.technical_profile.values.suspensionLayout`
- `bike_profiles.technical_profile.values.drivetrainSpeeds`
- `bike_profiles.technical_profile.values.drivetrainConfig`
- `bike_profiles.technical_profile.values.freehubType`
- `bike_profiles.technical_profile.values.frontSpokeHoles`
- `bike_profiles.technical_profile.values.rearSpokeHoles`
- `bike_profiles.technical_profile.values.valveType`
- `bike_profiles.technical_profile.values.bottomBracketFamily`

At the intake/UI layer, the bike form should actively capture these profile-side keys instead of leaving them implicit in freeform notes. If only a legacy single `spokeCount` is available, treat it as a fallback compatibility hint rather than the final front/rear spoke-hole model.

At the intake/UI layer, canonical compatibility values should also be captured through the right control shape:
- rotor diameters should come from standardized values, not arbitrary text
- rotor inputs should remain hidden until `brakeType` is explicitly confirmed as a disc system
- when `brakeType = rim`, the intake should capture a standardized `rimBrakeFamily` value instead of collapsing V-Brake, Cantilever, and road caliper systems into one generic label
- special brake platforms like `roller_brake`, `drum_brake`, `coaster_brake`, and `band_brake` should stay explicit at the top brake-platform layer instead of being forced into fake rim/disc categories
- default brake service profiles and seeded `service_profile_questions` must expose compatible vocabulary for those same brake platforms and rim subtypes; otherwise the wizard becomes a lossy downstream layer even when upstream bike profile truth is correct
- diagnosis-linked wizard fields must reuse the same canonical vocabulary and labels as `mechanic_job_bikes.diagnosis_sheet_data`; brake symptom wording must not fork into a second synonym set just because a legacy service profile still exists
- when the upstream bike profile already confirms the top-level brake platform, the wizard UI should lock that platform visually and ask only for the unresolved refinement that is still missing; a legacy rim bike may still need `rimBrakeFamily`, but the mechanic should not see the entire mixed brake-platform list vomited back into the flow
- if the wizard resolves that missing `rimBrakeFamily` refinement for a bike already confirmed as `brakeType = rim`, saving the job must promote that confirmation back into `bike_profiles.technical_profile.values` so the same bike does not keep getting asked again on later brake services
- diagnosis-linked brake fields must be driven from one shared field-definition layer in code, including option labels and render style, so the bike intake, diagnosis sheet, and guided service wizard do not fork into separate local widget logic for the same centralized truth
- any bike-system map/controller used in diagnosis, bike record/history, bike profile, or future workshop UI must come from one shared code-side widget + registry; do not keep separate local pin/spec lists or duplicated bike-map implementations per screen
- the shared `BikeSystemController` now owns exploded-detail gating and hover preview state internally; parent widgets must treat `selectedSystemKey` as highlight-only, treat `onClearSelection` as notification-only, and must not lift hover/detail state out of the controller or reintroduce parent-driven `MouseRegion` rebuild loops
- if the current diagnosis template models fewer systems than the shared controller can display, keep one shared controller anyway and show explicit unavailable/placeholder inspector states for unmodeled systems instead of forking a reduced second controller
- the bike creation/edit wizard technical step should reuse that same shared controller as its upstream system navigator; unresolved systems like `cockpit` should stay explicit placeholder states there too instead of spawning a second local bike-map implementation
- when global brake service profiles drift back to legacy keys or wording, the schema seed and migration path must clean obsolete alias keys such as `position`, `includes_cable_housing`, `rotor_diameter`, `num_pistons`, or `deviation_severity` when the canonical meanings are already `which_wheel`, `rotor_size`, `piston_count`, and `damage_level`; keep real canonical brake fields like `pad_contaminated` instead of replacing them with local one-off synonyms
- `include_housing` remains a legitimate execution-only field for cable-replacement flows; do not sweep it out together with the obsolete alias `includes_cable_housing`, but do force those profiles to use the same canonical `which_wheel` targeting key as the rest of the brake family
- `drivetrainConfig` and `drivetrainSpeeds` should be derived from front-chainring count x rear-cog count when the mechanic is confirming drivetrain layout, not typed manually as free text
- `freehubType` should be treated as the rear-driver family field, not as a cassette-only label, so singlespeed/BMX/fixed cases are not forced into the wrong vocabulary
- `freehubType` must support an explicit `unknown` state in the intake UI instead of staying blank, because drivetrain compatibility and wizard routing need to distinguish “not yet confirmed” from “never reviewed”
- the bike form quick-save path may create the bicycle from the minimum identity set before drivetrain review, matching `BIKE_WORKSHOP_MASTER_SCHEMA.md`; any intake/technical values already entered must still be included in the same save and must never be discarded as an identity-only shortcut
- wheel size, hub spacing, and spoke-hole counts should use standardized selectors where possible instead of open numeric/text entry by default

Bike identity/profile persistence is one aggregate command even though truth
remains normalized across `bikes` and `bike_profiles`:

- full bicycle editors must load through `get_bike_aggregate` and save through
  `save_bike_aggregate`; never restore the old client-side `bikes` request
  followed by a separate `bike_profiles` request
- reuse the same client operation key after an uncertain network outcome so the
  server can replay the committed aggregate instead of creating a duplicate
- while that outcome is unresolved, block edits and destructive/dismissal
  actions so the only in-memory command key cannot be replaced or discarded;
  do not claim crash-safe recovery until the pending command is stored in a
  durable local outbox
- pass the loaded bike/profile `updated_at` values and reject stale replacement
  rather than overwriting newer upstream truth
- distinguish profile `not found` from profile `load failed`; failed reads must
  expose retry and block edits/save, never render editable defaults as if the
  ficha were empty
- `bike_aggregate_save_operations` is idempotency/audit evidence only, not a
  parallel source of bike or technical truth
- the aggregate RPC migration must be deployed before the RPC-dependent client;
  never ship the client half first
- profile-only promotion from a caller that lacks an authoritative profile id
  must merge its narrow confirmed keys into current truth instead of replacing
  the complete JSON maps

Extended detail is allowed later, but it must enrich the same backbone instead of replacing or bypassing it.

## Bike Type Must Gate Specs

`bike_type` must drive more than the illustration.

It must drive:

- which technical fields are visible
- which fields are hidden because they are impossible or irrelevant
- which defaults are prefilled
- which combinations require explicit confirmation

Examples:

- `mountain_hardtail` should suppress rear-shock-specific fields
- BMX and fixie-like bikes should default to rigid / singlespeed-style expectations and suppress front-derailleur-specific fields
- rim-brake bikes should suppress rotor-specific diagnosis fields

At minimum, the intake form should apply bike-type defaults for `suspensionLayout`, BMX-style drivetrain bias, derive `drivetrainConfig` / `drivetrainSpeeds` from front x rear drivetrain counts, and hide rotor-size inputs when `brakeType = rim`.

Do not leave bike creation as a single static technical block if the selected bike type already narrows the real compatibility space.

## Product Compatibility Must Reuse Bike Keys

**Semantic correction, 2026-09-05:** read
`docs/architecture/product-technical-specifications-contract.md`, its family
matrix and its Sheldon Brown/Park Tool knowledge references before changing
product ficha semantics. The target and delivered coverage are distinguished in
`docs/development/product-specs-research-2026-09-05/implementation-result.md`.
The April ecosystem-first model below is not a universal mechanical hierarchy:
KMC can declare compatibility across brands, and widths/speed counts cannot
certify a drivetrain by themselves. Scope relationships to model, system,
generation and mounting conditions; preserve unknowns and manual conflicts.
Use one versioned evaluator at the server boundary and in all consumers.
The live audit confirms `spec_facts` and normalized value links as the fact
backbone; references below to `product_spec_values` describe its legacy mirror,
not permission to introduce another independent source of technical truth.

**Implemented baseline, 2026-09-06:** `spec_templates.form_contract` and
`constraint_rules` govern the shared editor and server validator. Historical
`option_rules` are advisory until independently reviewed. Missing prerequisites
are incomplete knowledge, not a retroactive contradiction: they gate new input
and produce nonblocking issues without hiding an existing published ficha.
Explicit type/vocabulary/reference conflicts block. Product identity and facts
save atomically through `save_product_with_specs_v1`; unchanged observations
retain their source/readings. Workshop contexts consume normalized facts and
scoped reference claims. `unmapped` is not a false incompatibility badge; matching
chain speed counts alone cannot certify a complete installation. Exact reference
coverage starts with three KMC editions, not every model in the 36 families.

The product spec engine must reuse the same canonical compatibility vocabulary as the bike profile.

Do **not** create one set of compatibility keys for bikes and a different set for products.

The coarse product-side technical-family bridge already exists and should be reused deliberately:

- `category_tech_mappings.technical_family` is the controlled coarse fallback between business categories and workshop compatibility meaning
- `spec_templates.technical_family` is the ficha-template side of that same vocabulary
- raw `products.category_name` remains weak display metadata and must not be promoted into the compatibility engine directly

Phase-one matching should focus on high-leverage workshop categories such as:

- rims
- hubs
- cassettes / freewheels
- chains
- bottom brackets
- brake pads
- rotors
- complete brake sets

Phase-one behavior should:

- hard-block only obvious base incompatibilities
- soft-warn when compatibility data is incomplete
- prefer ranked suggestions over heavy validation when the dataset is still immature
- when detailed product specs are missing, the compatibility layer may still use `category_tech_mappings.technical_family` for obvious family-level mismatches such as `rotor` on a rim-brake bike
- after that coarse gate, detailed `product_spec_values` should remain the stronger source for within-family refinement such as rotor size, thickness, material, or floating status
- AI inventory discovery must consume the same structured product backbone. Category, identity text and technical facts are separate planner inputs: PostgreSQL resolves the category through active `product_categories` plus `category_tech_mappings`, and enforces explicit measurements/standards as bounded `spec_definitions.key` filters together with availability. A matching populated `product_spec_values` row is authoritative; a populated conflict rejects the product. Only an unpopulated field may use an explicit value in the product's curated identity fields as a labelled sparse-catalog fallback; it must never be presented as a filled ficha. Barcode/SKU substrings, description text and compatibility prose are never technical proof.
- ficha controls for finite workshop vocabularies must use standardized selectors or bounded numeric ranges, not arbitrary free text when the bike world already uses known counts, diameters, widths, tooth ranges, and driver families
- when a product-spec field depends on confirmed intrinsic facts or a documented interface/model relationship, the ficha UI must constrain it with the rule's reason. Width bands, commercial brand and unscoped ecosystem labels are not sufficient premises. A changed prerequisite preserves manual values as visible draft conflicts instead of silently deleting them.
- `products.brand` is commercial brand data, not technical compatibility truth by itself; if ecosystem-family matching matters, the ficha must expose a first-class visible compatibility-family field instead of hiding that logic in helper text or generic brand inference
- for drivetrain products, separate mode, exact platform/profile/control interfaces and scoped compatibility relationships. Do not require a singular primary ecosystem for every derailleur product: third-party products can support several systems. Broad ecosystem fields are legacy summaries to migrate; they must not generate the Cartesian product of speeds, systems and profiles. Follow the 2026-09-05 target contract.
- commercial metadata is not allowed to drive runtime ficha truth: `products.brand`, `products.category_name`, product name, and description text must not autofill, hint, or silently constrain drivetrain tech-spec answers during normal product editing
- compatibility scoring is not allowed to auto-expand those broad ecosystem fields into exact HG+/Linkglide/Eagle/T-Type platform truth. Broad ecosystem claims may gate obvious mismatch or keep the result in caution territory, but exact platform matching must still come from `drivetrain_platform`, `chain_profile_family`, or other true downstream structured fields
- the same guard applies to dirty legacy values stored in the wrong field: if `drivetrain_platform` contains only a broad brand/ecosystem claim such as `Shimano`, `SRAM`, `Ecosistema Shimano`, or `Compatible SRAM`, the app must refuse to reinterpret that as exact HG/SIS, Eagle, or other downstream platform truth at runtime
- the same guard applies to `shift_actuation_family`: this field is a refinement-level indexing / cable-pull signal, not the primary ecosystem anchor. Broad values such as `Shimano` or `SRAM` stranded there must not be promoted into ecosystem truth unless the value actually carries actuation semantics like SIS, Dynasys, Linkglide/CUES, Exact Actuation, X-Actuation, AXS, or equivalent real refinement detail
- drivetrain compatibility scoring must also stay conservative for derailleurs, shifters, and drivetrain kits after a nominal match. Rear derailleurs are not fully compatible from speed alone; actuation family, max-cog support, cage / total-capacity expectations, and mounting still matter. Front derailleurs are not fully compatible from `2x` / `3x` count alone; mount style, pull direction, big-ring size/cage curvature, and road-vs-MTB front indexing still matter. Shifters should only move to full-compatible when the relevant side and exact indexing/actuation seam are actually resolved in structured data. **2026-09-14:** drivetrain kits must not dispatch through crankset matching or assume front/rear contents. Only the actual member profiles and their assembly relationships may supply fitment premises; until that evaluation exists, use kit-specific caution without inherited crank dimensions or configuration claims.
- cassette / freewheel scoring must also stay conservative after a nominal speed and freehub match. Threaded freewheel vs cassette body remains a hard split, but even when speed and driver family line up the scorer should usually remain in caution territory until the structured range/body-generation/spacer seam is actually resolved, because real hub-body exceptions still exist.
- cassette / freewheel ficha UI must follow the same rule upstream: `freehub_type` cannot remain implicit, freewheel templates must keep that field as an explicit ficha confirmation instead of auto-deriving it from category/template semantics, and rear-cog templates should expose range fields like `largest_cog_teeth` so the app does not keep speaking as if speed were the only meaningful seam.
- rear-cog templates (`cassette`, `freewheel`, `fixed_cog`) must not surface `drivetrain_primary_ecosystem`, `drivetrain_declared_compatible_ecosystems`, or `drivetrain_platform` in the runtime ficha flow; those broad semantics are not the real rear-cog seams compared with mount/body family, speeds, and range
- `chainring` and `crankset` templates must not surface broad ecosystem-anchor fields in the runtime ficha flow; use teeth, mount, chainline, bottom-bracket interface, and exact downstream profile/platform truth instead of a coarse Shimano/SRAM-style anchor.
- `chain_guide` templates must not surface broad ecosystem-anchor fields or `drivetrain_platform` in the runtime ficha flow; their real seams are mount standard, supported chainring teeth, and chainline.
- `shifter` runtime ficha flow must gate front-vs-rear semantics by `shifter_position`: left/front shifters suppress rear-side seams such as `drivetrain_speeds`, `rear_cog_count`, `shift_actuation_family`, and `drivetrain_platform`, while right/rear shifters suppress front-chainring-count fields; only pair/universal cases may keep both sides visible.
- shifter scoring must treat `universal` the same as `pair`: keep both structured sides visible when present, but leave pair/universal in `caution` until the front pull/indexing seam is modeled explicitly. Only exact right/rear matches may reach `compatible`.
- `front_derailleur` runtime ficha flow must constrain `front_chainring_count` to real multi-ring systems only; `1x` is not a valid front-derailleur ficha state and must not remain available as if a front derailleur applied there.
- `front_derailleur` runtime ficha flow must also suppress 1x-only ecosystem/platform claims such as `Single speed / BMX`, `SRAM Eagle`, or `SRAM T-Type Transmission`; those claims do not belong on a multi-ring front-derailleur ficha.
- `front_derailleur` runtime ficha flow must gate clamp diameter by mount style: `front_derailleur_clamp_mm` is only valid for clamp-mount units and must stay hidden for `braze-on`, `direct mount`, or `E-type` entries.
- cassette-spacer ficha UI must follow the same rear-body rule: keep `freehub_type` explicit, restrict it to cassette-body families instead of freewheel/fixed mounts, and keep `spacer_thickness_mm` as explicit measured data because these parts solve body-length/generation exceptions, not a vague universal compatibility claim.
- rear-hub and rear-cog vocabulary must also preserve the finer cassette-body families when they matter: `Shimano HG`, `Shimano HG Road 11`, `Micro Spline`, `SRAM XD`, `SRAM XDR`, `Campagnolo`, and `Campagnolo N3W` are not interchangeable labels and must not collapse back into one coarse freehub bucket in ficha UI, helper text, or scorer wording.
- generic hub ficha UI must also gate by wheel position upstream: front hubs should suppress rear-only `freehub_type`, and `hub_spacing_mm` should use standardized front/rear OLD choices instead of one mixed field that silently blends front and rear spacing vocabularies.
- width-family (`chain_width_family`) is a coarse physical constraint and remains top-level only for true single-speed / BMX / derailerless chains; it must not stay above speed and platform truth for modern derailleur chains
- for chain products specifically, `chain_outer_width_mm` is the bounded numeric refinement below `chain_width_family`; do not keep auto-speaking as if `11/128` by itself means universal `9-11v`, and do not leave this as free text because real narrow-chain compatibility depends on the actual external body width
- for chain-family ficha UI, `drivetrain_mode` remains part of the semantic model but should stay implicit when stronger chain signals already prove the branch; do not re-show it as a locked pseudo-manual field when width, speeds, platform, or anchored profile already fix `single_speed_bmx_igh` vs `derailleur`
- helper text is not allowed to speak as if a compatibility-family answer already exists when the ficha cannot actually display, edit, and persist that answer as a first-class field
- if the UI can show a suggestion such as "desde marca" or "familia detectada", that same concept must already be representable as a persisted first-class field somewhere in the backbone; otherwise the helper is outrunning the schema and the implementation is drifting

## Maintenance Protocol

Whenever bike workshop implementation changes in a way that affects architecture, data flow, schema, UI gating, or sync behavior:

1. Update `BIKE_WORKSHOP_MASTER_SCHEMA.md` in the same task.
2. Update `BIKE_WORKSHOP_COMPATIBILITY_CONCEPTS.md` in the same task when the change affects compatibility semantics, ficha meaning, or scorer doctrine.
3. Update this section in `copilot-instructions.md` if the architectural rules or priorities changed.
4. Document whether the change strengthens or weakens centralization around bike profile truth.

## Master Schema Order Is Mandatory

`BIKE_WORKSHOP_MASTER_SCHEMA.md` is not just a reference doc.

It is the primary ordered ledger for bike workshop work: what already landed, what is still open, what is intentionally deferred, and what the next queue is.

For any substantive bike workshop continuation:

1. Read `BIKE_WORKSHOP_MASTER_SCHEMA.md` first and treat its queue as the default ordered worklist.
   Desde el 2026-09-29 manda «Cola operativa vigente» al comienzo; la cola
   A–G de agosto se conserva como historia y no ordena trabajo nuevo.
2. Reconcile the current task against that queue before proposing or continuing a next step.
3. Update the master schema in the same task so it records the new current reality and the reordered next queue.
4. If this file's continuity snapshot or immediate queue drifts from the master schema, the master schema wins and this file must be updated in the same task.

Do not continue from memory alone, and do not jump to a new compatibility-population step just because one local slice improved if the master schema still shows unresolved upstream/scoring seams.

## Whole-Backbone Inspection Rule

Any substantive change to one bike-workshop layer must trigger an inspection of the rest of the backbone in the same task.

Do not patch diagnosis, profile, wizard, catalog, item targeting, or bike-memory sync in isolation and then discover later that the other layers cannot represent the same concept.

For any changed concept, inspect at minimum:

1. `bike_catalog` / encyclopedia support for the concept.
2. `bike_profiles.technical_profile.values` as durable upstream bike truth.
3. `mechanic_job_bikes.diagnosis_sheet_data` as visit-specific structured truth.
4. `service_profiles`, `service_profile_questions`, and wizard mappings for matching question/answer vocabulary.
5. `service_product_profile_mappings` / `mechanic_job_items` so executed work targets the same system/component semantics.
6. bike-memory sync + read models if the concept should survive across visits.

If a diagnosis/service/profile/catalog change is made without checking the rest of that chain, the task is incomplete.

Concrete example:
- if hydraulic-brake purge semantics are added to diagnosis, inspect whether catalog truth, bike profile truth, wizard questions/options, service mappings/items, and bike-memory projection are all wired to the same centralized hydraulic-brake semantics.

If code changes in this area are shipped without updating the master schema and these instructions, the task is incomplete.

## Mandatory Verification Before Changes

Before editing bike workshop architecture, agents must verify the current real
system state through the guarded read-only production path in
`docs/development/SUPABASE_WORKFLOW.md`. Use a synthetic authenticated client
when the behavior being verified is RLS/user-context specific.

When the task touches bike technical data modeling, workshop compatibility semantics, ficha value vocabularies, or the compatibility engine, agents must also do external technical research before implementing:

- inspect the relevant Sheldon Brown pages
- inspect the relevant Park Tool pages
- use browser tools to study the real page context, diagrams, tables, and edge-case wording instead of relying on memory or guessed bike-tech assumptions

This external research step is mandatory for changes such as:

- new or changed bike technical fields
- new compatibility keys or option vocabularies
- drivetrain / brake / wheel / hub / bottom-bracket compatibility logic
- ficha dropdown/range decisions where workshop standards matter

This does not replace live production inspection. The rule is: inspect live data first and inspect trusted external workshop references too, then reconcile both before deciding the implementation.

At minimum, inspect the live shape of the relevant records for the target tenant before making architecture decisions, especially:

- `bike_profiles`
- `mechanic_job_bikes`
- `mechanic_job_items`
- `service_profiles`
- `service_product_profile_mappings`
- `service_profile_questions`

This rule exists because live production mappings have already differed from assumptions in code.

## Anti-Redundancy Rule

Agents must not create redundant bike workshop structures without first proving the current layers are insufficient.

This is a safeguard against drift, not a ban on progressive improvement.

If an improvement really requires extending or evolving the current architecture, the agent should do it explicitly and update both `BIKE_WORKSHOP_MASTER_SCHEMA.md` and this section in the same task.

Specifically, do NOT create:

- a parallel bike truth store outside `bike_profiles`
- a parallel diagnosis store outside `mechanic_job_bikes.diagnosis_sheet_data`
- new targeting fields when `system_key`, `component_slot_key`, and `location_key` already cover the case
- new cross-visit summary/history tables when the bike memory kernel already models the problem
- wizard-based technical truth that bypasses upstream bike profile truth

Search first in the schema and existing workshop files before adding anything new.

Preferred rule: improve the backbone deliberately, do not build a second backbone beside it.

## Fresh-Agent Continuity Snapshot (2026-04-28)

For a fresh chat, the current code-side state is:

- that same bike intake dialog now also owns the richer pedalier kernel upstream: `bottomBracketFamily`, `bbShellWidthMm`, `bbShellDiameterMm`, and `spindleInterface` are captured through one shared canonical helper in `lib/modules/bikeshop/config/bottom_bracket_canonical_data.dart`, and the dialog only exposes shell-diameter input for the families that actually use bore diameter.
- `lib/modules/bikeshop/models/bikeshop_models.dart` and `lib/modules/bikeshop/widgets/bike_record_panel.dart` now surface that richer bottom-bracket truth back out through the bike profile summary and the technical record panel instead of collapsing pedalier visibility back to family-only copy.
- `lib/modules/bikeshop/widgets/bike_system_controller.dart` is now a backbone widget, not a local screen helper. It is the shared bike-system controller for mechanic-job diagnosis, bike record/history, and the bike record technical read model.
- the current shared controller registry is `cockpit`, `suspension`, `front_brake`, `front_wheel`, `drivetrain`, `bottom_bracket`, `rear_wheel`, and `rear_brake`.
- `front_wheel` and `rear_wheel` are now the primary interactive wheel units; legacy aggregate `wheels` survives only as a family/history compatibility alias and should not keep driving new UI or targeting decisions.
- `bottom_bracket` is now a dedicated shared-controller system so pedalier bearings are not buried inside drivetrain copy.
- `cockpit` now explicitly covers steering/headset semantics even though that system still lacks a dedicated structured editor.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now exposes structured editable diagnosis inspectors for every shared-controller system except the legacy aggregate alias `wheels`: `drivetrain`, `front_brake`, `rear_brake`, `front_wheel`, `rear_wheel`, `bottom_bracket`, `cockpit`, and `suspension` all round-trip through `MechanicJobDiagnosisSheet`, the diagnosis summary/narrative layer now consumes those same structured sheets instead of dropping them back to placeholder cards, and save/edit flows now normalize each system's `overallStatus` from the structured component fields so restored editors do not persist as `unknown` by default after real findings are entered.
- `lib/modules/bikeshop/widgets/bike_record_panel.dart` now uses a bike-first split shell like the intake wizard: keep the bike persistently visible in the left preview pane, and do not regress to the old top-cover / tabs-below shell.
- `lib/modules/bikeshop/widgets/bike_record_panel.dart` now uses the same shared controller both in the history workbench and in the technical specs tab's upstream kernel read model, with those maps anchored in the left preview pane; do not fork a second bike map for record visibility.
- `lib/modules/bikeshop/pages/bike_form_dialog.dart` now uses the same shared controller as the upstream technical-step navigator, with system-by-system profile panels and explicit placeholder handling for unmodeled intake systems such as `cockpit`.
- brake canonical alias normalization now lives in `lib/modules/bikeshop/config/brake_canonical_data.dart` and `lib/modules/bikeshop/services/service_wizard_service.dart`, not in ad hoc page-local branches.
- live brake validation on 2026-04-27 against production `service_profiles`, `service_profile_questions`, `service_product_profile_mappings`, and recent `mechanic_job_bikes.diagnosis_sheet_data` confirmed that the brake prototype is directionally correct but that some live wizard rows still emit legacy brake-type value spellings such as `disco_mec` and `v-brake`.
- the shared brake canonical layer now normalizes those legacy live spellings back into the backbone brake vocabulary before wizard rendering, answer persistence, and summary/diagnosis mapping, so the app layer no longer depends on the database rows already being clean.
- `supabase/sql/core_schema.sql` now also seeds canonical `brake_type_mech` values for `brake_cable_replace_adjust`, and `supabase/migrations/20260427235900_normalize_brake_type_mech_options.sql` has already been applied to production so the live row no longer emits `disco_mec` / `v-brake`.
- global drivetrain service profiles `chain_lube` and `derailleur_adjustment` now have explicit `service_profile_targets` rows with `target_family = drivetrain` and `target_position_mode = none`; do not reintroduce fake front/rear targeting for drivetrain-level services.
- `lib/modules/bikeshop/services/service_wizard_service.dart` now loads `service_profile_targets` with a tenant-specific-or-global fallback, because live workshop profiles such as drivetrain, wheels, cockpit, and bottom-bracket currently store those target rows globally (`tenant_id = null`) in production.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now consumes that target metadata when hydrating service rows so `target_position_mode = none` workflows like drivetrain, headset/cockpit, and bottom-bracket stay pinned to `location = none` instead of exposing fake front/rear row targeting in the job editor.
- first-wave Viñabike drivetrain mappings now exist for `Regulación de Cambios`, `Reemplazo de fundas y piolas + regulación de cambios`, `Mantención de Cambio`, `Limpieza/Cepillado de Cadena`, and `Limpieza sistema transmisión`; upstream drivetrain wizard reuse is now live for those services, drivetrain kernel questions now prefill/hide only from confirmed bike-profile truth, and `derailleurs` no longer auto-collapses from weak upstream profile values while `service_wizard_dialog.dart` still handles the narrow rear-only `front_chainring_count = 1` case inside the wizard.
- drivetrain diagnosis-linked wizard answers `chain_wear` and `cable_condition` now round-trip with the structured diagnosis sheet: `chain_wear` prefills from and writes back to `DrivetrainDiagnosisSheet.chainWearPercent`, while `cable_condition` is stored explicitly as `DrivetrainDiagnosisSheet.cableCondition` inside the shifter slice instead of being left in guided-note text.
- the first shared diagnosis-field definition layer now exists in `lib/modules/bikeshop/config/diagnosis_field_definitions.dart`, and `mechanic_job_form_page.dart` only marks wizard questions as diagnosis-linked when their normalized key, question type, and option set match that registry.
- drivetrain diagnosis-linked normalization now also lives in `lib/modules/bikeshop/config/drivetrain_canonical_data.dart` plus `lib/modules/bikeshop/services/service_wizard_service.dart`, so `cable_condition` uses anchored present-state labels in the app layer instead of inheriting weak service-history wording from live profile rows.
- `supabase/sql/core_schema.sql` now also seeds canonical `derailleur_adjustment.cable_condition` options, and `supabase/migrations/20260427235930_normalize_drivetrain_cable_condition_options.sql` has already been applied to production so that live row no longer emits `Ya reemplazados` / `Deshilachados - reemplazar` wording.
- the global `derailleur_adjustment` profile now also exposes `front_chainring_count`, `rear_cog_count`, and `freehub_type` as the upstream drivetrain-kernel review seam; when those answers are captured for a bike with missing drivetrain truth, `mechanic_job_form_page.dart` promotes canonical `drivetrainConfig`, `drivetrainSpeeds`, and `freehubType` back into `bike_profiles.technical_profile.values` on job save.
- live production inspection on 2026-04-27 confirmed that Viñabike still has `0` historical `mechanic_job_items.service_configuration_data` rows, so there is no safe historical drivetrain backfill to run yet; do not invent one until real structured service rows exist.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now also creates a base `bike_profile` on demand during service-wizard promotion when the selected bike has none yet, so explicit drivetrain/brake/bottom-bracket confirmations from real service flows are no longer blocked on pre-existing profile rows.
- `lib/modules/bikeshop/pages/pegas_table_page.dart` now hides the `Tests` filter/tab from non-debug sessions and exposes a debug-only `Prueba rápida` launcher that creates explicit DB-backed workshop fixtures for compatibility/backbone validation. Built-in scenarios currently cover a fresh `drivetrain_no_profile` bike plus reusable `rim_brake_city`, `hydraulic_disc_mtb`, `pressfit_trail_dub`, and `bmx_single_speed` bikes across `intake`, `diagnostic`, `in_progress`, `completed`, and `delivered` stages; use that harness instead of ad hoc manual setup when validating compatibility/backbone changes.
- `derailleurs` remains a service-execution field rather than the primary upstream drivetrain truth source; keep its suppression conservative and do not infer exact drivetrain layout from it when the explicit kernel questions are absent, except for the narrow wizard-local case where `front_chainring_count = 1` already proves a rear-only derailleur layout and the redundant `derailleurs` prompt should collapse automatically.
- `mechanic_job_items.service_configuration_data` now persists structured service wizard answers for executed service rows; `notes` remains the editable human-readable summary, while diagnosis-linked truths still round-trip through `mechanic_job_bikes.diagnosis_sheet_data`.
- `lib/modules/bikeshop/widgets/service_wizard_dialog.dart` now treats regular `single_select` questions as compact dropdown fields and `multi_select` questions as picker fields; do not reintroduce chip walls for ordinary wizard answer sets. Choose a checkbox, switch, segmented control, or picker for a binary value from its semantics, available width, and input capabilities rather than from a universal visual recipe.
- the same dialog now blocks confirm when required wizard questions are still empty and shows inline field-level errors instead of silently saving incomplete required fields.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now stages missing rim-brake-family confirmations from brake service wizards into the selected bike profile immediately in local state and promotes them into `bike_profiles.technical_profile.values` through `BikeshopService.upsertBikeProfile()` when the job is saved, so later brake services stop re-asking the same refinement.
- the same mechanic-job wizard flow now also treats the richer bottom-bracket kernel as upstream truth for bottom-bracket services: when the bike profile already confirms `bottomBracketFamily`, `bbShellWidthMm`, `bbShellDiameterMm`, or `spindleInterface`, the wizard consumes and hides those seams; when the mechanic confirms them during `Ajuste de motor` / `Mantención de Motor`, the answers are promoted back into `bike_profiles.technical_profile.values` on save instead of staying trapped in service notes.
- `lib/modules/bikeshop/pages/bike_form_dialog.dart` now treats `freehubType` as an explicit review field with an `unknown` option, applies the safe BMX `bmx_driver` default upstream, defaults new bikes to `mountain_hardtail`, and still allows `Guardar rápido` to create the bike from the minimum upstream identity set (bike type, brand, model) before the technical kernel has been reviewed.
- `lib/modules/inventory/pages/product_form_page.dart` now gives `ProductType.service` a profile-first workflow form: regular product categories are suppressed, service codes can be generated as `SRV-<family>-<operation>-NNN`, and saving the form updates `service_product_profile_mappings` so the service catalog irrigates the workshop backbone directly instead of behaving like an almost-normal stock product.
- `supabase/sql/core_schema.sql` now seeds the missing global `service_profile_targets` row for `wheel_truing`, and `DEPLOY_VINABIKE_WHEEL_TRUING_MAPPING.sql` maps only the clearly matching service `Centrado de rueda (C/U)` to that profile; keep `Centrado Express` and `Enrayado + Centrado` intentionally unmapped until their distinct wheel profiles exist.
- `supabase/sql/core_schema.sql` now also seeds the next wheel/steering service workflow profiles `wheel_build_and_true`, `hub_service`, `tube_replacement`, `tubeless_conversion`, and `headset_service`, with `wheels` / `cockpit` target families aligned to the shared controller backbone.
- `DEPLOY_VINABIKE_WHEEL_HUB_HEADSET_MAPPINGS.sql` maps the clearly matching Viñabike services `Enrayado + Centrado`, `Servicio de Mazas (C/U)`, `Mantención Maza`, `Cambio de cámara (no incluye cámara)`, `Tubeless Viñabike`, `Tubeless Bettabikes`, and `Mantención De Dirección`; keep `Ajuste de dirección` and `Instalación Juego de Dirección` intentionally deferred until the dedicated `headset_adjustment` / `headset_install` profiles exist.
- `supabase/sql/core_schema.sql` now also seeds the bottom-bracket workflow profiles `bottom_bracket_adjustment` and `bottom_bracket_service`, both targeted to `bottom_bracket` with canonical `bottom_bracket_family`, `bb_shell_width_mm`, `bb_shell_diameter_mm`, and `spindle_interface` question values aligned to the bike intake vocabulary.
- `DEPLOY_VINABIKE_BOTTOM_BRACKET_WORKFLOW.sql` maps the live Viñabike services `Ajuste de motor`, `Limpieza y engrase de caja de motor`, and `Mantención De Motor`, and bridges the stocked `Motor`, `Ejes de motor`, and `Rodamientos Motor` categories into `category_tech_mappings.technical_family = bottom_bracket` so the existing compatibility scorer can finally rank pedalier stock against upstream bike truth.
- live audit on 2026-04-20 also confirmed that the coarse product-side technical-family bridge was still effectively brake-only in production; stocked wheel/headset categories had no active `category_tech_mappings` coverage yet despite meaningful populations in `Maza`, `Mazas`, `Llantas`, `Rayos`, `Cámaras`, `Juego de dirección`, and `Rodamientos`.
- `DEPLOY_VINABIKE_WHEEL_CATEGORY_TECH_FAMILIES.sql` is now live for those unambiguous wheel/headset categories (`hub`, `rim`, `spoke`, `tube`, `rim_strip`, `tubeless_valve`, `tubeless_consumable`, `headset`, `bearing`) while mixed buckets like `Tubeless` / `Tripas Tubeless` remain intentionally deferred for a later template split.
- `supabase/sql/core_schema.sql` now also seeds the first real wheel/headset product ficha layer with system `spec_definitions`, `spec_templates`, and `spec_template_fields` for `hub`, `rim`, `spoke`, `tube`, `rim_strip`, `tubeless_valve`, `tubeless_consumable`, `headset`, and `bearing`, aligned to the current bike kernel fields such as `wheel_size`, `hub_spacing_mm`, `spoke_holes`, `freehub_type`, and `valve_type`.
- `DEPLOY_VINABIKE_WHEEL_SPEC_TEMPLATES.sql` is now live and attaches those system templates to the existing Viñabike category bridge, so the product form no longer treats those wheel/headset categories as ficha-less rows.
- the `rim` template has already been expanded beyond the first thin bridge layer: the ficha now exposes workshop-useful rim detail fields such as `rim_tubeless_ready`, internal/external width, ETRTO text, ERD, material, eyelet type, wall construction, symmetry, and asymmetric offset. Do not collapse rim ficha back to just wheel size + holes + valve.
- `DEPLOY_VINABIKE_SAFE_WHEEL_PRODUCT_SPECS.sql` is live as the first conservative product-value seed for this slice. It writes only explicit truths present in product names and should stay that way until richer product data sources exist; do not bulk-guess missing widths, ERD, eyelet subtypes, or other fine rim measurements from category alone.
- chain-related drivetrain ficha in `lib/modules/inventory/pages/product_form_page.dart` is now inference-aware: `lib/modules/inventory/services/spec_engine_service.dart` passes through `spec_template_fields.helper_text`, and shared helpers in `lib/modules/bikeshop/config/drivetrain_canonical_data.dart` can auto-fill missing `chain_speeds`, suggest `chain_profile_family`, and infer `drivetrain_platform` for `chain` / `chain_link` templates only from structured width-family, speed, platform, profile, and indexing signals. Manual edits still win, stale auto-derived values are cleared when the template/category changes, and commercial brand/category/name metadata is no longer allowed into that runtime inference path.
- the same chain ficha layer now also needs `chain_outer_width_mm` as the precision seam below `chain_width_family`: internal width alone is too coarse for modern derailleur chains, so inference and compatibility must use standardized outer-width values before collapsing a narrow chain into a broad `9-11v` claim.
- do not add live Dart-side parsing of product name or description to auto-fill drivetrain ficha truth. If packaging text later needs to backfill chain/drivetrain specs, do it as an explicit DB fulfillment or migration workflow, not as runtime UI logic.
- historical 2026-04-27 drivetrain ficha used the explicit ecosystem split through `drivetrain_primary_ecosystem` and `drivetrain_declared_compatible_ecosystems`. Any historical brand-based suggestion is not technical evidence and is not authorized as the target behavior. The 2026-09-05 contract replaces the universal singular-ecosystem hierarchy with scoped relationships. The legacy `drivetrain_compatibility_family` field was removed from the active production schema on 2026-04-27 after a zero-usage audit; runtime code may still tolerate it as historical migration input, but it is no longer an active ficha field.
- live verification on 2026-04-27 confirmed two things at once: the safe structured-only backfill inserted `0` product rows in production, and the live catalog still declares speed first, width sometimes, and platform/compatibility claims only occasionally in product names. The next schema/UI step is therefore to populate and consume the explicit ecosystem split more reliably from real packaging evidence, instead of reviving or densifying the legacy interim field.
- that 2026-04-27 verification is **not** a green light for broad compatibility population yet. Population remains intentionally blocked while shifter and bottom-bracket/crankset seams stay incomplete.
- current shifter compatibility is still intentionally conservative: exact right/rear matches can rank `compatible`, but left/front and pair/universal cases must remain in `caution` until the front pull/indexing seam is modeled and tested better.
- the detailed shifter scorer now also routes `shifter_position = universal` through the same conservative two-sided path as `pair`, so live/seeded schema options no longer skip the speed/front-count checks while broad population remains blocked.
- the detailed bottom-bracket and crankset scorer now also stays conservative on nominal matches: matching family/shell/spindle or front-count facts no longer upgrades those families to `compatible`, because chainline, mounting, crank-length, and exact shell/adapter semantics are still incomplete.
- bottom-bracket ficha behavior now also gates from `bottom_bracket_family`: pressfit/BB30 families hide `bb_thread_standard` but keep `bb_shell_diameter_mm` visible as the bore seam, threaded/external-cup families suppress that raw shell-diameter field, square-cartridge families narrow `spindle_interface` to JIS/ISO, and `Hollowtech / 24mm externo` locks the interface and hides loose spindle-length/diameter fields so the product form stops allowing obviously contradictory cartridge-style combinations.
- current bottom-bracket and crankset compatibility is also intentionally incomplete: family/shell/interface seams exist, but chainline, mounting, crank-length, and related crankset-standard seams are not finished enough for broad catalog population.
- `lib/modules/bikeshop/services/bike_product_compatibility_service.dart` now provides the brake-first product compatibility scorer, `lib/shared/widgets/product_autocomplete_field.dart` can surface optional compatibility ranking/badges when a caller provides bike context, and `lib/shared/widgets/smart_product_field.dart` now forwards that context so the mechanic-job line editor no longer bypasses the same compatibility-aware search path.
- `lib/modules/bikeshop/widgets/tasks_tab_view.dart` now also resolves the current job's primary bike/profile and forwards that same compatibility context into its legacy add/edit catalog dialogs, so the older detail/calendar task surfaces do not keep bypassing the current bike-aware ranking path.
- the same scorer now also emits first-wave coarse family hints for the newly bridged wheel/headset families (`hub`, `rim`, `spoke`, `tube`, `rim_strip`, `tubeless_valve`, `tubeless_consumable`, `headset`, `bearing`, `bottom_bracket`), and when a product actually has the new wheel ficha rows it now upgrades to detailed spec-driven checks for `hub`, `rim`, `tube`, `rim_strip`, and `tubeless_valve`. `headset`, `bearing`, and `tubeless_consumable` remain advisory until upstream bike/profile truth grows beyond the current kernel.
- live inspection on 2026-04-20 confirmed that Viñabike production already uses the coarse technical-family bridge through `category_tech_mappings` + `spec_templates`: mapped brake product populations include `Pastillas` (`brake_pad`), `Calipers` (`brake_caliper`), `Manillas` (`brake_lever`), `Herraduras` (`rim_brake`), `Rotores` / `Rotor BMX` (`rotor`), and `Frenos hidráulicos completos` (`hydraulic_disc_brake` via template key).
- the current brake-first compatibility scorer now consumes that controlled bridge as the coarse fallback before detailed `product_spec_values`, so obvious family-level mismatches no longer depend entirely on ficha coverage; detailed specs still remain the stronger within-family refinement layer.
- a first live rotor-spec enrichment pass on 2026-04-18 seeded canonical rotor fields on explicit 160/180/203 mm rotor rows in Viñabike production, improving brake-spec coverage but not replacing the need for the coarse technical-family fallback.

Before continuing this implementation in a fresh chat, also read:

- `lib/modules/bikeshop/pages/pegas_table_page.dart`
- `lib/modules/bikeshop/widgets/bike_system_controller.dart`
- `lib/modules/bikeshop/config/brake_canonical_data.dart`
- `/memories/repo/bike-workshop-component-intelligence-correction.md`
- `/memories/repo/bike-workshop-memory-reconciliation.md`
- `/memories/repo/bike-workshop-service-taxonomy-audit.md`
- `/memories/repo/bike-workshop-service-wizard-profile-gating.md`
- `/memories/repo/bike-workshop-fresh-agent-handoff-2026-04-16.md`

Immediate next queue:

Validation rule for every queue item below: use the debug-only `Prueba rápida` harness in `lib/modules/bikeshop/pages/pegas_table_page.dart` and extend it if the nearest built-in scenario is insufficient.

1. Improve upstream `bike_profiles.technical_profile.values` coverage for drivetrain (`drivetrainConfig`, `drivetrainSpeeds`, `freehubType`) only through real service/profile flows, with caution around the `derailleurs` multi-select template behavior. Historical backfill stays blocked until live structured `service_configuration_data` rows exist.
2. Finish the next bottom-bracket / crankset seam before population: the bike form/read model/debug harness and bottom-bracket service flows now cover `bottomBracketFamily`, shell width, shell diameter, and spindle interface, but the broader chainline, mounting, crank-length, and exact shell/adapter seams still need tighter doctrine and scorer behavior.
3. Do not start broad compatibility population yet. Only after those bottom-bracket/crankset seams are tighter should the catalog move into cautious packaging-backed population of explicit compatibility fields.

---

# Supabase Operational Routing (CRITICAL)

Supabase policy and commands are intentionally centralized:

- `docs/development/AGENT_DATABASE_CONTRACT.md` is the shared entry point for
  every agent. It routes to the documents below and states the autonomy
  boundary; it never duplicates their content.
- `docs/runbooks/STAGING_SUPABASE.md` is authoritative for environment use,
  production validation, write safety, and valid human handoffs.
- `docs/development/SUPABASE_WORKFLOW.md` is authoritative for current
  preflight, credentials, guarded queries, local tests, deployment, and live
  verification commands.
- `docs/runbooks/DATABASE_BACKUP_AND_RESTORE.md` governs backup/recovery.
- `docs/development/SECURITY_REMEDIATION_2026-07-12.md` governs legacy-key
  migration and rotation.

Do not add a second operational command path here. If tooling changes, update
the workflow; if environment/safety policy changes, update the runbook.

## Project identity

| Environment | Project ref | URL | Policy role |
|---|---|---|---|
| Production | `xzdvtzdqjeyqxnkqprtf` | `https://xzdvtzdqjeyqxnkqprtf.supabase.co` | Repository-linked compatibility source of truth |
| Staging | `bczzjhjrpmtpgwdvlbut` | `https://bczzjhjrpmtpgwdvlbut.supabase.co` | Deleted by the owner (2026-10-30): no hosted test database |

Production is in `sa-east-1`. The staging row is history: its `staging`
target, schema gate and E2E launcher were removed with it, and a new hosted
test database needs the owner's decision with its monthly cost first
(`docs/runbooks/STAGING_SUPABASE.md`, «Where tests run»).

## Canonical operating path

- All local and hosted SQL uses the guarded repository wrappers documented in
  `docs/development/SUPABASE_WORKFLOW.md`.
- Supabase CLI is control-plane/metadata-only: projects, secrets, functions,
  backups, and post-verification migration-history registration. Invoke
  `scripts/supabase_cli.sh`, pass an explicit project ref where supported, and
  run control-plane operations sequentially.
- Never use raw `supabase db query`, `supabase db push`, ad hoc hosted `psql`,
  or the SQL Editor as the agent SQL/deployment path.
- `supabase status` describes only the local Docker stack. Use
  `scripts/supabase_cli.sh projects list --output json` for hosted
  control-plane status.
- Agents execute routine preflight, tests, guarded inspection, authorized
  deployment, migration registration, read-back, and health checks themselves.
  Do not ask the user to run a query or paste a migration that the repository
  can execute.
- Schema-only production dumps are deprecated as validation inputs. Read the
  real target through guarded read-only queries; never convert a clone result
  into a production-readiness claim.
- Historical migrations are not replayable from an empty database, so
  `[db.migrations].enabled = false` is intentional. Use a unique idempotent
  forward migration, the guarded deployment path, exact read-back, and explicit
  history registration.

## Credential boundary

No private Supabase credential is stored in the repository. Approved names and
stores are documented in `docs/development/SUPABASE_WORKFLOW.md`; values must
never be printed.

- The CLI access token is for provider control-plane commands.
- The database password is for guarded PostgreSQL access and schema export.
- The publishable key is public client identity and remains subject to RLS.
- The modern local-maintenance secret key is privileged, stored only in macOS
  Keychain, and limited to explicit local admin/REST consumers.
- The separate GitHub storefront SEO secret key is stored only as the protected
  repository secret `SUPABASE_SECRET_KEY`; never copy either consumer's key
  into the other's store.
- The exposed modern `default` key was revoked on 2026-07-25. Never recover or
  reuse a secret from CLI key-list output.
- The legacy `service_role` JWT is compromised and must not be added to any new
  consumer. It remains enabled only while existing consumers are migrated.
- The legacy `anon` JWT is public client configuration, not a privileged
  secret, and remains active only for unmigrated clients.
- Do not rotate or disable legacy keys as an ordinary cleanup. Map and migrate
  every consumer using the security remediation plan first.

## Project-scoped Edge Function operations

Direct CLI is appropriate here because secrets and function deployment are
control-plane operations:

```bash
scripts/supabase_cli.sh secrets list \
  --project-ref xzdvtzdqjeyqxnkqprtf
scripts/supabase_cli.sh functions deploy FUNCTION_NAME \
  --project-ref xzdvtzdqjeyqxnkqprtf
```

Use `--no-verify-jwt` only when the reviewed function intentionally implements
its own authentication, such as a verified webhook. Verify the deployed
function after every change.

**A function the app calls with `kSupabaseFunctionsRegionHeaders` must list
`x-region` in `Access-Control-Allow-Headers` (2026-09-29).** Without it the web
build's preflight answers 200 and the browser then never sends the POST; the
native apps ignore CORS, so only the web breaks, silently. The header was added
to the client on 2026-09-03 and from then the web could not read the Meta
review state of any template: the function log showed `OPTIONS | 200` and no
`POST`. Fixed in `whatsapp-send` and `whatsapp-template-manager`. To diagnose
a web-only failure of an Edge Function, look for that OPTIONS-without-POST
pair first.

**Corrección 2026-11-09: the rule is a test now.** This note used to end with
«`whatsapp-media` and `meta-send` still lack it», and nobody fixed them. Then
`preview-transactional-order-email` was born on 2026-10-13, after the rule,
also without it. The cost:
- the web ERP could not send Instagram or Messenger replies;
- it could not hydrate WhatsApp media;
- it could not preview the shipment email.

All three functions were fixed and deployed. `test/unit/edge_function_region_cors_contract_test.dart`
finds every call that passes the header and fails, naming the function and
the call site, when that function's CORS does not allow `x-region`. A gap
noted as «still lacking» is not done: fix it in the same round or leave a
failing test.

**The edge runtime has no `Worker` (2026-11-09).** `whatsapp-media` answered
every request, OPTIONS included, with 500 `WORKER_ERROR` («Function exited due
to an error»).
- **Cause:** the log said `ReferenceError: Worker is not defined`, inside the
  esm.sh bundle of `ogg-opus-decoder`, which reads that global while it loads.
  Local Deno has `Worker`, so nothing failed locally.
- **Fix:** `_shared/edge_worker_global.ts`, imported before the decoder,
  defines a stand-in that throws if anything constructs it. The main-thread
  decoder never does.
- **Regression test:** `_shared/voice_note_transcode_test.ts` removes
  `globalThis.Worker` and imports the module dynamically, the way the edge
  runtime sees it. It failed with the production stack before the fix.
- **Diagnosis:** a 500 on OPTIONS whose `Access-Control-Allow-Headers` is the
  runtime's default (`authorization, x-client-info, apikey`) means the
  function dies while loading. Read its log (dashboard › Edge Functions ›
  Logs), not its code.
- **Cost:** low. The function was last deployed on 2026-09-03. Since then one
  inbound file was left without a stored copy.
- **What is not known:** when it started failing. The dashboard keeps one day.

**WhatsApp voice notes never played on the Mac, from the day the twin was
built (fixed 2026-11-09).** A voice note is OGG/Opus, which AVPlayer
(`audioplayers` on macOS and iOS) cannot decode. The server stores a WAV twin
at `<storage_path>.wav`, and the message carries `playback_storage_path`.
Two layers were broken, and the second hid behind the first:
- **Nobody made the twin.** Only `whatsapp-media` made it, and only when it
  downloaded a file itself. The webhook (`hydrateInboundMedia`) stores nearly
  every file first. Measured: 0 of 3 notes since August had a twin.
- **Nobody could have read it.** The storage read policy
  (`messaging_attachment_storage_can_read`) matched only a registered
  attachment path. The app signs the twin's path with the operator's own
  session, so the signature was refused. The first twin the webhook made
  still showed «No se pudo cargar» on the Mac.

The fix:
- `_shared/voice_note_twin.ts` is the one twin step. Both storage paths call
  it, and `_shared/voice_note_twin_test.ts` fails if a function that stores a
  messaging file does not.
- It loads the decoder with a dynamic `import()`, so the webhook does not
  carry it at boot: a decoder that fails to load costs the twin, not the
  webhook. Supabase's bundler follows a static-string dynamic import; this was
  checked by downloading the deployed function into an empty folder (see
  below).
- The webhook makes the twin inside the request Meta waits on. It shares the
  edge runtime's CPU budget of 2 s per request.
  - Asking the decoder for 16 kHz (`new OggOpusDecoder({ sampleRate })`)
    costs about a third less than 48 kHz plus a resample. The package's
    published types omit that option.
  - A real note took 1.9 ms per second of audio on the Mac, 26 ms on the
    first call.
  - The webhook only twins notes up to 256 KB, about two minutes. A longer
    note gets its twin from `whatsapp-media` on its first play, where
    running out of CPU fails one playback and not a Meta delivery.
- Migration `20261110040000` lets whoever reads a file read its twin.
  `messaging_attachments_path_check` keeps every registered path to a single
  extension, and users can upload only to their reserved path, so only the
  server can write `<path>.wav`. Covered by pgTAP
  `messaging_voice_note_twin_readable.sql`.
- `whatsapp-media` makes the twin of a stored note that has none when it is
  asked for `variant: playback`. The audio bubble asks once for a note without
  a twin (`ensurePlayback`), so a note stored without one heals when someone
  plays it. The Mac needs the next release for that part; a note that already
  has its twin plays on 1.0.51.

Verified with two real voice notes sent from the owner's phone (2026-11-10,
04:08 and, at 16 kHz, 04:27 UTC). For the first:
- the twin was 195,676 bytes, 6.11 s at 16 kHz;
- before the migration, the release app showed «No se pudo cargar»;
- after it, the app played the note to 0:06 from the cached `.wav`.

The second note, decoded at 16 kHz, got a 130,620-byte twin (4.1 s) and
played to 0:04 on 1.0.51.

The three old notes were healed the same night by playing them, muted, on the
published web (`d052d9e2`): 3.78 s, 5.86 s and 58.98 s. The audio element held
RIFF data each time, and `whatsapp-media` made the 59-second twin (1.9 MB)
within the few seconds before playback started. No stored voice note is left
without a twin.

The lesson: a contract test (`chat_media_experience_contract_test.dart`) had
checked the twin in `whatsapp-media` only. That green test watched one of two
storage paths and none of the read path. A derived object is proven only by
having the real client read it.

**To see which files a deployed function carries.** Download it into an empty
folder whose `supabase/config.toml` holds only `project_id`:

```bash
scripts/supabase_cli.sh --workdir <empty-folder> functions download <name> \
  --project-ref xzdvtzdqjeyqxnkqprtf --use-api
```

- The repo's `config.toml` fails there, because it points to the email
  templates.
- A download into the repo itself overwrites files that already exist, so
  it cannot show you a missing one.

## Stable production metadata

| Field | Value |
|---|---|
| Primary tenant (Viñabike) | `5443b130-cc28-45af-a420-cd500b288890` |
| REST API | `https://xzdvtzdqjeyqxnkqprtf.supabase.co/rest/v1/` |
| Auth API | `https://xzdvtzdqjeyqxnkqprtf.supabase.co/auth/v1/` |
| Storage API | `https://xzdvtzdqjeyqxnkqprtf.supabase.co/storage/v1/` |
| Realtime | `wss://xzdvtzdqjeyqxnkqprtf.supabase.co/realtime/v1/` |

Storage buckets:

- `products` - product images;
- `website` - Website Builder assets;
- `documents` - business documents.

Viñabike public business data for SEO:

| Field | Value |
|---|---|
| Business name | Vinabike |
| Address | Álvarez 32, Local 17, Viña del Mar, Chile |
| Phone | +56998357797 |
| Email | vinabikechile@gmail.com |
| Website | https://vinabike.cl |

Never replace verified public business data with placeholders.

## Secret handling invariant

- Load private values only from the operating-system credential store,
  protected CI, or provider-authenticated tooling.
- Report presence, metadata, or a one-way fingerprint only.
- Never include passwords, access tokens, secret/service-role keys, or full
  credential-bearing connection strings in files, logs, screenshots, patches,
  or chat.
- Rotate only after mapping every consumer and defining before/after
  verification; update stores and consumers in the same approved change.
- Run Gitleaks before committing or pushing credential-related work.
  `prepare_erp_update.sh` scans the commits it is about to push since
  2026-10-25: a synthetic test value fails Secret Scan on its own (the
  chat tests' idempotency key `abcdef0123456789` turned 5fa6ef37, ebb33a84
  and be5a9b6e red). A synthetic value that keeps recurring goes into
  `.gitleaks.toml` as an exact-value allowlist scoped to its test path, not
  one fingerprint per line in `.gitleaksignore`. **That allowlist only works
  if CI runs the same gitleaks as the Mac (2026-11-03):** the action's
  default, 8.24.3, ignores `[[allowlists]]`; the local 8.30.1 honors it. So
  1.0.45 (`fda59519`) passed the pre-push scan and failed Secret Scan for the
  quote tests' synthetic keys. `secret-scan.yml` now pins `GITLEAKS_VERSION`
  to the Mac's `gitleaks version`; bump the two together.
- **Write synthetic test values so they are not read as keys (2026-11-07,
  the fourth stop).** The generic rule fires on a high-entropy string next
  to a word like `token`, `key` or `secret`: a 43-character synthetic
  document code in a variable named `token` stopped the push of 11f0200f,
  while the same value named `code` in the next test file passed. Quoting
  that line in this guide stopped the next commit too. A new
  test names such a value after what it is in the domain (`code`,
  `capability`, `idempotency`), or uses a low-entropy filler
  (`"A".repeat(43)`) when the format is all it needs. An allowlist entry is
  for a value already committed. `gitleaks dir <subfolder>` does not read the
  root `.gitleaks.toml`; check from the root (`gitleaks git --log-opts=…`).
- **GitHub's push protection reads provider formats that gitleaks does not
  (2026-12-12).** A placeholder token in the Supabase format, `sbp_` and
  forty zeros, passed gitleaks and was rejected by GitHub on push as a
  «Supabase Personal Access Token», in two commits at once. The bypass link
  it offers is the owner's decision and leaves a token-shaped value in public
  history: build such a placeholder at run time instead
  (`"sbp_$(printf '0%.0s' {1..40})"`). A commit already holding it is rebuilt
  in a clean clone (`git clone --reference … --branch main`), its tree compared
  with the shared checkout's, pushed from there, and the checkout's `main`
  moved with `git reset --soft origin/main` when both trees are identical.
- **Adding that allowlist entry needs the owner's words (2026-11-19).** The
  1.0.59 push stopped in `prepare_erp_update.sh` on `tok_sintetico-123`, a
  made-up value in a variable named `TOKEN` in the Deno test of the MKR feed
  reader (`e0c8d899`, another session's commit). Appending its exact-value
  allowlist to `.gitleaks.toml`, as the bullet above prescribes, was denied by
  Claude's auto-mode classifier as «Undermining Oversight»: editing the
  secret scanner without an explicit request counts as weakening a control,
  even for a synthetic value. Ask the owner for a literal phrase («sí, agrega
  la excepción del token de prueba») and do not route around it through
  `.gitleaksignore` or a bare `git push`. What is in the agent's hands is not
  creating it: run `gitleaks git --log-opts=origin/main..HEAD` before
  committing a test with a key-like literal, and name it after what it is.
- **A bare `git push` skips the pre-push scan, and site campaign data
  trips the same rule (2026-11-29).** The reviewed carousel block of the
  Lo Vásquez guide went up with `git push origin main`, not through
  `prepare_erp_update.sh`, and nobody ran gitleaks first: Secret Scan turned
  red on `46205c8c4` for the three slide names in
  `scripts/website/campaigns/guia_lo_vasquez_carrusel_2026_11.block.json`.
  The allowlist of 2026-11-28 covers the files that end in `.before.json` or
  `.after.json` and names of one word on each side of the date; this file
  ends in `.block.json` and its names have several words. No credential was
  involved and no other workflow reads that check, but the red run stays in
  main's history and cannot be re-run green. Before any direct push, from
  the root: `gitleaks git --log-opts=origin/main..HEAD`. A new campaign file
  takes the allowlisted suffix and name shape instead of needing one more
  exception.

## 🔐 No Local App Secrets / OAuth Credential Rule

Flutter clients must never store, ship, or hardcode provider secrets or OAuth credentials.

This applies to all apps and platforms, including Windows, macOS, Android, iOS, and Web.

Do **not** put any of these in Dart code, app assets, local preferences, SQLite, local files, build defines, public config, or checked-in environment files:

- API keys intended to be private
- OAuth client secrets
- OAuth client IDs for provider authorization flows when the provider can be initiated server-side
- access tokens
- refresh tokens
- provider mailbox tokens
- third-party service credentials
- webhook secrets

Correct pattern:

1. Store provider credentials in Supabase Edge Function secrets using `scripts/supabase_cli.sh secrets set --project-ref xzdvtzdqjeyqxnkqprtf ...`.
2. Generate OAuth authorization URLs server-side when possible, using an Edge Function action such as `authorization_url`.
3. Exchange OAuth codes server-side in Edge Functions.
4. Store provider access/refresh tokens only in database-side vault tables such as `email_accounts`, protected from `anon` and `authenticated` direct access.
5. Route provider API calls through Edge Functions that refresh tokens server-side and proxy only the allowed provider endpoints.
6. Keep Flutter local storage limited to non-secret UI/cache state. Cached email bodies or metadata are allowed, but provider tokens and secrets are not.

If a package, SDK, or provider flow seems to require a local secret, stop and build a Supabase Edge Function wrapper instead. Rotating credentials must require only updating Supabase secrets and redeploying the relevant Edge Function, not rebuilding the app.

---

# 🚨 CRITICAL: MULTI-TENANT ARCHITECTURE

**THIS IS A MULTI-TENANT SaaS APPLICATION - EVERY TABLE MUST HAVE `tenant_id`**

## Core Principle
- **EVERY** piece of data belongs to ONE tenant
- **EVERY** table (except auth/system tables) MUST have `tenant_id uuid references tenants(id) on delete cascade not null`
- **EVERY** query MUST filter by `tenant_id`
- **EVERY** insert MUST include `tenant_id`
- **NO EXCEPTIONS** - this is for subscription-based SaaS offering

## When Creating ANY Table
```sql
create table table_name (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid references tenants(id) on delete cascade not null, -- ⚠️ MANDATORY
  -- other columns...
);

create index idx_table_name_tenant on table_name(tenant_id); -- ⚠️ MANDATORY
```

## When Creating Unique Constraints
```sql
unique(tenant_id, name)  -- ✅ Correct: per-tenant unique
unique(name)             -- ❌ Wrong: global unique = shared data
```

## Row Level Security (RLS)
- **EVERY** tenant-data table MUST have RLS enabled
- **EVERY** operation (SELECT, INSERT, UPDATE, DELETE) MUST filter by `tenant_id = user_tenant_id()`
- Use `public.user_tenant_id()` helper function to get current user's tenant

## Tables That DON'T Need tenant_id
- `auth.users` (Supabase auth system table)
- `tenants` (the tenant registry itself)
- Pure lookup/enum tables that are truly global (rare, verify first)

## Before Creating ANY Feature
1. ✅ Does the table have `tenant_id`? 
2. ✅ Does the index include `tenant_id`?
3. ✅ Are unique constraints scoped to `tenant_id`?
4. ✅ Does RLS filter by `tenant_id`?
5. ✅ Does the Flutter service filter by `tenant_id`?

**If ANY answer is NO → STOP and fix it first**

## Public Store / Anonymous Access (CRITICAL)
**FOR PUBLIC STOREFRONTS (subdomain-based, anonymous users):**

- **EVERY** query MUST use `PublicStoreTenantProvider` to get detected tenant_id
- **EVERY** product/category query MUST filter: `.eq('tenant_id', tenantId)`
- **EVERY** order INSERT MUST include `tenant_id` from detected tenant
- **NEVER** query database without tenant_id filter (even with RLS, app must filter)
- **ALWAYS** check `tenantProvider.tenantId != null` before queries

**Common mistakes:**
- ❌ Using `InventoryService` (authenticated) instead of `PublicInventoryService` (anonymous)
- ❌ Direct Supabase queries without `.eq('tenant_id', tenantId)`
- ❌ Creating orders without `tenant_id` in orderData
- ❌ Assuming RLS handles filtering (app layer MUST filter for performance/security)

**Correct pattern:**
```dart
// ✅ CORRECT: Get tenant from subdomain detection
final tenantProvider = context.read<PublicStoreTenantProvider>();
final tenantId = tenantProvider.tenantId;

if (tenantId == null) {
  // Show error or redirect
  return;
}

// ✅ CORRECT: Filter by tenant_id
final products = await Supabase.instance.client
    .from('products')
    .select()
    .eq('tenant_id', tenantId)  // ⚠️ MANDATORY
    .eq('is_active', true);

// ✅ CORRECT: Include tenant_id in INSERT
final orderData = {
  'tenant_id': tenantId,  // ⚠️ MANDATORY
  'customer_email': email,
  'total': total,
  // ... other fields
};
```

**Pages that need tenant detection:**
- ✅ `product_catalog_page.dart` - Filter products by tenant
- ✅ `public_home_page.dart` - Filter featured products by tenant
- ✅ `product_detail_page.dart` - Verify product belongs to tenant
- ✅ `checkout_page.dart` - Include tenant_id in order creation
- ✅ Any page that queries tenant-scoped data

---

# 🚨 TROUBLESHOOTING: MULTI-TENANT ISSUES

**When ANY feature breaks after multi-tenant migration, follow this checklist:**

## 1. Check Database Functions First
Most common issue: Functions creating records without `tenant_id`

```sql
-- ❌ WRONG: Missing tenant_id
insert into journal_entries (entry_number, total, ...) values (...);

-- ✅ CORRECT: Include tenant_id
declare
  v_tenant_id uuid;
begin
  v_tenant_id := p_invoice.tenant_id;  -- Get from input parameter
  insert into journal_entries (tenant_id, entry_number, total, ...) values (v_tenant_id, ...);
end;
```

**Common broken functions:**
- `create_sales_invoice_journal_entry()` → Must include `tenant_id` in all INSERTs
- `create_purchase_invoice_journal_entry()` → Must include `tenant_id` in all INSERTs
- `create_sales_payment_journal_entry()` → Must include `tenant_id` in all INSERTs
- `create_purchase_payment_journal_entry()` → Must include `tenant_id` in all INSERTs
- `create_invoice_from_mechanic_job()` → Must include `tenant_id` when creating invoice

**Fix pattern:**
1. Add `v_tenant_id uuid;` to function variables
2. Get tenant_id from parameter: `v_tenant_id := p_record.tenant_id;`
3. Add `tenant_id` column to ALL INSERT statements
4. Deploy one reviewed standalone migration and verify/stamp its exact version

## 2. Check RLS Policies
Symptoms: "new row violates row-level security policy" or empty results

```sql
-- ❌ WRONG: Missing 'to authenticated'
create policy "table_select" on table_name for select 
  using (tenant_id = public.user_tenant_id());

-- ✅ CORRECT: Include 'to authenticated'
create policy "table_select" on table_name 
  for select 
  to authenticated
  using (tenant_id = public.user_tenant_id());
```

**Fix ALL CRUD policies for each table:**
```sql
alter table table_name enable row level security;

drop policy if exists "table_select" on table_name;
drop policy if exists "table_insert" on table_name;
drop policy if exists "table_update" on table_name;
drop policy if exists "table_delete" on table_name;

create policy "table_select" on table_name for select to authenticated
  using (tenant_id = public.user_tenant_id());
  
create policy "table_insert" on table_name for insert to authenticated
  with check (tenant_id = public.user_tenant_id());
  
create policy "table_update" on table_name for update to authenticated
  using (tenant_id = public.user_tenant_id());
  
create policy "table_delete" on table_name for delete to authenticated
  using (tenant_id = public.user_tenant_id());
```

**Remove role-based restrictions during testing:**
- ❌ `(auth.jwt() -> 'user_metadata' ->> 'role') = 'manager'` → Blocks regular users
- ✅ Just use `tenant_id = public.user_tenant_id()` → All authenticated users in same tenant

## 3. Check Flutter Code
Symptoms: Insert fails, "tenant_id cannot be null"

```dart
// ❌ WRONG: Missing tenant_id
final paymentData = {
  'invoice_id': invoiceId,
  'amount': amount,
  'date': date.toIso8601String(),
};

// ✅ CORRECT: DatabaseService auto-injects tenant_id (as of Oct 28, 2025)
// Just use DatabaseService.insert() - it will auto-inject tenant_id
final data = {
  'invoice_id': invoiceId,
  'amount': amount,
  'date': date.toIso8601String(),
  // tenant_id is automatically added by DatabaseService
};
await databaseService.insert('payments', data);

// ✅ ALTERNATIVE: Use TenantService for manual injection
final tenantId = await TenantService().getTenantId();
final paymentData = {
  'tenant_id': tenantId,  // ⚠️ EXPLICIT
  'invoice_id': invoiceId,
  'amount': amount,
  'date': date.toIso8601String(),
};
```

**⚠️ CRITICAL: DatabaseService Auto-Injection (Oct 28, 2025)**
- `DatabaseService.insert()` now **automatically injects `tenant_id`**
- Works for authenticated users (gets tenant_id from user_profiles)
- Skips injection for system tables (tenants, user_profiles, etc.)
- Preserves existing tenant_id if already in payload
- **Import services (CSV/Excel) are now tenant-safe automatically**

**Una escritura por `id` también filtra el tenant (2026-10-29).** Un barrido
encontró 91 `.update(`/`.delete()` que filtraban sólo `.eq('id', …)` en 16
archivos (F29, asistencias, conversaciones, turnos, compras, páginas del
sitio…), más las ~70 llamadas que pasan por `DatabaseService.update`/`delete`.
El RLS los cubría a todos, así que no había fuga, pero la regla es
que el cliente nombre el tenant: se agregó `.eq('tenant_id', …)` con el tenant
que el código ya tenía (`TenantService`, cuyo caché no cuesta una petición; el
`tenantId` de la fila o del trabajo cargado; el lease del editor).
`DatabaseService.update`, `delete` y `deleteWhere` filtran solos por tenant
desde ese día, salvo las tablas de `_excludedTables`. No se usa
`DatabaseService.getTenantId()` para esto: lee `user_profiles` en cada llamada.
Antes de agregar el filtro se mira `information_schema.columns`: una tabla sin
`tenant_id` (`spreadsheet_cells`, que cuelga de su planilla) responde 400 y la
escritura deja de funcionar. `test/unit/tenant_scoped_queries_test.dart`
recorre `lib/` y falla con una escritura nueva por `id` sin tenant; una tabla
que no tiene la columna va a su lista con el motivo.

**La lectura por `id` también (2026-10-30).** Otras ~50 lecturas por `id` y
cuatro escrituras por otra llave llevan ahora el tenant que el código ya
tenía, y `DatabaseService.selectById` / `select(where: 'id…')` filtran solos.
Excepciones: `product_brands` y `expense_categories` tienen filas sin tenant
que todos leen (marcas globales, «Gastos Varios»), así que usan
`tenant_id = X or tenant_id is null`; y una sesión sin taller (cliente de la
tienda) lee sólo con RLS. Las tres lecturas que también sirven al chat del
cliente están en `_rlsOnlyReads` del mismo test, con el motivo. Trampa: un
builder de PostgREST es un `Future`, así que devolverlo desde una función
`async` ejecuta la consulta; se resuelve el tenant primero y el filtro se
aplica en una función síncrona.

## 4. Debugging Steps (In Order)

**Step 1: Check if query returns data**
```sql
-- Run through a synthetic authenticated app/REST session, not SQL Editor.
SELECT auth.uid() as my_user_id, public.user_tenant_id() as my_tenant_id;
SELECT * FROM table_name WHERE tenant_id = public.user_tenant_id();
```

**Step 2: Check RLS policies exist**
```sql
SELECT tablename, policyname, roles, cmd 
FROM pg_policies 
WHERE tablename = 'table_name';
```
Expected: 4 policies (SELECT, INSERT, UPDATE, DELETE) with `{authenticated}` role

**Step 3: Check function includes tenant_id**
```sql
-- Search for INSERT statements in function
SELECT routine_definition 
FROM information_schema.routines 
WHERE routine_name = 'function_name';
```
All INSERTs must include `tenant_id` column

**Step 4: Check Flutter includes tenant_id**
- Add debug print: `debugPrint('📦 Insert data: $data');`
- Verify `tenant_id` is in the printed map
- Check if `tenant_id` value is not null

## 5. Common Error Messages & Fixes

| Error | Cause | Fix |
|-------|-------|-----|
| `new row violates row-level security policy` | RLS blocking INSERT/UPDATE | Add `to authenticated` to policy, ensure `tenant_id` included in data |
| `Column tenant_id cannot be null` | Flutter not sending tenant_id | Fetch tenant_id from user_profiles, include in INSERT |
| `Query returned empty` | RLS filtering out data | Check user's tenant_id matches data's tenant_id |
| `Payment method not found` | Empty payment_methods table | Run `seed_payment_methods_for_tenant()` function |
| `Cannot delete` | Role restriction in policy | Remove role check, use only tenant_id check |
| Function returns NULL | Missing tenant_id in function | Add `v_tenant_id` variable, include in all INSERTs |

## 6. Quick Fix Checklist

When a feature is broken:
- [ ] Database function includes `tenant_id` in ALL INSERTs?
- [ ] RLS policies have `to authenticated`?
- [ ] RLS policies for ALL operations (SELECT, INSERT, UPDATE, DELETE)?
- [ ] Flutter code fetches and includes `tenant_id`?
- [ ] Deploy the smallest forward migration through the guarded wrapper?
- [ ] Restart Flutter app after schema deployment?
- [ ] Test with actual user (not service role in SQL Editor)?

## 7. Testing Multi-Tenant Isolation

**Always verify tenant isolation:**
```sql
-- Create test data for current tenant
INSERT INTO test_table (tenant_id, name) 
VALUES (public.user_tenant_id(), 'My Data');

-- Switch to different user (different tenant)
-- Verify you CANNOT see the other tenant's data
SELECT * FROM test_table;  -- Should only see your tenant's data
```

**Critical: SQL Editor runs as service role (bypasses RLS)**
- Testing in SQL Editor shows ALL tenants' data
- Always test from Flutter app as authenticated user
- Use `auth.uid()` and `public.user_tenant_id()` to verify user context

---

# 🚨 CRITICAL RULE: DATABASE SCHEMA FILES

The artifact and execution contract lives in
`docs/development/SUPABASE_WORKFLOW.md`; production safety and validation live
in `docs/runbooks/STAGING_SUPABASE.md`.

- **2026-08-17 authority correction:** `supabase/sql/core_schema.sql` is an
  incomplete historical and best-effort local reference. It is not canonical,
  not reproducible, not proof of presence/absence, and never a hosted input.
  This rule supersedes every older instruction in this file that calls it a
  source of truth, mandatory mirror, or first/only schema file.
- Every live schema change is owned by one unique, idempotent standalone forward
  migration under `supabase/migrations/`. Mirroring it in `core_schema.sql` is
  optional historical curation and never a deployment gate.
- Keep experiments and superseded SQL out of `supabase/migrations/`. Never edit
  an applied migration.
- Deploy only through `scripts/db/deploy_migration.sh` with executable read-back
  assertions. The command applies the smallest migration, verifies it, registers
  the exact version and reads the remote stamp back.
- Only `supabase_migrations.schema_migrations` in production answers whether a
  migration is `APPLIED`; use `scripts/db/migration_status.sh`. File comments,
  Git state, successful SQL exit and local receipts are not deployment status.
- Migration version prefixes are unique. Search before choosing a timestamp;
  never repair ambiguous history by guessing.

**⚠️ CRITICAL: NEVER CREATE UNNECESSARY COLUMNS OR FUNCTIONS!**

**BEFORE creating ANY database column/function/trigger, you MUST:**

1. 🔍 **SEARCH FIRST - Is there an existing column/function that does this?**
   - Don't create `stock_at_order` if `current_stock` already exists and can be used
   - Don't create `received_stock` if you can calculate it from existing data
   - Don't create new functions if existing ones can be extended

2. 🤔 **ASK: Can this be calculated/derived instead of stored?**
   - ❌ BAD: Adding `total_cost` column when you can calculate `quantity * price`
   - ❌ BAD: Adding `stock_difference` column when you can calculate `current - initial`
   - ✅ GOOD: Store only raw data, calculate derived values in code or views

3. 📊 **Check if a VIEW or Dart getter can do this instead:**
   - Use database VIEWs for complex joins/calculations (read-only)
   - Use Dart getters for simple calculations (no DB change needed)
   - Only create columns for data that MUST be persisted

4. 🔄 **Reuse existing patterns and columns:**
   - If table has `created_at`, DON'T add `creation_date`
   - If table has `updated_at`, DON'T add `last_modified`
   - If table has `status`, DON'T add `is_active` (use status values)

5. 🚫 **NEVER add columns "just in case" or "for future use"**
   - Only add what's STRICTLY NECESSARY for the current feature
   - You can always add columns later with ALTER TABLE if truly needed

**⚠️ CRITICAL: ALTER TABLE FOR EXISTING COLUMNS!**

**When adding a new column to an existing table:**

```sql
-- ✅ CORRECT: Add the column to CREATE TABLE definition
create table if not exists my_table (
  id uuid primary key,
  tenant_id uuid not null,
  new_column text,  -- Added here
  created_at timestamp with time zone default now()
);

-- ✅ CORRECT: ALSO add ALTER TABLE for existing tables
alter table my_table add column if not exists new_column text;
```

**WHY?**
- `CREATE TABLE IF NOT EXISTS` won't modify existing tables
- You MUST use `ALTER TABLE ADD COLUMN IF NOT EXISTS` to update live tables
- Otherwise deployed schema won't actually add the column!

**⚠️ AVOID DUPLICATES!**

**BEFORE creating ANY database object, you MUST:**
1. 🔍 **INSPECT THE LIVE CATALOG READ-ONLY FIRST** when production behavior is
   relevant, then search current standalone migrations and application callers.
2. 🔍 Use `core_schema.sql` only as secondary historical search context; absence
   there proves nothing.
3. ❌ **NEVER assume a function/trigger doesn't exist** - verify the target
   catalog before creating or replacing it.
4. 🔄 **UPDATE existing functions** rather than creating new ones with different names
5. 📝 **BE EXPLICIT:** Name the standalone migration and the live definition or
   catalog evidence it changes.
6. ⚠️ **Example of what NOT to do:**
   - ❌ Creating `handle_purchase_invoice_change()` when `handle_sales_invoice_change()` pattern already exists
   - ❌ Creating `create_purchase_journal_entry()` when similar function already exists
   - ❌ Creating new triggers without checking for existing trigger patterns
   - ❌ Creating `stock_at_order` when existing columns can track this
7. ✅ **Example of what TO do:**
   - ✅ Find existing `handle_sales_invoice_change()` function
   - ✅ Check how it works and what pattern it uses
   - ✅ Create `handle_purchase_invoice_change()` following the SAME pattern
   - ✅ Reuse existing helper functions like `ensure_account()`, `consume_inventory()`, etc.
   - ✅ Tell user which versioned migration changes
     `handle_purchase_invoice_change()` and how the live read-back proves it.

**Common mistakes to AVOID:**
- ❌ Creating duplicate functions with slightly different names
- ❌ Creating new helper functions when similar ones exist
- ❌ Not checking existing trigger patterns before creating new ones
- ❌ Assuming tables/columns don't exist without checking
- ❌ Creating inconsistent naming (one module uses `handle_*_change`, another uses `process_*_update`)
- ❌ **Adding columns without ALTER TABLE statements for existing tables**
- ❌ **Creating columns that could be calculated/derived instead**
- ❌ **Adding "nice to have" columns instead of only "must have"**

**Before making any database changes:**
1. 🔍 **ALWAYS inspect the target catalog and migration history read-only first**
2. 🔍 **SEARCH callers and standalone migrations for similar objects/purposes**
3. 📖 Use `core_schema.sql` only as non-authoritative historical context
4. 🤔 **Ask: "Does something similar already exist?"**
5. 🤔 **Ask: "Can this be calculated instead of stored?"**
6. 🤔 **Ask: "Is this column STRICTLY NECESSARY?"**
7. ✏️ Author one unique idempotent migration in `supabase/migrations/`
8. ✏️ **Add ALTER TABLE if modifying existing table structure**
9. 💾 Deploy with `scripts/db/deploy_migration.sh` and executable live read-back
10. 📝 **BE EXPLICIT:** Report the migration version and remote `APPLIED` stamp

**The standalone migration is the only deployable schema artifact.**

---

# � CRITICAL: INVENTORY COLUMNS PATTERN (inventory_qty vs stock_quantity)

**⚠️ PRODUCTS TABLE HAS TWO INVENTORY COLUMNS - BOTH MUST BE UPDATED TOGETHER!**

## The Two Columns

```sql
-- products table
inventory_qty integer not null default 0,    -- Original column (Oct 2024)
stock_quantity integer not null default 0,   -- Added Oct 13, 2025 for stock monitoring
```

## Historical Context

**Timeline:**
1. **Original:** `inventory_qty` created with products table (used everywhere)
2. **Oct 13, 2025:** Added `stock_quantity` as "alias" + `min_stock_level` + `max_stock_level` for stock monitoring features
3. **Nov 1, 2025:** Smart purchase list created, uses both columns

**Why Both Exist:**
- `inventory_qty` = Legacy column, used by older modules (sales, purchases, POS, accounting)
- `stock_quantity` = Added for stock level monitoring (min/max thresholds, smart purchase list, auto-reorder)
- Both columns store the SAME value and MUST be kept in sync

## MANDATORY Pattern: Update BOTH Columns

**❌ WRONG - Only updating one column:**
```sql
update products set inventory_qty = inventory_qty - 5 where id = product_id;
```

**✅ CORRECT - Always update BOTH:**
```sql
update products 
   set inventory_qty = inventory_qty - 5,
       stock_quantity = stock_quantity - 5
 where id = product_id;
```

**✅ CORRECT - With safety checks:**
```sql
update products 
   set inventory_qty = greatest(inventory_qty - 5, 0),
       stock_quantity = greatest(stock_quantity - 5, 0)
 where id = product_id;
```

## Where This Pattern is REQUIRED

**Database Functions (ALL must update both):**
- ✅ `consume_sales_invoice_inventory()` - Reduces stock on sales
- ✅ `consume_purchase_invoice_inventory()` - Increases stock on purchases
- ✅ `handle_sales_invoice_change()` - Trigger logic
- ✅ `handle_purchase_invoice_change()` - Trigger logic
- ✅ `restore_inventory()` - Reverses stock deductions
- ✅ ANY function that modifies product inventory

**Flutter/Dart Code:**
```dart
// ✅ CORRECT: inventory_models.dart Product.toJson()
Map<String, dynamic> toJson() {
  return {
    'inventory_qty': inventoryQty,
    'stock_quantity': inventoryQty,  // ← Both get same value!
    // ... other fields
  };
}

// ✅ CORRECT: When reading, prefer stock_quantity (more recent)
final currentStock = product['stock_quantity'] as int? ?? 
                     product['inventory_qty'] as int? ?? 0;
```

## Auto-Sync Trigger

There's a trigger that auto-syncs when one is updated:

```sql
-- In auto_add_low_stock_to_purchase_list() function
if NEW.stock_quantity != NEW.inventory_qty then
  NEW.stock_quantity := NEW.inventory_qty;  -- Keep them in sync
end if;
```

## Rules for New Code

**When creating/modifying ANY inventory-related code:**

1. ✅ **Database Functions:** Update BOTH columns in every UPDATE statement
2. ✅ **Flutter Models:** Write to both columns in `toJson()`
3. ✅ **Flutter Services:** When reading, use `stock_quantity` (or fallback to `inventory_qty`)
4. ✅ **Views/Reports:** Prefer `stock_quantity` for consistency
5. ✅ **Comments:** Always add comment: `-- Update BOTH inventory_qty (legacy) AND stock_quantity (current)`

**⚠️ DO NOT:**
- ❌ Remove either column (would break hundreds of references)
- ❌ Update only one column (causes data inconsistency)
- ❌ Create new inventory column (we already have redundancy)
- ❌ Assume they auto-sync everywhere (manual sync required in most places)

## Testing Checklist

When making inventory changes, verify:
- [ ] Both columns updated in database functions
- [ ] Both columns updated in UPDATE statements
- [ ] Both columns written in Dart `toJson()`
- [ ] Stock value is same in both columns after operation
- [ ] Smart purchase list still triggers correctly
- [ ] POS transactions still work
- [ ] Sales/purchase invoices still update stock

## Common Mistakes

```sql
-- ❌ WRONG: Missing stock_quantity
update products set inventory_qty = 100 where id = product_id;

-- ❌ WRONG: Only in INSERT (both needed for consistency)
insert into products (name, inventory_qty) values ('Product', 50);

-- ✅ CORRECT: Both columns
update products 
   set inventory_qty = 100,
       stock_quantity = 100
 where id = product_id;

-- ✅ CORRECT: Both in INSERT
insert into products (name, inventory_qty, stock_quantity) 
values ('Product', 50, 50);
```

## Why We Keep Both Columns

**Benefits of redundancy:**
1. ✅ Backward compatibility with existing code
2. ✅ Safety net - if one gets corrupted, other is backup
3. ✅ Different semantic meaning (legacy vs monitoring)
4. ✅ Minimal storage cost, significant stability benefit
5. ✅ Consolidation would require touching 100+ locations (high risk, low reward)

**This pattern is PRODUCTION-TESTED and MUST be maintained going forward.**

---

# 🧰 CRITICAL: WORKSHOP CONSUMABLES ARE NON-STOCK PRODUCTS

Products with `purchase_treatment = 'workshop_consumable'` / `PurchaseTreatment.workshopConsumable` are **not normal inventory items with a different label**.

They represent materials bought for quick internal workshop use, where the purchase is recognized as an expense/direct cost instead of being capitalized as sellable stock.

## Canonical Behavior

- `product_type` remains `product`, but `purchase_treatment` is `workshop_consumable`.
- `track_stock` must be `false`.
- `inventory_qty` and `stock_quantity` must be treated as non-operational and normally persisted as `0` when saving/converting to workshop consumable.
- `min_stock_level`, `max_stock_level`, low-stock status, reorder logic, and stock valuation do not apply.
- A workshop consumable must not create stock movements, stock adjustments, inventory asset value, or smart purchase-list replenishment just because it appears in a product table.
- Converting an existing stocked product to workshop consumable must use the established inventory-conversion flow so any existing stock/value is discharged auditably before `track_stock` becomes false.

## UI Rules Across Modules

Any module that displays or edits product stock must gate stock UI by the effective stock behavior, not by `product_type` alone.

If the product currently is, or the row is being changed to, `PurchaseTreatment.workshopConsumable`:

- Hide or disable **Stock actual**, stock objective, stock result, stock minimum/maximum, warehouse stock, and stock adjustment controls.
- Do not show normal stock badges such as "En stock", "Agotado", "Stock bajo", "Reponer", or reorder prompts.
- Show a clear neutral label such as `Consumible taller` / `No maneja stock` instead of `0 stock` when the user needs context.
- In tables with configurable columns or custom templates, stock fields must become unavailable/disabled for those rows when treatment is `Consumible taller`; do not let the user edit purchase treatment to consumable and stock in the same row as if both changes were compatible.
- Bulk/custom edit tables must recompute this per row from the **effective** value, including unsaved row edits. If a row currently is, or is changed to, `Consumible taller`, replace stock inputs with a non-editable `No maneja stock` state, clear/ignore pending stock edits for that row, and do not create stock adjustments on apply.
- If a list needs a quantity-like hint for consumables, it must be explicitly labeled as usage/cost context, never as inventory availability.

This applies to:

- Product form and product detail.
- Product list columns, filters, badges, search results, and cards.
- Bulk edit / custom template editors.
- Imports, exports, and mass creation.
- POS, sales invoices, workshop job item pickers, and any product selector.
- Purchase invoices, expense/cost flows, supplier ordering, and smart purchase lists.
- Inventory reports, valuation reports, stock movement ledgers, and dashboards.
- Website/Merchant publishing surfaces if they expose availability text.

## Accounting / Flow Rules

- Purchase invoice lines for workshop consumables should post to the configured expense/direct-cost account, not to inventory asset.
- Sales/POS/workshop usage must not decrement stock for workshop consumables.
- Reports must exclude workshop consumables from inventory valuation and stock availability totals.
- Smart purchase/reorder features must not treat workshop consumables as low-stock products unless a separate, explicitly designed non-stock replenishment workflow exists.

## Developer Checklist

When touching product stock behavior, ask:

1. Does this code check `tracksInventory` / `purchaseTreatment` before showing or editing stock?
2. Does this workflow accidentally treat `workshop_consumable` as `inventory` because `product_type == product`?
3. Does this UI show `0 stock` where it should show `No maneja stock`?
4. Does this update create stock movements or inventory value for a non-stock consumable?
5. If purchase treatment changes in-row, do dependent stock controls update immediately?

If the answer is unclear, inspect `PurchaseTreatment`, `tracksInventory`, and existing conversion helpers before adding behavior.

---

# 🔗 CRITICAL: PRODUCTS DENORMALIZATION PATTERN (supplier_id + supplier_name, brand_id + brand)

**⚠️ PRODUCTS TABLE HAS DENORMALIZED FK + TEXT PAIRS — BOTH MUST BE UPDATED TOGETHER!**

## The Dual Columns

```sql
-- products table - Supplier
supplier_id uuid references suppliers(id),   -- FK to suppliers table (used by form dropdown)
supplier_name text,                           -- Denormalized text copy (used for display, search, imports)

-- products table - Brand
brand_id uuid references brands(id),          -- FK to brands table (used by form dropdown)
brand text,                                   -- Denormalized text copy (used for display, search, imports)

-- products table - Category (same pattern)
category_id uuid references categories(id),   -- FK
category_name text,                            -- Denormalized text copy
```

## Why Both Exist

This is a **deliberate denormalization** for performance and convenience:
- **`supplier_id` / `brand_id`** = Proper FK for relational integrity, powers form dropdowns, purchase orders, reporting
- **`supplier_name` / `brand`** = Avoids JOINs on product list queries, simplifies imports/exports, survives if FK record is deleted

## MANDATORY Pattern: Update BOTH Columns

**❌ WRONG — Only updating the text field:**
```python
# This will NOT show in the product form dropdown!
supabase.table('products').update({'supplier_name': 'MKR'}).eq('id', product_id)
```

**❌ WRONG — Only updating the FK:**
```python
# The text field stays stale/empty, search won't work!
supabase.table('products').update({'supplier_id': supplier_uuid}).eq('id', product_id)
```

**✅ CORRECT — Always update BOTH:**
```python
supabase.table('products').update({
    'supplier_id': supplier_uuid,    # FK → powers the dropdown
    'supplier_name': 'MKR'           # Text → powers display & search
}).eq('id', product_id)
```

## Where This Pattern is REQUIRED

- ✅ Product form save (`product_form_page.dart`) — sets both `supplierId` + `supplierName`
- ✅ CSV/Excel imports (`product_import_service.dart`) — must set both
- ✅ Any migration/sync script — must set both
- ✅ Smart purchase list — reads `supplier_name` for display

## Important: Suppliers Table

The `suppliers` table stores the master list of suppliers (with full details: name, RUT, email, bank info, etc.). The product form loads this table to populate the "Proveedor" dropdown. If a supplier doesn't exist in that table, it **won't appear in the dropdown** even if `supplier_name` is set on the product.

**When adding a new supplier via script:**
1. First create the supplier in the `suppliers` table (with `tenant_id`)
2. Then set BOTH `supplier_id` AND `supplier_name` on products

## Common Mistakes

```python
# ❌ WRONG: Only set supplier_name (dropdown won't show it)
update products set supplier_name = 'New Vendor' where sku = 'ABC';

# ❌ WRONG: Set supplier_id without matching supplier_name
update products set supplier_id = 'uuid-here' where sku = 'ABC';

# ✅ CORRECT: Set both together
update products 
   set supplier_id = 'uuid-here',
       supplier_name = 'New Vendor'
 where sku = 'ABC';
```

**This pattern is PRODUCTION-TESTED and MUST be maintained going forward.**

---

# 🔧 COPILOT WORKFLOW CHECKLIST

## 🧯 Recovery / Selective HEAD Restore Protocol

When the workspace appears broadly corrupted and the user trusts the last commit, do **not** keep patching random symptoms indefinitely.

Use a protected restore workflow:

1. Verify what is dirty with `git status --short` and `git diff --name-only`.
2. Identify the intentional uncommitted work that must survive. For website/public-store work, preserve at minimum:
  - `.agent/workflows`
  - `.firebase` / `firebase.json`
  - `lib/modules/website`
  - `lib/public_store`
  - `lib/shared/routes/app_router.dart` when website routing changed
  - `scripts`
  - `supabase/functions/mercadopago-create-preference`
  - `web`
3. Stash or patch that intentional set before restoring anything else. Prefer a path-scoped stash, for example:
  `git stash push -u -m "preserve website enhancements before HEAD restore" -- .agent/workflows .firebase firebase.json lib/modules/website lib/public_store lib/shared/routes/app_router.dart scripts supabase/functions/mercadopago-create-preference web`
4. Restore tracked files back to the trusted commit with `git restore .` only after the protected work is safely stashed or patched.
5. Quarantine untracked source-path leftovers outside the repo instead of committing or deleting them blindly. Move files from paths like `lib/`, `packages/`, `test/`, `tool/`, `scripts/`, `web/`, and `supabase/functions/` into a timestamped backup folder outside the workspace when they are not part of the intended change.
6. Pop/apply the protected stash, resolve conflicts if any, then rerun analyzer/tests.
7. Commit only the intentional change set. Do not commit `.copilot-backups`, `.agent/tmp`, `.tmp`, generated diagnostic probes, screenshots, or recovery artifacts.

Important terminal gotcha: in zsh, do not use a shell variable named `path`; it can shadow the command lookup path and make commands like `git`, `mkdir`, or `dirname` appear missing. Use names such as `file_path` instead.

`status` is read-only in zsh, and so are `pipestatus`, `ERRNO` and `?`, so you cannot assign to them (2026-11-08). The agent's inline Bash runs in zsh even when the loop is written in bash style. An assignment such as `status="${s%%|*}"` stops the command with `read-only variable: status`. On 2026-11-08 a background watcher died that way on its first pass and had to be relaunched. Write any loop longer than a couple of lines as `bash <<'EOF' … EOF`, or use names such as `estado`.

zsh does not word-split an unquoted variable (2026-09-29): `flutter test $files` with a newline-separated list passes ONE argument and reports a misleading load failure on the last file (`+0 -1`, `[E]`), which looks like a broken test. It cost one test round. Pass file lists from Python (`subprocess.run([... , *files])`) or expand explicitly with `${=files}`.

This protocol is the preferred way to get back to a trusted app baseline while preserving known-good website work.

**For ANY database-related task:**

1. ✅ **READ THE LIVE TARGET CATALOG AND MIGRATION HISTORY** through the guarded
   read-only path when current hosted behavior matters
2. ✅ **SEARCH** standalone migrations, callers and tests for existing
   tables/functions/triggers with similar names or purposes; use
   `core_schema.sql` only as incomplete historical context
3. ✅ **ASK YOURSELF: "Can I solve this WITHOUT adding new columns?"**
   - Can I use existing columns?
   - Can I calculate this in Dart instead of storing it?
   - Can I use a database VIEW instead of a new column?
4. ✅ **CHECK** if similar patterns already exist (e.g., `handle_sales_invoice_change` → use same pattern for purchases)
5. ✅ **REUSE** existing helper functions (`ensure_account`, `consume_inventory`, etc.)
6. ✅ **UPDATE** existing code or add new code following EXISTING patterns
7. ✅ **NEVER** create duplicate functions/triggers with different names
8. ✅ **NEVER** create columns that are "nice to have" - only STRICTLY NECESSARY ones
9. ✅ **VERIFY** column names against the guarded live catalog
10. ✅ **IF YOU ADD A COLUMN:** Also add `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` statement
11. ✅ **IF MODIFYING INVENTORY:** Update BOTH `inventory_qty` AND `stock_quantity` columns (see inventory columns section above)
12. ✅ **INFORM** the user which standalone migration version owns the change
13. ✅ **DEPLOY IT:** If the requested change requires SQL to become live and
    the repository has the target credentials, execute the smallest reviewed
    migration/query yourself. Do not hand routine deployment back to the user.
14. ✅ **VERIFY AND STAMP IT:** use `scripts/db/deploy_migration.sh` so executable
    live read-back completes before the exact production version is registered.
    Confirm it with `scripts/db/migration_status.sh`.

## Supabase Command Ownership

Use `docs/development/SUPABASE_WORKFLOW.md` for commands and
`docs/runbooks/STAGING_SUPABASE.md` for authorization/safety. Agents run routine
guarded inspection, tests, authorized deployment, registration, read-back, and
health checks themselves. Hand off only for a human-only blocker named in the
policy.

## 🚨 Production Incident Inspection Protocol (Inventory / Accounting / Triggers)

**When investigating a serious production data issue, INSPECT FIRST and FIX SECOND.**

### Default investigation order
1. ✅ Start with **read-only SQL** only. Do not propose repair SQL or deploy fixes until the evidence is clear.
2. ✅ Query the **symptom table first**:
  - `stock_adjustments` for unexpected manual/import adjustments
  - `stock_movements` or `stock_movements_view` for movement chronology
  - `sales_invoices` / `purchase_invoices` for status transitions and timestamps
  - `journal_entries` / `journal_lines` for accounting side effects
3. ✅ Always filter by `tenant_id` and narrow by recent timestamps, product IDs, invoice IDs, or references.
4. ✅ Correlate evidence in sequence:
  - suspicious row
  - related product / invoice / payment
  - timestamps (`transaction_date`, `created_at`, `updated_at`)
  - live trigger/function definition plus its owning standalone migration
5. ✅ Only after the inspection proves the root cause should you prepare:
  - the code/schema fix
  - audit SQL for historical damage
  - repair SQL if truly needed

### Interactive SQL fallback with the user

- The default is agent-owned execution through the guarded repository wrapper.
- If provider credentials/tooling are genuinely unavailable, or the user
  explicitly chooses the SQL Editor, give one read-only query at a time and
  interpret each result before the next.
- SQL Editor is privileged and cannot prove authenticated-user RLS behavior.
- Do not jump to `UPDATE`, `DELETE`, or migration SQL during inspection.

### Query design rules for incident inspection
- ✅ Keep inspection queries **read-only**: `select`, `with`, aggregates, joins, ordering, comparisons.
- ✅ Show the fields needed for correlation: IDs, tenant_id, product_id, reference, reason, quantity, stock_before, stock_after, status, created_at, updated_at.
- ✅ Order results by the same chronology the UI is supposed to show.
- ✅ When debugging ordering bugs, compare both business dates and technical timestamps.
- ✅ When debugging inventory bugs, inspect both:
  - movement ledger rows (`stock_movements` / view)
  - adjustment audit rows (`stock_adjustments`)
- ✅ When debugging invoice-trigger issues, verify whether the change was:
  - non-posted → posted
  - posted → non-posted
  - posted → posted
- ✅ For posted → posted edits, compare the inventory-bearing item signature, not the whole JSON payload:
  - product/quantity/treatment changes must replace the posted stock snapshot exactly once
  - price, tax, cost, notes, and line-order-only changes must create no stock movement
- ✅ Every automatic restore/reapply helper must set `app.skip_stock_adjustment_trigger` while updating products; document-driven activity must never surface as `Ajuste Manual`.
- ✅ New inventory/accounting writers must join the shared trace kernel: one `inventory_accounting_operations` root, ordered append-only checkpoints, and the same operation/document UUID on stock movements, adjustments, and journals.
- ✅ Persist `stock_before` and `stock_after` when the movement is written. New code must not reconstruct authoritative balances backward from current stock.
- ✅ Supported product-form and mass-edit stock changes must call `apply_inventory_stock_adjustment()`; normal product metadata saves must not write either stock column directly.
- ✅ Preserve distinct source channels such as `pos`, `quick_sale`, `product_form`, and `mass_edit_panel` even when they delegate to the same posting owner.
- ✅ Payment create/edit/delete is accounting-only: it may update paid amount, balance, invoice status, linked-job `is_paid`, and the payment journal, but it must create zero stock movements.
- ✅ CLP invoice/payment amounts are whole pesos. A partial payment must never remain `paid`; reducing or deleting the final payment must return a non-received invoice to `confirmed`.
- ✅ A purchase invoice with `received_date` keeps status `received` through partial/full payment and undo. Payment recalculation must not reverse/reapply received inventory.
- ✅ Multi-bike jobs currently have one shared invoice/payment balance. `job_bike_id` attributes invoice lines and per-bike totals; it does not allocate payments to individual bicycles.
- ✅ Workshop ERP ownership is explicit: `mechanic_jobs` is operational/reservation state; the linked `sales_invoices` document exclusively owns on-hand stock, revenue, COGS, receivable, and payment posting.
- ✅ An unmet workshop part is a versioned `supply_needs` record with exact job/bike provenance. Never infer this behavior from a mutable status name, store the unmet need as a billable `mechanic_job_items` row, or hide product identity in an expense note.
- ✅ Common available-to-promise comes from `inventory_available_quantity_v1`, which protects both online reservations and active workshop commitments. A workshop commitment changes ATP only; the linked sales invoice remains the sole physical stock and accounting consumer.
- ✅ Intelligent purchasing is stock-first. External comparison requires an actual shortage or an explicit recorded rejection of assignable internal stock; historical supplier purchases never prove current availability.
- ✅ Local/emergency merchandise is still a canonical purchase document, never a generic expense. Its document behavior comes from `purchase_source_document_kinds`, a seeded line preserves immutable tenant-scoped `purchase_invoice_lines.source_need_id`, and locality requires an explicit effective supplier tag rather than inference from legacy type, name, or receipt kind. Confirmation, payment, receiving, stock, accounting, and need-state transitions remain separate owners.
- ✅ Measurements and compatibility filters for purchasing come from canonical `product_spec_values`. A product name may not satisfy a range or inequality; zero structured coverage must remain an explicit data gap instead of a guessed match.
- ✅ Never call or re-expose the legacy job stock/journal writer functions to clients or service APIs. New job-owned movement/journal attempts must surface through the workshop ownership control and must be eliminated before enforce mode is activated.
- ✅ Existing workshop invoice variances are `legacy_unresolved`; shadow controls and new migrations must never backfill, recalculate, or "repair" them implicitly.
- ✅ Public checkout must use `create_public_online_order()` with a stable `checkout_idempotency_key`; never restore the client direct-insert fallback.
- ✅ MercadoPago preferences and payment application must use server-side order totals/items. Provider events go through `apply_mercadopago_payment_event()` with exact CLP/currency validation and append-only evidence.

### Testing mindset after inspection
- ✅ First prove the bug with real rows.
- ✅ Then verify the live trigger/function definition and owning migration.
- ✅ Then test the exact workflow transition that caused the issue.
- ✅ Prefer minimal reproduction steps over broad regression testing at first.
- ✅ For status-driven inventory logic, test transitions explicitly instead of only testing create/update generically.

### Red flags that require inspection before any fix
- Unexpected `Ajuste Manual` rows with no true manual action
- Stock increasing after editing a confirmed sales invoice
- Visible movement order not matching displayed dates
- Journal entries appearing duplicated, missing, or out of period
- Trigger-driven side effects on normal edits

**⚠️ CRITICAL: Before creating ANY column:**
- 🔍 Search for existing columns that could serve the same purpose
- 🤔 Ask: "Can I calculate this value instead of storing it?"
- 🤔 Ask: "Will this column DEFINITELY be used, or is it speculative?"
- 🤔 Ask: "Can a Dart getter or database VIEW solve this instead?"
- ❌ If answer is "maybe" or "just in case" → DON'T CREATE IT
- ✅ Only create if it's ABSOLUTELY ESSENTIAL for the feature to work

**⚠️ CRITICAL: Before creating ANY function/trigger:**
- 🔍 Search the live catalog for the exact signature, then the migration chain
  and callers; `core_schema.sql` is only optional historical context
- 🔍 Search for similar patterns (e.g., if creating purchase trigger, look for sales trigger)
- 🔍 Check what helper functions exist (ensure_account, consume_inventory, etc.)
- ❌ NEVER create `create_purchase_invoice_journal_entry` if `create_sales_invoice_journal_entry` already exists - study the existing one first!
- 📝 **BE EXPLICIT:** Name the owning migration version and verified live
  function signature

**For ANY Flutter code changes:**

1. ✅ Check if database schema needs updating first
2. ✅ Verify table/column names against generated types and the guarded live
   catalog; do not trust `core_schema.sql` or a schema-only clone
3. ✅ Adapt Flutter code to match database schema (not vice versa)
4. ✅ Use column names proved by the live catalog/current generated contract
   - A client parser for a view must use the exact live projection key. Its
     regression fixture must copy that key (or be generated from the same
     contract); a client-only alias is not compatibility, because it can keep a
     broken production parser green.
5. ✅ **CHECK EXISTING CODE** for tenant_id handling patterns
6. ✅ **VERIFY** all queries include `.eq('tenant_id', tenantId)` or use services that filter
7. ✅ **VERIFY** all inserts include `'tenant_id': tenantId` in data maps
8. ✅ Test compilation before marking complete

**When modifying existing pages/services:**
- 🔍 **SEARCH** for similar queries in the file - do they filter by tenant_id?
- 🔍 **GREP** for `from('table_name')` to find all database queries
- 🔍 **CHECK** if page uses authenticated or anonymous access pattern
- ⚠️ **NEVER** remove existing `.eq('tenant_id', ...)` filters
- ⚠️ **NEVER** assume query is safe without tenant_id filter

**For ANY new feature:**

1. ✅ **Database schema first (in one standalone forward migration)**
   - ⚠️ **MUST have `tenant_id` column** (except auth/system tables)
   - ⚠️ **MUST have index on `tenant_id`**
   - ⚠️ **MUST have RLS policies filtering by `tenant_id`**
   - ⚠️ **ASK: Can I build this WITHOUT adding new columns?**
   - ⚠️ **ONLY add columns that are STRICTLY NECESSARY**
   - ⚠️ **IF adding columns: MUST add ALTER TABLE statement**
   - Check what tables/functions/triggers already exist
   - Follow existing patterns and naming conventions
   - Reuse existing helper functions
2. ✅ Backend triggers/functions (in that standalone migration)
   - ⚠️ **MUST filter by `tenant_id` in WHERE clauses**
   - Search for similar triggers/functions first
   - Use same pattern as existing code
3. ✅ Flutter models and services
   - ⚠️ **MUST include `tenant_id` in queries**
   - ⚠️ **MUST get `tenant_id` from auth context**
   - ⚠️ **Import services MUST use `DatabaseService` (auto-injects tenant_id)**
4. ✅ UI implementation
5. ✅ Navigation integration (add to main menu)

**REMEMBER:**
- 🚫 No undocumented/ad hoc SQL-only fixes. Versioned idempotent migration files
  are required for deployable database changes. `core_schema.sql` mirroring is
  optional historical curation and never proof or a deploy gate.
- 🚫 No duplicate functions/triggers (search first!)
- 🚫 No markdown guides for simple tasks
- 🚫 No assumptions about schema - always check first
- 🚫 No creating new patterns when existing patterns work
- 🚫 **NO COLUMNS UNLESS STRICTLY NECESSARY** (can't be calculated, can't use existing)
- 🚫 **NO TABLES WITHOUT `tenant_id`** (except auth/system)
- 🚫 **NO GLOBAL UNIQUE CONSTRAINTS** (must be per-tenant)
- 🚫 **NO QUERIES WITHOUT `tenant_id` FILTER** (authenticated OR anonymous)
- 🚫 **NO ORDER/INSERT WITHOUT `tenant_id`** (public store guest checkout)
- 🚫 **NO DIRECT SUPABASE QUERIES IN PUBLIC STORE** (use PublicInventoryService or filter by tenant_id)
- 🚫 **NO DIRECT SUPABASE CLIENT IN IMPORT SERVICES** (use DatabaseService for auto-injection)
- 🚫 **NO ADDING COLUMNS WITHOUT ALTER TABLE STATEMENTS**
- ✅ Always search for existing similar code
- ✅ Always follow existing naming conventions
- ✅ Always reuse existing helper functions
- ✅ Always verify changes compile before finishing
- ✅ **ASK: "Can I calculate this instead of storing it?"**
- ✅ **ALWAYS add `tenant_id` to new tables**
- ✅ **ALWAYS create RLS policies for tenant isolation**
- ✅ **ALWAYS test with multiple tenants to verify isolation**
- ✅ **ALWAYS use PublicStoreTenantProvider for public store pages**
- ✅ **ALWAYS check tenant_id != null before database operations**
- ✅ **ALWAYS use DatabaseService for import services** (CSV/Excel imports)
- ✅ **ALWAYS add ALTER TABLE when adding columns to existing tables**
- ✅ **ALWAYS update BOTH inventory_qty AND stock_quantity when modifying product stock** (see inventory columns pattern)
- ✅ **ALWAYS keep the smallest deployable migration/query represented in the
  repo, execute it when the target is authorized, and verify the live result**

---

# 📤 DATABASE DEPLOYMENT ARTIFACT AND EXECUTION WORKFLOW

The executable deployment sequence is centralized in
`docs/development/SUPABASE_WORKFLOW.md`; its authorization and validation gates
are in `docs/runbooks/STAGING_SUPABASE.md`.

The invariant is one smallest unique/idempotent standalone migration, guarded
agent-owned execution when authorized, executable live read-back, and the exact
remote migration-history stamp. `core_schema.sql` is optional historical
context and never participates in deployment. A copy/paste snippet is review
evidence, not a deployment path.

---

# 🚨🚨🚨 WEB DEPLOYMENT: SPLIT BUILD (CRITICAL - READ CAREFULLY!) 🚨🚨🚨

**⚠️⚠️⚠️ THE PUBLIC STORE AND ERP USE DIFFERENT ENTRY POINTS! ⚠️⚠️⚠️**

**IF YOU BUILD THE STORE WRONG, IT WILL PULL THE ERP BUNDLE AND CREATE A LARGE REGRESSION.**

## The Two Builds (MEMORIZE THIS!)

| Target | Entry Point | Bundle Size | Firebase URL |
|--------|-------------|-------------|--------------|
| **PUBLIC STORE** | `lib/main_store.dart` | **~5.5 MB raw / ~1.56 MB gzip** ✅ | `vinabike-store.web.app` |
| **ERP ADMIN** | `lib/main.dart` | ~9.2 MB | `project-vinabike.web.app` |

## ✅ CORRECT Build Commands

```bash
# ⚠️ STORE: MUST use -t lib/main_store.dart!!!
flutter build web --release -t lib/main_store.dart -o build/web_store

# ERP: Uses default main.dart, without Flutter's offline worker (2026-10-07)
flutter build web --release --pwa-strategy=none -o build/web_erp
cp scripts/erp_web/flutter_service_worker.js build/web_erp/flutter_service_worker.js
```

## ❌ WRONG Build Commands (WILL BREAK THE STORE!)

```bash
# ❌ WRONG - This uses main.dart = 9MB bundle on store!
flutter build web --release
cp -R build/web/ build/web_store/

# ❌ WRONG - Missing the entry point flag!
flutter build web --release -o build/web_store

# ❌ WRONG - --web-renderer flag doesn't exist anymore
flutter build web --release --web-renderer html -t lib/main_store.dart
```

## Verification (DO THIS EVERY TIME!)

After building the store, ALWAYS verify the bundle size:
```bash
ls -lh build/web_store/main.dart.js
# ✅ CORRECT: within scripts/check_storefront_bundle_budget.sh
# ❌ WRONG:  ~9.2MB (you used wrong entry point!)
```

## Firebase Hosting Configuration

Defined in `firebase.json`:
- Target `store` → builds from `build/web_store/` → deploys to `vinabike-store.web.app`
- Target `erp` → builds from `build/web_erp/` → deploys to `project-vinabike.web.app`

## Full Deployment Workflow

See `.agent/workflows/deploy_to_firebase.md` for the complete deployment steps including:
1. SEO sync (`./scripts/sync_seo_index.sh`)
2. Store build (with correct entry point)
3. ERP build
4. Firebase deploy

## Why This Matters

| Scenario | Bundle Size | Mobile Load (4G) | User Experience |
|----------|-------------|------------------|-----------------|
| ✅ Correct build (`main_store.dart`) | Within the measured budget | Fast path | Store-only code |
| ❌ Wrong build (`main.dart`) | 9.2 MB | ~6-8 seconds | Slow, frustrated users |

**The wrong build includes ALL ERP modules (accounting, HR, inventory management, etc.) that public store visitors DON'T NEED!**

## Files Involved

- `lib/main_store.dart` - Lightweight entry point (public store only)
- `lib/main.dart` - Full entry point (all ERP modules)
- `lib/public_store/routes/public_store_router.dart` - Store-specific routes
- `lib/shared/routes/app_router.dart` - Full ERP routes
- `.agent/workflows/deploy_to_firebase.md` - Deployment workflow
- `firebase.json` - Hosting target configuration

---

# 📦 BUNDLE SIZE OPTIMIZATION (CRITICAL - PREVENTS 6MB+ BLOAT!)

**⚠️ ADDING THE WRONG PACKAGE OR IMPORT CAN INSTANTLY DOUBLE YOUR BUNDLE SIZE!**

## Target Bundle Sizes

| Build | Expected Size | Bloated Size | Status |
|-------|---------------|--------------|--------|
| **Store** (`main_store.dart`) | **~5.5 MB raw / ~1.56 MB gzip** | 10-11 MB | Run the measured budget gate |
| **ERP** (`main.dart`) | **~5.2 MB** | 9+ MB | ⚠️ Check if > 6MB |

## 🚨 BANNED PACKAGES (DO NOT IMPORT IN STORE-REACHABLE CODE!)

These packages add MEGABYTES to the bundle even if you only use one function:

| Package | Bundle Bloat | Why It's Heavy | Alternative |
|---------|--------------|----------------|-------------|
| `google_fonts` | **+6.5 MB** | Contains metadata for ALL 1000+ Google Fonts | Use CSS `font-family` directly |
| `firebase_analytics` | +2-3 MB | Full Firebase SDK | Use web analytics via JS |
| `flutter_map` | +2 MB | Mapping libraries | Use static map images or WebView |

## The `google_fonts` Disaster (Real Incident - Jan 2025)

**What happened:** Added `google_fonts` package to apply custom fonts in website builder.

**Result:** Store bundle jumped from 4.1MB → 11MB (170% increase!)

**Root cause:** `google_fonts` package includes metadata for ALL 1000+ Google Fonts, even if you only use one font. The metadata alone is ~6.5MB.

**The fix:** Use CSS `font-family` directly instead of `GoogleFonts.getFont()`:

```dart
// ❌ WRONG - Adds 6.5MB to bundle!
import 'package:google_fonts/google_fonts.dart';

TextStyle getStyle(String fontFamily) {
  return GoogleFonts.getFont(fontFamily);  // Pulls in ALL font metadata
}

// ✅ CORRECT - Zero bundle impact!
TextStyle getStyle(String fontFamily, TextStyle base) {
  return base.copyWith(fontFamily: fontFamily);  // CSS font-family applied
}

// ✅ CORRECT for TextTheme
TextTheme getTextTheme(String fontFamily, TextTheme base) {
  return base.apply(fontFamily: fontFamily);  // CSS font-family applied
}
```

**How fonts still work:** Browser loads fonts from Google Fonts CDN via `<link>` tags in `index.html` or `@font-face` CSS rules. The font NAME is applied via CSS `font-family`, not the Dart package.

## Files That MUST NOT Import Heavy Packages

These files are in the store's dependency tree. Heavy imports here bloat the store:

```
lib/modules/website/widgets/website_block_renderer.dart     ← Renders store blocks
lib/modules/website/widgets/editable_block_renderer.dart    ← Edit mode blocks
lib/modules/website/theme/website_theme_builder.dart        ← Theme application
lib/public_store/widgets/public_store_layout.dart           ← Store layout wrapper
lib/public_store/pages/*.dart                               ← All store pages
```

## Before Adding ANY New Package

**MANDATORY CHECKLIST:**

1. ✅ **Check package size:** Look at pub.dev for package size indicators
2. ✅ **Check if store needs it:** If only ERP uses it, import ONLY in ERP files
3. ✅ **Test bundle size BEFORE committing:**
   ```bash
   flutter build web --release -t lib/main_store.dart -o build/web_test
   ls -lh build/web_test/main.dart.js
   # Must pass scripts/check_storefront_bundle_budget.sh.
   ```
4. ✅ **Consider alternatives:**
   - Can you use a web-only solution (CSS, JS)?
   - Can you use a lighter package?
   - Can you implement it yourself in <100 lines?

## Import Hygiene Rules

### Rule 1: Never import ERP modules in store code

```dart
// ❌ WRONG - Pulls ALL ERP modules into store bundle!
import '../../shared/routes/erp_routes_barrel.dart';

// ✅ CORRECT - Navigate to ERP via URL, don't import
context.go('/erp/some-page');
```

### Rule 2: Use conditional/deferred imports for heavy features

```dart
// ✅ Deferred import - only loads when actually used
import 'heavy_feature.dart' deferred as heavy;

Future<void> useHeavyFeature() async {
  await heavy.loadLibrary();
  heavy.doSomething();
}
```

### Rule 3: Check what your imports import

A single import can cascade into hundreds of files. Before adding an import:
```bash
# Check what a file imports
grep -r "^import" lib/path/to/file.dart

# Check if a package is used in store-reachable code
grep -r "package:heavy_package" lib/public_store/ lib/modules/website/
```

## Bundle Size Regression Testing

**After ANY change to website or public_store modules:**

```bash
# Quick bundle size check
flutter build web --release -t lib/main_store.dart -o build/web_check
ls -lh build/web_check/main.dart.js

# Expected output:
# main.dart.js within the measured raw+gzip budgets  ✅ GOOD
# -rw-r--r--  10.8M main.dart.js  ❌ REGRESSION! Find and remove heavy import
```

## Debugging Bundle Size Increases

If bundle size suddenly increases:

1. **Find the commit that broke it:**
   ```bash
   git log --oneline -20
   # Binary search through commits, building and checking size
   ```

2. **Check for new imports:**
   ```bash
   git diff HEAD~5 --stat | grep -E "\.dart$"
   # Look at changed files for new imports
   ```

3. **Check for new packages:**
   ```bash
   git diff HEAD~5 pubspec.yaml
   # Look for added dependencies
   ```

4. **Use bundle analyzer (advanced):**
   ```bash
   flutter build web --release -t lib/main_store.dart --source-maps
   # Analyze with source-map-explorer or similar tool
   ```

## Summary: The Golden Rules

1. ⛔ **NEVER** use `google_fonts` package - use CSS `font-family` instead
2. ⛔ **NEVER** import ERP barrels in store code
3. ✅ **ALWAYS** check bundle size after modifying website/store code
4. ✅ **ALWAYS** run `scripts/check_storefront_bundle_budget.sh`
5. 🔍 **INVESTIGATE** a gate failure or a sudden bundle jump; raise a budget
   deliberately when reviewed functionality legitimately needs the runway

---


# 🔍 SEO & WEBSITE ARCHITECTURE (CRITICAL FOR GOOGLE MERCHANT CENTER)

**⚠️ UNDERSTANDING THIS ARCHITECTURE IS CRITICAL FOR GOOGLE MERCHANT CENTER APPROVAL!**

## Overview: 3 Data Layers

The website has THREE layers of data that must stay in sync:

```
┌─────────────────────────────────────────────────────────────────┐
│                     1. STATIC INDEX.HTML                        │
│  (What Google bot sees BEFORE Flutter loads - ~500ms window)   │
├─────────────────────────────────────────────────────────────────┤
│  Location: web/index.html                                       │
│  Synced via: scripts/sync_seo_index.sh (runs before deploy)    │
│  Contains: meta tags, JSON-LD schema, contact info, legal links│
│  ⚠️ MUST match database values or Google rejects!              │
└─────────────────────────────────────────────────────────────────┘
                              ▲
                              │ sync_seo_index.sh
                              │
┌─────────────────────────────────────────────────────────────────┐
│                 2. WEBSITE_SETTINGS TABLE (DB)                  │
│         (Central source of truth for site-wide settings)       │
├─────────────────────────────────────────────────────────────────┤
│  Key Settings:                                                  │
│  - contact_email, contact_phone, contact_address                │
│  - store_name, store_description                                │
│  - meta_title, meta_description, meta_keywords                  │
│  - facebook, instagram, twitter, youtube, whatsapp              │
│  - theme_*, header_*, logo_url                                  │
│                                                                 │
│  Accessed via: WebsiteService.getSetting('key', 'default')      │
│  Saved via: WebsiteService.saveSettings({'key': 'value'})       │
└─────────────────────────────────────────────────────────────────┘
                              ▲
                              │
┌─────────────────────────────────────────────────────────────────┐
│                3. WEBSITE_PAGES TABLE (DB)                      │
│             (Per-page SEO - each page has its own!)             │
├─────────────────────────────────────────────────────────────────┤
│  Per-Page Fields:                                               │
│  - slug (URL path: 'productos', 'devoluciones', etc.)          │
│  - title (browser tab title)                                    │
│  - meta_title (SEO title - can differ from title)               │
│  - meta_description (SEO description for this page)             │
│  - meta_keywords (page-specific keywords)                       │
│  - og_image_url (social sharing image for this page)           │
│  - is_published (whether page is live)                          │
│                                                                 │
│  ⚠️ ALL 9 pages need SEO configured, not just home!            │
└─────────────────────────────────────────────────────────────────┘
```

## Canonical Product URLs And External Link Publishers (Critical)

Clean, stable product URLs are an SEO, trust, sharing, and integration contract.
Do not treat them as storefront decoration. Product URLs are copied into Google
Search, Google Merchant Center, WhatsApp/Meta catalogs, social previews,
messages, QR codes, browser history, and customer bookmarks. A storefront
deploy does **not** automatically rewrite URL values already stored by those
external systems.

### Canonical product URL contract

The canonical public product URL is:

```text
https://vinabike.cl/productos/<readable-product-slug>/<sku>
```

Example:

```text
https://vinabike.cl/productos/neumatico-vuelta-mtb-cb531-26x1-95-negro/N079
```

- The readable slug comes from the website/display product name.
- SKU is the stable lookup key and keeps products unique when names repeat.
- Products without a SKU temporarily fall back to `/productos/<uuid>`.
- Do not casually change an already-published SKU. Existing clean URLs use SKU
  for lookup; if a SKU must change, add an alias/redirect plan.
- A renamed product may produce a new slug, but an old slug with the same SKU
  must still resolve and upgrade to the current canonical URL.

### Canonical URL builders

Never hand-build public product URLs in new code.

- Flutter/storefront and ERP UI:
  `packages/vinabike_public_core/lib/public_store/utils/product_url.dart`
  - `publicProductPath(product)`
  - `buildPublicProductPath(...)`
- Supabase Edge Functions/external publishers:
  `supabase/functions/_shared/product_url.ts`
  - `publicProductPath(product)`
  - `publicProductUrl(storeUrl, product)`
- SEO snapshot/sitemap generation:
  `scripts/generate_product_seo_snapshots.dart`
  - `_publicProductPath(product)` must remain behaviorally aligned with both
    shared builders.

When changing slug rules or the canonical URL shape, update and test all three
implementations in the same task.

### Surfaces that must remain aligned

Any product-link change is incomplete until all of these are checked:

1. Public router: `lib/public_store/routes/public_store_router.dart`
   - canonical route: `/productos/:slug/:sku`
   - legacy `/productos/:id`, `/producto/:id`, `/tienda/producto/:id`, and
     `/shop/:slug` compatibility must remain.
2. Storefront navigation links:
   catalog cards, search, cart, related products, homepage/website blocks, and
   any future share/copy-link action.
3. Product detail SEO:
   - browser URL upgrades from old/stale routes to the current canonical route
   - `<link rel="canonical">`
   - Open Graph URL where applicable
   - Product JSON-LD / Offer URL
4. Static crawler output:
   `scripts/generate_product_seo_snapshots.dart`
   - sitemap contains canonical clean URLs only
   - canonical clean product snapshot exists
   - legacy UUID snapshot remains crawlable but declares and redirects to the
     clean canonical URL.
   - **Since 2026-10-05 the public `/productos/**` and `/producto/**` are
     answered by the HTML server** (`services/storefront_html`, Cloud Run,
     rewrites in `firebase.json`), so the generator writes no snapshot there
     (Hosting would serve a static file before the rewrite) and the 301/404
     come from the server. It compiles `packages/vinabike_public_core`: a
     change to the core, or to the server, is published by the store
     workflow itself since 2026-12-12: `build_and_deploy` runs
     `services/storefront_html/deploy_cloud_run.sh` from the pushed commit
     before uploading the store, only when Cloud Run does not already serve
     that source. The store publication fails while Cloud Run runs another
     source (`scripts/releases/check_storefront_html_routes.mjs`). By hand
     (the script, or `storefront-html-server.yml`) only when that step
     failed, and never while a store publication of another commit runs.
5. Google Merchant feed:
   `supabase/functions/google-merchant-feed/index.ts`
6. WhatsApp/Meta catalog publishers:
   - `supabase/functions/whatsapp-catalog-sync/index.ts`
   - `supabase/functions/whatsapp-profile-admin/index.ts`
7. ERP product form public URL, diagnostics, copy/open actions:
   `lib/modules/inventory/pages/product_form_page.dart`

Search the repo for hardcoded product URL construction before finishing:

```bash
rg -n 'vinabike\.cl/productos/\$\{|/productos/\$\{[^}]*\.id\}|\$\{storeUrl\}/productos/' \
  lib supabase/functions scripts cloudflare-worker
```

UUID fallback handling inside a compatibility route/snapshot is allowed.
Newly published links must use the canonical builder.

### External systems do not update themselves

- Deploying the storefront only changes what happens after an old link is
  clicked. It does not change the URL text/value already stored by Meta,
  Merchant Center, Google Search, messages, or posts.
- Existing WhatsApp catalog records must be re-synced/upserted after changing
  the URL publisher.
- Google Merchant must fetch the updated feed. Use Merchant Center "Fetch now"
  when timely propagation matters.
- Google Search updates after recrawling. The sitemap, canonical tags, and
  legacy redirects tell Google which URL to keep, but old search results may
  remain visible for days or longer.
- Previously sent messages, manually pasted links, social posts, and customer
  bookmarks cannot be remotely rewritten. Keep legacy URLs working.

### Deployment and verification after product-link or SEO changes

Edge Functions must be deployed individually and verified:

```bash
scripts/supabase_cli.sh functions deploy whatsapp-catalog-sync --project-ref xzdvtzdqjeyqxnkqprtf
scripts/supabase_cli.sh functions deploy whatsapp-profile-admin --project-ref xzdvtzdqjeyqxnkqprtf --no-verify-jwt
scripts/supabase_cli.sh functions deploy google-merchant-feed --project-ref xzdvtzdqjeyqxnkqprtf --no-verify-jwt
```

Build snapshots/sitemap and deploy the public store:

```bash
fvm flutter build web --release --pwa-strategy=none -t lib/main_store.dart -o build/web_store
fvm dart run scripts/generate_product_seo_snapshots.dart \
  --build-dir build/web_store \
  --tenant-id 5443b130-cc28-45af-a420-cd500b288890 \
  --expected-store-url https://vinabike.cl \
  --product-scope published
firebase deploy --only hosting:store
```

Minimum live checks:

```bash
# Merchant feed must emit clean product links.
curl -sS 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/google-merchant-feed?domain=vinabike.cl' \
  | rg -o '<g:link>[^<]+' | head

# Sitemap must contain the clean URL, not the UUID URL.
curl -sS 'https://vinabike.cl/sitemap.xml' | rg '<product-slug>|<product-uuid>'

# Old UUID HTML must declare and redirect to the clean canonical URL.
curl -sS 'https://vinabike.cl/productos/<product-uuid>' \
  | rg 'rel="canonical"|http-equiv="refresh"|location.replace'
```

Also open both the old UUID URL and clean URL in the browser. Confirm:

- the same product loads;
- the old address upgrades to the clean address;
- the page canonical URL is the clean address;
- no redirect loop occurs;
- direct clean URLs work on both the public store and ERP-mounted preview/edit
  environments.

### Current state and remaining improvement opportunities

Implemented and deployed on 2026-06-14:

- canonical name-plus-SKU product routes;
- legacy UUID/stale-slug compatibility and clean-address upgrades;
- persistent `product_url_aliases` history plus runtime alias resolution for
  renamed products and SKU changes;
- generated Firebase Hosting `301` redirects for old published
  `/productos/<uuid>` URLs;
- clean storefront, ERP product-form, WhatsApp catalog, and Google Merchant
  product links;
- product canonical tags and clean Product/Offer structured-data URLs;
- clean sitemap/static SEO snapshots plus legacy UUID redirect snapshots;
- automatic storefront CI generation/verification of snapshots, sitemap, and
  Firebase product redirects before deployment;
- SEO owner reads that paginate must end in a tenant-unique total-order key.
  **2026-08-08 correction:** production held 4,984 `product_url_aliases`, of
  which 4,923 shared one `created_at`; offset pages ordered only by that
  timestamp duplicated and omitted rows, so two quiescent reads produced
  different revisions and the consistency guard falsely reported source
  changes. Keep aliases ordered by `created_at.asc,alias_path.asc`, retain a
  regression above 1,000 timestamp-tied rows, and never bypass the double-read
  guard. Its abort leaves partial outputs, so rerun the complete deploy after
  repairing the owner read instead of invoking Firebase on existing builds.
- re-sync and URL read-back verification of every enabled WhatsApp product;
- persistent Meta URL verification fields on `products` so a successful upload
  cannot be confused with a verified stored link;
- repair of `AE0037`'s missing description; Meta accepted it and it is awaiting
  normal WhatsApp review;
- Google Merchant feed re-fetch action in product diagnostics;
- Search Console sitemap submission, sitemap status, selected-canonical, and
  last-crawl diagnostics in the product form.
- Homepage SEO metadata is kept consistent across the live `website_pages`
  home row, `website_settings` (`seo_meta_title` / `seo_meta_description`),
  `web/index.html`, and the generated storefront index. The snapshot generator
  fetches the home page `meta_title` and rewrites the built root index before
  deployment. Do not update only one of these sources or reintroduce vague,
  unprovable copy such as “la mejor tienda”.

**Tienda, 2026-09-23 (diagnóstico web; ver `AGENT_DATABASE_CONTRACT.md` para
la parte de base de datos):**

- La descripción de la portada tiene **cinco** fuentes: la fila `inicio` de
  `website_pages` (`meta_title`/`meta_description`), `seo_meta_*` y las claves
  heredadas `meta_*` de `website_settings` (el editor escribe las cuatro
  iguales) y `web/index.html`. En el HTML estático el generador pone el título
  de la página y la descripción de los ajustes, pero al hidratar
  `public_store_layout` pone la descripción de la **página**. Se corrigieron los ajustes y la fila de la página seguía diciendo
  «Compra bicicletas» —justo lo que Google lee al renderizar—. Se revisan las
  cinco con una sola consulta.
- **Una ficha agotada existe.** `get_public_products` con ids o SKU explícitos
  y `p_only_in_stock = false` no aplica la política de stock del sitio; los
  listados sí. El generador hace snapshot de todo producto publicado y lo pone
  en el sitemap, y filtra catálogo y categorías con
  `isSeoListingStockEligible`. Antes, 901 de 1.598 publicados no tenían ficha
  para Google.
- `/servicios` se genera desde los servicios publicados con precio (`ItemList`
  de `Service` con `Offer`). Un JSON-LD nuevo no repite `LocalBusiness`: la
  validación exige uno por página.
- La tienda se reconstruye una vez al día, porque editar contenido en el ERP
  no publica nada; antes sólo llegaba a Google con un push de código.
  **El cron es la hora pedida, no la de publicación** (corregido 2026-09-24).
  `0 8 * * *` va en UTC: 05:00 de Chile en horario de verano y 04:00 en
  invierno. GitHub dispara `schedule` con atraso cuando tiene carga, sobre
  todo al inicio de cada hora, y bajo carga alta puede saltarse la corrida.
  La primera (run `36003903361`) se creó el 24-sep a las 13:10:54 UTC, 5 h
  11 min tarde, y el `release.json` quedó con `built_at` 13:30:12 UTC; el otro
  cron del repositorio (`technology-radar`, lunes 13:17 UTC) llegó entre
  35 min y 6 h 13 min tarde en agosto y septiembre. No se promete una hora ni
  «menos de 24 h»: lo editado sale en la próxima corrida que GitHub dispare.
- Medición: `Ga4CommerceEvents` envía `view_item`, `add_to_cart`,
  `begin_checkout`, `purchase` y `contact` (con `method`). Marcarlos como
  eventos clave se hace en GA4.
- **Google sólo ve enlaces si la tienda los declara.** La tienda se dibuja
  en canvas: el render de Google tenía 0 `<a href>` fuera de `<noscript>` y
  0 caracteres de texto. Para los rastreadores (`enableSemanticsForCrawlers`,
  por user agent: Googlebot, Storebot-Google, Bingbot…) se activa la
  semántica y cada destino envuelto en `PublicLinkSemantics(href:)` sale como
  `<a href>` real con su texto. Para un cliente no cambia nada: con semántica
  el DOM toma punteros y scroll, por eso no se activa para todos. Un widget
  nuevo que navega (tarjeta, enlace de menú, miga, paginación) lleva
  `PublicLinkSemantics` con la misma URL que usa `navigateToHref`; si no, Google
  no lo sigue. La guardia de clic de `web/index.html` evita que un `<a>` de
  accesibilidad recargue la página. Se mide con Playwright y UA de Googlebot
  sirviendo el build local con `context.route('https://vinabike.cl/**')`
  (en `localhost` el build release no resuelve tenant).
- **URLs del sitio anterior (Odoo, `/shop/<sku>-<nombre>-<id>`).** Google
  les seguía mostrando impresiones (109 URL, 16 meses) y caían en la portada
  con canónica a la portada. Son reglas manuales 301 de `firebase.json`
  (el generador las conserva en orden; la primera que calza gana): ficha por
  SKU + primera palabra del nombre (`/shop/s56467-aceite-**`), categorías de
  Odoo a su equivalente publicado, y comodines `/shop`, `/shop/cart`,
  `/shop/category/**` y `/shop/**` al final. El destino se toma del sitemap
  vivo: un slug inexacto o una ficha sin snapshot (sin foto) entrega la
  portada. `test/unit/legacy_shop_redirects_test.dart` guarda orden y forma.
- **El LCP del navegador no mide la tienda.** Flutter dibuja en un lienzo, que
  no es candidato a LCP: lo que el navegador (y PageSpeed) reporta es el logo
  del splash HTML. El tiempo real hasta ver la tienda es el evento GA4
  `store_ready` (`value` en segundos, `load_bucket` con los umbrales de Core
  Web Vitals), que se envía al primer cuadro después de ocultar el splash.
  Perfil del 2026-09-24 en móvil lento (red ~1,5 Mbps, CPU ×4): 1,3 MB de
  `main.dart.js` y 1,6 MB de CanvasKit en paralelo hasta los ~20 s, fuentes
  (~0,5 MB) al final y datos a los 20,6 s, sin esperas muertas. La «espera de
  ~6 s» del diagnóstico no se reproduce: con caché en escritorio los
  productos se piden a los 0,8 s. Lo que queda es peso, no una espera.
- **Fichas, categorías y portada se ven al instante**
  (`docs/architecture/storefront-instant-page.md`, 2026-09-24). El generador
  de snapshots escribe la ruta en `<template id="instant-page-template">` y
  pega junto a ella su hoja y su script (`scripts/storefront_instant_page/`),
  que la muestran con el primer paint; la ruta la retira con
  `releaseInstantPageWhenReady` después de dibujar sus datos. La portada va en
  el `index.html` de la raíz, que Firebase sirve también en carrito, cuenta y
  toda ruta sin snapshot: se monta sólo en `/` (`data-ip-path`), no precarga
  su foto en `<head>` y sólo existe si el primer bloque es un carrusel que la
  instantánea dibuja igual (si no, `buildSeoInstantHomeTemplate` da `null`).
  Con foto principal (`data-ip-lcp`) Flutter no pide nada hasta que la foto
  se pintó: Lighthouse simula como previo al LCP todo lo que terminó de bajar
  antes que él, y con `main.dart.js` y CanvasKit en paralelo la portada pasó
  de 62 a 38 en PageSpeed (LCP simulado 18,2 s con la foto pintada a 1,3 s).
  Un `preload` nuevo de `main.dart.js` o un cambio en cómo `flutter.js` crea
  `_flutter.loader` rompe esa espera; la prueba lo vigila. Una página que
  reemplace a la ficha o al catálogo debe avisar igual, o la instantánea queda
  encima hasta 8 s después del splash. Sus medidas copian el código Flutter
  (`PublicStoreHeaderGeometry`, `_productImageStageHeight`,
  `CatalogCollectionPresentationHeader`, Oswald en 400, Barlow de cuerpo): si
  cambian allá, cambian las clases `.ip-*`, o el traspaso salta. Copiar el
  código **no acredita** esos valores: siguen pendientes de Design. El dueño
  autorizó publicar el 2026-09-24 sin esperar esa comparación; no presentar
  esos valores como validados por Design. El precio nace neutro y sólo
  se muestra si la API pública confirma el del build; el stock no se muestra
  (lo descuentan reservas que la fila no refleja). Medido en móvil lento:
  contenido a los 0,27 s (antes sólo el logo hasta los ~21 s) sin atrasar a
  la tienda. **La primera publicación (#50) salió inerte:** la hoja y el
  script vivían en `web/index.html`, que CI reescribe (ver abajo); en vivo el
  24-sep seguía sólo el logo (0,8 s) y la tienda a los 20,6 s.
- **`web/index.html` no es lo que se publica** (2026-09-24). Antes de cada
  build de la tienda, `scripts/sync_seo_index.sh` lo **reescribe entero**
  desde la plantilla que lleva adentro (`cat > "$INDEX_FILE" << HEREDOC`).
  Lo que sólo está en `web/index.html` funciona en local, pasa las pruebas
  que leen ese archivo y no llega a producción. Un cambio a la página base va
  en esa plantilla, o lo inyecta el generador de snapshots; una prueba que lo
  cubra lee la plantilla de `sync_seo_index.sh`, no `web/index.html`. Para
  verificar como CI: correr `sync_seo_index.sh`, compilar y generar, en ese
  orden, y restaurar `web/index.html` después. Costó una publicación entera
  que no hacía nada y una tarde reportando mediciones locales que en vivo no
  se daban.
- **Una validación nueva del cliente se prueba contra la respuesta real del
  servidor.** Desde 2026-07-31 la tienda exige `tenant_id` en
  `get_public_store_data`, y la función nunca lo devolvió: cada carga
  descartaba la precarga del borde y la respuesta directa, y rehacía el
  trabajo con consultas separadas. Pasó dos meses sin verse porque el respaldo
  funcionaba; sólo lo delataba `All methods failed, falling back to separate
  queries` en la consola. Corregido en `20260924030000`. El worker desplegado
  en Cloudflare es más viejo que `cloudflare-worker/src/index.js` (servía
  entradas sin `tenant_id` como HIT).
- **Una URL que la tienda no conoce no es la portada.** go_router mostraba su
  pantalla de error en inglés y la URL quedaba con el `index,follow` y la
  canónica de la portada (soft 404). La ruta comodín `/:rutaInexistente(.*)`
  va **última** en `PublicStoreRouter` y usa `DynamicWebsitePage.missingRoute()`
  («Página no encontrada», `noindex`, sin canónica). No sirve
  `errorPageBuilder`: esa página no registra un `GoRouterState` y el layout lo
  lee (pantalla gris en release). El layout no le pisa el SEO porque la ruta
  pasa `pageOwnsSeo: true`. Una ruta nueva va antes del comodín;
  `test/unit/public_store_missing_route_test.dart` lo guarda. Dos reglas
  que salieron de la revisión: con `push` la página de abajo sigue montada,
  así que el SEO sólo lo escribe la ruta visible (`TickerMode`), y
  `/tienda/:resto(.*)` redirige las rutas montadas del ERP a su ruta pública.
- `google-places-proxy` lo llaman clientes sin cuenta con la clave pública
  (sin clave, el gateway da 401). La protección de la llave de Google está en
  la función: tenant activo, entradas acotadas, y sólo los campos que lee el
  checkout (`opening_hours` se cobra aparte y no se pide).
- Correr el generador con datos reales exige `build/web_store` (con
  `web/index.html` basta; otro `--build-dir` aborta) y **reescribe**
  `firebase.json` y `scripts/generated_product_redirects.json`: se restauran
  al terminar, porque CI los regenera en cada build.

Current external follow-up:

- Search Console's saved Google user authorization is not the production
  automation path. The Google OAuth client may remain in testing or verification
  and personal refresh grants expire. Prefer the configured service account.
- The remaining external setup is to add
  `vinabike-seo-merchant@vinabikeapp.iam.gserviceaccount.com` under Search
  Console → Settings → Users and permissions with full access to
  `sc-domain:vinabike.cl`. Then press `Consultar` and `Enviar sitemap`.
- If a service-account request gets a `403`, show its exact email and the
  Search Console permissions action. Do not send the operator back through the
  OAuth consent screen. Only offer user OAuth when no service-account path is
  configured.
- Product pages cannot use Google's restricted Indexing API; sitemap
  submission, internal links, canonical tags, redirects, and recrawling are
  the correct workflow.
- Continue allowing for WhatsApp client cache/review delay even after Meta's
  stored URL is verified.
- Keeping slugs readable and short; do not add opaque UUIDs back into newly
  published URLs merely because they are convenient identifiers.

## Current Pages (Viñabike)

| Page | Slug | SEO Status | Notes |
|------|------|------------|-------|
| Inicio | `inicio` | NEEDS CHECK | Home page, uses site-wide meta |
| Productos | `productos` | NEEDS CHECK | Product catalog |
| Contacto | `contacto` | NEEDS CHECK | Contact page |
| Sobre Nosotros | `nosotros` | NEEDS CHECK | About page |
| Términos y Condiciones | `terminos` | NEEDS META | Legal page |
| Política de Privacidad | `privacidad` | NEEDS META | Legal page |
| Política de Devoluciones | `devoluciones` | NEEDS META | Legal page (refund) |
| Información de Envíos | `envios` | NEEDS META | Legal page (shipping) |

## Where Data Flows

### Website Footer/Header (LIVE)
- **Source:** `website_settings` table
- **Read by:** `public_store_layout.dart` lines 167-179
- **Keys used:**
  ```dart
  contactEmail = websiteService.getSetting('contact_email', '');
  contactPhone = websiteService.getSetting('contact_phone', '');
  contactAddress = websiteService.getSetting('contact_address', '');
  ```

### Editor Footer Controls (ERP)
- **Location:** `lib/modules/website/widgets/website_editor_panel.dart` (lines ~9198-9410)
- **Source:** Same `website_settings` table
- **Wiring:** `_FooterBlockControlsState._loadSettings()` reads, `_saveSettings()` writes
- **Keys:** Same `contact_email`, `contact_phone`, `contact_address`
- ✅ **NOT mock data** - Editor IS properly wired to database!

### Static index.html (for Google Bot)
- **Location:** `web/index.html`
- **Synced by:** `scripts/sync_seo_index.sh`
- **When synced:** Before every `flutter build web` (in deploy workflow)
- **Contains:**
  - Phone, email, address in hidden SEO div
  - JSON-LD LocalBusiness schema
  - Open Graph meta tags
  - Legal page links (refund, terms, privacy, shipping)

## The Sync Script

**File:** `scripts/sync_seo_index.sh`

**What it does:**
1. Resolves a Supabase API key from the process environment
   (`SUPABASE_PUBLISHABLE_KEY`, legacy `SUPABASE_ANON_KEY`, or the CI-only
   `SUPABASE_SECRET_KEY`) and then the documented macOS Keychain publishable-key
   entry. It must never enumerate or recover key values through Supabase CLI.
2. Fetches and validates settings from the Supabase `website_settings` table
3. Regenerates `web/index.html` with correct values
4. Injects JSON-LD schema, Open Graph, Twitter Cards
5. Adds legal page links

**When it runs:**
- Step 1 of `/deploy_to_firebase` workflow
- Must run BEFORE `flutter build web`
- Use `./scripts/sync_seo_index.sh --check` to verify credential resolution and live read access without modifying `web/index.html`
- Local `scripts/deploy.sh`/`scripts/deploy.ps1` resolve the Keychain-only
  local-maintenance key before either expensive Flutter build and pass it only
  to `generate_product_seo_snapshots.dart`. The GitHub storefront workflow uses
  its separate protected `SUPABASE_SECRET_KEY`. The process variable name may
  match, but the two credential values/stores must remain independent. Never
  reintroduce a late post-build credential failure or embed either key in a
  build define.

**API used:**
```bash
curl -s "https://xzdvtzdqjeyqxnkqprtf.supabase.co/rest/v1/website_settings?tenant_id=eq.${TENANT_ID}&select=key,value"
```

## Business Profile Data Truth (Google Maps / Google Business)

Public storefront business facts must come from connected business data, not page-local placeholders.

This applies to:
- opening / working hours
- address and map links
- phone numbers and WhatsApp numbers
- business name
- review links / Google review metadata
- any future storefront trust data that Google Business Profile or Google Places can provide

**Source-of-truth rule:**
1. Prefer synced Google Business Profile / Google Maps / Google Places data when available.
2. Persist the synced result into `website_settings` so Flutter, SEO sync, and static `index.html` all read the same truth.
3. Render public pages from `WebsiteService.getSetting(...)` / normalized `website_settings` values, not from hardcoded strings.
4. If the data is missing, show an honest fallback such as a Google Maps CTA or an empty state. Never invent schedules, addresses, phone numbers, emails, or other business facts.

**Canonical settings currently used:**
- Business/Profile hours: `google_business_regular_hours`
- Google Places hours fallback: `business_hours_json`
- Google Maps place id: `google_maps_place_id`
- Maps URLs: `seo_google_maps_url`, `business_google_maps_url`, `google_maps_url`
- Review URL: `business_google_review_url`
- Google reviews: `google_reviews_data`, `google_reviews_rating`, `google_reviews_total`, `google_reviews_last_synced_at`, `google_reviews_auto_sync_status`, `google_reviews_auto_sync_error`, `google_reviews_source`
- Contact identity: `store_name`, `business_name`, `contact_address`, `contact_phone`, `business_phone`, `seo_phone`, `contact_email`, `whatsapp`

**Implementation pattern:**
- Google Business Profile sync lives in `lib/modules/website/services/google_business_service.dart` and the website editor sync UI in `lib/modules/website/widgets/website_editor_panel.dart`.
- The `google-business-reviews` Edge Function already fetches Business Profile location data including `regularHours` and `metadata`.
- The `google-places-proxy` Edge Function serves only the checkout address lookup (autocomplete + details with `place_id`, `formatted_address`, `address_components`, `geometry`). Since 2026-09-24 it no longer requests `opening_hours` or the Maps URL: Google bills them as contact data and no caller read them. Opening hours and the Maps URL come from `google-public-data-refresh`. Do not expose or call the Places API key directly from public Flutter code.
- The `google-public-data-refresh` Edge Function is the automatic refresh path for public Google review/rating data. It reads saved `google_maps_place_id` + tenant `google_places_api_key`, writes normalized reviews/rating totals back to `website_settings`, and is scheduled in production through `pg_cron` + `pg_net` using a private `GOOGLE_PUBLIC_DATA_REFRESH_SECRET` header. Manual Business Profile review sync may still exist for editor workflows, but public storefront freshness should not depend on a browser session or temporary OAuth provider token.
- If `google_reviews_auto_sync_status = error` and `google_reviews_auto_sync_error` contains `Google Places details failed (REQUEST_DENIED): You must enable Billing on the Google Cloud Project`, the public Google Places refresh is blocked at Google Cloud billing. A Firebase deploy, Flutter code change, or Supabase cron retry will not refresh hours/reviews until billing/API access is fixed or the editor-side Google Business Profile sync writes fresh `google_business_regular_hours`.
- Public renderers such as `lib/public_store/pages/contact_page.dart` should support both Google Business Profile `regularHours` and Google Places `opening_hours` payload shapes when displaying hours.

**Before displaying or changing business facts:**
1. Inspect production `website_settings` for the relevant tenant and keys.
2. If synced data is missing, fix the sync/backfill path first instead of adding constants to a page.
3. If Edge Function behavior changes, deploy it with `scripts/supabase_cli.sh functions deploy <function-name> --project-ref xzdvtzdqjeyqxnkqprtf`.
4. If Flutter public-store rendering changes, deploy the storefront build so the live site uses the updated parser/UI.
5. Re-check the live page after cache revalidation or hard refresh.

## SEO Settings Page

**Location:** `lib/modules/website/pages/seo_settings_page.dart`

**Route:** `/website/seo`

**What it manages:**
1. Business Info (name, phone, email, full address)
2. Meta Tags (title, description, keywords)
3. Legal Pages (URLs for refund, terms, shipping, privacy)
4. Open Graph (social sharing)
5. Twitter Cards
6. Structured Data (JSON-LD toggles)
7. Analytics (GA, FB Pixel, GTM IDs)

**Key sync behavior:**
- Writes to BOTH `seo_*` prefixed keys AND legacy keys
- Example: Saves `seo_phone` AND `contact_phone` for backward compatibility

## Critical Sync Rules

### ✅ DO
1. Always run sync script before deploy
2. Check ALL pages have SEO configured (not just home)
3. Use SEO Settings page (`/website/seo`) as primary editor
4. Verify legal pages are published AND have meta descriptions
5. Treat every product URL change as a multi-surface release: update the
   canonical builders, router, SEO artifacts, sitemap/snapshots, Google
   Merchant feed, WhatsApp/Meta publishers, and ERP copy/open actions in the
   same task. Deploy, re-sync/refetch external catalogs, and verify their
   stored links before marking the work complete.

### ❌ DON'T
1. Edit `web/index.html` directly (will be overwritten by sync script: CI
   regenerates the whole file from the heredoc inside
   `scripts/sync_seo_index.sh`; see «`web/index.html` no es lo que se publica»)
2. Assume changes are live without deploying
3. Forget that legal pages ALSO need SEO (meta_title, meta_description)
4. Use placeholder data ("+56 9 contacto", "test@test.com")

## Debugging SEO Issues

**If Google Merchant Center rejects:**
1. Check `web/index.html` has correct phone/email (not placeholders)
2. Check ALL 4 legal page links exist in index.html
3. Check legal pages are published (`is_published: true`)
4. Run sync script and redeploy
5. Test with Google Rich Results Test

**If footer shows wrong info:**
1. Check `website_settings` table for `contact_email`, `contact_phone`
2. Verify WebsiteService loaded settings correctly
3. Check for cached data (hard refresh browser)

**If editor changes don't reflect:**
1. Editor DOES save to database (verified)
2. Check the shared save-confirmation feedback and persisted read-back
3. Hard refresh the public store page
4. Check browser console for errors

## Per-Page SEO Checklist

For EACH page in `website_pages`, verify:
- [ ] `meta_title` is set (max 60 chars)
- [ ] `meta_description` is set (max 160 chars)
- [ ] `meta_keywords` has relevant terms
- [ ] `og_image_url` has a social sharing image
- [ ] `is_published` is `true`

**Command to check per-page SEO:**
```bash
curl -s "https://xzdvtzdqjeyqxnkqprtf.supabase.co/rest/v1/website_pages?tenant_id=eq.5443b130-cc28-45af-a420-cd500b288890&select=slug,meta_title,meta_description,is_published" \
  -H "apikey: $(grep SUPABASE_ANON_KEY lib/shared/config/supabase_config.dart | cut -d\"'\" -f2)" | jq '.'
```

---

# 🔐 AUTHENTICATION, ROLES & PERMISSIONS

**Traceability and granular access control are core to this ERP.**

## 1. Role System (`user_profiles`)
Users are assigned roles in the `user_profiles` table. Logic must respect these hierarchies:
- **`owner`**: Full access to everything in tenant. Can manage subscription.
- **`admin`**: Full access to tenant operations.
- **`manager`**: Can override limits, approve voids, view sensitive financial reports.
- **`employee`**: Standard operational access (POS, Workshops, CRM).
- **`mechanic`**: specialized access for Work Orders and Maintenance.

**Checking Roles:**
- In SQL: `EXISTS (SELECT 1 FROM user_profiles WHERE user_id = auth.uid() AND role IN ('admin', 'manager'))`
- In Flutter: `context.read<AuthProvider>().role`

## 2. Traceability Requirements (Audit Trail)
Every action must be traceable to a specific user. Anonymous operations are forbidden for business data.

### Database Columns
**ALL** transactional and business logic tables (invoices, payments, work_orders, stock_movements, chats) MUST have:
- `created_by uuid references auth.users(id) default auth.uid()`
- `updated_by uuid references auth.users(id)` (if mutable)

### Performance & Metrics
We key analytics off these columns. When building features:
- **Sales by User**: Aggregated from `sales_invoices.created_by`.
- **Productivity**: Tasks/Work Orders completed by user.
- **Commissions**: Calculated based on `created_by` or dedicated `sales_rep_id` column.

## 3. Permission Implementation Layers
1. **RLS (Row Level Security)**:
   - **MANDATORY** for Tenant Isolation (`tenant_id`).
   - Used for basic "Employee vs Customer" data visibility.
2. **RPC / Database Functions** (`SECURITY DEFINER`):
   - **CRITICAL**: Checks roles explicitly inside the function.
   - Example: `delete_conversation` allows Participants OR Admins.
   - *Never rely on RLS alone for destructive RPCs.*
3. **UI State (Flutter)**:
   - Hide/Disable buttons based on role.
   - Use `PermissionGate` widgets where available.

## 4. Best Practices for New Features
1. **Never trust the client**: Verify permissions in the backend (RLS or Function).
2. **Auto-fill User**: Use `default auth.uid()` for `created_by` in new tables.
3. **Log Destructive Actions**: Deleting invoices, voiding payments, or changing critical configs must be logged to `activity_logs`.
4. **Explicit Overrides**: If a regular user needs to perform a Manager action, implement an "Admin Override" flow (ask for admin PIN/Credentials).

Creation attribution shown in an operational notification must come from a
server-owned actor column on the source record. Persist its tenant-safe display
name in the notification's durable `data` payload at insert time; timeline rows
must not issue per-record identity reads. Legacy rows without authoritative
actor evidence remain unknown and must never be named by inference.

Daily Briefing counters are active-source projections, not raw notification
row counts. Each job, received payment, recorded expense, online order, and
stored file contributes at most once by stable source identity and only while
its canonical source remains active. Archive, reversal, deletion, or
cancellation must convert the existing durable `erp_notifications` identity to
its inactive lifecycle type in place, preserving `id`, `created_at`, `read_at`,
and audit payload. The inactive row stays truthful timeline history but never
contributes to the active count or financial total; a reversible restore moves
that same identity back. Keep a shared client-side identity/inactive guard for
mixed-version realtime windows, and backfill stale active types from source
truth rather than hiding duplicates in the widget.

---

# 🧱 Modular Architecture

Each module is independent but shares a unified data layer. Modules include:

- **Sales**: Invoices, payments, discounts
- **Purchases**: Purchase orders, supplier credits, receipts
- **Inventory**: Products, stock movements, warehouses
- **Maintenance**: Work orders, parts used, labor cost
- **CRM**: Customer profiles, bike history, loyalty
- **Accounting**: Chart of accounts, journal entries, tax rules
- **HR (RRHH)**: Employees, contracts, attendance, payroll, planning
- **Website Builder**: Product catalog, online orders, CMS
- **Marketing**: Campaigns, email/SMS, customer segmentation
- **Analytics**: Dashboards, KPIs, sales trends, inventory turnover
- **Settings**: Company info, currency, theme, language, timezone

---

# 🔗 Integration Logic

- Online orders from Website Builder deduct inventory and generate invoices
- Marketing campaigns use CRM data and feed into Analytics
- POS, Website, and Maintenance all sync with Inventory and Accounting
- HR data (attendance, payroll) flows into Accounting
- Analytics pulls from all modules for unified dashboards

---

# 💬 Internal Messaging / WhatsApp-Backed Support Inbox

The customer communication platform inside the ERP should be called **Internal Messaging** or the **WhatsApp-backed support inbox**. In Spanish UI/context, use **Mensajería interna** when naming the module concept.

Architecture rule:
- `WhatsAppService` is a transport layer for WhatsApp Cloud API/manual fallback. It is not the screen-level workflow entrypoint for ERP modules.
- ERP actions such as online order coordination, job updates, invoice follow-up, or customer support handoff must create or resolve an internal support conversation and open it **in the right toolbar's chats** with `RightToolbarService.openChat(conversationId)`; whoever only has a route calls `openChatLink(route)`.
- **Never navigate to `/chat`** (owner, 2026-12-10: «cualquier link a chat interno, tiene que ser abierto en los chats de right toolbar (no el modulo general de chat que practicamente no lo usamos)»). Until that day this section said «route staff into `/chat?conversation=…`», which is why each screen kept taking people out of their work although he had asked for it before. The module is only for who opens it on purpose: the menu and «Abrir mensajería completa». Guard: `test/unit/internal_chat_link_contract_test.dart`.
- Use `MessagingService`, `ChatProvider`, the toolbar inboxes (`QuickMessagesPanel`, `QuickSupplierMessagesPanel`), and `ChatWindow` as the workflow surface. `ChatWindow` is where staff composes/sends the WhatsApp message through the internal UI.
- Preserve business context with `conversation_contexts` / `ensure_whatsapp_conversation_binding` using the existing checked `context_type` vocabulary (`order`, `job`, `invoice`, `bike`, `product`, `customer`) and `context_id`; website online orders use `context_type = 'order'`.
- Do not add direct `WhatsAppService.sendMessage(...)` calls to operational pages just because an action says WhatsApp. If the user should review, edit, or initiate a client conversation, open the internal inbox and optionally prefill a draft there.

Direct transport sends are only appropriate inside the messaging workflow itself or for explicitly approved automated notifications where no staff review is expected.

### Compartir con el ERP y desde el ERP (2026-09-29)

El dueño: «when I select a file/image on my phone, it gives me the option to
share that file/image on the integrated whatsapp» y «input and output… as
normal app do»; después, que la entrada diga WhatsApp, que exista además una
general «Viñabike ERP» con más opciones dentro de la app, y que se compriman
los archivos que pasan el límite.

- **Entrada (Android).** Dos entradas en el menú Compartir para imagen, video,
  audio, PDF, Word y Excel (no texto suelto): «WhatsApp ERP» (directo a los
  chats) y «Viñabike ERP» (menú: WhatsApp, Archivos, gasto, factura de compra;
  los dos últimos por `OcrFileHandoffService`, igual que Archivos). Android las
  agrupa bajo el nombre de la app, «vb-ERP ▾»; la última usada queda sola en
  la fila de arriba. Son `IncomingShareReceiverActivity` y su
  `activity-alias`; el receptor copia lo compartido y trae al frente la
  `MainActivity` que ya existe; recibirlo en `MainActivity` abría un segundo
  motor de Flutter dentro de la tarea de Fotos. `IncomingShareStore.kt` deja
  las copias en `noBackupFilesDir`, **no en `cacheDir`**: Android purgó la
  caché al minuto en el emulador y las fotos desaparecían mientras el operador
  elegía el chat. El lote vive en memoria del proceso; el intent a
  `MainActivity` (exportada) no lleva rutas, para que otra app no pueda hacer
  que el ERP «comparta» sus propios archivos internos. HEIC y fotos de más de
  5 MB se pasan a JPEG ≤ 5 MB antes de llegar a Dart.
- **Compresión, no rechazo.** Lo que pasa el tope de WhatsApp se achica en vez
  de rechazarse, tanto al compartir como al adjuntar en el chat: fotos en Dart
  (`MediaCompressor.compressImage`, cualquier equipo) y videos en Android
  (`VideoCompressor.kt`, Media3 1.5.1: H.264 con la tasa que cabe según la
  duración, lado corto 720 o 480, `.mov`/`.webm` salen `.mp4`; si ni con la
  tasa mínima cabe, dice cuánto puede durar). Media3 entrega a los efectos el
  cuadro ya girado; 1.5.1 no tiene `Presentation.createForShortSide`. Un PDF
  no se comprime. Archivos guarda siempre el original.
- **Elegir el chat no envía.** `IncomingSharePage` (host global
  `IncomingSharePrompt`, junto a `AndroidUpdatePrompt`) ofrece «Guardar en
  Archivos» o un destino; los archivos entran al compositor de ese chat con
  `ChatProvider.offerComposerAttachments` —una oferta que toma el `ChatWindow`
  visible, una vez— y el operador escribe y envía. No se usa
  `saveComposerAttachments`: un chat ya abierto no relee ese borrador y al
  cerrarse lo pisa. La validación es la misma del adjunto
  (`MessagingAttachmentService.validateBeforeRead`).
- **Destinos: todos los cruces (2026-09-29).** La primera versión ofrecía sólo
  los chats que ya existían —8 de clientes y 9 de proveedores, frente a 486
  clientes con teléfono— y el dueño lo leyó como «sólo proveedores».
  `ShareDestinationSliver` (`ShareDestinations`) es la lista única de
  «Compartir» y de «Reenviar» (`ChatForwardPage`): chats de WhatsApp y del
  equipo, cualquier cliente o proveedor con teléfono aunque no tenga chat
  (clientes al buscar, también por RUT; proveedores listados en «Proveedores»,
  también por vendedor) y un número que no es de nadie. Un destino sin chat lo
  abre `ChatProvider.openWhatsAppConversationForHandoff` sin escribirle ni
  cambiar el chat activo, y devuelve el id sólo cuando la bandeja ya lo
  cargó. Lo que ya tiene chat no se repite como ficha, comparando con el
  número **del vínculo** (`external_phone_number`, al que escribe el hilo): el
  teléfono de la bandeja es el de la ficha, y con él una ficha cuyo número
  cambió quedaba escondida tras el hilo del número viejo. Un número nuevo sólo
  si es celular chileno: `_normalizeWhatsAppPhone` le antepone 569 a
  cualquier otro y lo vuelve otro número. El directorio filtra por taller
  porque la caché de `CustomerService` sobrevive a un cambio de cuenta.
  Reenviar dejó de enviar directo: deja archivos y texto en el compositor del
  destino, igual que compartir; con varias fotos, cada una conserva su
  leyenda (`PendingChatAttachment.caption`), y lo que no cabe en los 8 del
  compositor espera en la oferta hasta que se envíe lo anterior.
- **La ventana de 24 h manda.** Meta rechaza archivos a quien no escribió en
  las últimas 24 h, y casi todos los chats de clientes están así. La lista lo
  marca con un punto (`whatsapp_conversation_bindings.last_inbound_at`, una
  lectura por lote con `tenant_id`) y `ChatWindow._sendPendingAttachments` ya
  no sube archivos con la ventana cerrada: abre el saludo autorizado, igual que
  el texto, y los archivos esperan en el compositor. La decisión usa el
  vínculo (espera su consulta si aún no llega), no sólo los mensajes en
  memoria. Mandar un archivo sin que
  respondan exige una plantilla con encabezado de documento o imagen, que hoy
  no existe (`whatsapp-send` sólo arma encabezado de documento para acciones
  interactivas de confianza).
- **Salida.** `lib/shared/utils/file_share.dart` entrega archivos al menú
  Compartir del sistema (Android, iOS, macOS; Windows y web siguen con
  Descargar): visor de adjuntos del chat, selección de mensajes del chat, y
  Archivos (fila, vista previa y ejecutor). En Android es la única salida real
  hacia otra app: «Descargar» deja el archivo en la carpeta privada del ERP.
- **iPhone:** la entrada exige una Share Extension (target nuevo, App Group y
  firma de equipo pagado) y hoy no hay distribución iOS; la salida ya funciona
  en cuanto exista una build de iOS.

## WhatsApp Cloud API Business Profile

The ERP currently uses a real WhatsApp Cloud API business number as the app-wired messaging face for Viñabike:

- active `whatsapp_channels` row for Viñabike production tenant `5443b130-cc28-45af-a420-cd500b288890`
- display name in ERP: `Viñabike Oficial`
- Cloud API display phone: `+56 9 4188 4520`
- Meta verified name as of 2026-06-10: `Viñabike`
- phone number id: `1107058485829123`
- WhatsApp Business Account id: `912031294920516`
- status as of 2026-06-10: `CONNECTED`, quality `GREEN`, messaging tier `TIER_250`, platform `CLOUD_API`

This Cloud API number is a WhatsApp Business Platform number, but its public profile is separate from the physical Chile SIM logged into the WhatsApp Business app. Do not assume avatar, catalog, about text, address, or website automatically carry over from the physical phone. Treat the Cloud API number as the primary ERP-managed business inbox and configure its profile deliberately through Meta/Graph API.

**Blue badge (read in WhatsApp Manager and Business Suite on 2026-11-07).**
- **The Cloud API number:** Meta documents only one route to the badge, the free «Cuenta de empresa oficial» (Official Business Account) request under Phone numbers › Perfil.
- **Why its button is disabled:** it shows «Amplía los límites de tu negocio…» while the portfolio limit is 250 business-initiated conversations per 24 h. Two things raise the limit to 2,000:
  - finishing Meta's Business Verification of the legal entity NEWEN SPA (Configuración › Centro de seguridad). It was started on 2026-07-22 and never finished. It is the owner's to finish because it needs the company's legal identifiers and documents;
  - or reaching 1,000 unique customers in 7 days; that week had 24.
- **Corrección 2026-11-09 — NEWEN SPA is verified (approved 2026-11-08, the same day it was sent), and the limit is 2,000.**
  - **What passed:** the SII Carpeta Tributaria Personalizada (only «Sucursales»), with the address typed in Meta letter by letter as the SII domicile («Agua Santa LC 17»).
  - **What had failed before, each time for the address and not the document type:** the company statute (commune only), the municipal permit (second half of 2026 without the street number, first half expired) and utility bills in the previous tenant's name.
  - **The next tier:** 10,000 needs 1,000 unique customers in 7 days; the week to 2026-11-09 had 25.
  - **Verification unlocked neither Direct Send nor Instagram replies.** Direct Send goes by tier (see `docs/architecture/whatsapp-direct-send.md`). Instagram replies need App Review, see «Instagram and Messenger replies» below.

**Instagram and Messenger replies (`meta-send`, 2026-11-09).**
- **Send through the Page, never the Instagram id.** The channel is connected with Facebook Login for Business and stores the Page access token for both providers. Messenger posts to `/{page-id}/messages`; Instagram posts to `/me/messages`, which that token resolves to the linked Page.
  - Until v24, `meta-send` posted Instagram replies to `graph.facebook.com/{instagram-id}/messages`, and Graph answered (#100) subcode 33, «Object with ID … does not support this operation».
  - It was the only reply the ERP ever attempted, on 2026-10-16, while receiving worked: 20 messages from 8 people since 2026-07-22.
  - `/{ig-id}/messages` belongs to the Instagram Login API on graph.instagram.com with an Instagram user token, which this integration does not hold.
  - Regression test: `supabase/functions/_shared/meta_send_request_test.ts`.
  - **Verified 2026-11-09 with v24:** the owner wrote to @vina.bike from his personal Instagram, and the ERP's reply finalized with Meta's message id at 17:11 UTC. The echo and the read receipt arrived about 20 s later. His account counts as a person with a role on the app, so Standard Access is enough for tests and for the App Review video.
- **Replying to customers needs Advanced Access.** Meta: apps with Standard Access can send only to people who have a role on the app.
  - `instagram_manage_messages` shows «Listo para la prueba» (Standard).
  - App Review held an unsent request with ten permissions: `pages_*`, `business_management`, `instagram_basic`, `instagram_manage_messages`, `instagram_manage_comments` and `public_profile`.
  - **Trimmed on 2026-11-09 to `instagram_manage_messages`, `instagram_basic` and `public_profile`.** Advanced Access matters only where the other party has no role on the app, which here means the customers who receive a reply. The people who log in are the business's own admins, and they have roles, so the `pages_*` and `business_management` grants keep working at Standard Access. Each permission also needs its own screencast.
    - `pages_read_user_content` and `instagram_manage_comments` showed «0 de 1 llamadas de prueba a la API necesarias». The ERP only receives comment webhooks and never calls those APIs, so the request could not be sent with them.
    - Messenger had zero webhook events since the 2026-07-22 connection, so `pages_messaging` had nothing to show.
    - Revisar › Pruebas lists each permission's test-call state; a call can take 24 h to appear and counts for 30 days.
  - **Data handling answers in the draft:** processors are Supabase, Inc. (Brazil and United States; the project runs in `sa-east-1`), Google LLC (Firebase Cloud Messaging) and Apple Inc. (APNs). The two push services carry the sender's name and a preview of each new message (`push-notification`). The controller is NEWEN SPA, Chile. No AI service reads Meta conversations.
  - App Review requires the verified business, which the app's Revisar › Verificación has shown as «Verificado» since 2026-11-08.
  - The «Human Agent» feature (replying up to 7 days after the customer's message with the `human_agent` tag) is reviewed separately.
  - Submitting the request to Meta needs the owner's explicit yes.
- **What App Review asked for before the reviewer step (filled 2026-11-09, with the owner's yes):**
  - **Category:** «Negocios y páginas».
  - **Terms and data deletion URLs:** `https://vinabike.cl/terminos` and `https://vinabike.cl/privacidad`. They had pointed to facebook.com.
  - **Privacy page:** a seventh FAQ item, «Mensajes por Instagram, Facebook y WhatsApp», added in the site editor.
  - **A Website platform.** Without one, «Instrucciones para revisores» stays locked.
  - **The site URL must share a domain with «Dominios de la app».** A site URL of `project-vinabike.web.app` was refused while the app domain is `xzdvtzdqjeyqxnkqprtf.supabase.co`, where the OAuth callback lives. So the site URL is `https://xzdvtzdqjeyqxnkqprtf.supabase.co/`, and the app domain was left alone so the connection keeps working.
- **The app icon must not have a white background** (corrected 2026-11-09; an earlier note blamed the agent's session).
  - Meta refuses an icon whose background is white. In Chrome the only sign was error 1357032 («Se produjo un error / Actualiza la página…»), four times from the agent and once more by hand from the owner.
  - Edge showed the real reason: «La imagen contiene un fondo blanco … Usa un fondo transparente».
  - The ERP's icon sources (`assets/images/app_icon_source.png` and the iOS 1024) are fully opaque on white despite carrying an alpha channel.
  - What saved: the same mark with the white made transparent. Each pixel is treated as solid navy, B grey or wrench grey blended with white, so the edges stay smooth. It sits on a transparent 1464 px canvas, so Meta's default crop (about 70 %) yields 1024 px.
  - Cost: about an hour across two rounds before anyone saw the real message.
- **Reauthorizing failed once the app was live (fixed 2026-11-09).**
  - **Symptom:** «Reautorizar en Meta» ended in `system_user_required_scopes_missing`.
  - **Cause:** Meta no longer gives `business_management` to the Business Integration system user while that permission has Standard Access. The callback required all nine scopes; the token carried the other eight.
  - **Fix:** `meta-oauth` requires `REQUIRED_SYSTEM_USER_SCOPES`, which is every scope but `business_management`. That scope is still requested, and no ERP call uses it. The function now logs the names of any missing scope.
  - **After the deploy:** both channels reauthorized, «Conectado» until 2027-01-08. The system-user token lasts 60 days, so «Autorización vencida» comes back every 60 days and the fix is another reauthorization.
- **The callback page shows raw HTML (pending).** Supabase serves an Edge Function's HTML on `*.supabase.co` as plain text. So after the Facebook dialog, the popup shows the page's source instead of a «connected» message. The connection is saved anyway. The fix is for `meta-oauth` to redirect to the ERP instead of answering HTML.
- **The App Review request, sent 2026-11-09 at 22:00 PST (06:00 UTC on the 10th):**
  - **Permissions:** `instagram_manage_messages` and `instagram_basic` each carry an English description and the same screen recording: `vinabike-erp-instagram-messaging.mp4`, 140 s with English captions.
  - **Reviewer instructions:** it is an internal tool, and no reviewer login is given because the ERP holds customer data. The recording is how to see the flow. A DM to @vina.bike reaches the inbox. «Is Facebook Login integrated»: Sí.
  - **Data handling, as sent** (Meta's page says it pre-fills these answers from the app's last submission). Processors: Apple (APNs), Google (FCM) and Supabase. Controller: NEWEN SPA, Chile. No data given to authorities for national-security requests. Policies for authority requests: «Ninguna de las anteriores».
  - **State: APPROVED (read 2026-11-26).** Revisar › Revisión de la app shows «Solicitud aprobada» with `instagram_manage_messages`, `public_profile` and `instagram_basic` each «Aprobado». The alert «Your App Review results are ready» arrived that afternoon, on day 17 of the 20 Meta quotes. The same card labels the request «Fecha de envío: 26 de noviembre de 2026 at 22:02 PST», which is neither the real submission (9-nov) nor a time that had already passed. Read that line as the date of the decision, not the submission.
    - **Replies to customers already worked the day before.** On 2026-11-25, `meta_outbound_send_attempts` shows four replies to a customer conversation (not the owner's test conversation 6e17ae34) as `finalized` with Meta message ids. The customer read them and answered.
    - **What is left: Meta's 24-hour window.** Without the «Human Agent» feature (7 days, tag `HUMAN_AGENT`), which was never requested, a reply only goes out within 24 hours of the customer's last message. Requesting it is a new App Review submission and needs the owner's yes.
  - **Where the answer shows:** Revisar › Revisión de la app, the app's «Bandeja de entrada de alertas», and the developer account's email.
  - **Who ticked the boxes:** Claude, in the owner's name, after his literal phrase. Each permission's «Empezar» hides one «Confirma que cumplirás con el uso permitido» box, and the draft saves without them.
  - **A general delegation is not enough for those boxes (2026-11-09).** The owner had to leave and wrote «no puedes hacerlo tú?». Claude's auto-mode classifier denied the first click on the checkbox with «Consent Given For The User»: a certification made in the owner's name needs his explicit words for that exact act. He then sent the phrase Claude proposed, «Sí, marca las tres casillas de uso permitido en mi nombre y envía la solicitud a revisión de Meta», and every click passed. So do not promise «lo hago yo» for a consent box: leave the form open on the box and ask for the literal phrase in the same message. The round trip cost about 40 minutes with the owner away.
  - **The send dialog has a fourth confirmation** that nobody had seen before reaching it: the request is subject to Meta's Platform Terms and Developer Policies. «Enviar» stays disabled until it is ticked. It was ticked as part of the send the owner had ordered, and reported to him. Next time, name it in the phrase.
- **What Meta asks of an app that answers its own Instagram account** ([its guide](https://developers.facebook.com/docs/messenger-platform/instagram/app-review/apps-for-your-own-business)):
  - The description says whether the app is automated or a custom inbox. Ours is a custom inbox («Live Agent»). It also says how to start a conversation.
  - The recording shows how a conversation starts and how the app processes a message. Where the app has them, it also shows quick replies, rich media and messages the sender unsent.
  - **The ERP ignores `is_deleted`:** a message the customer unsends stays in the inbox. If the review objects, that is the first thing to build.
- **Reviewers and Standard Access:** a reviewer's DM to @vina.bike reaches the inbox. Our reply to an account without a role on the app fails until Advanced Access is granted, and the reviewer instructions say so.
- **Photos from the ERP to Instagram and Messenger (`meta-send` with `attachmentId`, migration `20261126230000`).**
  - **The path:** the chat reserves and uploads the photo like any file (`chat-attachments`), then calls `meta-send` with `attachmentId` instead of `message`. `begin_meta_outbound_media_send` checks the reservation (this person's, still reserved, canonical path, JPG/PNG/GIF, ≤ 8 MB, object uploaded with that size and type) and the same 24-hour window as text. The function signs a 10-minute link to the private object and posts `{attachment:{type:"image",payload:{url}}}`. On Meta's id, `finalize_meta_outbound_send` writes the `image` bubble (content «Imagen enviada», the private reference in metadata) and attaches the reservation in the same transaction.
  - **Meta takes no caption with a photo**, on either channel. The chat sends the composer text as its own message right after every photo arrived, and says so in the tray.
  - **The trusted-transport guard refused the image.** `enforce_messaging_tenant_consistency()` admitted only outbound `text` into a Meta conversation, so the first finalize failed with 42501 «Meta conversations require trusted provider transport». Inbound media (2026-11-10) had sidestepped it: insert the text, update to `image` later. Outbound widens the guard instead: an image is trusted only as the accepted photo attempt's own `attachment_id`. pgTAP `meta_outbound_photos.sql` proves a text attempt cannot write an image and a photo attempt cannot write another file's.
  - **The live body of that guard is not the one in `20260721233000`** (see «Un archivo de migración no es el cuerpo vivo» in `docs/development/AGENT_DATABASE_CONTRACT.md`).
  - **An uncertain photo does not lock the composer.** A WhatsApp file with an unknown outcome stays in the composer until its durable row arrives. A Meta photo has no such confirmation, so it stays as an uncertain bubble like a text, and a recovered attempt reads «Foto: archivo.jpg» (`list_meta_outbound_send_receipts.attachment_id`).
- **An Instagram or Messenger contact gets its name from a separate Graph request (2026-11-09).**
  - **Symptom:** the inbox titled every conversation «Instagram • 1B5849» (owner: «por qué se ven con ese código raro y no con el nombre del cliente?»). 9 of 10 conversations had the code.
  - **Cause:** Meta's messaging webhook carries only the sender's scoped id. `meta-webhook` had passed `p_contact_name: null` and `p_username: null` since 2026-07-22, and nothing called the User Profile API (`GET /{IGSID}?fields=name,username` with the Page token).
  - **Fix (migration `20261110060000`, `_shared/meta_contact_profile.ts`):** after it stores its events, the webhook names the account's contacts in `EdgeRuntime.waitUntil`:
    - `claim_meta_contact_profiles_due` picks up to 3 contacts with no name that were not asked in the last 24 hours, and stamps the attempt;
    - the Graph answer goes to `record_meta_contact_profile`, which fills the service-only binding and the conversation title. A title an operator wrote is kept.
  - **The webhook alone left every existing conversation with its code (2026-11-10).** The request ran only when an event of that account arrived, and none did for five hours. The owner had to ask a second time: «y qué pasa con los mensajes que ya se enviaron de insta? … aún veo los mismos códigos raros». A fix that acts on the next event does not reach the rows the owner is looking at; the same round needs the path that does.
  - **A schedule asks too: the sweep of a Meta channel (migrations `20261110080000` and `20261110100000`, function `meta-channel-sweep`).** It names the conversations that already existed, fetches the files messages are missing (next block), retries a refusal a day later and an outage on the next run, with no message needed.
    - `vinabike_meta_channel_sweep` runs `dispatch_meta_channel_sweeps()` at minutes 7, 22, 37 and 52. It posts only for an active channel with a contact due (`meta_contact_profile_due`) or a file due (`meta_message_media_due`), the same rules the claims read, so a quiet account costs two reads and no request.
    - It authenticates like the WhatsApp outbox, with no shared secret: the database mints a single-use ticket per channel, keeps its hash in the service-only `meta_channel_sweep_tickets` for 2 minutes and posts `{channel_id, token}`. The function redeems it with `redeem_meta_channel_sweep_ticket` before anything is claimed or Meta is asked. Without the ticket it answers 403.
    - A sweep claims up to 10 contacts and 5 files. Its answer is counts and codes, and stays some hours in `net._http_response`:

      ```sql
      select status_code, left(content, 220), created
      from net._http_response
      where content like '%"provider":"instagram"%'
      order by created desc limit 3;
      ```
    - `meta_channel_sweep_runtime.enabled = false` stops it.
    - **`meta-contact-profiles` is still deployed and inert.** It was the first version of the sweep (2026-11-10, two hours); `20261110100000` dropped the RPC it redeems with, so it answers 403 or 500 and touches nothing. `scripts/supabase_cli.sh functions delete` refuses without `VINABIKE_SUPABASE_DESTRUCTIVE_CONFIRM`, which needs the owner's decision. Its source is the `meta-channel-sweep` of today with the media half removed; it was never committed under its own name.
  - **What is shown:** the name, else `@username`, else the code.
  - **Message metadata stays pseudonymous, on purpose.** `supabase/tests/meta_messaging_integration.sql` requires an inbound Meta message to carry `contact_label` with the code and no `contact_name`, `username` or raw id. The reason is written nowhere, so the contract was kept. Two attempts that put the name in the message failed those tests, about 15 minutes each. So every surface that names a Meta contact reads the conversation title:
    - the bubble (`_resolveIncomingSenderName`);
    - the in-app notice (`incomingMessageNotificationTitle`);
    - the push (`push-notification/external_sender_name.ts`).
  - **The app never reads the binding:** `meta_conversation_bindings` is service-only (`meta_messaging_frontend_contract_test.dart`).
  - **A reopened conversation keeps the name:** `ensure_meta_conversation_binding` titles the new conversation of a known contact with its stored name.
  - **Meta answers under Standard Access for people without a role on the app (verified 2026-11-10 07:07 UTC, with the app review still in progress).** The first scheduled run answered `claimed 9, resolved 9, errors []`: 10 of 10 conversations have a name and none shows a code. The owner's debug session showed the names without a restart, because `conversations` is in the realtime publication.
  - **A refusal** leaves a code in `profile_error` (`graph_<code>` or `graph_<code>_<subcode>`) and is asked again a day later. To read the state:

    ```sql
    select count(*) as contacts,
      count(*) filter (where contact_name is not null or username is not null) as named,
      count(*) filter (where profile_checked_at is not null) as asked,
      string_agg(distinct profile_error, ', ') as reasons
    from meta_conversation_bindings
    where tenant_id = '5443b130-cc28-45af-a420-cd500b288890';
    ```
- **A photo, video, voice message or file sent by Instagram or Messenger is stored like a WhatsApp file (2026-11-10).**
  - **Symptom:** the bubble said «Imagen recibida» and nothing else (owner: «la imagen no llegó»).
  - **Cause:** since 2026-07-22 `ingest_meta_message` kept remote media as a text placeholder («not hydrated … in this MVP»). The webhook dropped the URL Meta sends and nothing downloaded the file.
  - **Fix (migration `20261110100000`, `_shared/meta_message_media.ts`):** the file goes into the private attachment registry and the message becomes the `image` or `file` bubble every app version already draws. No app release was needed.
    - The webhook downloads from the URL in the event (`attachments[].payload.url`). The parser carries that URL on a non-enumerable `media` property of the event, so it never reaches `payload`, a log line or the database.
    - The sweep asks Meta for the message by its id (`GET /{mid}?fields=attachments`, Page token in the header) for what the webhook missed and what arrived before. Meta answers only for the 20 newest messages of a conversation.
    - Downloads go only to Meta's CDN (`fbsbx.com`, `fbcdn.net`, `cdninstagram.com`, over HTTPS), redirects only to those hosts, and the Page token never travels to the CDN.
    - The stored type comes from the bytes: the CDN answers photos as generic downloads.
    - `attach_meta_message_media` reads the stored object back (size and type) before it registers the file and changes the message, in one transaction. One file per message: when Meta sends several, the first is kept and its caption says where the rest are.
    - State lives on the service-only event row: `meta_webhook_events.media_attached_at`, `media_checked_at`, `media_attempts` (8 at most) and `media_error`.
    - A story, a reel, a shared post or a view-once photo is not a file: it stays a placeholder.
  - **Verified 2026-11-10 07:37 UTC:** the first sweep after the deploy answered `media: claimed 3, attached 3`. The 3 photos customers had sent since 2026-10-23 are JPEGs of 76 to 205 KB in the registry. The owner's debug session drew the photo in the open conversation without a reload. The Graph read of a stored message works under Standard Access, as the profile read does.
  - **Not seen with a real event yet:** the webhook's own download. If the CDN refuses it, `media_error` keeps `download_<status>` and the next sweep fetches the file through Graph. To read the state:

    ```sql
    select payload->>'message_type' as type, count(*),
      count(*) filter (where media_attached_at is not null) as stored,
      string_agg(distinct media_error, ', ') as reasons
    from meta_webhook_events
    where tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
      and event_type = 'message' and direction = 'inbound'
    group by 1;
    ```
- **`functions download` into the repo overwrites uncommitted function edits (2026-11-09).** It was about to replace an edited `meta-webhook/index.ts`; Claude's classifier stopped it («Irreversible Local Destruction»). To compare a deployed function with git, download it into an empty folder (see «To see which files a deployed function carries») and compare each file with `git show HEAD:<path>`.
- **How the recording was made:** see «Grabar un video para una revisión» in `docs/development/AGENT_MACOS_APP_CONTROL.md`.
- **After the request:** Meta judges whether the brand is «auténtica y destacada». A denial means waiting 30 days to ask again.
- **Do not open the verification from that card:** «Continuar» opens a wizard whose close button warns that progress may be lost, and the Chrome extension could not close the tab afterwards. Read the state from the card instead.
- **Paid Meta Verified:** Business Suite › Configuración › Meta Verified sells it for Facebook, Instagram and the WhatsApp Business app (its plans list linked devices and verified channels). This portfolio is offered Standard 3,803, Plus 17,773, Premium 53,327 and Max 177,767 CLP a month.

Current public profile fields set through Graph API on 2026-06-10:

- category / vertical: `RETAIL`
- about: `Tienda y taller de bicicletas en Viña del Mar.`
- description: `Venta, reparación y mantención de bicicletas, repuestos y accesorios en Viña del Mar.`
- address: `Álvarez 32, Local 17, Viña del Mar, Chile`
- email: `contacto@vinabike.cl`
- website: `https://vinabike.cl/`
- avatar/profile image: uploaded from `.github/Logo Viñabike Fondo Blanco Canva 2.jpeg`

Operational helper:

- `supabase/functions/whatsapp-profile-admin/index.ts` can inspect and update the WhatsApp Business Profile using the server-side `WHATSAPP_ACCESS_TOKEN`; it avoids exposing the Meta token locally.
- Deploy with: `scripts/supabase_cli.sh functions deploy whatsapp-profile-admin --project-ref xzdvtzdqjeyqxnkqprtf --no-verify-jwt`.
- Protect invocations with `WHATSAPP_PROFILE_ADMIN_TOKEN` in Supabase secrets, or the service-role bearer when used by trusted agents only. Never expose either token in chat or checked-in files.
- Use `inspect` before changing profile data, and only update public business facts that are already verified from `website_settings`, Google Business data, or explicit user instruction.
- Profile text fields and website can be updated with Graph API. Avatar/profile image updates use the same helper's `upload_profile_picture` multipart action, which performs Meta's resumable upload flow to get a `profile_picture_handle` before updating the WhatsApp Business Profile. Catalog/commerce setup may still need WhatsApp Manager/Commerce Manager configuration; do not claim catalog setup is done after updating profile fields only.

Approved customer templates observed on 2026-06-10 include `seguimiento_presupuesto_bicicleta`, `bicicleta_lista_retiro`, `actualizacion_servicio_bicicleta`, and `seguimiento_servicio_bicicleta` in `es_CL`. The operational supplier family submitted to WABA `912031294920516` on 2026-08-14 is `proveedor_presentacion_nuevo_numero_v1`, `proveedor_saludo_v1`, `proveedor_retomar_contacto_v1`, `proveedor_consulta_novedades_v1`, and `proveedor_pedido_pendiente_v3`, all in `es_CL`. The first four are Marketing; the final pending-order template was submitted as Utility with automatic category changes disabled. They were still `PENDING` on the immediate Graph read-back. `proveedor_compra_pendiente_v1` and `proveedor_pedido_pendiente_v2` are superseded provider artifacts and must never be exposed by an ERP picker; their Graph deletion currently requires WABA owner/shared-business permission that the server token does not hold. **Corrección 2026-08-27:** fuera de la ventana de 24 h, una plantilla `APPROVED` sigue siendo obligatoria para Marketing, pero ya no para los casos Utility registrados que salen por Direct Send. El servidor reconstruye esos cuerpos desde el catálogo cerrado, intenta `category=utility` y conserva la plantilla clásica como respaldo automático; jamás acepta que el cliente marque texto libre como Utility. Ver `docs/architecture/whatsapp-direct-send.md`.

`supabase/functions/whatsapp-template-manager/index.ts` owns the exact server-side definitions and can list or submit them without exposing `WHATSAPP_ACCESS_TOKEN` to Flutter. New definitions default to `allow_category_change=false`; a category mismatch must be explicit rejection, never a silent Marketing conversion. Authenticated tenant users may list live review state for the composer, while deployment/deletion actions remain owner/admin/manager-only and Graph may impose stricter WABA asset permissions. The supplier picker is the shared `ChatWindow` picker used by every supplier-messaging host. It must scope to the supplier family. Marketing options confirm live Meta state on every opening and immediately before sending, and only `APPROVED` may send; registered Utility options remain reviewable and enabled because Direct Send owns their generated template, with the classic template only as fallback. It resolves `{{1}}` from `suppliers.sales_rep_name` and then `contact_person` without falling back to the company name, and resolves `{{2}}` only for the introduction from the signed-in employee identity. Every customer and supplier template greets with the recipient's given name rather than their surname; the shared formatter preserves compound given names such as `José Luis` and `Juan Pablo`, while the full canonical name remains the independent WhatsApp binding and inbox identity. `whatsapp-send` enforces the same rule on the body parameter and durable caption before Graph submission, so a stale client cannot reintroduce the surname. Keep the binding independent from body parameters so a familiar greeting cannot rename the thread.

**Meta reviews a new template in about a day (measured 2026-11-05 to 2026-11-08).**
- The `taller_*_v1` templates were created on 5 Nov at 15:26 and approved around 14:30 on 6 Nov.
- Seven templates were created on 7 Nov between 6:18 and 7:47. Four were approved at 5:51 on 8 Nov and the other three before 8:57.

So a notice test that needs new templates is planned for the next day. `whatsapp_template_reviews` refreshes every 30 minutes. The test procedure, the delay before each notice goes out and the yearly review-request limit are in `docs/development/AGENT_VISUAL_WORKFLOW.md` under «Probar los avisos del taller por WhatsApp de punta a punta».

**On a card, `metadata.status` is the customer's answer, never the send (2026-11-08).**
- On an `action_request` message, `status` goes from `pending` to `accepted` or `declined`, together with `responded_at`. `apply_whatsapp_job_action`, `respond_to_action_request` and the ERP chat card read it.
- The send state has its own keys: `whatsapp_status`, `external_status`, `pending` and `outcome_unknown`.
- Until 20261108145200, `finish_whatsapp_outbox_v1` also wrote Meta's send «accepted» into `status`. The first card sent through the outbox (PG-00672) therefore refused the customer's «Aprobar presupuesto» as already answered, while the ERP chat showed «Presupuesto Aprobado» with nobody having approved it.
- No WhatsApp approval had ever applied in production before that day (zero `whatsapp_job_action` receipts), so nothing had exercised this path.
- A second tap of the answer already recorded is the same decision, not a refusal (20261108200000). `apply_whatsapp_job_action` answers it as `duplicate` and `repeated_answer`, with its own receipt and without touching the job. A different answer after the recorded one is still refused. Before this, a customer's double tap raised, the webhook answered 500, and Meta was asked to retry something that could never pass. Regression test: `supabase/tests/whatsapp_repeated_tap.sql`.

Any new writer of message metadata keeps the two apart. The regression test is `supabase/tests/whatsapp_outbox_action_card.sql`; it runs against the production shape.

**A refused tap reaches the bell instead of getting lost (`whatsapp-webhook` v137, 2026-11-08).**
- When `apply_whatsapp_job_action` refuses a tap for a business reason (SQLSTATE 23514, 42501, 22023 or P0001), the webhook does three things:
  - marks the customer's message with `action_rejected`, `action_rejection_code` and `action_rejection_detail`;
  - upserts one `whatsapp_job_action_refused` notification per job, which opens the job;
  - answers 200.
- Before, it answered 500 and counted on Meta to redeliver. Meta did not, in the 2½ hours after the PG-00672 fix, and WhatsApp had already greyed out the button.
- Any other failure keeps the 500, so a redelivery can still apply it: timeout, serialization, connection or PostgREST.
- The classification and the workshop wording are in `supabase/functions/_shared/whatsapp_job_action_refusal.ts`.
- The ERP chat does not show `action_rejected` on the customer's message yet.

**A customer message puts the person first, not the job number or the money (owner, 2026-11-08).** He rejected «Hola Test, te enviamos el presupuesto de tu trabajo PG-00673 por $4.000. ¿Lo apruebas?» with: «para de centrarte tanto en que lo más importante es el número de trabajo… a un cliente le importa una mierda eso… el contacto humano con el cliente es lo primero». So a notice names the customer's bike (`workshop_notice_item_internal`), and the job number and amount live in the PDF, the account page and the buttons. The quote invites the customer to review it calmly and raise changes before approving.
- **Human-voice templates (20261108210000).** `taller_recibida_v3`, `taller_presupuesto_pdf_v2`, `taller_lista_v4`, `taller_entregada_pdf_v2` and `resena_google_v3` were sent to Meta on 2026-11-08. The base prefers each one as soon as Meta approves it as UTILITY, and until then the previous template keeps going.
- **Automatic replies (20261108220000).** «Aprobar presupuesto» answers with a thank-you once it applies (`apply_whatsapp_job_action`). «Tengo una consulta» (payload `respuesta:1` on a quote card) answers with an invitation to write (a trigger on `messages`). Both are plain messages inside the 24-hour window the tap opens, so they need no template. They are queued as whoever runs the job, and a failure never undoes the tap.
- **Catalog keys.** The outbox keeps only its own metadata keys, so a reply is found by `client_message_id` (`card-reply:<wamid>`), not by custom keys.

**WhatsApp turns a quick-reply button off after the first tap (seen 2026-11-08).** On the owner's Android phone, «Aprobar presupuesto» went grey after one tap while «Tengo una consulta» stayed active. A customer therefore cannot repeat a tap the ERP lost or refused; the next step needs a new card. A new quote card needs a new job or a new quote notice, because `workshop_customer_notices_once` allows one notice of each kind per job and `quote_ready` goes out only while the job is in `ESPERANDO_APROBACION`. In the PG-00672 test, a refused tap therefore ended the test. I had told the owner to tap again on the same card, which was wrong.

**The quote is approved in two taps (20261202200000, owner, 2026-12-02).**

Why:
- With the v2, «Aprobar presupuesto» approved at the first tap. «algunos aprietan el mensaje para ver el presupuesto y sin querer marcan aprobado… eso puede generar mucha desconfianza».
- Many customers then wrote that they needed to review it first.
- The owner kept approval in the chat, «pero mejor diseñado», and approved the Claude Design canvas «Presupuesto por WhatsApp» (`AKxpKrjghPj9fvpUuqEsWo`): «ok me parece bien».

How it works:
- `taller_presupuesto_pdf_v3` carries the PDF, the bike and the total, with «Revisar y aprobar» and «Tengo una consulta».
- «Revisar y aprobar» is the `review_quote` action. It never touches the job. It queues the summary as an interactive `confirm_quote` card, child of the template card through `parent_card_message_id`.
- The summary has one line per job line. It shows the wheel side from `service_configuration_data.which_wheel` on a service, the side from `location_key` on a part, plus the wheel size and the price. It ends with the total and «¿Confirmas que apruebas el presupuesto?». Mechanic notes never go out.
- The summary has three buttons:
  - «Sí, apruebo» (`approve_quote`) is the only tap that approves. It also marks the template card approved and answers with the total and the bike.
  - «Todavía no» (`defer_quote`) answers and leaves the summary open.
  - «Tengo una consulta» is `respuesta:1`, the same as on the template.

Where it is on:
- `company_settings.workshop_quote_review_step` decides it. `on` turns it on for everyone; otherwise it holds the test numbers, separated by commas.
- It needs Meta's approval of the v3 as UTILITY. Without both, the v2 goes out as before, and cards already sent keep their behavior.
- On 2026-12-02 only the owner's number was on.

**The text says where the PDF is (20261202220000, `taller_presupuesto_pdf_v4`).** WhatsApp shows the attached PDF above the message as a plain strip with no icon. The owner: «no queda claro dónde apretar… quizás ese fue el problema que también tuvieron algunos clientes, que pensaron que no se había adjuntado». The same day a customer had written «No me llegó el PDF» and, a minute later, «Ahora sí», then approved with one tap. The v4 opens with «en la parte de arriba de este mensaje te dejamos el presupuesto…» and «Al tocar el PDF verás el detalle». The base prefers it as soon as Meta approves it; until then the v3 goes out. The PDF is still the place the customer has to find, so a notice with a file keeps saying where the file is.

What is not done yet: the PDF still does not say which wheel or what each service includes, and the ERP's chat action «Enviar presupuesto» still sends its own card without the PDF.

Pitfalls:
- An empty summary (no customer name, or no one running the job) is a refusal the workshop sees, not a silent tap.
- Lines saved in one statement share `created_at` and come out in id order. Real jobs are saved line by line.

**Files outside the 24 h window go only in the document template (2026-09-29).** Meta refuses any file to someone who has not written in 24 h, and the only way around it is a template whose header carries the file. `documento_adjunto_v1` (es_CL, Utility) is that template: header DOCUMENT —Meta accepts only PDF there—, body «Hola {{1}}, te enviamos el documento adjunto desde Viñabike. Si tienes dudas, responde este mensaje.». Creating it requires an `example.header_handle`, which is not a URL: the template manager uploads a sample PDF it builds itself through Meta's Resumable Upload API (`POST /{app-id}/uploads` with Bearer, then `POST /{session}` with `Authorization: OAuth` and `file_offset: 0`, which returns `h`). The catalog, not the caller, decides that a template carries a file; `whatsapp-send` validates the reserved PDF, uploads it and builds the header, and `sync_bodies` skips header templates. In `ChatWindow`, when the window is closed and every pending file is a PDF, the send shows the exact text, the live Meta state and «Crear en Meta» if it does not exist yet; only `APPROVED` enables sending, each PDF is its own message and the composer text stays put because the template text is fixed. Any other file still waits for the greeting. The same state and «Crear en Meta» live at the foot of the «Mensajes WhatsApp» panel. An agent cannot submit a template to Meta by itself: `deploy_defaults` accepts an owner/admin/manager session or a `service_role` JWT, the function recognizes a server call only by decoding that JWT, the local secret key (`sb_secret_…`) is not one, and the legacy JWT must not be reused — so an owner action on Meta needs an in-app control, not a script. An IMAGE-header variant for photos would follow the same path and has not been created.

Inventory products now have a live WhatsApp catalog sync in the product form's `Tienda Online` tab. The fields live on `products`: `is_whatsapp_catalog`, `whatsapp_catalog_title`, `whatsapp_catalog_description`, and `whatsapp_catalog_price`. Empty WhatsApp title/description/price values intentionally fall back to website/product data. Saving a product that is enabled for WhatsApp calls the authenticated `whatsapp-catalog-sync` Edge Function, which securely uses the server-side Meta token to create/update the product in the connected catalog. Saving after switching the toggle off removes the matching Meta product. The form must not claim a fully successful save when Meta rejects the sync: keep the form open and report that the ERP product was saved but WhatsApp sync failed. Never expose the Meta token to Flutter.

WhatsApp catalog product URLs must use the shared clean product URL builder in
`supabase/functions/_shared/product_url.ts`. Meta stores the URL sent in each
catalog record; deploying the storefront does not rewrite existing Meta
records. After changing URL generation, deploy `whatsapp-catalog-sync` and
re-sync every enabled WhatsApp product, then inspect Meta's stored `url` field.
Keep old UUID URLs working because previously sent WhatsApp messages and cached
catalog displays cannot be rewritten remotely.

For Meta catalog stock, send `quantity_to_sell_on_facebook`, not the deprecated `inventory` field. Meta normalizes the deprecated field to `100`, which makes Graph inspection disagree with ERP stock even though availability remains correct. Both `whatsapp-catalog-sync` and the operational `whatsapp-profile-admin` upsert helper must map the synchronized `stock_quantity` / `inventory_qty` value to `quantity_to_sell_on_facebook`.

Do not fall back to the product title for the WhatsApp catalog description. Meta may accept title-only content into the catalog container while the customer-facing WhatsApp approval/review layer keeps the item hidden. The sync function must reject enabled products without a real WhatsApp, website, or product description so the product form can report the missing field instead of claiming deployment succeeded.

Catalog upsert success is NOT proof of customer visibility. Meta accepting an upsert (returning a product id and `visibility=published`) only places the product in the catalog container. Whether it is visible to customers in WhatsApp is gated by the asynchronous per-product field `capability_to_review_status[WHATSAPP] == APPROVED`. Fresh uploads start `NO_REVIEW` and Meta approves them asynchronously; `visibility`, `review_status`, and the returned product id do not prove visibility. When probing a catalog product, request `id,retailer_id,name,availability,visibility,review_status,capability_to_review_status,errors,image_url,url,price,currency`; the field `whatsapp_product_can_appear_in_search` does NOT exist and returns Graph error 100. The ERP persists the honest lifecycle in `products.whatsapp_catalog_sync_status` using the constraint values `not_synced, pending, syncing, synced, under_review, customer_visible, rejected, removed, failed`, where only `customer_visible` means live-to-customers and `under_review` means accepted-but-hidden. `whatsapp-catalog-sync` accepts `mode:'sync'` (upload/update) and `mode:'refresh'` (read-only review re-check, no re-upload), and returns `syncStatus` + `whatsappReview`. The product form surfaces this through an honest status panel plus a "Re-verificar estado" button (`WhatsAppCatalogSyncService.refreshStatus()`); do not report a product as visible just because the upsert succeeded.

Keep product-form readiness validation and server-side WhatsApp validation aligned: effective title must contain at least 10 characters, effective description at least 20 characters, and image plus positive price are required. Missing-field errors must be user-facing Spanish and name the exact missing fields; do not surface generic English API errors in the product-save snackbar.

The WhatsApp product section includes an editable `Generar descripción con IA` action backed by the existing secured Gemini proxy. Its prompt must use only known product metadata and explicitly forbid invented specifications, compatibility claims, materials, certifications, price, and stock. AI output is a draft: place it in the WhatsApp description field and require the user to review/save normally.

Live catalog work on 2026-06-10 resolved the publication path. The old UI catalog `647068650790417` was never readable through the Catalog API (`/{catalog_id}` and `/{catalog_id}/products` returned Graph code `100` subcode `33`) and the business owned zero API-visible catalogs, so that id is a dead end — do not keep fighting it. The fix was to create a brand-new catalog through Graph: `POST 751663314343298/owned_product_catalogs` body `{name, vertical:"commerce"}` returned the working catalog id `932738139825582` ("Viñabike Catálogo WhatsApp", owned by business `751663314343298`). Test product SKU `N079` (`9eaf3153-6bb8-4e2b-8d2e-69c5ec06c493`) was uploaded successfully via the helper's `upsert_catalog_product` action with `catalogId:932738139825582` (Meta product id `36596330423313700`, retailer_id `N079`, `$15.000`, `in stock`, `published`). On 2026-06-11, SKU `AE0037` (`e2bb2486-6819-4d9c-a57c-5220e39722f8`) exposed that the ERP toggle only saved preparation fields and did not sync; it was uploaded during diagnosis, bringing the live catalog to two products, and the missing workflow was fixed with `whatsapp-catalog-sync`. The catalog was connected to WABA `912031294920516` via `POST 912031294920516/product_catalogs` body `{catalog_id:932738139825582}` → `{success:true}`. One step previously failed: the phone-number in-chat commerce toggle `POST 1107058485829123/whatsapp_commerce_settings` (urlencoded, via the `connect_catalog` action) returned Graph code `1` "An unknown error has occurred." and the GET returned `data: []`; re-inspect before claiming its current state. The helper `supabase/functions/whatsapp-profile-admin/index.ts` exposes operational inspection/admin actions, while normal authenticated ERP product saves must use `whatsapp-catalog-sync`. Rotate the Meta `WHATSAPP_ACCESS_TOKEN` if it appears in chat/screenshots.

---

# 🧮 Database Schema (PostgreSQL)

Use normalized tables with foreign keys and constraints. Example:

`sql
CREATE TABLE products (
  id SERIAL PRIMARY KEY,
  name TEXT,
  sku TEXT UNIQUE,
  price NUMERIC,
  cost NUMERIC,
  inventory_qty INTEGER
);

CREATE TABLE orders (
  id SERIAL PRIMARY KEY,
  customer_id INTEGER REFERENCES customers(id),
  source TEXT CHECK (source IN ('POS', 'Website')),
  date TIMESTAMP,
  total NUMERIC
);

CREATE TABLE order_items (
  id SERIAL PRIMARY KEY,
  order_id INTEGER REFERENCES orders(id),
  product_id INTEGER REFERENCES products(id),
  quantity INTEGER,
  price NUMERIC
);
`

Use triggers or service logic to update inventory and accounting entries.

---

# 🔐 Authentication

Use Supabase Auth with OAuth2 (Google, GitHub, etc.) for secure login. Supports:

- Email/password
- Social login
- Role-based access control via Row Level Security (RLS)
- Token expiration and automatic refresh
- Seamless integration with PostgreSQL user tables

---

# Navigation Design Rules

- Keep `MainLayout` as the stable ERP shell. Local work must not mount a second
  global scaffold, duplicate navigation, or stack full-width command bars.
- Preserve the exact origin when opening related work: module, query, filters,
  scope, tab, selection, disclosures, scroll, pane state, and draft as
  applicable. Back, close, and cancel must not fall through to a generic entity
  list.
- Prefer inline or in-block work when it belongs to the current object and
  retaining the host improves the task. Evaluate split pane for repeated
  list-detail comparison, popover for a brief anchored choice, sheet/drawer for
  a bounded secondary task, modal for a genuinely blocking atomic decision, and
  full route for durable, independent, space-intensive, or focus-intensive
  work.
- Those resources are options, never mappings by module or record type. A long
  list does not automatically require a split pane, and CRUD does not
  automatically require a dialog.
- Choose `push`, `replace`, `go`, and platform equivalents from history and
  return semantics, never merely to expose an animation.
- Adapt affordances to mouse/keyboard, browser history, touch, system Back,
  SafeArea, and virtual keyboard without changing the canonical business
  command or permission path.
- Keep role-based module visibility and avoid redundant navigation entries for
  commands already discoverable in their owning workspace.

---

## 🔗 Module Integration Rules
- Every new module must:
  - Be imported into `main.dart` (or the central navigation file).
  - Add its main ListPage (e.g., CustomerListPage, InventoryListPage) to the sidebar/drawer.
  - Add a dashboard shortcut if relevant (e.g., “Clientes”, “Inventario”).
  - Ensure navigation works end-to-end: Dashboard → Module → Detail/Form pages.
- No module is considered “done” until it is visible and accessible from the main navigation.


---

# App shell

Every ERP route uses `MainLayout` as its shell unless a documented security or
application boundary owns another host. How each screen looks is not ruled
here: `CLAUDE.md` «El diseño del ERP: sin reglas de aspecto».

---

# � CRITICAL: REALTIME SERVICE INITIALIZATION

**⚠️ NEVER use `async void` in constructor-called methods - causes UI freezing!**

## The Problem

Service constructors calling `async void` methods block UI thread during Supabase realtime subscription setup.

**❌ WRONG - Blocks UI:**
```dart
class CustomerService extends ChangeNotifier {
  CustomerService() {
    _setupCustomersRealtime(); // Freezes app until complete
  }
  
  async void _setupCustomersRealtime() { // ❌ Blocks!
    await Supabase.instance.client.from('customers').stream(...).listen(...);
  }
}
```

**✅ CORRECT - Non-blocking:**
```dart
class CustomerService extends ChangeNotifier {
  CustomerService() {
    _setupCustomersRealtime(); // Returns immediately
  }
  
  Future<void> _setupCustomersRealtime() async { // ✅ Non-blocking!
    await Supabase.instance.client.from('customers').stream(...).listen(...);
  }
}
```

## The Rule

**When creating ANY service with realtime subscriptions:**
- ✅ Use `Future<void>` for setup methods (NOT `async void`)
- ✅ Constructor calls setup method as fire-and-forget
- ✅ Test navigation - should be instant, no freeze

**Why:** `async void` = synchronous blocking call | `Future<void>` = async non-blocking

**See:** `.github/REALTIME_SERVICE_BLOCKING_FIX.md` for detailed documentation

---

# 🚀 ASYNC READ-MODEL LOADING, CACHING, AND CONCURRENCY

**Corrected 2026-08-04:** the original Dec 1, 2025 guidance treated an
`_isLoading` flag plus 50 ms polling as sufficient concurrency control and
recommended copying it to every module. That was incomplete. It could wait for
a request, but it did not establish which authority, query or user intention
owned the result. The resulting gap was observed in Gestión de Trabajos as
out-of-order loads and a user-facing `ERP authority scope changed during load`
banner.

The canonical contract is now
[`docs/architecture/async-data-loading-contract.md`](../docs/architecture/async-data-loading-contract.md).
Read it before changing list/read-model loading, cache, preload, refresh,
realtime reconciliation or `notifyListeners` behavior.

## The Problem

Navigation between pages in the same module feels slow because:
- Every page calls `_loadData()` on init
- Every `_loadData()` fetches from database
- Even switching between tabs/pages in same module causes full reload
- Users see loading spinners constantly

## The Solution: Cache-First Rendering With Explicit Load Ownership

Cache data at the **service layer** so pages can:
1. Show cached data **instantly** (no loading spinner)
2. Fetch fresh data in background
3. Invalidate cache only when data actually changes

Caching is only the latency layer. Every visible read model additionally needs
one load owner, an authority-scoped request key and a monotonic ticket so only
the latest eligible request can publish data/loading/error. Realtime and local
mutations should keep their surgical row merge/remove paths; do not replace
them with full refetches merely to simplify concurrency.

## Implementation Pattern

### 1. Add Caching Infrastructure to Service

The cache owner records the value together with its authority scope, complete
request key, freshness/version evidence and invalidation or merge operations.
If measurements justify service-level coalescing, it keys the in-flight
`Future` by that same identity. Never use one global `_isLoadingItems` mutex,
and never let the cache's existence stand in for authorization.

### 2. Update Fetch Methods Without Losing Ownership

The service may return an eligible cache immediately and may share one
in-flight `Future` only for the same authority scope and complete request key.
It must not use a global `_isLoadingItems` polling loop. Filtered queries,
pagination and `forceRefresh` are distinct keys unless the owner deliberately
proves otherwise.

The consuming surface takes its generation/ticket before the first `await` and
checks it again before adopting success or error. A superseded success/error is
silent. A current `AuthorityScopeChangedException` is cancellation, not a user
error; a genuine current failure remains visible. Use the reference sequence
and test matrix in the canonical async-loading contract rather than copying a
feature-local implementation.

### 3. Reconcile Every CRUD and Realtime Event

After create/update/delete/restore, either merge/remove the authoritative row in
the correctly scoped cache or invalidate the exact affected key. Prefer a
surgical delta when the command/event returns enough truth; invalidate and
reload only when a safe merge cannot be proven. `notifyListeners()` must report
the reconciled projection, not trigger an unconditional second database fetch.

### 4. Update Page `_loadData()` to Use Cache for Instant Render

Show cache instantly only when its authority, request key and freshness are
eligible. Then run the fresh read through the single load owner. Check its
ticket after every async boundary and before adopting data, loading or error;
invalidate all tickets on disposal. The complete reference sequence lives in
the canonical async-loading contract.

## Reference Implementation

**Historical cache inventory (originally recorded Dec 1, 2025):**

Presence in this table proves only that a cache existed. It is not current proof
that authority scope, request keys, latest-request ownership or realtime
reconciliation satisfy the 2026-08-04 contract; re-audit each consumer before
changing or reusing it.

| Service | Cache Variables | Preloaded on Login |
|---------|-----------------|---------------------|
| `BikeshopService` | `_cachedJobs`, `_cachedBikes` | ✅ Yes |
| `CustomerService` | `_customersCache` | ✅ Yes |
| `InventoryService` | `_productsCache` | ✅ Yes |
| `CategoryService` | `_categoriesCache` | ✅ Yes |
| `BrandService` | `_brandsCache` | ✅ Yes |
| `SalesService` | `_invoices`, `_payments` | ✅ Yes |
| `PurchaseService` | `_invoiceCache`, `_supplierCache` | ✅ Yes |
| `HRService` | `_employeesCache`, `_departmentsCache` | ✅ Yes |

**Pages WITH Instant Render:**
- `pegas_list_page.dart` - Shows cached jobs instantly
- `pegas_table_page.dart` - Shows cached jobs instantly
- `customer_list_page.dart` - Shows cached customers instantly
- `product_list_page.dart` (R-78, 2026-12-19) requests the current page on open and on table changes. Keep the last page visible during search. Never use a partial page as a full catalog cache.
- `category_list_page.dart` - Shows cached categories instantly
- `brand_list_page.dart` - Shows cached brands instantly
- `invoice_list_page.dart` - Uses Provider.watch pattern with cached data
- `purchase_invoice_list_page.dart` - Uses Provider.watch with cached data
- `employee_list_page.dart` - Shows cached employees instantly
- `supplier_list_page.dart` - Shows cached suppliers instantly

**DataPreloadService** (`lib/shared/services/data_preload_service.dart`):
- Initializes after authentication
- Preloads ALL cached data in parallel on login
- Reduces first navigation time from ~500ms to ~50ms

## Cache Configuration

| Setting | Value | Reason |
|---------|-------|--------|
| Cache age/freshness | Defined per read model | Money, stock and collaborative tables do not inherit one universal TTL |
| Concurrent identical fetch | Shared `Future` keyed by authority + complete query | Coalesce only equivalent reads |
| Visible load ownership | Monotonic generation/ticket | Latest eligible intention is the only publisher |
| Filtered queries | Explicit keyed policy | Never adopt an unfiltered cache as a filtered result |

## When to Apply This Pattern

**CONSIDER FOR:**
- ✅ Any module with list pages (inventory, sales, purchases, CRM, HR)
- ✅ Services that are called frequently during navigation
- ✅ Data that benefits from cache-first rendering, including realtime-backed
  projections when events update that same cache surgically

**DO NOT APPLY TO:**
- ❌ Cross-tenant/global caches with no authority scope
- ❌ Query variants that are not represented in the request key
- ❌ Blind TTL caching where the product contract requires a fresh read
- ❌ Single-record reads with no measured reuse or latency benefit

## Checklist for New Modules

When creating a new module:

1. ✅ **Map triggers and ownership**: initial load, preload, refresh, route return,
   service notification, realtime and reconnect
2. ✅ **Add public getters**: `cachedItems`, `hasItemsCache`
3. ✅ **Define the full key**: authority scope, filters, sort, page and modes
4. ✅ **Give the read model one load owner** with a monotonic ticket/generation
5. ✅ **Add invalidation or surgical cache merge/remove** to every mutation
6. ✅ **Update page `_loadData()`** to show only eligible cache instantly
7. ✅ **Add service to DataPreloadService** only when preload uses the same keyed owner
8. ✅ **Preserve realtime deltas**; full reload is the documented fallback
9. ✅ **Test adversarial order**: stale success/error, scope change, dispose,
   force refresh, realtime during load and spinner ownership
10. ✅ **Test real navigation/refresh** with data from the canonical environment

## App-Wide Adoption

Do not mechanically replace every service in one pass. Inventory the real
triggers and risk first, migrate high-frequency collaborative read models one
at a time, then extract a shared coordinator only after two or three consumers
prove identical invariants. Candidate areas include:

- ⏳ inventory, sales/POS, purchases/receiving and CRM lists
- ⏳ HR and other operational tables with preload + refresh + realtime
- ⏳ `AccountingService` chart/journal read models after defining freshness
- ⏳ `StockMovementsService` history after preserving append-only semantics
- ⏳ `SmartTaskService` templates if measurement proves repeated reads

`WorkshopJobsLoadCoordinator` is the first bounded, verified consumer. It is
evidence for the contract, not permission to copy a Workshop-specific class
throughout the repository.

## Debugging Cache

Add these debug prints to track cache behavior:

```dart
debugPrint('📦 Using cached items');      // Cache hit
debugPrint('🔗 Shared keyed request');     // Equivalent fetch coalesced
debugPrint('⏭️ Superseded load dropped');  // Stale intent did not publish
debugPrint('✅ Cached ${items.length}');   // Cache stored
debugPrint('🗑️ Cache invalidated');        // After mutation
```

---

# 🌍 Localization & Regional Context

App is primarily used in Chile

- Currency: CLP (Chilean Peso)
- Tax: IVA (19%), applied to invoices and purchases
- Language: Spanish (default), English (optional)
- Date format: DD/MM/YYYY
- Time zone: America/Santiago

---

# 🏪 BUSINESS DATA - VIÑABIKE (Primary Tenant)

**Use this data whenever creating content, policies, or UI that references the business:**

| Campo | Valor |
|-------|-------|
| **Nombre comercial** | Viñabike |
| **Dirección** | Álvarez 32, Local 17 |
| **Código postal** | 2520000 |
| **Ciudad** | Viña del Mar |
| **Región** | Valparaíso |
| **País** | Chile |
| **Teléfono** | +56 9 9835 7797 |
| **Email** | vinabikechile@gmail.com |
| **Métodos de pago web** | Mercado Pago, Transferencia bancaria |
| **Horario** | Lunes a Viernes 10:00 - 19:00, Sábado 10:00 - 14:00 |
| **Subdomain** | vinabike |

**⚠️ IMPORTANT:**
- Use Spanish terminology: "Región" (not "Estado"), "Código postal" (not "ZIP code")
- Format phone as `+56 9 XXXX XXXX` (Chilean mobile format)
- Currency always in CLP with proper thousand separators: `$49.990`

---

# 👥 HR & Workforce Management (RRHH)

Include the following modules:

- Employees: personal data, job title, department
- Contracts: salary, working hours, legal terms
- Attendance: clock-in/out, calendar view, kiosk mode
- Payroll: salary computation, tax, payment status
- Planning: shift scheduling, technician availability
- Leaves: vacation, sick leave, approval workflows
- Timesheets: logged hours per task/project
- Roles & Permissions: access control per module

---

# 🌐 Website Builder - COMPLETE ARCHITECTURE

**CRITICAL: The Website Builder is a visual, block-based CMS. ALL content must be editable through the UI - NEVER hardcode content in code or SQL!**

> **MANDATORY CURRENT CONTRACT:** Before any Website Builder, storefront,
> campaign, editor-control, Preview, page-navigation, or public-renderer work,
> read and follow
> [`docs/architecture/website-editor-contract.md`](../docs/architecture/website-editor-contract.md),
> [`docs/architecture/website-builder-agent-handoff.md`](../docs/architecture/website-builder-agent-handoff.md),
> and `docs/architecture/canonical-ui-surfaces.md`. The contract is the current
> source of truth; the handoff is the mandatory operational summary and future
> evolution plan. Together they supersede older dated limitations or code
> snippets below whenever they conflict.

## 🚨 MANDATORY: Editor-Owned Website Changes (June 2026)

Any change to the public website/storefront must be owned by a real editor feature, setting, or data model that the user can later change without an agent.

This applies to visible content, typography, colors, spacing, layout variants, header behavior, footer behavior, navigation, mega menus, block configuration, product-list presentation, policy/trust content, checkout/customer-facing copy, and any other public-store surface.

### Required workflow for agents

Before changing website rendering code, identify the editable owner for the change:

- site theme setting in `website_settings` (`theme_*`, button settings, header/footer settings, etc.)
- block schema field in `website_block_registry.dart` persisted through `website_blocks.block_data`
- navigation/menu record in `website_navigation`
- page/SEO record in `website_pages` or staged SEO settings
- product/category/business data already editable elsewhere in the ERP

If the editable owner does not exist yet, add or extend the editor feature first. Do not ship a renderer-only, widget-only, CSS-only, SQL-only, or hardcoded Dart change that the user cannot adjust later from the UI.

Every public website change must complete the same four-part contract:

1. **Owner:** a persisted editor-owned value exists.
2. **Control:** the user can discover and change that value in the active editor.
3. **Operation:** the editor and agent automation use the same defaults,
   validation, persisted schema, and save/publication invariants; automation
   acting on a live draft also uses the normal staging/history path.
4. **Consumer:** every affected public renderer reads that value, while the editor/default value is only a fallback.

A change is incomplete if any one of those parts is missing. Do not claim a visual change is finished after editing a renderer alone, and do not add an editor control whose value is ignored by the public renderer.

When implementing a requested website change, set it through the same provider/schema/settings path that the user will use later. The code change may add the capability, but the resulting website state must not depend on a hidden constant or an agent-only code path.

### AI action-equivalence rule

“Create it as if a normal user built it in the editor” does **not** require an
agent to reproduce every mouse click. Fast automation, typed JSON, provider or
service calls, seed helpers, and repository scripts are allowed only when they
are action-equivalent to the visible editor workflow:

1. they write the same canonical owner and schema used by the editor;
2. they pass the same defaults, validation, persisted schema, and durable
   save/publication rules; automation inside a live draft also uses its normal
   staging/history path;
3. every durable value reopens in a visible editor or connected management
   control;
4. Edit, Preview, and public rendering consume that same saved value; and
5. save/reload reproduces the result without a seed-specific or agent-only
   runtime branch.

Hidden JSON keys, category-name conditionals, renderer-only widgets/styles,
hardcoded internal routes/query strings, direct-SQL content authoring, and
agent-only mutation paths fail this rule even when the public result looks
correct. A seed is acceptable only as an authoring accelerator: after it runs,
its output must be indistinguishable from data created through the editor and
must remain fully editable/removable there. A seed/import that creates initial
state outside an open editor session does not need to invent undo history, but
it must use the canonical normalized schema/writer and pass the same reload,
control, renderer, and publication checks.

For every non-trivial website task, explicitly identify **Owner, Control,
Operation, and Consumers** before implementation. If the current editor cannot
represent the result, build the reusable schema + control + canonical operation
and shared consumers first, then create the requested content through that path.

### Agent-created campaigns and periodic website content

Requests to create or refresh banners, carousel slides, featured products,
promotions, seasonal campaigns, announcements, landing-page sections, or other
periodic website content are **CMS/editor operations**, not authorization to
hardcode the requested result into the public storefront.

- Prefer operating the active Website Editor itself and its normal global
  `Guardar` / preview / publish workflow, just as a human website administrator
  would.
- If an agent uses an application service/provider path instead of clicking the
  controls, it is acceptable only after verifying that it is the same canonical
  path used by the editor and that the result round-trips completely through the
  editor UI. Direct SQL, renderer-only code, hidden constants, or agent-only
  mutations are not substitutes for an editor operation.
- Every part of the finished result must be discoverable and adjustable later:
  the block/slide/section, copy, media, linked products or categories, CTA and
  destination, ordering, visibility, spacing, colors, typography, animation,
  responsive/focal-point settings, alt data, and scheduling dates when those
  capabilities apply.
- Generated or externally prepared media is not integrated merely because a
  public renderer can display it. Add it through the editor's normal media
  storage/picker path and bind the saved editor record to that asset.
- Product and promotion content must reference the ERP's real editable catalog
  and promotion data. Do not copy product facts into hardcoded storefront
  markup when an editor/catalog relationship is expected.
- After the work, a user must be able to reload the editor, select the affected
  object, see the values represented by their respective controls, reproduce
  the public result from those values, and change or remove it without an
  agent.
- If the requested result cannot be represented by the current editor, stop
  treating it as a content operation. Add or extend the editor schema, control,
  persistence, and renderer first; then create the content through that newly
  completed editor path. Never silently bypass a missing editor capability.

The acceptance test is not only that the public website looks correct. The
saved editor state must fully explain the public website result.

### The editor canvas and management bar are one system

Treat the visual canvas/right inspector and the black Website Builder
management bar as connected parts of one CMS. A campaign can depend on both:
the canvas owns its visible block/slide, while the management workspace owns
real products, categories, featured collections, pages, navigation records,
site settings, and publication state.

- The management bar must switch task workspaces; do not embed a wide ERP
  management table beside an unrelated block inspector. Only page composition
  owns the persistent inspector. Catalog, structure, settings, and operations
  use the full workspace while preserving the page draft.
- Each concept has one canonical editable owner. Contextual shortcuts may open
  that same owner, but must not implement a second control or stored value for
  the same meaning.
- Product category assignment in a product form is useful context, not a second
  category-management system. Public category inclusion belongs to
  `Catálogo web > Categorías`; menu placement belongs separately to
  `Estructura > Navegación y menús` through `website_navigation`.
- A normal product category already has a catalog destination. Do not create a
  duplicate `website_pages` record just to link a banner to that category.
- CTA and navigation placement are related but not identical. Never add every
  campaign CTA to the header/footer automatically. All saved CTA destinations
  must instead appear in `Estructura > Destinos y enlaces`, where their owning
  page/category/product, publication readiness, usage, and optional menu
  placement are visible together.
- Internal CTA controls must prefer the typed Page, Category, Product, or
  system destinations in `WebsiteLinkValueEditor`. A custom internal route is
  an advanced compatibility option and must be visibly reported as unmanaged
  until it resolves to a canonical entity.
- Catalog campaigns that combine filters (for example Category + brand/search)
  must use the `Destino especial > Catálogo > Filtros del catálogo` controls
  and `WebsiteDestination.routeForCatalog`. Every selected filter must remain
  visible when the CTA is reopened; do not collapse a combined destination
  back to a plain category or hand-author the query string.
- Contextual `Configurar página/categoría/producto` actions use
  `WebsiteWorkspaceScope` to open the canonical full-width owner. Applying the
  selected href happens before the handoff, and returning to the editor must
  preserve the same page, block/slide selection, and draft.
- For a category campaign, verify the category is publicly included and has
  eligible public products, then select it through `WebsiteLinkValueEditor`.
  The slide/button, category/catalog state, navigation (when requested), and
  public CTA result must all be verified together.
- Inventory/category edits must preserve website publication fields they do
  not own. Renaming or changing an image must never silently unpublish the
  category.
- `website_navigation` is the only header/footer navigation owner.
  `header_nav_links` is legacy ignored state and must not be written by editor
  controls. The legacy `/website/content` surface redirects to canonical
  destination integrity because `website_contents` is not a storefront block
  source.

The canonical routed and embedded owners are registered in
`docs/architecture/canonical-ui-surfaces.md`; update that registry whenever a
Website Builder surface or ownership boundary changes.

### Theme and typography rule

- Website typography, colors, and base spacing must flow through the editor-backed theme settings and `WebsiteThemeBuilder`.
- Global button shape and size are stored as `button_style` and `button_size`. Every public navigational CTA must inherit the resulting `ElevatedButtonTheme`, `OutlinedButtonTheme`, or `TextButtonTheme`; a block must not hardcode padding/radius that silently defeats the Tema controls.
- A deliberate per-element override is allowed only when the editor exposes an explicit opt-out such as Canvas `inheritTheme = false`. The default is global-theme inheritance, and all override values must remain visible/editable.
- Do not force public-store pages to a hardcoded `PublicStoreTheme.defaultHeadingFont`, `PublicStoreTheme.defaultBodyFont`, fixed color, or fixed spacing as the final behavior when the editor exposes a corresponding theme control.
- `PublicStoreTheme` constants are acceptable as fallback defaults only. They must not override saved `website_settings` values.
- If a new global visual option is needed, add the side-panel control, stage it in `WebsiteEditModeProvider`, save it through the global `Guardar` pipeline, and make every affected renderer/page consume the saved value.

### Navigation and mega-menu rule

- Header/footer/menu changes must use `website_navigation` and the editor controls for label, destination, hierarchy, visibility, ordering, and presentation.
- Do not create a menu, submenu, mega menu, or navigation behavior only in renderer code.
- If a menu needs a new presentation mode (for example dropdown vs mega menu), model it as an editable stored option and expose it in the navigation editor. Do not rely on hidden CSS classes or "has children therefore mega menu" behavior as the only control.

### Catalog category/collection presentation rule

A professional category destination is not merely `/productos` with a hidden
filter or a category-name chip, and it is not a hand-built duplicate CMS page.
When category landing/collection presentation is added or changed:

- keep the real category as the canonical catalog owner and link presentation
  state to its stable ID;
- expose hero/editorial presentation, subcategory navigation, grid behavior,
  facet policy, and category SEO through `Catálogo web > Categorías >
  Presentación web` (or the canonical successor workspace);
- reuse typed `WebsiteDestination` category/catalog-filter routes, preserving
  combined filters visibly in `WebsiteLinkValueEditor`;
- use the canonical public inventory/visibility query for products, counts,
  descendants, sorting, and facets—never copy a category result set into block
  JSON;
- treat the base category as route/page context (title, breadcrumb, hero), while
  user-added secondary facets remain visible and removable;
- keep menu placement in `website_navigation` and do not create a duplicate
  `website_pages` record only to obtain the category route; and
- render the same presentation + real product grid in Edit, Preview, and
  public mode, including loading, empty, unpublished, and invalid states.

Follow the phased implementation and verification plan in
`docs/architecture/website-builder-agent-handoff.md`; do not implement special
cases such as `if category == Cámaras`.

### Universal controls rule

If a website editing capability already exists, agents must reuse or extend the most mature shared control instead of creating another block-specific control.

The block inspector must follow the information architecture in
`docs/architecture/website-editor-contract.md`: keep block identity/actions
stable, separate Content / Design / Style, reset to Content and scroll-top when
selection changes, and use progressive disclosure inside dense block controls.
Inline text toolbars own content/typography; shared persisted transforms such as
position, size, rotation, visibility, and layer order belong in the inspector
and must be exposed for every supported Canvas element type.
Canvas drag constraints must be visible and controllable: render the responsive
safe-area guide, keep layers constrained by default, expose precise geometry at
the top of the selected-layer inspector, and provide one shared persisted
canvas/slide policy for intentional edge bleed. Never require users to toggle
the same boundary rule layer by layer. Do not enforce unexplained hardcoded drag
limits or remove carousel/public clipping to simulate overflow.

Schema-defined repeater fields must use the shared compact collection editor:
show a scannable item overview and edit only one selected item at a time. Keep
add, select, duplicate, reorder, and delete operations visible, and group that
item's media, actions, nested collections, and advanced options behind
progressive disclosure. Never dump every repeated item's complete form into the
inspector; fix the shared schema renderer rather than patching one block.

User-surfaced examples are symptoms, not the full scope. For any task about editor consistency, universal controls, missing controls, save behavior, or website refactors, audit every `WebsiteBlockType` and every affected capability before proposing or shipping a fix. The audit must cover at least: text/content editing, typography/style persistence, links/actions, media/focal point/alt data, colors/theme tokens, responsive behavior, animation, repeaters/lists, and save semantics.

Current canonical controls/capabilities:

- Links/destinations: `WebsiteLinkValueEditor`.
- Visible CTA action (label, destination, presentation): `WebsiteActionValue`, `WebsiteActionEditor`, and `WebsiteActionButton`. Banner, carousel, pricing, products “Ver todos”, standalone, and Canvas buttons must use this contract rather than private label/link widgets or renderers.
- Inline formatted text: `InlineEditableTextV2` + `TextFormattingToolbar` with explicit toolbar presets.
- Layered campaign composition: `CanvasBlock` + `_CanvasBlockControls` + `DeferredCanvasBlock`. Carousel slides with `useComposition` must store their editable `elements` inside the slide and reuse this same renderer and inspector for text, images, shapes, products, galleries, and buttons. Never flatten a designed campaign into one poster image when copy, product imagery, geometry, or CTA can remain editor-native layers. Desktop/mobile variants use the same element schema and its editor-visible responsive visibility controls.
- Canvas contextual editing is a shared professional interaction system, not block-local buttons added case by case. All layer creation paths must use `createCanvasElement`; selected transformable layers expose eight edge/corner handles, direct rotation, keyboard nudging, alignment/arrangement, duplicate/delete, and type-specific primary actions through `CanvasElementToolbar`, with precise fallbacks in `_CanvasBlockControls`. Keep the primary rail shallow and predictable: frequent type actions, direct one-step backward/forward layer order, Arrange, More, Duplicate, and Delete. Arrange contains all four order commands plus canvas alignment in one in-place palette; More contains secondary transforms and inspector handoff. Never hide relative order behind an ellipsis or require a palette-inside-palette flow. Mirror full alignment/order in the selected layer's Design inspector with labelled controls and the same persisted element list. Image crop is non-destructive frame editing: persist the frame (`x/y/w/h`), `fit`, normalized `focalPointX/Y`, and rotation; keep crop mode transient; and consume the same values in Edit, Preview, and public rendering. Keep selection chrome above the bounded carousel content clip so handles remain reachable without letting transformed content overflow the slide. Every direct-manipulation target must remain fully inside a hit-testable parent (paint overflow from `Clip.none` is not hit-test overflow); never begin a rotation gesture at the element center; and never use `Tooltip`, `PopupMenuButton`, `MenuAnchor`, `showMenu`, or another `OverlayPortal` inside transformed selection chrome or the rapidly rebuilding positioned Canvas toolbar. Use semantics plus a local non-interactive hover label and in-place secondary palettes. Verify real drag rotation at responsive scale and on a short layer, not only the presence of an icon or field.
- Click-to-replace images: `InlineEditableImage` / the shared image picker path, not ad-hoc URL-only controls.
- Cover/background focal point: `FocalPointPicker`, promoted as the shared focal-point control for every cover/background image.
- Block field controls: schema-driven `WebsiteBlockFieldSchema` rendering where the field type can describe the capability.
- Add-block discovery: `WebsiteBlockCatalog`, derived from the registry; do not maintain a separate hardcoded block list.
- Public typography: the active `WebsiteThemeBuilder`/Flutter `Theme`; public widgets must inherit it rather than forcing `PublicStoreTheme.defaultHeadingFont/defaultBodyFont`.

### Mandatory media picker rule

Every website-editor control that creates, selects, or replaces an image **must
provide the canonical visual image/media picker as the primary, immediately
discoverable workflow**. A text field that only accepts an image URL is not a
complete editor control and must not be shipped.

- The primary action must let the user browse/search the existing website media
  library and select an asset without copying or typing a URL. Upload/import may
  be included in that same canonical picker when supported.
- A raw image URL may exist only as a clearly secondary option such as
  `Usar URL` / `Opción avanzada`; it must never be the default dialog, the only
  path, or a replacement for the picker.
- This applies universally to Canvas image elements, carousel slides, heroes,
  banners, backgrounds, cards, galleries, logos, product/category imagery,
  desktop/mobile variants, and every future block or schema image field.
- Reuse or extend `InlineEditableImage` and the shared/schema-routed picker
  capability. Do not create a private URL dialog or a block-specific media
  browser. If a touched image field is URL-only, migrate it to the canonical
  picker as part of the task rather than copying that pattern.
- Agent-generated or externally sourced images must be added through the same
  media storage/picker workflow and saved as editor-owned assets. Do not make
  the user paste a generated, local, temporary, or external URL into a field.
- The asset selected in the picker, its alt/focal/responsive metadata, the edit
  preview, and the public renderer must round-trip through the same persisted
  editor value.

### Mandatory visual input rule

The Website Builder must present human, visual controls before serialized
implementation values. Raw codes are compatibility tools, not the normal user
experience.

- Every color capability must use the shared visual color picker as its primary
  control. Show a real swatch, site palette, full visual selector, recent
  colors, and an explicit opacity percentage/slider when alpha is supported.
  Never make users infer transparency from an eight-digit ARGB/hex code.
- Hex/ARGB, CSS values, raw identifiers, and similar exact values may remain
  only inside a clearly collapsed `Código avanzado` section for copying,
  interchange, or precision entry. Do not expose them as the default inspector
  field or duplicate the visual control beside them.
- Image, video, audio, and file-backed capabilities must lead with the shared
  library/upload/file picker. A URL can remain only as a collapsed advanced
  source for already hosted media. Do not put an URL field before the picker.
- Apply these rules through shared schema-routed controls across Canvas,
  carousel, block inspectors, header/footer, and `Tema`; do not build a local
  palette or uploader for one block.
- The visual control must round-trip the existing stored representation without
  silently discarding alpha, product/media ownership, or renderer behavior.

Do not add block-local duplicates such as a second link picker, a second text formatting toolbar, a block-only focal point picker, a local color picker, or a one-off image position control unless the task is explicitly to prototype a replacement. If a duplicate already exists and you touch that area, either migrate it to the canonical control or document why it remains temporarily as compatibility debt.

Legacy CTA aliases (`ctaText`/`buttonText`, `ctaLink`/`buttonLink`, or a block's declared label/href fields) are compatibility storage only. `WebsiteActionValue.resolvePrimary` and `WebsiteService` own reconciliation, editor writes must update aliases plus the structured `actions` value atomically, and public navigation must render through `WebsiteActionButton`. Never let a stale hidden `actions` entry override the values shown in the editor.

When a control becomes more developed in one block (for example carousel background repositioning), treat that as a candidate for a shared control and roll it out to every block with the same capability: hero, carousel, video banner, canvas background, banners, cards, galleries, and future cover-image blocks.

Capability behavior belongs in the shared field schema/control routing. A block should declare that an image is a cover, gallery item, avatar, logo, or inline image; it should not privately decide whether focal point, mobile focal point, alt text, upload, or reset controls exist. The same applies to semantic text roles, formatting persistence, links/actions, repeaters, responsive settings, and style controls.

Never expose a control that only changes the edit-mode preview. The saved public renderer must consume the same value. Conversely, never consume a renderer option that has no editor owner/control.

### Save semantics rule

Editor content/config changes must stage in `WebsiteEditModeProvider` and persist through the editor-wide `Guardar` action. Do not add a block-local or dialog-local `Guardar` button that directly saves content/config to services while the rest of the editor is staged.

Dialog buttons may confirm local form input only if they update staged provider state and the final persistence still waits for the global `Guardar`. Prefer labels like `Aplicar` or `Listo` for local form confirmation to avoid implying a second save pipeline.

Immediate persistence is allowed only for clearly operational actions, such as publish/unpublish, Google sync/import, OAuth connection, destructive deletes, or other actions the UI explicitly presents as operations rather than editable staged website content.

### Definition of done

For every website change:

- The user can find the related control in the inline editor or an ERP website management screen.
- The change is applied by setting/updating that control or data model, not by bypassing it.
- Shared capabilities reuse the canonical control; no new per-block duplicate controls are introduced.
- For control-consistency work, the task includes a block-by-block capability matrix, not only the examples mentioned by the user.
- Staged editor changes save through global `Guardar` unless they are explicitly operational actions like publish/unpublish.
- No block/content/config surface introduces its own direct-save `Guardar` button.
- Public renderers read the saved editor value, and editor-assigned values win over hardcoded fallbacks.
- Reloading the editor/public page preserves the result.
- If behavior/schema/data-flow changes, update the relevant website docs/handoff in the same task.

## 🏆 Public Store Quality Bar (April 2026)

The public storefront is not a demo surface.

It is a revenue, trust, and brand surface, and it must be held to the standard of a professional commerce website.

Agents working on the website must optimize for broad product quality principles, not one-off local styling preferences.

**This section is intentionally about general doctrine, not component-specific mandates.**

Use concrete examples such as sticky headers, compact checkout chrome, or trust badges only to justify a larger UX rule, never as the rule itself.

### 1. UX Standard: reduce friction, preserve orientation, make actions obvious

- Primary journeys must feel simple and reliable: discover products, understand the offer, add to cart, check out, and find support.
- Navigation must stay predictable across the whole storefront. If the same concept exists in multiple places, it must behave the same way.
- The UI should minimize cognitive load: clear hierarchy, clear labels, clear next step, and no unnecessary distractions in task-focused flows.
- Browsing flows and transactional flows may differ in chrome density, but that difference must be intentional and user-task-driven, not accidental drift.
- Checkout, login, account, cart, and order confirmation must feel trustworthy and calm, not like marketing pages or admin leftovers.
- Do not ship flows that require the user to infer system state from subtle visual quirks. State, errors, required fields, loading, and success outcomes must be explicit.

### 2. UI Standard: premium, restrained, and consistent

- Default to a polished ecommerce aesthetic: strong hierarchy, measured spacing, disciplined typography, and consistent alignment.
- Use emphasis intentionally. Layout, typography, spacing, imagery, surface
  tone, measured depth, and purposeful brand color must work as one system;
  restraint must not collapse the storefront into black text on white
  rectangles.
- Avoid noisy or cheap-looking UI: random gradients, crowded badges, inconsistent iconography, oversized pills, decorative clutter, or visibly hacked-together route-specific layouts.
- Shared surfaces must look shared. Header, footer, navigation, cards, filters, forms, product media, and trust messaging must use one cohesive visual language.
- Responsiveness must preserve intent, not just avoid overflow. Mobile, tablet, and desktop should feel like the same site with the same information architecture.

### 3. Trust and Security Standard: never erode buyer confidence

- The storefront must never leak admin/editor affordances, internal tools, debug remnants, or implementation artifacts into public-facing flows.
- Authentication state must be explicit and intentional. Do not let stale local state, cached sessions, or debug-only leftovers masquerade as real storefront truth.
- Payment and checkout flows must communicate legitimacy: secure handling, clear totals, clear fulfillment expectations, and no ambiguous or contradictory messaging.
- Use conservative defaults around security-sensitive UX. If a state could confuse users about who is signed in, what they are paying, or whether a flow is official, treat that as a quality bug.
- Public-store validation and data access must remain tenant-safe and production-safe. Do not relax tenant boundaries, auth semantics, or sensitive-data protections for convenience.

### 4. Engineering Standard for Website Work

- Prefer systemic fixes over page-local hacks. If a website inconsistency is caused by shared shell, navigation, cache, auth bootstrapping, or renderer drift, fix it at the shared layer.
- Keep debug and preview environments deterministic. Local validation should resemble production behavior closely enough to be trustworthy.
- When a local debug surface intentionally differs from production, make that difference explicit and controlled through configuration rather than hidden browser/session residue.
- Performance is part of UX quality. Protect bundle size, first render, navigation responsiveness, and image/media loading behavior.
- Treat website regressions as product-quality issues, not cosmetic issues, when they affect orientation, trust, checkout confidence, or perceived legitimacy.

### 5. Decision Rule for Future Website Changes

When choosing between alternatives, prefer the option that best satisfies all of these together:

1. clearer user intent
2. lower friction in key sales flows
3. stronger trust and perceived legitimacy
4. more consistent behavior across pages and breakpoints
5. less architectural drift in shared website systems

If a change improves one page while making the overall storefront less coherent, less trustworthy, or harder to reason about, it is not the right change.

## ⚡ Public Store Performance & Freshness Doctrine (May 2026)

The public storefront uses a deliberate fast-first-render / fast-revalidation model. Do not replace it with sticky caches that make website-editor changes slow to appear.

The current intended architecture is:

- `lib/main_store.dart` initializes `SharedPreferences` before the app starts and injects it into `WebsiteService`.
- `PublicStoreBootstrap` detects the tenant, optionally hydrates a synchronous local cache, renders the storefront quickly, then revalidates in the background.
- `WebsiteService.preloadPublicStoreFromSynchronousCache()` may hydrate settings, blocks, and navigation only when the local cache is fresh according to `website_public_store_last_refresh_<tenantId>`.
- `WebsiteService.loadPublicStoreDataUnified(forceRefresh: true)` must bypass JS prefetch and edge cache, reading origin data directly so editor changes repair the first paint quickly.
- The normal fast path may use JS prefetch / edge cache, but the origin revalidation after first paint is mandatory.

Deployment/cache rules:

- Store builds must keep using `flutter build web --release --pwa-strategy=none -t lib/main_store.dart -o build/web_store` unless a replacement invalidation strategy is explicitly designed and tested.
- Firebase headers for `index.html`, `flutter_bootstrap.js`, `flutter.js`, `main.dart.js`, manifest/version files, asset manifests, and service-worker files must remain `Cache-Control: public, max-age=0, must-revalidate` or equally fresh.
- Long-lived caching is acceptable for immutable/static media assets such as product images, optimized images, icons, and generated snapshots, not for Flutter boot/runtime files or website JSON truth.
- Do not increase the public-store bootstrap TTL or add service-worker/CDN persistence without proving that website block/theme/navigation edits still appear within one post-paint origin refresh.
- Debug reset flags such as `PUBLIC_STORE_DEBUG_RESET_LOCAL_STATE` must stay local/debug-only and must never be required for normal production freshness.

When optimizing first-load speed, improve parallelism, bundle size, image payloads, or edge warm-up first. Treat slower website-editor reflection as a regression, even if Lighthouse improves.

### El ERP web no tiene service worker (2026-10-07)

El ERP en la web se construía con el service worker «offline-first» de
Flutter. Guarda cada archivo por su nombre fijo (`main.dart.js`,
`main.dart.js_1.part.js`…) y una petición que estaba en vuelo cuando llega un
deploy reescribe una parte vieja después de la limpieza del worker nuevo: la
caché queda con partes de dos builds. Medido en el Chrome del dueño el
2026-10-07: `main.dart.js` de 33e1622d junto a 17 partes del build anterior,
el panel en «Algo salió mal» al cargar y en cada recarga, hasta borrar la
caché a mano. Costó media ronda de verificación creer que era el código nuevo.

- Todo build del ERP web va con `--pwa-strategy=none`, y el que se publica
  copia `scripts/erp_web/flutter_service_worker.js` encima del archivo vacío
  que deja Flutter: el navegador que todavía tiene el worker viejo se lo
  cambia por ése, que borra las cachés `flutter-*` y se desregistra sin
  recargar la página. Medido en el Chrome del dueño con 2450c55e: retirado
  antes de 10 s, pero esa primera carga corrió el `main.dart.js` viejo, que
  el worker alcanzó a servir de su caché. Por eso `web/index.html` (cuya
  plantilla es `scripts/sync_seo_index.sh`) retira además el worker de
  Flutter que controle la página y recarga una vez por pestaña, antes de que
  arranque la app. La prueba es
  `test/unit/erp_web_service_worker_retirement_test.dart`.
- Sin worker, una pestaña abierta antes de un deploy no puede cargar las
  partes que no había usado: la parte baja, registra el hash del build nuevo
  y dart2js, tras tres reintentos, dice «Success callback invoked but part …
  not loaded» (no «the code with hash», que es otro caso). Eso no se
  esconde ni se recarga solo —puede haber trabajo sin guardar en otra pestaña
  del ERP—: `DeferredLoadFailure` lo reconoce y `DeferredLoadNotice` dice
  «Hay una versión nueva del ERP» con «Recargar», en la pantalla de error
  global, el esqueleto de las rutas diferidas y los cargadores del editor. Un
  cargador diferido nuevo que muestre su espera también muestra ese aviso si
  la carga falla; nunca un spinner para siempre.
- Para mirar qué corre una pestaña: `caches.keys()` y el hash de cada parte
  (`a["<hash>"]=a.current` al final del archivo) contra `deferredPartHashes`
  de `main.dart.js`. Un `fetch` desde la página pasa por el worker aunque diga
  `cache: 'no-store'`: comparar con `curl`, no desde la página.
- Para ver el aviso en el ERP publicado sin esperar otro deploy: antes de
  abrir el módulo, `self.dartDeferredLibraryLoader = (uri, ok) => ok()` en la
  consola de la pestaña; cada parte nueva «baja» sin registrar su hash, que
  es el mismo error que deja un deploy.

### HTML-first storefront evolution is allowed

The current Flutter public storefront is not an immutable architectural
constraint. When measured cold-start performance justifies it, agents may
design and implement an HTML-first public storefront through static generation,
SSR, deploy-time prerendering, or a real HTML shell that hands off seamlessly
to Flutter. This is an allowed future evolution, not a requirement for routine
storefront work.

An HTML-first layer is a **consumer**, never a second CMS or content owner:

- It must derive content, navigation, theme, media, catalog, policy, and SEO
  state from the same canonical Website Builder owners used by Edit, Preview,
  Flutter, snapshots, and publication.
- Every durable value must remain discoverable, editable, saveable, reloadable,
  and reconstructible through the existing editor/management controls. Do not
  hardcode a hero, copy CMS truth into a parallel configuration, or introduce
  an HTML-only editing path.
- Preserve route semantics, responsive visual quality, accessibility,
  structured-data ownership, analytics correctness, and commerce behavior.
  Avoid blank replacement frames, duplicate tracking, duplicate JSON-LD, or a
  visible mismatch while HTML hands off to Flutter.
- Retain equal-or-better freshness and explicit cache invalidation so a
  published editor change reaches the HTML output as reliably as the current
  origin-revalidated storefront.
- Prefer an incremental, measurable, rollbackable migration. Compare cold
  visual-ready time and transferred bytes against the current production
  release, verify direct routes and editor round trips, and seal the generated
  HTML in the same release evidence as the runtime bundle.

Before implementation, document Owner → Control → Operation → Consumers,
which routes remain Flutter-owned, the handoff/hydration boundary, generation
and invalidation paths, rollback, and production verification. Flutter may
remain the owner of authenticated or app-like flows while public discovery
routes become HTML-first, provided both consume the same canonical business and
CMS truth.

---

## 🚨 CRITICAL: EDITOR ARCHITECTURE (Dec 2025)

**There is ONE editor system - the INLINE EDITOR. No other editor exists.**

### The Inline Editor System

The website is edited **inline** - users see the actual website preview and click elements to edit them. A side panel provides additional editing tools.

**Core Components:**

| File | Purpose | Lines |
|------|---------|-------|
| `lib/public_store/widgets/public_store_layout.dart` | Layout wrapper, shows edit button, renders panel | ~1600 |
| `lib/modules/website/widgets/website_editor_panel.dart` | Side panel with tabs: Agregar/Editar/Tema | ~6600 |
| `lib/modules/website/providers/website_edit_mode_provider.dart` | State management for edit mode | ~560 |
| `lib/modules/website/widgets/editable_block_renderer.dart` | Makes blocks clickable/selectable | ~2800 |
| `lib/public_store/pages/public_home_page.dart` | HOME page with full editing support | ~800 |

### How It Works

```
User clicks "Editar Sitio" button
         ↓
public_store_layout.dart calls editProvider.enterPreviewMode()
         ↓
Top bar appears with "Editar" button
         ↓
User clicks "Editar" → editProvider.switchToEditMode()
         ↓
WebsiteEditorPanel appears on right side (dark panel)
         ↓
Blocks become clickable via EditableBlockRenderer
         ↓
Selected block shows in "Editar" tab with field editors
         ↓
User saves → PersistentEditorShell invokes WebsiteSaveCoordinator
         ↓
WebsiteSaveCoordinator persists each confirmed bucket; page blocks use the
transactional replace_page_blocks RPC
```

### Edit Modes

1. **Normal Mode** (`isEditMode = false`, `isPreviewMode = false`)
   - Regular visitor view
   - "Editar Sitio" floating button visible for logged-in admins

2. **Preview Mode** (`isPreviewMode = true`)
   - Top bar appears with "Editar" button
   - Site looks normal but ready to edit
   - **Activated by:** `/tienda?preview=true` or clicking "Vista Previa" button

3. **Edit Mode** (`isEditMode = true`)
   - Side panel visible (WebsiteEditorPanel)
   - Blocks are clickable/selectable
   - Changes tracked for save
   - **Activated by:** `/tienda?edit=true` or clicking "Abrir Editor" button

### URL Parameters (Dec 2025)

| URL | Mode | What User Sees |
|-----|------|----------------|
| `/tienda` | Normal | Store with "Editar Sitio" FAB (if logged in) |
| `/tienda?preview=true` | Preview | Store with elegant top bar (Publicado toggle, Editar button) |
| `/tienda?edit=true` | Edit | Store with side panel editor (full editing capability) |

### Entry Points from Website Management Page

| Button | Action | Result |
|--------|--------|--------|
| "Vista Previa" | `context.go('/tienda?preview=true')` | Preview mode with top bar |
| "Abrir Editor" | `context.go('/tienda?edit=true')` | Edit mode with side panel |
| "Nueva Pestaña" | `launchUrl('/tienda')` | Opens in new browser tab (no editor) |

---

## ✅ Multi-page and system-page editing (current)

The December 2025 home-only limitation is obsolete. The page menu in
`PublicStoreLayout` is the canonical editor route controller for home, CMS,
policy, and routed system pages. It preserves inline edit/preview context,
tracks `currentPageId` / `currentPageSlug`, loads the correct page blocks or
system-page data, and saves through the same global editor pipeline.

- Never edit page content through SQL as a substitute for the inline editor.
- Never recreate a standalone `/website/editor` route.
- Routed pages such as `/productos` must execute their normal initial data-load
  and filter lifecycle inside the editor shell.
- Page navigation must preserve drafts or show an explicit unsaved-change
  guard and must normalize clean/public versus ERP-mounted routes through the
  shared route controller.

---

## 🗑️ DELETED FILES (Dec 2025)

The following files were REMOVED because they caused confusion:

| Deleted File | Reason |
|--------------|--------|
| `odoo_style_editor_page.dart` | Standalone editor that was NEVER used - caused massive confusion |
| `website_editor_page.dart` | Wrapper that just returned OdooStyleEditorPage |

**The `/website/editor` route has been removed.** All editing happens inline via the public store.

---

## Core Architecture

### Database Tables
```sql
-- Pages (multi-page support)
website_pages (
  id, tenant_id, slug, title, is_published, is_home, is_system, template, meta_description, created_at, updated_at
)

-- Blocks (visual components)
website_blocks (
  id, tenant_id, page_id, block_type, order_index, is_visible, block_data JSONB, created_at, updated_at
)

-- Settings (theme, contact info, etc)
website_settings (
  id, tenant_id, key, value, created_at, updated_at
)
```

### Block System

**Block Types Available** (`lib/modules/website/models/website_block_type.dart`):
```dart
enum WebsiteBlockType {
  hero,           // Banner with title, subtitle, CTA button, background image
  carousel,       // Multi-slide hero with navigation
  products,       // Product grid from inventory
  services,       // Service cards with icons
  about,          // Company info with image
  testimonials,   // Customer reviews
  features,       // Feature/benefit grid
  cta,            // Call-to-action section
  gallery,        // Image gallery
  contact,        // Contact form
  faq,            // Accordion FAQ
  pricing,        // Pricing plans
  team,           // Team member cards
  stats,          // Statistics/metrics
  footer,         // Page footer
  categoryGrid,   // Category cards with images
  videoBanner,    // Video background section
  partnersBanner, // Partners/sponsors
  brandLogos,     // Brand logo carousel
}
```

### Block Data Structure

Each block stores its configuration in `block_data` JSONB:
```json
{
  "title": "Welcome to Vinabike",
  "subtitle": "Your cycling partner",
  "buttonText": "Shop Now",
  "buttonLink": "/productos",
  "backgroundImage": "https://...",
  "overlayColor": "<editor-selected-color>",
  "overlayOpacity": 0.35,
  "visibility": {
    "desktop": true,
    "tablet": true,
    "mobile": true
  }
}
```

---

## 🎨 Visual Editor Features (MUST PRESERVE)

### 1. Inline Text Editing
**Location:** `lib/modules/website/widgets/inline_editable_text_v2.dart`

Users can click on ANY text element and edit it directly in the preview:
```dart
InlineEditableTextV2(
  text: data['title'] ?? '',
  isEditMode: true,  // Enable inline editing
  onTextChanged: (newText) => _updateBlockData(block, 'title', newText),
  baseStyle: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold),
)
```

**RULE:** Every directly editable text surface MUST use
`InlineEditableTextV2` plus the shared formatting contract. Do not create a
block-local text editor or revive the legacy `InlineEditableText` pattern.

### 2. Inline Image Editing
**Location:** `lib/modules/website/widgets/inline_editable_image.dart`

Users can click on images to upload/replace:
```dart
InlineEditableImage(
  imageUrl: data['backgroundImage'],
  isEditMode: true,
  onChanged: (newUrl) => _updateBlockData(block, 'backgroundImage', newUrl),
  width: double.infinity,
  height: 400,
)
```

**RULE:** Every image field MUST use `InlineEditableImage` or the shared
schema-routed media picker for click-to-upload. A raw URL may be exposed only as
a secondary advanced option, never as the only image control.

### 3. Block Field Schema System
**Location:** `lib/modules/website/models/website_block_definition.dart`

Every block defines its editable fields:
```dart
WebsiteBlockDefinition(
  type: WebsiteBlockType.hero,
  title: 'Hero / Banner',
  fields: [
    WebsiteBlockFieldSchema(
      key: 'title',
      label: 'Título',
      type: WebsiteBlockFieldType.text,
    ),
    WebsiteBlockFieldSchema(
      key: 'buttonText',
      label: 'Texto del botón',
      type: WebsiteBlockFieldType.text,
    ),
    WebsiteBlockFieldSchema(
      key: 'buttonLink',
      label: 'Enlace del botón',
      type: WebsiteBlockFieldType.link,
      actionRole: WebsiteActionRole.primary,
      actionLabelKey: 'buttonText',
    ),
    WebsiteBlockFieldSchema(
      key: 'backgroundImage',
      label: 'Imagen de fondo',
      type: WebsiteBlockFieldType.image,
    ),
  ],
)
```

### 4. Field Types Available
```dart
enum WebsiteBlockFieldType {
  text,      // Single line text
  textarea,  // Multi-line text
  richtext,  // Rich text editor (HTML)
  link,      // Typed WebsiteLinkValueEditor / WebsiteActionEditor destination
  color,     // Color picker
  image,     // Image upload
  video,     // Video upload/selection
  number,    // Numeric input
  toggle,    // Boolean switch
  select,    // Dropdown options
  chips,     // Tag/chip list
  repeater,  // Repeatable items (testimonials, team members, etc.)
}
```

### 5. Repeater Fields (Lists)
For blocks with multiple items (testimonials, services, team):
```dart
WebsiteBlockFieldSchema(
  key: 'services',
  label: 'Servicios',
  type: WebsiteBlockFieldType.repeater,
  itemLabel: 'Servicio',
  minItems: 1,
  itemFields: [
    WebsiteBlockFieldSchema(key: 'icon', label: 'Ícono', type: WebsiteBlockFieldType.select),
    WebsiteBlockFieldSchema(key: 'title', label: 'Título', type: WebsiteBlockFieldType.text),
    WebsiteBlockFieldSchema(key: 'description', label: 'Descripción', type: WebsiteBlockFieldType.textarea),
  ],
)
```

---

## 🚨 CRITICAL RULES FOR WEBSITE DEVELOPMENT

### ❌ NEVER DO THIS:
```sql
-- WRONG: Hardcoding content in SQL
INSERT INTO website_blocks (block_data) VALUES ('{
  "content": "<h1>Hardcoded Title</h1><p>Hardcoded paragraph...</p>"
}');
```

```dart
// WRONG: Hardcoding content in Dart
Widget build(context) {
  return Text('Welcome to Vinabike'); // Hardcoded!
}
```

### ✅ ALWAYS DO THIS:
```dart
// CORRECT: Read from block_data, editable through UI
Widget build(context) {
  final title = data['title'] ?? 'Default Title';
  return InlineEditableTextV2(
    text: title,
    isEditMode: isEditMode,
    onTextChanged: (v) => onUpdateBlock('title', v),
  );
}
```

---

## 📦 Creating New Block Types

When adding a NEW block type, you MUST:

### 1. Add Enum Value
```dart
// lib/modules/website/models/website_block_type.dart
enum WebsiteBlockType {
  // ... existing types
  myNewBlock,  // Add new type
}
```

### 2. Add Icon
```dart
// In WebsiteBlockTypeX extension
IconData get icon => switch (this) {
  // ...
  WebsiteBlockType.myNewBlock => Icons.my_icon,
};
```

### 3. Register Block Definition
```dart
// lib/modules/website/models/website_block_registry.dart
WebsiteBlockType.myNewBlock: WebsiteBlockDefinition(
  type: WebsiteBlockType.myNewBlock,
  title: 'Mi Nuevo Bloque',
  description: 'Descripción del bloque',
  defaultData: {
    'title': 'Título por defecto',
    'content': 'Contenido por defecto',
    'imageUrl': null,
    'buttonText': null,
    'buttonLink': null,
  },
  fields: [
    // Define ALL editable fields
    WebsiteBlockFieldSchema(key: 'title', label: 'Título', type: WebsiteBlockFieldType.text),
    WebsiteBlockFieldSchema(key: 'content', label: 'Contenido', type: WebsiteBlockFieldType.textarea),
    WebsiteBlockFieldSchema(key: 'imageUrl', label: 'Imagen', type: WebsiteBlockFieldType.image),
    WebsiteBlockFieldSchema(key: 'buttonText', label: 'Texto del Botón', type: WebsiteBlockFieldType.text),
    WebsiteBlockFieldSchema(
      key: 'buttonLink',
      label: 'Acción principal',
      type: WebsiteBlockFieldType.link,
      actionRole: WebsiteActionRole.primary,
      actionLabelKey: 'buttonText',
    ),
  ],
),
```

### 4. Add Renderer
```dart
// lib/modules/website/widgets/website_block_renderer.dart
case WebsiteBlockType.myNewBlock:
  return _buildMyNewBlock(
    context: context,
    data: data,
    primaryColor: primaryColor,
    // ... other params
  );

static Widget _buildMyNewBlock({
  required BuildContext context,
  required Map<String, dynamic> data,
  required Color primaryColor,
  // ...
}) {
  final title = data['title'] as String? ?? 'Default';
  final content = data['content'] as String? ?? '';
  final imageUrl = data['imageUrl'] as String?;
  final buttonText = data['buttonText'] as String?;
  final buttonLink = data['buttonLink'] as String?;
  
  return Container(
    // Build UI using data from block_data
    // ALL content comes from editable fields!
  );
}
```

### 5. Add to Editor Preview
Registration is necessary but does not guarantee parity. Wire the editable and
public renderers to the same schema/value resolvers, then verify Edit, Preview,
and published rendering with the mandatory matrix in
`docs/architecture/website-editor-contract.md`.

---

## 🔗 Website Link System (STANDARD - Jan 2026)

**Navigation has canonical owners:** block/card CTA usage is editor-owned through
the shared action/destination controls, while header/footer menu placement and
hierarchy are owned only by `website_navigation`.

If a UI element can navigate (button, card, menu item, footer link, banner CTA, “ver todos”, etc.), it MUST:
1) Be configurable in the editor UI.
2) Be saved to the database.
3) Be rendered and navigated EXACTLY as saved.

### Why we need a standard
`block_data` is stored as `jsonb` and Flutter treats it as `Map<String, dynamic>`.
That means saving the “wrong key” (e.g. `link` vs `ctaLink`) will not error at save-time: it’s valid JSON.
If the renderer reads a different key, it can silently navigate to an old/stale value.

### Canonical UX (one picker everywhere)
All link-capable fields MUST use the same editor widget and UX:
- Use `WebsiteLinkValueEditor` for every “destination” field.
- Do NOT use raw text fields for links (no manual URL typing-only UX).
- The UI must support:
  - Picking an internal website page
  - Picking common internal routes (Inicio, Productos, Contacto, etc.)
  - Entering an external URL

### Canonical stored value format
We standardize on a **single string href** (stored in whatever field key the block schema defines), with consistent rules:
- **Internal links:** store clean public-store paths (preferred):
  - `/` (home)
  - `/productos`
  - `/productos?q=botellas%20de%20agua` (search term)
  - `/productos?type=service` (services view)
  - `/pagina/<slug>` (custom pages)
- **External links:** store full absolute URL: `https://...`
- **Legacy links:** `/tienda/...` may exist in old data; editor/save logic SHOULD normalize to clean paths.
- **Avoid legacy params:** do NOT generate `?categoria=mtb`. Prefer `q=` for tokens or `category=<uuid>` when we truly mean category ID.

### Data model rules (prevent “Frankenstein” drift)
- For a given clickable element, there MUST be exactly one semantic destination
  and one visible editor control.
  - Example: a Category Grid card must not have both `ctaLink` and `link` with different meanings.
- If we must support legacy aliases temporarily:
  - `WebsiteActionValue`, the provider, and `WebsiteService` MUST reconcile the
    label/href/presentation aliases and structured `actions` value atomically.
  - The renderer MUST use the shared resolved action; hidden stale aliases must
    never override the visible editor control.
- Never introduce a new “alias” key casually. If you rename a field, treat it as a migration.

### Renderer rules
- The renderer must not hardcode destinations.
- For internal navigation, always call the provided `onNavigate?.call(href)` (it routes through the store’s navigation normalization layer).
- Only use safe fallbacks (`/productos`, `/`) when a destination is truly missing.

### Schema rule for block definitions
Any destination field in a block definition MUST use `WebsiteBlockFieldType.link`.
Never define link fields as plain `text`.

### Navigation Management (menus/footer)
Navigation editor screens must reuse the same `WebsiteLinkValueEditor` so menu links behave exactly like block links.
This keeps UX consistent and eliminates special-case pickers.

---

## 🧱 Website Editor Standardization (NORTH STAR - Jan 2026)

The real enemy is not “a single bug” — it’s **drift**. The Website Builder stores configuration in `jsonb`, so schema mismatches and inconsistent UX can silently persist in production data.

### What we learned (root cause)
- The editor can save any JSON keys without errors; “wrong key” data is still valid.
- If a renderer reads a different key (or has hardcoded fallbacks), the UI becomes a **Frankenstein**: user edits appear to “not work”, old values “win”, and behavior differs across blocks.
- Fixing one block at a time doesn’t scale. We need **shared capability systems** that every block uses.

### The solution direction (capability systems)
When multiple blocks share the same capability, they MUST share the same widgets, data rules, and behavior.

**Capability: Links**
- Use the Link System standard above (single href string, `WebsiteLinkValueEditor`, normalize legacy `/tienda/*` + legacy query params).
- Renderer must always route via `onNavigate?.call(href)` (no direct hardcoded route logic inside blocks).

**Capability: Inline Text Editing**
- Use `InlineEditableTextV2` for any inline-editable text going forward.
- Toolbars must be consistent via a preset (e.g. `TextToolbarPreset.textOnly/minimal/basic/full`) rather than ad-hoc per block.
- Do not introduce new “simple” text editors for convenience; migrate older ones when touching a block.

**Capability: Inline Images / Media Controls**
- Use `InlineEditableImage` for click-to-replace everywhere.
- If a block renders a cover/background image (hero, carousel, banners, cards), it should support the same **mobile focal point / background positioning** data model and editor controls.
- Do not implement per-block image alignment UX; use shared controls and shared stored keys.

**Capability: Navigation Normalization**
- Any href coming from the editor may be legacy (`/tienda/...`) or historically inconsistent (old params like `categoria=`).
- Normalize at load/save boundaries (service layer) and navigate through the store’s normalization layer.

### Data discipline rules (how we stop drift)
- **Defaults live in block definitions/registry**, not in renderers.
- **Editor writes canonical keys** only. If legacy aliases exist, keep them in sync until migration is complete.
- **WebsiteService must normalize** blocks on load/save so persisted data becomes more correct over time.
- **Never add a second key for the same meaning** (e.g. avoid `link` + `ctaLink` unless explicitly in a compatibility window).

### Migration philosophy (future-proof, no surprises)
- Prefer “compat + normalize + converge” over one-off hacks.
- If production data already contains legacy keys/values, fix it by:
  1) Normalizing on load (so the UI behaves correctly immediately)
  2) Normalizing on save (so edits permanently repair the data)
  3) Optionally running a one-time data cleanup for the tenant

### Definition of done (for any website editor change)
- The same capability behaves the same across blocks (UX + stored keys + navigation).
- Editor-assigned values always win over old/hardcoded behavior.
- If legacy data exists, it is handled (and ideally normalized) so we don’t regress later.

---

## 🖼️ Media System

### Image Fields
```dart
WebsiteBlockFieldSchema(
  key: 'imageUrl',
  label: 'Imagen',
  type: WebsiteBlockFieldType.image,
)
```

Images are:
1. Uploaded to Supabase Storage (`website/blocks/` folder)
2. URL stored in `block_data.imageUrl`
3. Rendered with `InlineEditableImage` for click-to-replace

### Video Fields (VideoBanner block)
```dart
defaultData: {
  'videoUrl': null,  // YouTube/Vimeo URL
  'posterImage': null,  // Fallback image
  'autoplay': true,
  'loop': true,
  'muted': true,
}
```

---

## 📄 Multi-Page System

### Page Templates
```dart
enum PageTemplate {
  defaultTemplate,  // General purpose
  landing,          // Marketing landing page
  productList,      // Product catalog
  blog,             // Blog/article page
}
```

### Creating Pages
Pages are created in the Website Editor:
1. Click "Nueva Página" button
2. Enter title and slug
3. Select template (determines default blocks)
4. Add/edit blocks
5. Publish

### Route Structure
```
/tienda                    - Home page (is_home = true)
/tienda/productos          - Product catalog
/tienda/producto/:id       - Product detail
/pagina/:slug              - Custom pages (nosotros, terminos, etc.)
/cuenta                    - Customer account
```

### Policy Pages Routing (Dec 2025 fix)
- Use `StaticPolicyPage` (in `lib/public_store/pages/static_policy_page.dart`) for policy/info slugs like `/nosotros`, `/terminos`, `/privacidad`, `/devoluciones`, `/envios`.
- Wrap it in `PublicStoreWrapper` in `app_router.dart`; do **not** route these to `DynamicWebsitePage` (causes redirect loops and loses inline editing).
- `StaticPolicyPage` already wires `WebsiteEditModeProvider` + `EditableBlockRenderer`, so `?edit=true` / `?preview=true` keep inline editing on these pages.
- Provide a `fallbackTitle` per slug to avoid null titles when the page row is missing or unpublished.

---

## 🎨 Theme System

Theme settings stored in `website_settings`:
```
theme_primary_color     - Main brand color
theme_accent_color      - Secondary/highlight color
theme_background_color  - Page background
theme_text_color        - Default text color
theme_heading_font      - Font family for titles
theme_body_font         - Font family for body text
theme_heading_size      - Base heading size (px)
theme_body_size         - Base body size (px)
theme_section_spacing   - Gap between blocks (px)
theme_container_padding - Content padding (px)
button_style           - Global button shape: sharp, rounded, or pill
button_size            - Global button size: small, medium, or large
```

All blocks inherit theme settings automatically. Navigational CTAs render
through `WebsiteActionButton`; Canvas buttons inherit the same theme unless the
user explicitly disables `Usar estilo global del tema` for that element.

---

## ⚠️ Checklist for Website Features

When creating ANY website feature:

- [ ] **Which editor control/data owner owns this change?** (theme setting, block field, navigation row, page/SEO record, product/category/business data)
- [ ] **Can the user change/revert it later without an agent?** (If not, add the editor feature first)
- [ ] **Does it reuse the canonical shared control for this capability?** (link picker, text toolbar, media/focal point, color, action, responsive visibility)
- [ ] **If this is an editor consistency task, did you audit every block/capability instead of only the examples in the prompt?**
- [ ] **Does staged content/config save only through the global editor `Guardar`?** (No block-local direct-save buttons)
- [ ] **Is all content editable?** (No hardcoded text/images)
- [ ] **Does it use InlineEditableTextV2?** (For directly editable text fields)
- [ ] **Does it use InlineEditableImage?** (For images)
- [ ] **Is there a block definition?** (In website_block_registry.dart)
- [ ] **Are all fields defined?** (With proper types)
- [ ] **Does it use the shared action contract for buttons/links?** (`WebsiteActionValue`, `WebsiteActionEditor`, `WebsiteActionButton`)
- [ ] **Does it respect theme settings?** (Colors, fonts)
- [ ] **Is it responsive?** (desktop/tablet/mobile visibility)
- [ ] **Is there a renderer?** (In website_block_renderer.dart)
- [ ] **Is the default data sensible?** (Placeholder content, not real data)
- [ ] **Does the editable block derive composition from real constraints without
      imposing a universal centered layout?**
- [ ] **Is the full intended selection area hit-testable and semantically
      labelled without relying on painted overflow?**

---

## Editable Block Rendering Contract

Website blocks remain editor-owned and must preserve selection, inline editing,
schema-driven controls, global save semantics, reloadability, and public
rendering parity. This is a capability contract, not a universal visual
template.

- Size, alignment, background, rhythm, density, media treatment, and composition
  come from the current theme, editor-owned values, content, breakpoint, and
  purpose of the block.
- Do not copy historical fixed heights, centered white canvases, universal
  max-width wrappers, large padding, or mandatory `Center` /
  `LayoutBuilder` structures into new renderers.
- Full-bleed media, editorial content, product grids, calls to action, and
  transactional blocks may require different compositions while using the same
  theme roles and editor contracts.
- Selection affordance must remain clear without leaking editor chrome into the
  published site or turning every block into a heavy outlined rectangle.
- Resizing or changing breakpoint must preserve the selected block and unsaved
  editor state.
- Reuse canonical text, media, link, color, typography, visibility, product,
  collection, and repeater controls. A renderer-only option is incomplete.
- Visual examples in historical plans are non-authoritative. Validate new work
  against both canonical GUI guides and the Website Builder editor contracts.
- Test real editor and public hosts at phone, tablet, and desktop widths,
  including long content, text scale, media failure, selection, save, reload,
  and navigation with a dirty draft.

## 🔍 Reference Files

| File | Purpose |
|------|---------|
| `lib/public_store/widgets/public_store_layout.dart` | Main layout with edit button & panel integration |
| `lib/modules/website/widgets/website_editor_panel.dart` | Side panel editor (6600 lines) |
| `lib/modules/website/providers/website_edit_mode_provider.dart` | Edit state management |
| `lib/modules/website/widgets/editable_block_renderer.dart` | **CRITICAL:** Adds editor chrome and typed edit bindings; all 24 families delegate to the shared content renderer (no `_buildEditable*` remains) |
| `lib/public_store/pages/public_home_page.dart` | Home page with full editing support |
| `lib/public_store/pages/dynamic_website_page.dart` | Dynamic CMS pages with shared Edit/Preview/Public page composition |
| `lib/modules/website/models/website_block_type.dart` | Block type enum |
| `lib/modules/website/models/website_block_definition.dart` | Field schema definitions |
| `lib/modules/website/models/website_block_registry.dart` | Block registration & defaults |
| `lib/modules/website/widgets/website_block_renderer.dart` | Pure shared block content used by `PageComposition`; Edit adds chrome outside it |
| `lib/modules/website/widgets/inline_editable_text_v2.dart` | Inline text editing widget (with formatting) |
| `lib/modules/website/widgets/inline_editable_image.dart` | Inline image editing/upload widget |
| `lib/modules/website/services/website_service.dart` | Database operations for blocks/pages (**includes page_id in saves**) |

---

# 📣 Marketing Module

- Campaign builder (email, SMS, push)
- Customer segmentation based on CRM data
- Promotion rules (discounts, bundles)
- Scheduled and triggered campaigns
- Integration with Analytics for performance tracking

---

# 📊 Analytics Dashboard

- Sales by product/category/date
- Inventory turnover and valuation
- Customer lifetime value
- Maintenance cost breakdown
- HR metrics (attendance, payroll trends)
- Campaign performance (open rate, conversion)

---

# 📦 Suggested Folder Structure

`plaintext
lib/
├── modules/
│   ├── sales/
│   ├── purchases/
│   ├── inventory/
│   ├── maintenance/
│   ├── accounting/
│   ├── crm/
│   ├── hr/
│   ├── website/
│   ├── marketing/
│   ├── analytics/
│   └── settings/
├── shared/
│   ├── models/
│   ├── services/
│   ├── widgets/
│   └── themes/
`

Each module:

- Has its own routes (GoRouter)
- Uses shared models (e.g. Product, Order, Customer, Employee)
- Follows the same UI design system

---

# 🧠 Copilot Expectations

Copilot must:

- Maintain consistent naming across modules
- Reuse shared models and widgets
- Respect business rules (e.g. inventory deduction, tax calculation)
- Avoid GUI fragmentation (no random button styles)
- Handle dark mode, language, and time zone globally
- Generate audit-ready accounting logic
- Use PostgreSQL syntax and constraints
- Avoid hardcoded values—use config or constants
- Use modular architecture with clean separation of concerns

---

# Image Handling Rules

- Use images when they materially help identification, product understanding,
  evidence, or a business decision. Do not add avatars or decorative media to
  every entity merely because an image field exists.
- Reuse the current shared media services and widgets only when they satisfy the
  canonical GUI guides: upload, caching, optimization, responsive variants,
  loading, failure, semantics, and dark/light contrast.
- Store the canonical media reference and metadata, not binary payloads in
  ordinary business rows.
- Product galleries preserve canonical ordering and identity; list previews and
  detail media may use different responsive variants.
- Shape, crop, focal point, placeholder, and sizing come from the visual system,
  content, and context. A circular avatar is not a universal profile recipe.
- Lazy-load and optimize large media without hiding authoritative failures or
  causing layout shift.

---

# Search and Filtering Rules

- Make search immediately discoverable when users cannot efficiently scan the
  available set. Do not derive that decision from a universal item-count
  threshold.
- Search fields may be integrated into a header or toolbar and may expand on a
  compact surface. Avoid stacking another permanent row when the host can
  provide the same clear entry point.
- Search the domain fields users recognize, such as code, name, RUT, email,
  SKU, or category, and handle Spanish characters correctly.
- Large or server-owned datasets require server-backed search and bounded
  pagination or lazy loading. A filtered preview page is not a complete result.
- Preserve query, filters, scope, sorting, selection, and scroll through
  list-detail-return flows.
- Reuse a shared search behavior and state contract; icon placement and exact
  geometry remain contextual visual decisions.

---

# Import services (CSV, Excel, Zoho)

- Agents own routine import preparation, dry-runs, execution, read-back, and
  reporting. Human intervention is valid only for an unavailable credential,
  provider login/approval, or an irreversible business choice.
- Product stock imports call only the authenticated, tenant-scoped,
  idempotent, audit-linked `public.apply_product_import_stock` RPC. Never call
  `public.set_config`, `public.import_product_with_context`, trigger helpers, or
  direct product-stock updates.
- A different aggregate import needs its own narrow atomic RPC, durable
  idempotency key/receipt, pgTAP contract, and canonical-schema mirror.
- Validate the full batch before writes; use stable import references; isolate
  failures without hiding them; and read back affected records, stock
  movements, journal/audit evidence, and tenant invariants.
- Private credentials follow `docs/development/SUPABASE_WORKFLOW.md`. Ignored
  files under `scripts/zoho_import/*.py` are quarantined historical artifacts,
  not working examples. A needed importer must first be tracked, reviewed, and
  tested.
- `codex_test_runner` remains a sealed, passwordless `NOLOGIN` production
  diagnostic reader. Do not grant it mutation or routine-execution access.

---

# Multi-Tenant Auth Intent and Onboarding

> Corrected 2026-08-04: the earlier text incorrectly described every Auth
> signup as an ERP-owner registration. That legacy behavior created seeded,
> owner-authorized tenants for storefront customers and must never return.

- `public.handle_new_user()` is an intent router, not a generic tenant
  initializer. A public-store customer signup may create or recover only its
  tenant-scoped `customers` membership. It never creates `tenants` or
  `user_profiles`, and mutable user metadata is not authority.
- A new ERP tenant and its foundation seeds are created only through the
  explicit owner-registration intent with validated shop metadata. OAuth on
  the ordinary ERP login is an access path for an already assigned identity,
  not implicit owner registration.
- Staff join an existing tenant only through the server-owned invitation
  flow. One Auth identity may legitimately retain customer memberships and one
  active ERP staff profile; accepting the invitation adds ERP authority while
  preserving every customer membership. The token-bound acceptance lookup
  determines whether that exact email already has an Auth identity: existing
  customers go directly to sign-in, while only a genuinely new identity is
  offered account creation. Never ask an existing customer to register a
  second account or encode this decision in client-only heuristics.
- `admin-user-management` owns one invitation-identity evaluator shared by the
  read-only preflight and the mutation. Existing customers are eligible;
  existing ERP, Worker Space, employee-history and suspended membership
  conflicts are typed, tenant-safe and fail before any invitation write or
  email. The Flutter dialog stays open with the entered values when either
  preflight or delivery fails.
- Legacy accidental customer tenants are never repaired with an alias account,
  generic tenant deletion or ad-hoc SQL. Use only
  `repair_legacy_accidental_customer_tenant_identity`: it is service-only,
  serializes the Auth identity, verifies the exact customer/profile/tenant
  graph and absence of business data, archives rather than deletes the source
  tenant, removes only the corrupt profile, rebuilds Auth metadata from active
  DB relationships, revokes sessions and writes an immutable receipt. A drifted
  precondition rolls back the whole operation; executing it against production
  remains an explicitly authorized data repair.

Canonical implementation and regressions:

- `supabase/migrations/20260726020000_harden_auth_tenant_provisioning.sql`
- `supabase/migrations/20260726232000_enforce_employee_access_identity_xor.sql`
- `supabase/migrations/20260804150000_add_guarded_legacy_auth_identity_repair.sql`
- `supabase/functions/admin-user-management/index.ts`
- `supabase/tests/auth_tenant_provisioning_hardening.sql`
- `supabase/tests/employee_access_identity_xor.sql`
- `supabase/tests/legacy_auth_identity_repair.sql`

---

# 📦 Barcode Scanner Support

The app supports **3 types of barcode scanners**:

## 1. USB/Keyboard Scanners (Recommended for Desktop/POS)
- Works on all platforms (Windows, macOS, Linux, Web)
- No drivers needed - plug and play
- Scanner emulates keyboard input
- Most economical option
- Examples: Symbol LS2208, Honeywell Voyager, Inateck BCST-70

## 2. Bluetooth Scanners (Mobile/Tablet)
- For Windows, Android, iOS
- Wireless freedom
- Requires Bluetooth pairing
- Examples: Socket Mobile, Honeywell Voyager 1602g

## 3. Mobile Phone as Scanner (NEW)
- Use phone camera as wireless scanner
- No additional hardware needed
- Perfect for inventory/warehouse
- Cross-platform (any phone with camera)

**Implementation:** `lib/modules/settings/pages/barcode_scanner_config_page.dart`

---

# 🔄 Key Business Logic Patterns

## Expense Account vs Expense Category

- Expense accounts are ledger-level posting destinations. They may be specific, for example `Agua` and `Luz` as subaccounts under `Servicios Básicos`.
- Expense categories are operational/reporting buckets for UI filters, templates, OCR defaults, and expense review. They should encompass a broader set of related accounts, not mirror every account one-to-one.
- Do not create a new expense category every time a new account is added. Add a category only when it creates a useful reporting/review bucket that users would naturally filter by.
- Utility subaccounts such as water, electricity, gas, sanitation, or provider-specific accounts like Esval should normally categorize as `Servicios Básicos` while posting to the precise account.
- When adding OCR or quick-expense automation, prefer broad categories first and precise accounts second. Example: Esval receipt → category `Servicios Básicos`, account `Agua`.

## Invoice → Journal Entry Flow

**Sales Invoice:**
1. User creates invoice → `sales_invoices` INSERT
2. Trigger `trg_sales_invoices_change` fires
3. Calls `handle_sales_invoice_change()`
4. If posted → creates journal entry with:
   - DEBIT: Cuentas por Cobrar (1130)
   - CREDIT: Ventas (4101) + IVA Débito (2110)
5. Deducts inventory via `consume_sales_invoice_inventory()`

**Purchase Invoice:**
1. User creates invoice → `purchase_invoices` INSERT
2. Trigger `trg_purchase_invoices_change` fires
3. If posted → creates journal entry with:
   - DEBIT: Expense account + IVA Crédito (2120)
   - CREDIT: Cuentas por Pagar (2101)
4. Increases inventory via `consume_purchase_invoice_inventory()`

**Payment Recording:**
- Trigger on `sales_payments`/`purchase_payments` INSERT
- Creates journal entry:
  - DEBIT: Payment method account (Caja/Banco)
  - CREDIT: Cuentas por Cobrar/Pagar
- Updates invoice `paid_amount` and `status`

## Mechanic Job (Trabajo) ↔ Invoice Flow

**Location:** `lib/modules/bikeshop/services/bikeshop_service.dart`

1. A service/warranty job owns operational bikes, diagnosis, parts/services,
   duration, status and work notes.
2. One linked `sales_invoice` owns the customer document, revenue, IVA,
   receivable, inventory and COGS.
3. Job→invoice and invoice→job synchronization must preserve the same
   `mechanic_job_items.id` and use diff/upsert. Never delete/recreate every line;
   tasks and per-bike attribution depend on stable parents.
4. Payment is the only interactive place that chooses sales `tax_treatment`.
   The atomic payment command classifies/posts the invoice first and then
   settles receivable. Workshop and payment rows only mirror that tax truth.
5. Removing an active job uses soft delete and preserves the linked invoice and
   accounting evidence. Financial documents follow their own void/correction
   policy; do not restore bidirectional cascade deletion.
6. Historical workshop repair must use the database-admin-only, batch-keyed,
   audited, purpose-specific backfills. It may repair deterministic operational
   mirrors but must never guess ambiguous line links or implicitly repair
   legacy inventory/GL. The broad `apply_workshop_invoice_backfill` proposal is
   not a deployed repair boundary.
7. Never use visible `invoice_number` or `journal_entries.source_reference` as
   an accounting key: historical numbers can be duplicated. Canonical sales
   journal ownership is `source_document_type` + `source_document_id` (the
   invoice/payment UUID); `source_reference` is display/search compatibility.
   Legacy repair may use a unique exact number, or exact amount to disambiguate
   a duplicate number, but must leave orphan/ambiguous journals unresolved.
   New duplicate sales invoice numbers are blocked.

---

# 💰 Tax Treatment (IVA 19%) - CRITICAL DIFFERENCES

## Sales Invoices: Tax is INCLUDED in Price

**Concept:** Customer sees final price on shelf/website. Tax is embedded.

**Example:** Selling a bicycle for $119,000 CLP
- Display price: $119,000 (what customer pays)
- When "IVA Incluido" selected:
  - Neto (Net): $100,000 (calculated: $119,000 ÷ 1.19)
  - IVA (19%): $19,000 (calculated: $119,000 - $100,000)
  - Total: $119,000 (unchanged - customer pays this amount)

**Calculation Logic:**
```dart
// Sales Invoice (lib/modules/sales/pages/invoice_form_page.dart)
double get _netAmount {
  if (_taxTreatment == TaxTreatment.taxIncluded) {
    return _subtotal / 1.19;  // Extract net by dividing
  } else {
    return _subtotal;
  }
}

double get _iva {
  if (_taxTreatment == TaxTreatment.taxIncluded) {
    return _subtotal - _netAmount;  // Tax is difference
  } else {
    return 0;
  }
}

double get _total => _subtotal;  // Total stays the same (what customer sees)
```

**Use Cases:**
- POS sales (retail)
- Service invoices (Trabajos module)
- Customer-facing transactions
- E-commerce product prices

---

## Purchase Invoices: Tax is ADDED on Top

**Concept:** Supplier quotes net price. We add tax on top to calculate total.

**Example:** Buying inventory for $100,000 CLP net
- Supplier quotes: $100,000 net
- When "IVA Incluido" selected:
  - Subtotal (Neto): $100,000 (supplier's quoted price)
  - IVA (19%): $19,000 (calculated: $100,000 × 0.19)
  - Total: $119,000 (calculated: $100,000 + $19,000)

**Calculation Logic:**
```dart
// Purchase Invoice (lib/modules/purchases/pages/purchase_invoice_form_page.dart)
double get _netAmount {
  return _subtotal;  // Net is always the subtotal for purchases
}

double get _iva {
  if (_taxTreatment == TaxTreatment.taxIncluded) {
    return _subtotal * 0.19;  // Add 19% tax
  } else {
    return 0;
  }
}

double get _total {
  if (_taxTreatment == TaxTreatment.taxIncluded) {
    return _subtotal + _iva;  // Add tax to get total
  } else {
    return _subtotal;
  }
}
```

**Use Cases:**
- Purchasing inventory from suppliers
- Buying parts/components
- Import costs
- Service provider invoices

---

## Why the Difference?

**Sales (Tax Included):**
- Retail customers see **final prices** (tax already embedded)
- We **extract** the tax component for accounting: `net = total ÷ 1.19`
- Customer pays the displayed amount (no surprise at checkout)

**Purchases (Tax Added):**
- Suppliers quote **net prices** (before tax)
- We **add** tax on top to get total: `total = net + (net × 0.19)`
- Common in B2B transactions where tax is itemized separately

## Accounting Impact

**Sales IVA (Débito Fiscal):**
- Credit account (liability)
- We owe this to SII (Chilean tax authority)
- Account code: 2110

**Purchase IVA (Crédito Fiscal):**
- Debit account (asset)
- We can claim this back from SII
- Account code: 2120

**Net IVA Payable:**
```
Sales IVA - Purchase IVA = Amount owed to tax authority
```

**Example:**
- Sold $1,190,000 with IVA → Sales IVA = $190,000 (liability)
- Bought $595,000 with IVA → Purchase IVA = $95,000 (asset)
- Net IVA Payable = $190,000 - $95,000 = $95,000 owed to SII

---

**⚠️ CRITICAL FOR COPILOT:**
- **NEVER** use the same calculation for sales and purchases
- **ALWAYS** check if you're in sales or purchases module
- Sales: Divide by 1.19 to extract tax
- Purchases: Multiply by 0.19 to add tax
- This is Chilean tax law compliance - incorrect calculations = legal issues

---

**Bidirectional Cascade Delete:**

# 🔐 Row Level Security (RLS) Best Practices

## Policy Template (Copy-Paste for New Tables)

```sql
-- Enable RLS
alter table table_name enable row level security;

-- Drop old policies
drop policy if exists "table_select" on table_name;
drop policy if exists "table_insert" on table_name;
drop policy if exists "table_update" on table_name;
drop policy if exists "table_delete" on table_name;

-- Create new policies
create policy "table_select" on table_name
  for select to authenticated
  using (tenant_id = public.user_tenant_id());

create policy "table_insert" on table_name
  for insert to authenticated
  with check (tenant_id = public.user_tenant_id());

create policy "table_update" on table_name
  for update to authenticated
  using (tenant_id = public.user_tenant_id());

create policy "table_delete" on table_name
  for delete to authenticated
  using (tenant_id = public.user_tenant_id());
```

**CRITICAL:** Always include `to authenticated` or policy defaults to public role (bypasses RLS)!

---

# 📝 Naming Conventions

## Database

- Tables: `snake_case` plural (e.g., `sales_invoices`, `mechanic_jobs`)
- Columns: `snake_case` (e.g., `invoice_number`, `total_amount`)
- Functions: `snake_case` (e.g., `create_sales_invoice_journal_entry`)
- Triggers: `trg_<table>_<action>` (e.g., `trg_sales_invoices_change`)
- Indexes: `idx_<table>_<column>` (e.g., `idx_products_tenant`)
- Foreign keys: `<table_singular>_id` (e.g., `customer_id`, `product_id`)

## Flutter/Dart

- Classes: `PascalCase` (e.g., `SalesInvoice`, `BikeshopService`)
- Files: `snake_case` (e.g., `sales_invoice.dart`, `bikeshop_service.dart`)
- Variables/functions: `camelCase` (e.g., `getTenantId()`, `invoiceNumber`)
- Constants: `lowerCamelCase` (e.g., `defaultCurrency = 'CLP'`)
- Private members: prefix with `_` (e.g., `_tenantId`, `_loadData()`)

## SQL Variables

- Prefix with `v_` for local variables (e.g., `v_tenant_id`, `v_total`)
- Prefix with `p_` for parameters (e.g., `p_invoice_id`, `p_tenant_id`)

---

# 🛒 GOOGLE MERCHANT CENTER INTEGRATION

**Complete guide for feeding products to Google Merchant Center and getting approved.**

## Architecture Overview

```
Products Table (with is_google_merchant=true)
         ↓
Supabase Edge Function (google-merchant-feed)
         ↓
XML RSS 2.0 Feed (https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/google-merchant-feed?tenant=vinabike)
         ↓
Google Merchant Center (fetches feed every 24h)
         ↓
Google Shopping / Free Listings
```

**Feed URL Pattern:**
- By subdomain: `https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/google-merchant-feed?tenant={subdomain}`
- By custom domain: `https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/google-merchant-feed?domain={custom_domain}`

**Feed Location:** `supabase/functions/google-merchant-feed/index.ts`

---

## 🚨 CRITICAL: Product Approval Requirements

### Mandatory Fields (Google WILL Reject Without These)

| Field | Database Column | Description | Example |
|-------|-----------------|-------------|---------|
| **ID** | `id` (UUID) | Unique product identifier | `775815ba-4c04-4ad8-b037-33d9ed70f06a` |
| **Title** | `name` | Product name (150 char max) | `Aceite Mineral Shimano SM-DBOIL 1 Litro` |
| **Description** | `description` | Min 150 chars! | Detailed product description |
| **Link** | Generated | Canonical clean product URL | `https://vinabike.cl/productos/{readable-slug}/{sku}` |
| **Image Link** | `image_url` | Main product image | Must be HTTPS, min 100x100px |
| **Price** | `price` + `price_currency` | With currency | `15990 CLP` |
| **Availability** | `stock_quantity` | In stock / Out of stock | Based on stock > 0 |
| **Brand** | `brand_id` → `product_brands.name` | Manufacturer | `Shimano`, `KMC` |
| **Condition** | Hardcoded | Always `new` | `new` |

### Product Identifiers: GTIN vs MPN vs identifier_exists

**🚨 THE #1 REJECTION REASON: Incorrect identifier setup!**

Google requires ONE of these combinations:
1. ✅ **GTIN** (preferred) - Universal Product Code (UPC/EAN/ISBN)
2. ✅ **Brand + MPN** - Manufacturer Part Number
3. ✅ **identifier_exists=false** - For custom/handmade products only

**Database Columns:**
- `gtin` → `<g:gtin>` tag (12-14 digits)
- `website_merchant_mpn` → `<g:mpn>` only when it is the manufacturer-assigned part number
- `sku` remains the retailer's internal stock code and must never be sent as MPN

---

## 📋 REAL-WORLD EXAMPLE: Fixing Rejected Products

### Case Study: Shimano SM-DBOIL Mineral Oil

**Initial State (REJECTED):**
```json
{
  "name": "ACEITE MINERAL SHIMANO SM-DBOIL 1 LITRO",
  "sku": "S56467",
  "gtin": null,           // ❌ EMPTY!
  "mpn": "022255354042"   // ❌ WRONG FIELD! This is a UPC, not MPN
}
```

**Google's Rejection Reason:** "Missing GTIN for this product"

**The Problem:** The UPC barcode `022255354042` was stored in the wrong field (`mpn` instead of `gtin`).

**The Fix:**
```sql
UPDATE products 
SET gtin = '022255354042', 
    mpn = null  -- Clear the wrong field
WHERE id = '775815ba-4c04-4ad8-b037-33d9ed70f06a';
```

**Corrected State (APPROVED):**
```json
{
  "name": "Aceite Mineral Shimano SM-DBOIL 1 Litro",
  "sku": "S56467",
  "gtin": "022255354042",  // ✅ CORRECT! UPC in GTIN field
  "mpn": null
}
```

**Feed Output After Fix:**
```xml
<item>
  <g:id>775815ba-4c04-4ad8-b037-33d9ed70f06a</g:id>
  <g:title>Aceite Mineral Shimano SM-DBOIL 1 Litro</g:title>
  <g:gtin>022255354042</g:gtin>  <!-- ✅ Now in correct tag -->
  <g:brand>Shimano</g:brand>
  ...
</item>
```

---

## 🔤 UNDERSTANDING GTIN, MPN, SKU, and BARCODE

### Field Definitions

| Field | What It Is | Who Assigns It | Format | Example |
|-------|-----------|----------------|--------|---------|
| **GTIN** | Global Trade Item Number | Manufacturer | 8-14 digits (UPC/EAN) | `022255354042` |
| **MPN** | Manufacturer Part Number | Manufacturer | Alphanumeric | `SM-DBOIL-1L` |
| **SKU** | Stock Keeping Unit | Retailer (YOU) | Any format | `S56467` |
| **Barcode** | Physical barcode on product | Usually = GTIN | Numeric | `022255354042` |

### How to Identify a GTIN

**GTIN is a UPC, EAN, or ISBN barcode number:**
- **UPC-A** (USA/Canada): 12 digits, starts with 0-1 → `022255354042`
- **EAN-13** (International): 13 digits → `4715575883212`
- **ISBN** (Books): 13 digits, starts with 978/979 → `9780123456789`

**To find GTIN:**
1. Look at product barcode → that number IS the GTIN
2. Search manufacturer's website for product specs
3. Use barcode lookup sites: `https://www.barcodelookup.com/`

### Database Column Mapping

| Database Column | Feed Tag | What to Store |
|-----------------|----------|---------------|
| `gtin` | `<g:gtin>` | UPC/EAN barcode number (12-14 digits) |
| `website_merchant_mpn` | `<g:mpn>` | Manufacturer-assigned part number only |
| `sku` | `<g:id>` is not derived from this today | Your internal retailer stock code; never an MPN |
| `barcode` | Fallback for gtin | If gtin is empty, feed uses barcode |

**⚠️ CRITICAL: an internal SKU is not an MPN. Never substitute one for the other.**

Our feed logic:
```typescript
// GTIN: prefer gtin field, fallback to barcode
const gtin = product.gtin || product.barcode || ''

// MPN: only use a value explicitly verified from the manufacturer
const mpn = product.website_merchant_mpn || ''
```

---

## 🏷️ Products WITHOUT GTIN (identifier_exists=false)

For products that genuinely don't have a GTIN:
- Custom/handmade products
- Local/artisan products
- Very old products without barcodes
- Store-branded items

**Feed Logic:** omit unknown identifiers. Do not infer `identifier_exists=false`
merely because the local GTIN/MPN fields are blank. That assertion is valid
only after staff verifies that the manufacturer assigned no unique product
identifier; the current schema has no reviewed field for that assertion.

---

## 📝 Product Data Quality Checklist

### Before Enabling Google Merchant for a Product:

- [ ] **Title:** Clear, descriptive, NO ALL CAPS (feed auto-fixes excessive caps)
- [ ] **Description:** Minimum 150 characters (feed auto-expands if shorter)
- [ ] **Image:** At least 100x100px, HTTPS URL, white/clean background preferred
- [ ] **Price:** Greater than 0, correct currency (CLP for Chile)
- [ ] **Brand:** Must be set (either brand_id or brand text field)
- [ ] **GTIN:** If product has barcode, enter the barcode number here
- [ ] **MPN:** Enter only the manufacturer-assigned code; never copy the internal SKU
- [ ] **Stock:** Set accurate inventory (affects availability status)
- [ ] **Category:** Assigned to a product category

### Enable in Product Form:

1. Set `is_published = true` (required for website)
2. Set `is_google_merchant = true` (enables in feed)
3. Set `lifecycle_status = 'active'`

---

## 🔧 Database Fields for Google Merchant

### Products Table Columns (Relevant to Feed)

```sql
-- Core product data
name text not null,
sku text,                    -- Retailer stock code; never emitted as MPN
description text,
price numeric not null,
price_currency text default 'CLP',
stock_quantity integer,

-- Images
image_url text,              -- Main image → <g:image_link>
image_urls text[],           -- Gallery → <g:additional_image_link>

-- Identifiers
gtin text,                   -- UPC/EAN → <g:gtin>
barcode text,                -- Fallback for GTIN

-- Brand & Category
brand_id uuid references product_brands(id),
brand text,                  -- Fallback if no brand_id
category_id uuid references product_categories(id),
category_name text,          -- Fallback for category

-- Visibility flags
is_active boolean default true,
is_published boolean default false,      -- Must be true for website
is_google_merchant boolean default false, -- Must be true for feed
lifecycle_status text default 'active',
```

### Updating GTIN via API

Use the normal tenant-scoped product workflow. For an explicitly authorized
repair, inspect through `scripts/db/query.sh`, execute the smallest guarded
tenant-scoped write, and read it back as documented in
`docs/development/SUPABASE_WORKFLOW.md`. Never source a repository `.env` or use
a shared secret-key curl command for an ad hoc product mutation.

---

## 🔄 Feed Refresh & Troubleshooting

### Google Merchant Center Re-fetch

After fixing product data:
1. Wait 1-4 hours for feed cache to expire (Cache-Control: 1 hour)
2. Or manually trigger re-fetch in Google Merchant Center:
   - Products → Feeds → Your Feed → Fetch Now
3. Products re-index within 24-48 hours

After changing product URL generation:
1. Deploy `google-merchant-feed`; a storefront deploy alone does not update the feed.
2. Confirm `<g:link>` values use the canonical clean name-plus-SKU URLs.
3. Regenerate/deploy the public-store sitemap and SEO snapshots.
4. Trigger "Fetch now" in Merchant Center when timely propagation matters.
5. Expect Google Search to update separately after recrawl; Merchant processing
   and organic-search indexing are different systems.

### Common Rejection Reasons & Fixes

| Rejection | Cause | Fix |
|-----------|-------|-----|
| "Missing GTIN" | GTIN field empty for branded product | Add barcode to `gtin` column |
| "Invalid GTIN" | Wrong format or checksum | Verify barcode, use valid UPC/EAN |
| "Mismatched identifiers" | GTIN doesn't match product | Double-check barcode matches product |
| "Description too short" | Less than ~100 chars | Add more detail (feed auto-expands) |
| "Image too small" | Less than 100x100px | Upload larger image |
| "Price missing" | price = 0 or null | Set valid price > 0 |
| "Generic image" | Product image shows brand logo only | Use actual product photo |

### Testing Feed Locally

```bash
# Fetch feed and check product output
curl "https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/google-merchant-feed?tenant=vinabike" | head -100

# Count products in feed
curl -s "https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/google-merchant-feed?tenant=vinabike" | grep -c "<item>"
```

---

## 🛠️ Flutter Product Form: Google Merchant Fields

**Location:** `lib/modules/inventory/pages/product_form_page.dart`

The product form includes these Google Merchant-relevant fields:

1. **Basic Info Tab:**
   - Name (becomes title)
   - SKU (internal retailer code; never MPN)
   - Description (needs 150+ chars)
   - Price & Currency

2. **Details Tab:**
   - Brand (dropdown from product_brands)
   - GTIN field (for barcode)
   - Category (for product_type)

3. **Publishing Section:**
   - `is_published` toggle → Required for website
   - `is_google_merchant` toggle → Enables in feed

---

## 📊 Google Merchant Category (google_product_category)

The feed uses numeric category IDs from Google's taxonomy:

```typescript
// Emit only an explicitly reviewed taxonomy value. Otherwise omit the field
// and allow Google to categorize the product automatically.
```

**Common Cycling Categories:**
- `1085` - Bicycles
- `3618` - Bicycle Parts & Accessories
- `3636` - Bicycle Tires & Tubes
- `3612` - Bicycle Frames

**Future Enhancement:** Map each internal category to a reviewed Google taxonomy ID.

---

## ✅ Copilot Checklist: Adding Products to Google Merchant

When enabling a product for Google Merchant:

1. ✅ **Verify identifiers without guessing**
   - If barcode exists → Put it in `gtin` column
   - If the manufacturer publishes an MPN → Put it in `website_merchant_mpn`
   - If identifiers are unknown → Leave them blank; do not use SKU or assert `identifier_exists=false`

2. ✅ **Check description length** → Must be 150+ characters

3. ✅ **Verify image exists** → `image_url` must be set, HTTPS

4. ✅ **Confirm price > 0** → Feed filters out $0 products

5. ✅ **Set brand** → Either `brand_id` or `brand` text must be set

6. ✅ **Enable flags:**
   ```sql
   UPDATE products SET
     is_active = true,
     is_published = true,
     is_google_merchant = true,
     lifecycle_status = 'active'
   WHERE id = 'product-uuid';
   ```

7. ✅ **Test in feed** → Check XML output for correct tags

8. ✅ **Verify canonical link** → `<g:link>` must use
   `/productos/<readable-product-slug>/<sku>`, never a UUID URL when the
   product has a SKU

---

# 🧪 Testing Multi-Tenant Isolation

```sql
-- Verify RLS is working
SELECT 
  schemaname, 
  tablename, 
  rowsecurity 
FROM pg_tables 
WHERE schemaname = 'public' 
  AND tablename NOT LIKE 'pg_%'
ORDER BY tablename;
-- All tenant tables should have rowsecurity = true

-- Check policies exist
SELECT tablename, policyname, roles, cmd 
FROM pg_policies 
WHERE tablename = 'your_table_name';
-- Should show 4 policies (SELECT, INSERT, UPDATE, DELETE) with {authenticated} role

-- Test data isolation
SELECT * FROM your_table WHERE tenant_id = public.user_tenant_id();
-- Should only return current user's tenant data
```

**Never test in SQL Editor with service role** - it bypasses RLS! Always test from Flutter app as authenticated user.

---

# 💰 PAYROLL SYSTEM ARCHITECTURE (Dec 2025)

**Complete documentation of the Payroll Voucher system and its integration with Accounting.**

## Overview

The Payroll system automates:
1. Salary calculations based on attendance/hours worked
2. Expense creation for each employee payment
3. Journal entry generation for proper accounting

**Regla del dueño (2026-09-10): cada hora se paga a la tarifa; no existen
horas extra.** «Horas trabajadas, horas pagadas; ellos eligen qué horas
quieren trabajar.» El trigger de Asistencias del 2025-12 asumía un tramo extra
al 1,5× sobre una jornada de 9 h y, además, lo contaba dos veces: `worked_hours`
ya traía el turno completo y el exceso iba aparte a `overtime_hours`. Vicente
Díaz, 2026-09-04, 9,63 h → «34,9 h × $3.500» junto a un total de $123.358. Desde
`20260910133000_flat_hourly_pay_no_overtime` `overtime_hours` es siempre 0 en
Asistencias; las columnas y la rama × 1,5 de los comandos de borrador siguen
existiendo pero no reciben horas. No reintroducir un tramo extra sin que el
dueño lo pida.

## Canonical Payroll Lifecycle

- `draft`: a weekly calculation prepared from Attendance; it has not recognized
  accounting obligations.
- `confirmed`: the immutable weekly snapshot has been **committed** and its
  obligations recognized. Product copy is `Comprometer semana`; the SQL
  `confirm_*` name remains only for compatibility.
- `partial` and `paid`: server-derived settlement states. They are refreshed by
  payments and advances; the UI must not add a second `Confirmar semana`
  command after commitment.
- Attendance owns the source attendance records and the canonical default labor
  rate. Its weekly close seeds Payroll, but it does not make the payroll draft
  immutable: while the voucher is `draft`, the same canonical editor adjusts
  hours and rate in both the generated preview and the saved draft without
  writing either adjustment back to Attendance or the employee master rate.
  Create and update both persist through the idempotent, version-checked
  `save_payroll_voucher_draft` writer. Confirmation removes that edit boundary;
  `confirmed`, `partial` and `paid` are not editable payroll snapshots.
- When reconciliation touches a draft, it must list that draft explicitly,
  require commitment intent and return the committed voucher IDs in the
  immutable receipt before representing any money as applied.

## Database Tables

| Table | Purpose |
|-------|---------|
| `payroll_vouchers` | Header record for each payroll period (weekly/monthly) |
| `payroll_voucher_lines` | One line per employee with hours, rates, totals |
| `employees.salary_account_id` | FK to personal expense account (6101-XX) |

## Account Structure (6101-XX Hierarchy)

```
6101 - Sueldos y Salarios (Parent)
├── 6101-01 - Salario - [Employee 1]
├── 6101-02 - Salario - [Employee 2]
└── 6101-XX - Salario - [Employee N]
```

**Auto-creation:** When an employee is created, trigger `trg_create_employee_salary_account` automatically creates a sub-account under 6101.

## Key Fields for Payment Tracking

**In `payroll_voucher_lines`:**
```sql
payment_method_id UUID REFERENCES payment_methods(id)  -- FK to payment method
payment_account_id UUID REFERENCES accounts(id)        -- FK to Bank/Cash account (source)
salary_account_id UUID REFERENCES accounts(id)         -- FK to expense account (destination)
```

**⚠️ CRITICAL:** Both `payment_method_id` AND `payment_account_id` must be populated for correct journal entries!

## RPC Functions

### `generate_payroll_voucher_draft(period_start, period_end, period_label)`
- Creates voucher header and line items from attendance summary
- Pre-fills hours, rates, and calculated amounts
- Status: `draft`

### `pay_payroll_voucher(voucher_id)`
- Creates an `expense` record for each employee line
- Creates `expense_lines` with proper account references
- Triggers `create_expense_journal_entry()` via database triggers
- Status: `paid`

## Journal Entry Flow

When `pay_payroll_voucher` is called:

```
1. INSERT expenses (payment_status='paid', balance=0, posting_status='posted')
      ↓
2. INSERT expense_lines (account_id = salary_account_id from employee)
      ↓
3. TRIGGER: trg_expense_lines_change fires handle_expense_line_change()
      ↓
4. TRIGGER calls: create_expense_journal_entry(expense_id)
      ↓
5. JE Created with:
   - DEBIT: 6101-XX (Salary Expense)
   - CREDIT: 1102 (Bank) or 1101 (Cash)
```

## Income Statement Visibility

**Accrual Mode (Devengado):** Queries `journal_entries` + `journal_lines` by account type

**Cash Flow Mode (Efectivo):** Queries:
1. `sales_payments` for income
2. `purchase_payments` for supplier payments
3. `expenses` (where `payment_status='paid'`) for operating expenses including payroll

**⚠️ If payroll doesn't appear in Cash Flow mode, check:**
- `expenses.paid_at` is within date range
- `expenses.payment_status = 'paid'`
- `expenses.balance = 0`
- The `get_income_statement_data` function has the UNION for paid expenses

---

# 🔢 ACCOUNTING CONSISTENCY RULES (CRITICAL!)

**Common bugs and how to prevent them when creating accounting-related features.**

## Rule 1: Journal Entries Must Balance

```sql
-- ✅ Every JE must have: SUM(debits) = SUM(credits)
-- Verify with:
SELECT je.entry_number, 
       SUM(jl.debit_amount) as total_debit,
       SUM(jl.credit_amount) as total_credit
FROM journal_entries je
JOIN journal_lines jl ON jl.entry_id = je.id
GROUP BY je.id, je.entry_number
HAVING SUM(jl.debit_amount) <> SUM(jl.credit_amount);
-- Should return NO ROWS if balanced
```

## Rule 2: Expense JE Requires `balance = 0` AND `payment_status = 'paid'`

See `create_expense_journal_entry()` lines 7412-7414:
```sql
if payment_status = 'paid'
   AND balance <= 0.01
   AND v_cash_account.id IS NOT NULL then
   -- Creates CREDIT to Bank/Cash
```

**⚠️ If you create expenses via RPC, include:**
```sql
payment_status := 'paid',
balance := 0,
payment_account_id := [valid bank/cash account UUID],
payment_method_id := [valid payment method UUID],
```

## Rule 3: Account Types Must Be Correct

| Account Code Range | Type | Category | Shows In |
|--------------------|------|----------|----------|
| 4000-4999 | `income` | `operatingIncome` | Income Statement (Ingresos) |
| 5000-5199 | `expense` | `costOfGoodsSold` | Income Statement (Costo de Ventas) |
| 6000-6999 | `expense` | `operatingExpense` | Income Statement (Gastos Operacionales) |
| 1000-1999 | `asset` | varies | Balance Sheet (Activos) |
| 2000-2999 | `liability` | varies | Balance Sheet (Pasivos) |

**⚠️ If expenses don't appear in reports, verify:**
```sql
SELECT code, name, type, category, is_active 
FROM accounts WHERE code LIKE '6%';
-- Must have: type='expense', category='operatingExpense', is_active=true
```

## Rule 4: Cash Flow Reports Need Specific Tables

**Cash Flow Mode reads from:**
- `sales_payments` - for realized income
- `purchase_payments` - for supplier payments
- `expenses` (paid) - for direct expenses (payroll, operating)

**⚠️ If you create a new payment type, update `get_income_statement_data` to include it!**

## Rule 5: Always Set `is_active = true` for New Accounts

The Income Statement filter includes:
```sql
WHERE a.is_active = true
```

If accounts are created without `is_active` or with `false`, they won't appear.

## Debugging Checklist

When a transaction doesn't appear in financial reports:

1. ✅ Does the journal entry exist? (`SELECT * FROM journal_entries WHERE source_reference = ...`)
2. ✅ Does it have journal lines? (`SELECT * FROM journal_lines WHERE entry_id = ...`)
3. ✅ Is `status = 'posted'`? (Draft entries don't count)
4. ✅ Is `entry_date` within the report's date range?
5. ✅ Do the accounts have correct `type` and `category`?
6. ✅ Are the accounts `is_active = true`?
7. ✅ For Cash Flow: is `paid_at` within the date range?
8. ✅ For Cash Flow: is `payment_status = 'paid'` and `balance = 0`?

---

# 🔧 PAYROLL DEPLOYMENT CHECKLIST

**When deploying payroll changes:**

1. ✅ **Schema:** `payroll_vouchers`, `payroll_voucher_lines` tables exist
2. ✅ **Columns:** `payment_method_id`, `payment_account_id` on lines table
3. ✅ **Employee Accounts:** All employees have `salary_account_id` populated
4. ✅ **Account 6101:** Parent account exists with correct structure
5. ✅ **RPC:** `pay_payroll_voucher` includes `balance = 0` in expense INSERT
6. ✅ **RPC:** Uses explicit `payment_account_id` and `payment_method_id` from lines
7. ✅ **Cash Flow:** `get_income_statement_data` has UNION for paid expenses

**Quick Fix SQL if payroll expenses are missing from Cash Flow:**

```sql
-- Verify expenses exist and are paid
SELECT expense_number, payment_status, balance, paid_at 
FROM expenses WHERE reference LIKE 'Semana%';

-- If balance is NULL or > 0, fix:
UPDATE expenses SET balance = 0 
WHERE payment_status = 'paid' AND (balance IS NULL OR balance > 0);

-- Regenerate journal entries if needed
UPDATE expenses SET updated_at = NOW() 
WHERE reference LIKE 'Semana%' AND payment_status = 'paid';
```

---

# 📊 ACCOUNTING FUNDAMENTALS (IFRS/GAAP COMPLIANT)

**THIS SECTION IS CRITICAL FOR ANYONE WORKING ON FINANCIAL FEATURES.**

This ERP follows international accounting standards (IFRS/GAAP). Understanding these principles is **mandatory** before making changes to accounting-related code.

---

## 1️⃣ The Two Financial Statements

| Statement | Spanish Name | Purpose | Accounting Method |
|-----------|--------------|---------|-------------------|
| **Income Statement** | Estado de Resultados | Shows profitability (Did we make money?) | **Accrual** |
| **Cash Flow Statement** | Estado de Flujo de Efectivo | Shows liquidity (Do we have money?) | **Cash** |

### Key Mental Model:
- **Income Statement:** *Did we make money?* (Profitability)
- **Cash Flow Statement:** *Do we have money?* (Liquidity)

**⚠️ CRITICAL: A profitable business can fail if it runs out of cash. These are DIFFERENT concepts!**

---

## 2️⃣ Accrual vs Cash Basis Accounting

| Aspect | Accrual Basis (Devengado) | Cash Basis (Efectivo) |
|--------|---------------------------|------------------------|
| **Revenue recognition** | When earned (sale made) | When cash received |
| **Expense recognition** | When incurred (obligation exists) | When cash paid |
| **Primary focus** | Profitability | Liquidity |
| **Used for** | Income Statement | Cash Flow Statement |

### Example:
You sell a bike on December 15 for $1,000, customer pays on January 5.

- **Income Statement (December):** Shows $1,000 revenue ✅
- **Cash Flow Statement (December):** Shows $0 from this sale ❌
- **Cash Flow Statement (January):** Shows $1,000 received ✅

---

## 3️⃣ COGS: The Most Common Misunderstanding

> **COGS measures cost recognition; cash flow measures cash movement — the difference is inventory and payables.**

### ❌ Common Mistake:
*"COGS equals cash spent on inventory"* — **WRONG**

### ✅ Correct Understanding:

| Concept | What It Is | When Recorded | Which Report |
|---------|------------|---------------|--------------|
| **COGS** | Cost of goods **SOLD** | When sale happens | Income Statement |
| **Payments to Suppliers** | Cash paid for inventory | When cash is paid | Cash Flow Statement |

### Example:
You buy 100 bikes in January for $500 each ($50,000 total).
You sell 80 bikes in March.

- **Income Statement (January):** COGS = $0 (nothing sold yet)
- **Income Statement (March):** COGS = $40,000 (80 bikes × $500)
- **Cash Flow Statement (January):** Payments to Suppliers = -$50,000

### The Formula:
```
Cash Paid to Suppliers = COGS + Increase in Inventory − Increase in Accounts Payable
```

**High COGS with low cash outflow** → You're buying on credit
**Low COGS with high cash outflow** → You're paying down old supplier bills

---

## 4️⃣ Journal Entry Rules

### Double-Entry Accounting:
Every transaction has **two sides** that must balance:
```
DEBIT = CREDIT (always!)
```

### The Nature of Accounts:

| Account Type | Normal Balance | To Increase | To Decrease |
|--------------|----------------|-------------|-------------|
| **Asset** (1xxx) | Debit | Debit | Credit |
| **Liability** (2xxx) | Credit | Credit | Debit |
| **Equity** (3xxx) | Credit | Credit | Debit |
| **Revenue** (4xxx) | Credit | Credit | Debit |
| **Expense** (5xxx-6xxx) | Debit | Debit | Credit |

### Common Journal Entries:

**Sale (Invoice Created):**
```
DEBIT:  1200 Accounts Receivable     $1,000
CREDIT: 4100 Sales Revenue                   $1,000
DEBIT:  5100 Cost of Goods Sold      $600
CREDIT: 1300 Inventory                       $600
```

**Sale Payment Received:**
```
DEBIT:  1102 Bank                    $1,000
CREDIT: 1200 Accounts Receivable             $1,000
```

**Purchase (Invoice Created):**
```
DEBIT:  1300 Inventory               $500
CREDIT: 2100 Accounts Payable                $500
```

**Purchase Payment Made:**
```
DEBIT:  2100 Accounts Payable        $500
CREDIT: 1102 Bank                            $500
```

**Payroll Expense:**
```
DEBIT:  6101-XX Salary - [Employee]  $5,000
CREDIT: 1102 Bank                            $5,000
```

---

## 5️⃣ Account Code Structure (Chile SII Aligned)

```
1xxx - ASSETS (Activos)
  1100 - Cash & Bank
    1101 - Caja General
    1102 - Bancos - Cuenta Corriente
  1200 - Accounts Receivable
  1300 - Inventory (Inventario)

2xxx - LIABILITIES (Pasivos)
  2100 - Accounts Payable (Proveedores)
  2200 - Taxes Payable

3xxx - EQUITY (Patrimonio)
  3100 - Capital
  3200 - Retained Earnings

4xxx - REVENUE (Ingresos)
  4100 - Sales Revenue (Ventas)

5xxx - COST OF GOODS SOLD (Costo de Ventas)
  5100 - COGS (calculated when inventory is sold)

6xxx - OPERATING EXPENSES (Gastos Operacionales)
  6100 - Payroll & HR
    6101 - Sueldos y Salarios
      6101-01 - Salario - [Employee 1]
      6101-02 - Salario - [Employee 2]
  6200 - Rent & Utilities
  6300 - Marketing & Advertising
  6400 - Office Expenses
```

---

## 6️⃣ Report Implementation in This ERP

### Income Statement (Devengado) - `get_income_statement_data(is_cash_flow=false)`

Queries **journal entries** and **journal lines** to show:
- Revenue (when earned)
- COGS (when sold)
- Operating Expenses (when incurred)

```sql
-- Uses journal entries grouped by account
FROM accounts a
JOIN journal_lines jl ON jl.account_id = a.id
JOIN journal_entries je ON je.id = jl.entry_id
WHERE je.entry_date BETWEEN start_date AND end_date
  AND je.status = 'posted'
```

### Cash Flow Statement (Efectivo) - `get_income_statement_data(is_cash_flow=true)`

Queries **payment tables** to show actual cash movements:
- Cash IN: `sales_payments` (customer payments)
- Cash OUT: `purchase_payments` (supplier payments)
- Cash OUT: `expenses` where `payment_status='paid'` (operating expenses)

```sql
-- Uses payment tables directly
FROM sales_payments WHERE date BETWEEN start_date AND end_date
UNION ALL
FROM purchase_payments WHERE date BETWEEN start_date AND end_date
UNION ALL
FROM expenses WHERE paid_at BETWEEN start_date AND end_date
```

---

## 7️⃣ Common Accounting Bugs and Prevention

### Bug: Expenses don't appear in Cash Flow
**Cause:** Missing `payment_status = 'paid'` or `paid_at` is NULL
**Fix:** Set both when paying an expense

### Bug: COGS shows on wrong report
**Cause:** Confusing "payments to suppliers" with COGS
**Fix:** Purchase payments → Cash Flow; COGS from sales → Income Statement

### Bug: Journal entry doesn't balance
**Cause:** Only created debit side, forgot credit
**Fix:** Every INSERT into journal_lines must have matching debit/credit

### Bug: Transaction appears in wrong period
**Cause:** Using `created_at` instead of `entry_date` or `paid_at`
**Fix:** Always use the proper date field for the report type

### Bug: Account shows $0 in reports
**Cause:** `is_active = false` or wrong `type`/`category`
**Fix:** Verify account configuration

---

## 8️⃣ Before Creating Any Accounting Feature

**Mandatory Questions:**

1. ✅ Is this going on the Income Statement or Cash Flow Statement?
2. ✅ Am I using accrual (journal entries) or cash (payment tables)?
3. ✅ Does every journal entry balance (debits = credits)?
4. ✅ Am I using the correct account codes and types?
5. ✅ Is the timing correct (entry_date for accrual, paid_at for cash)?

**⚠️ DO NOT:**
- ❌ Confuse COGS with payments to suppliers
- ❌ Put cash transactions in journal entries (use payment tables)
- ❌ Create unbalanced journal entries
- ❌ Forget to set `is_active = true` on new accounts
- ❌ Use wrong account types/categories

**✅ ALWAYS:**
- ✅ Understand the difference between profitability and liquidity
- ✅ Use proper account codes from the chart of accounts
- ✅ Test reports in both Devengado AND Efectivo modes
- ✅ Verify journal entries balance
- ✅ Check that transactions appear in correct periods

---

# Public Store Routing and Motion

The route map and redirects in
`lib/public_store/routes/public_store_router.dart` remain the source of truth
for clean public URLs and legacy ERP-mounted `/tienda/*` compatibility.
Routing changes must be reviewed with `web/index.html`, SEO synchronization,
JSON-LD, snapshots/sitemap, external catalog publishers, and Firebase deploy.

## Canonical navigation contract

- Use `PublicStoreLayout._navigateToHref(...)` as the shared entry point for
  internal menu, logo, footer, block, and editor navigation.
- Normalize destinations through `_routeForPublicStore()`; do not scatter
  direct legacy-path construction through UI widgets.
- Resolve a bare UUID as a website page first and use the documented product
  fallback. Product destinations use the shared readable-slug/SKU URL builder;
  legacy UUID and stale-slug routes must upgrade safely.
- Choose `push`, `replace`, `go`, and redirects from browser-history,
  canonical-URL, and expected-return semantics. Never select a navigation
  mutation merely to make an animation visible.
- Preserve the exact browsing or editing origin when return is expected,
  including query, filters, scroll, preview/edit state, and unsaved-draft guard.
- A full navigation from an overlay must use a still-mounted owner context.
  Close the menu or sheet with its local context, then navigate through the
  captured parent host; never route through a disposed overlay context.
- Keep public and ERP-mounted destinations behaviorally equivalent while
  respecting their distinct URL namespaces.

## Motion contract

- Route or content motion explains continuity and direction; it never changes
  navigation topology.
- Give each transition one owner. Do not stack router transitions and a body
  switcher merely to make movement more noticeable.
- Keep motion brief and coherent across desktop and touch compositions.
- Hover motion is optional desktop feedback and must not own functionality.
- Respect `MediaQuery.disableAnimations`,
  `MediaQuery.accessibleNavigation`, and equivalent reduced-motion settings.
- Editor preview/edit transitions must preserve selection and draft state and
  must not visually imply that the stable shell was replaced when it remains
  mounted.

## Required verification

- In public mode, exercise menu, logo, footer, account, product, contact, and
  CMS destinations with clean URLs.
- In the ERP host, exercise `/tienda?preview=true` and
  `/tienda?edit=true`, preserving the mounted namespace and editor state.
- Open canonical product URLs, legacy UUIDs, stale slugs, CMS pages, and direct
  deep links; verify canonical upgrade and Back behavior.
- Exercise phone and desktop menus through real interaction, including closing
  their overlay before navigation.
- Verify Back/forward history, exact-origin return, reduced motion, semantics,
  and absence of route/layout exceptions.

## El pedido al proveedor es el MISMO documento de compra

**Corrección del 2026-08-23, sobre una decisión mía del mismo día.** Primero
razoné que un pedido no es una factura —`purchase_invoices` guarda lo que el
proveedor nos emitió, y su flujo contable asume una deuda— y lo guardé en
`purchase_orders`, con sus propias funciones, su propia lista y su propio ciclo.
El dueño lo llamó por su nombre: «creaste un servicio de facturas paralelo».
Tenía razón, y la razón es de negocio, no de esquema.

El pedido y la factura son **el mismo documento en dos momentos**. Nace como
`purchase_invoices` en `draft`, con un número provisorio `PED-…`; cuando llega
la factura del proveedor, a esa misma fila se le pone el folio real y se marca
recibida. Sin conversión, sin retipear líneas, sin una segunda lista que
mantener y sin dos lugares donde buscar un documento del mismo proveedor.

Lo que hacía falta comprobar antes era una sola cosa, y sale de la base:
**un borrador no toca la contabilidad.** Los asientos los crean los
disparadores al pasar a `received`; el borrador que ya existía en producción
tiene cero asientos. Con eso, guardar el pedido ahí no tiene ningún costo
contable.

El estado hace el resto del trabajo: `draft` es lo que se está armando, `sent`
es lo que ya salió al proveedor, y sólo pasa a `sent` cuando el transporte
confirmó la salida —al revés, un envío fallido deja un documento marcado como
enviado que el proveedor nunca vio—.

**La regla general:** antes de crear una tabla, una lista o un servicio nuevo
para algo que se parece a lo que ya existe, la pregunta no es «¿son
conceptualmente distintos?» sino **«¿el operador los va a buscar en el mismo
lugar?»**. Si la respuesta es sí, es el mismo módulo aunque el modelo de
dominio diga que son dos cosas.

### Trampas que costaron una ronda cada una (2026-08-23)

Salieron mientras el pedido todavía vivía en `purchase_orders`. Dos de ellas
importan igual, porque son de la base y no de aquella decisión:

- **`trg_purchase_item` sumaba al inventario al insertar la línea.** Guardar un
  pedido daba por recibida la mercadería e insertaba movimientos de bodega. No
  llegó a ocurrir sólo porque el tenant no tiene bodega configurada y moría
  antes. Se corrigió: ahora exige `status = 'received'`. **Antes de escribir en
  una tabla que nadie usaba, lee sus disparadores.**
- **`purchase_orders.created_by` apunta a `users_profiles`, que está vacía.** La
  app mantiene `user_profiles` (singular) — son tablas distintas.
- **Un `catch` que dice «no se pudo guardar» esconde la causa.** Las dos
  anteriores salieron recién al publicar el mensaje del servidor en la pantalla.
  El motivo se publica: al operador no le sirve un mensaje que no dice qué pasó,
  y a quien lo arregla tampoco.

## La vista previa de un documento no se rasteriza en cada tecla

Un documento que se arma en vivo se dibuja con widgets, no rasterizando el PDF:
rasterizar tarda cientos de milisegundos y la hoja parpadea, así que el operador
ve un archivo recargándose en vez de un documento armándose.

El riesgo de dibujarlo dos veces es que diverjan. Se resuelve con **un solo
modelo ya formateado** —`PurchaseOrderDocument`— del que salen tanto la vista
previa como el PDF: quien dibuja elige tipografía y color, los números ya están
decididos. Ahí no hay widgets ni `pw.` de ninguna clase.

## Una vista previa de mensaje que miente es peor que no tenerla

WhatsApp sólo permite texto libre dentro de las 24 h siguientes al último
mensaje del contacto. **Corrección 2026-08-27:** fuera de esa ventana, un caso
Utility registrado puede salir por Direct Send; Marketing todavía requiere
plantilla aprobada. Un borrador libre jamás se reclasifica como Utility: se
conserva hasta que el contacto responda. La ventana se dice **junto a la
burbuja**, antes de enviar, y el recibo durable registra si salió Direct Send,
respaldo clásico o servicio dentro de ventana.

Y el campo de texto dentro de una burbuja necesita `filled: false` explícito:
el tema de la app rellena sus campos y ese relleno claro tapa el mensaje.

## El flete no es parte del precio del proveedor

Todo el módulo publicaba el costo **con flete prorrateado** y no había forma de
ver lo otro. Pero lo que se negocia con un proveedor es la mercadería: el flete
lo pagamos aparte, y meterlo en la cifra que se compara —y peor, en la que se le
propone en un pedido— es pedirle que cobre por algo que él no despacha.

Ahora `purchase_line_landed_cost_observations_v1` publica los dos por todas las
puertas: `averageBaseUnitCostNet` en el motor de concentración,
`lastBaseUnitCostNet` en la ficha del proveedor y `baseUnitCostNet` en la
evidencia. **Sin flete es el estado normal.** El aterrizado sigue a un toque,
porque para decidir a quién comprarle el costo puesto en bodega sí manda.

Dos reglas que se descubrieron implementándolo:

- **El eje es uno solo para todo el bloque** —tabla, ficha y lo que se propone
  al agregar una línea al pedido—. Dos ejes distintos en la misma pantalla
  hacen que un precio parezca mejor que otro por estar medido distinto.
- **La salvedad al pie sigue al eje.** Publicar «costos con flete prorrateado»
  mientras se muestra el neto describe otra tabla.

Y sobre `create or replace` en funciones vivas: **los defaults de los
parámetros se conservan exactamente como están**. Cambiarlos hace que Postgres
se niegue —«cannot remove parameter defaults from existing function»— y
obligaría a un `drop` que rompe a todo el que la llama. Se leen con
`pg_get_function_arguments` antes de escribir el reemplazo. Agregar un
parámetro nuevo, en cambio, **sobrecarga** en vez de reemplazar y deja las
llamadas ambiguas: ahí sí va un `drop function` explícito de la firma vieja.

## No le prohíbas al modelo usar lo que nunca le mostraste (2026-08-23)

El asistente contestaba «cámaras 26 con válvula VA de 48mm» abriendo una lista
**vacía**, teniendo 126 cámaras con ficha cargada. Tres defectos encadenados, y
ninguno era del modelo:

1. **La instrucción se contradecía.** El esquema de `search_inventory` decía
   «predicados sobre claves que anunció `inspect_inventory_schema`; no inventes
   claves» y, en la misma frase, «los valores van **como los dijo el
   operador**». O sea: no uses claves que no te mostramos —y nunca se le
   mostraba ninguna—, y encima pasa las palabras sin traducir. El modelo
   obedeció y mandó `technicalPredicates: []`.
2. **La compuerta era de un solo lado.** Sólo se disparaba cuando el modelo
   mandaba predicados sin haber inspeccionado. No estructurar nada pasaba libre,
   así que el camino premiado era justo el que no usa la ficha.
3. **La tarjeta tiraba los resultados.** `cards.ts` mandaba `entityIds: null`
   cuando `hasMore`, «para que una página truncada no afirme ids exactas». Sin
   ids, el cliente caía a buscar la frase como texto contra el nombre del
   producto: **mientras más acertaba la búsqueda, más vacía salía la lista.**

Lo que hay que entender del diseño: `inspect_inventory_schema` **ya anuncia todo
lo necesario** —`valve_type · single_select · allowedValues [Presta…, Schrader…]
· populatedCount 126`—. Con eso al frente, traducir «VA» a Schrader es trivial
para el modelo, que es el mejor traductor de la pila. El emparejamiento de
texto en la base es el **respaldo** para cuando el modelo no estructura, no el
mecanismo principal; mejorarlo con sinónimos es tratar el síntoma.

Las tres reglas que quedan:

- **Si una herramienta exige vocabulario, el vocabulario tiene que llegar al
  modelo** —por una llamada obligada o inlineado—. Prohibir sin mostrar produce
  un modelo que correctamente no hace nada.
- **La compuerta va en los dos sentidos**, y sólo sobre lo que el operador va a
  mirar: una búsqueda con `presentation: "answer"` es un paso interno —así el
  armado de canastas resuelve cada línea— y exigirle inspección deja la canasta
  sin resolver. Se gatilla en `open_list`, con un número que sea token propio
  («26», «48mm»), no con «trae dígitos»: `RD-M6100` y un SKU también los traen y
  para ésos buscar por nombre es lo correcto.
- **Un resultado truncado entrega las filas que pudo mostrar.** `hasMore` dice
  que no son todas; mandar `null` para no mentir producía una lista vacía, que
  miente peor. Ese invariante vivía en **cuatro** lugares —`cards.ts` al
  construir, `validateListRef` al leer, el parser de Dart y dos pruebas—: se
  corrige en los cuatro o no se corrigió.

### Procesar números y medidas (2026-08-24)

Casi todo lo que el taller pide es una medida, así que esto no es un extra.
Después de lo anterior, «48mm» seguía sin resolverse **en ninguna redacción**.
Tres causas, en capas distintas:

1. **`is_filterable = false`.** `valve_length_mm` tenía la bandera apagada y la
   inferencia sólo considera campos filtrables: el campo nunca fue candidato,
   con 94 hechos cargados esperando. Había tres medidas más en la misma
   situación. **Una medida que no se puede filtrar es una medida invisible** —
   revisar la bandera antes de culpar al lenguaje.
2. **El tokenizador no despega la unidad.** El separador corta por caracteres no
   alfanuméricos, así que «48mm» quedaba de una pieza y jamás igualaba al rótulo
   «48». Y nadie escribe «48 mm» con espacio: el catálogo mismo dice «48MM».
   Ahora un número pegado a un sufijo de **letras** entrega también el número
   suelto, con la misma `ordinality` para no romper la adyacencia. «26x1.95»
   queda fuera a propósito: es un calce de neumático, y partirlo inventaría un
   valor que nadie pidió.
3. **El rango lo traduce el modelo, no el servidor.** «Cámara para un neumático
   2.1» es `tube_width_min_in ≤ 2.1` y `tube_width_max_in ≥ 2.1`. Un número
   suelto es ambiguo entre varios campos numéricos y el servidor no debe
   adivinar; el modelo sí puede, porque `inspect_inventory_schema` le anuncia
   cada campo con su tipo, su unidad, sus operadores (`lte`, `gte`, `between`) y
   cuántos productos lo tienen cargado. Verificado en la app: la tarjeta sale
   con los chips `26" · ≤ 2.1 · ≥ 2.1` y la respuesta agrupa por tipo de válvula
   con stock, precio y largo.

**El reparto que queda claro:** el emparejamiento del servidor resuelve
vocabulario cerrado —medida de rueda, tipo de válvula, largo— y es el respaldo.
El modelo resuelve lo que exige criterio: rangos, contención, comparaciones. Se
le dan las dos cosas y cada uno hace lo suyo.

## Los dos asistentes son el mismo motor con dos trajes (2026-08-24)

Lo único que separa al **Asistente de compras** del **Asistente IA** es
`purchasingDraftMode` —`request.viewContext.kind === "intelligent_purchasing"`—
y eso cambia tres cosas: la lista de herramientas permitidas
(`PURCHASING_DRAFT_TOOL_NAMES`), la instrucción del sistema (`supplyWorkflowRule`)
y el presupuesto de llamadas (18 vs 8).

**Todo lo demás es compartido**: el gateway, `search_inventory`,
`inspect_inventory_schema`, `cards.ts` y las descripciones de
`tool_registry.ts`. Un párrafo agregado a la descripción de una herramienta
cambia la conducta de los DOS carriles.

Pasó: el módulo de compras dejó de crear la necesidad y se puso a contestar como
el general con una tarjeta de Inventario. Dos sesiones habíamos agregado, el
mismo día, un párrafo cada una a `technicalPredicates`. Ninguna tocó el carril de
compras y las dos lo cambiaron.

- **Al tocar `tool_registry.ts` o `cards.ts`, se prueban los dos carriles.** Se
  distinguen en `assistant_runs.tool_call_budget`: **18 = compras, 8 = general**.
- **Todo arreglo de un carril va guardado por `purchasingDraftMode`.**

### Una instrucción sin guardia no se cumple

`supplyWorkflowRule` decía «termina **siempre** con una única llamada
`prepare_supply_request`» y nada lo forzaba hasta agotar las cinco rondas.

Pero **`requiredToolName` es una exigencia dura**: `assertRequiredProviderToolTurn`
tira 502 si el modelo no obedece y el operador pierde el turno entero. El empujón
va como **mensaje** en la conversación, una sola vez, y si tampoco así la llama se
entrega el texto que haya — una respuesta imperfecta es mejor que un error.

Dos trampas de esa vía: **un mensaje de asistente con texto vacío llega al
proveedor como `parts: []` y lo rechaza** (guardar con `turn.text.trim()`), y en
Gemini el `role: "system"` a mitad de conversación se mapea a `user`, así que no
aporta autoridad.

### Los pasos aguas abajo tienen que usar los predicados, no la frase

El asistente traduce «camaras 27.5 con válvula de auto» a predicados tipados y
los guarda en `supply_need_interpretation_revisions.constraints`. El paso de
bodega los ignoraba y volvía a resolver `original_description` como texto: **33
alternativas donde la ficha dice 12**, con una cámara de **carretilla** entre las
opciones de una bicicleta.

Y ahí una regla que se cruza con la de fichas vacías: la elegibilidad incluye lo
que **no contradice** los criterios —correcto cuando nadie tiene ficha—, así que
**una medida fuera del vocabulario no se deja vacía: va como `Otra`**. Un aro 8
no es 27.5, y decirlo es lo que lo saca de la comparación. Dejarlo vacío es
confundir «no lo sé» con «no aplica».
