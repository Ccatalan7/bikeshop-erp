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
| Any UI or frontend | `.github/GUI_DESIGN_PRINCIPLES.md` |
| Mobile, tablet, compact, adaptive, responsive UI | the GUI guide **and** `.github/GUI_MOBILE_DESIGN_PRINCIPLES.md` |
| Business-workflow UI | `docs/architecture/canonical-ui-surfaces.md`, and update its registry when a surface changes |
| **Probar la app** (sesión de debug, clics, lectura de pantalla, capturas) | `docs/development/AGENT_VISUAL_WORKFLOW.md` — es el procedimiento; el runbook macOS es la referencia de cada herramienta |
| Running, clicking and screenshotting the app | `docs/development/AGENT_MACOS_APP_CONTROL.md` |
| Palettes, light/dark, semantic roles | `docs/architecture/appearance-palette-contract.md` |
| **Cómo se ve el ERP** (colores, medidas, componentes) | la sección «El diseño del ERP es abierto» de abajo |
| Duplicados, matching de catálogo, «¿ya existe este producto?» | `docs/architecture/product-identity-matching-contract.md` |
| **Compatibilidad de partes** («¿calza?», estándares de bicicleta, fichas y motor de compatibilidad) | `docs/wiki/compatibilidad/index.md` y la skill `compatibilidad` |
| **Sitio web y su editor** (vinabike.cl, tienda, editor del sitio, SEO, checkout, portal, Merchant, GA4, rendimiento) | `docs/wiki/sitio-web/index.md` y la skill `sitio-web` |
| Bike workshop architecture | `BIKE_WORKSHOP_MASTER_SCHEMA.md`, updated in the same task when behavior/schema/data-flow changes |
| **Rendimiento, guardados, avisos, caché, listas, funciones; o cualquier cosa mal hecha de raíz que encuentres** | `docs/development/AGENT_ROOT_FIX_PLAN.md` — el registro vivo, la regla de horario y la revisión periódica |
| **Contabilidad, plata, ventas, gastos, pagos** (arreglos de lógica o de datos) | la sección «Claude es el único agente» de abajo y `docs/development/AGENT_SESSIONS.md`: cómo se prueba un arreglo de plata |
| Otra sesión de Claude trabajando en el mismo checkout (índice, commits, push, procesos) | `docs/development/AGENT_SESSIONS.md` |

## El diseño del ERP es abierto (dueño, 2026-09-27)

«necesito que dejes abierto el diseño del ERP, no más guías que aseguran
resultados outdated y horribles; los que estás creando con Design son mucho
más modernos y bonitos» — el dueño, al ver una propuesta para la ficha del
trabajo hecha en un lienzo de Claude Design.

Corrige la regla anterior (valores sólo desde `GUÍA GENERAL Viñabike -
Componentes` vía `DesignSync`, un único líder de diseño, compuerta de seis
dimensiones por frame). Desde ese día el ERP sigue lo que el sitio público ya
tenía desde el 2026-09-24:

- **El aspecto lo decide Claude, el agente que hace el trabajo:**
  color, radio, sombra, borde, espaciado, tipografía, alto, contenedores y la
  anatomía de cada control, y también la dirección visual y la composición.
  No se leen de la guía ni con `DesignSync`, no se reportan como «ilegibles»,
  nadie espera un `/design-login` y no hay compuerta por frame. La vara:
  moderno, serio y con personalidad; nunca anticuado ni «AI'ish».
- **Proponer en un lienzo de Claude Design es bienvenido** (Artifact de tipo
  Design) antes de un cambio grande: es lo que el dueño elogió. Se arma con
  datos reales del negocio y después se construye en la app.
- **Sigue valiendo el funcionamiento, no el aspecto:** retorno de navegación
  (`ReturnNavigation.close`), el registro de superficies canónicas, estados,
  palabras de taller, accesibilidad (contraste, foco, tamaño de toque),
  teléfono y tableta, claro y oscuro. Los colores pasan por los roles del
  tema (`lib/shared/themes/`, `docs/architecture/appearance-palette-contract.md`)
  para que el oscuro funcione; cambiar el tema mismo para modernizarlo está
  permitido. Un control compartido (`VbButton`, `VbStatusBadge`…) se mejora en
  su dueño, no se copia suelto en un módulo.
- **Se demuestra igual:** capturas reales de la app (escritorio y teléfono,
  claro y oscuro) antes de darlo por listo.

Las dos guías del repo (`.github/GUI_DESIGN_PRINCIPLES.md` y
`.github/GUI_MOBILE_DESIGN_PRINCIPLES.md`) quedan como contrato de
funcionamiento; lo que prescriben del aspecto es historia, no regla. Tampoco
son precedente los prompts antiguos, las capturas, los planes, los widgets
existentes ni los tests de aspecto.

El proyecto de Design `ERP Bikeshop UI Mockups`
(`projectId = a0fa3196-6315-4b96-bde7-7cc801e7a74e`) queda como consulta
opcional. Si se lee: `list_projects` devuelve `[]` por diseño y el id va
explícito; el procedimiento está en
`docs/development/DESIGN_HANDOFF_SYNC_CONTRACT.md`.

## Lo mal hecho se arregla de raíz (dueño, 2026-12-04)

«Si las cosas están mal hechas desde la raíz, hay que arreglarlas desde la
raíz»: sin caché, límite, reloj más lento ni máquina más grande encima. Lo
que encuentres se mide, se anota en `docs/development/AGENT_ROOT_FIX_PLAN.md`
en la misma tarea y se arregla si cabe. Un cambio grande o brusco se hace
fuera del horario del taller en Chile; publicar la app o la tienda sigue
pidiendo la palabra del dueño, salvo el arreglo de un problema que reportó su
coworker, que se publica solo (dueño, 2026-12-04; compuertas en §3 de ese
archivo). El dueño quiere agentes que encuentren las
fallas y las mejoras sin que él las señale: ese archivo dice cómo.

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
  candidatos en el scratchpad— se va a la Papelera antes de cerrar.
- Si corriste pruebas, `build/test_cache/` crece sin techo con cada corrida
  (15 GB el 2026-09-18) y no lo usa la sesión de debug: va a la Papelera.
- Mide con `df -h /System/Volumes/Data`. Bajo 50 GB libres, aplica «Local
  Storage Hygiene» de `.github/copilot-instructions.md` sin esperar a que el
  dueño lo pida.
- `rm -rf` y `kill` los bloquea el hook: se **mueve** a
  `~/.Trash/limpieza-<fecha>/` y el dueño vacía la Papelera. Nunca se toca la
  media de WhatsApp, los volúmenes de Colima ni la otra cuenta del Mac.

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
- **Siguen siendo del dueño:**
  - publicar la app o la tienda: necesita su palabra, salvo el arreglo de un
    problema que reportó su coworker;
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
