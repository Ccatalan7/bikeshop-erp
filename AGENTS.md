# Agent Instructions (Repo-Wide)

Claude es el único agente de este repositorio desde el 2026-12-06: decide y
hace todo, contabilidad y plata incluidas, sin otro agente ni revisión doble.
La regla y sus límites están en `CLAUDE.md` («Claude es el único agente») y
en `docs/development/AGENT_SESSIONS.md`.

- Before making changes, read `.github/copilot-instructions.md` and follow it.
- **There are no UI rule documents.** How the ERP looks is Claude's to create,
  following `CLAUDE.md` «El diseño del ERP: sin reglas de aspecto» (owner,
  2026-12-06: «todas las "reglas" antiguas de UI, sácalas TODAS»). Only the
  functional must-haves listed there stay: navigation return, theme roles for
  light/dark, shared controls changed in their owner, accessibility and
  correctness, and real screenshots as proof.
- For business-workflow UI changes, read
  `docs/architecture/canonical-ui-surfaces.md`, update its registry when a
  surface changes, and verify the shared action on every registered routed,
  embedded, inline, split-pane, quick-action, desktop, tablet, and phone
  surface.
- Any routed detail, form, or editor must close through
  `ReturnNavigation.close` and be opened with `push`, never closed with
  `context.go('<list route>')`. The guard is
  `test/unit/navigation_return_contract_test.dart`.
- **Para probar la app, sigue `docs/development/AGENT_VISUAL_WORKFLOW.md`.**
  Es el procedimiento completo: sesión de debug, tocar por identidad (una
  coordenada sólo sirve para un objetivo sin identidad, desde el frame actual
  y sin reutilizarla: la app corre contra producción), leer la pantalla por
  semántica y capturar el frame real.
- To see a UI change in a real browser, use `scripts/dev/web_preview.sh` — the
  single owner of preview lifecycle (debug and `--release` modes) — and
  read `docs/development/WEB_PREVIEW.md` first. Open only the URL that script
  prints: after a server restart a tab holding the previous bootstrap never
  finishes loading and looks identical to a slow compile, so waiting on it
  burns whole verification rounds. The `web-server` device has no hot restart —
  batch edits, run the analyzer and tests, then restart once per round.
- For native macOS iteration, preserve one canonical
  `fvm flutter run -d macos -t lib/main.dart` session and use its terminal for
  `r`/`R`. Before every launch, inspect for an existing matching Flutter process
  and Debug `vinabike_erp.app`; never start a second debug session while either
  is alive. The installed Release app may coexist: Debug owns the distinct
  `com.vinabike.vinabikeErp.debug` identity/container, while tools still target
  the exact debug executable path and PID because both executables share the
  same name. If the terminal handle is unavailable, do not silently kill or
  replace the live session: report it and recover control deliberately.
- An agent can own that session end to end — start it, hot reload in 2-5 s,
  click and type in the running app and screenshot the exact rendered frame —
  with the versioned tooling in `scripts/dev/native_session.sh` and
  `scripts/dev/app_control.sh`. Read
  `docs/development/AGENT_MACOS_APP_CONTROL.md` before using them: it encodes
  the traps that otherwise cost a full round each (piping `flutter run` kills
  its key commands, `screen` needs `-p 0`, an installed old build steals the
  clicks, and the two Accessibility entries macOS requires). Phone layouts are
  verified with `app_control.sh view 384x832 [dark]`, which redraws the app at that size without
  moving the owner's window (2026-12-30); the iOS Simulator is no longer
  installed (2026-12-20, same runbook).
- **Cada ronda limpia lo que generó, antes de cerrar.** El Mac del dueño se
  llena una y otra vez con basura de agentes (2026-09-18: 28 GB libres de 460).
  Capturas, PDFs, renders, descargas y archivos de prueba fuera del repo van a
  `~/.Trash/limpieza-<fecha>/`; tras correr pruebas, también
  `build/test_cache/` (15 GB ese día, crece con cada corrida). Bajo 50 GB
  libres (`df -h /System/Volumes/Data`) se aplica «Local Storage Hygiene» de
  `.github/copilot-instructions.md` sin que el dueño lo pida. Se mueve a la
  Papelera, no se borra; lo nuestro sale de ahí a los dos días con
  `scripts/dev/empty_agent_trash.sh --empty` (dueño, 2026-12-30). La limpieza
  la inicia Claude, sin esperar que él reclame.
- **Cada ronda que descubre algo, lo escribe antes de cerrar.** Una trampa de
  una herramienta, una preferencia del dueño, un documento que resultó falso, o
  una regla de dominio que sólo aparece con datos reales: se documenta en la
  misma tarea, no al final del proyecto.
  `.github/copilot-instructions.md` es el documento padre y tiene la tabla de
  qué aprendizaje va a qué archivo; si el proceso descrito ahí resulta
  equivocado o mejorable, se corrige ahí en vez de rodearlo. Escribe la causa y
  no el síntoma, fecha lo que corrige algo anterior, y di el costo real cuando
  lo hubo. No documentes el relato de la sesión ni lo que ya se ve en git.
- For duplicate detection, catalog matching or anything that answers «¿este
  producto ya existe?», read
  `docs/architecture/product-identity-matching-contract.md` first. It owns the
  eliminate-then-rank order, the identity/fitment split, and why a measurement
  is never a model.
- For part compatibility («¿calza?»), bicycle standards, spec option sets or the
  compatibility engine, start at `docs/wiki/compatibilidad/index.md` (a Karpathy
  «LLM wiki» from Sheldon Brown, Park Tool and Bike Matrix research, with a map to
  the bike sheet, spec keys and engine). Its `README.md` says how to query, ingest
  and lint it (`scripts/knowledge/lint_compat_wiki.py`); what you learn goes back
  into it in the same task.
- For vinabike.cl and the site editor (storefront, Website Builder, SEO,
  structured data, checkout, customer portal, Merchant, GA4, performance, the
  store build), start at `docs/wiki/sitio-web/index.md` (a Karpathy «LLM wiki»:
  the end-to-end map of owners plus Google/web.dev/Flutter expertise and the
  dated live state). Its `README.md` says how to query, ingest and lint it
  (`scripts/knowledge/lint_site_wiki.py`); `test/unit/site_wiki_contract_test.dart`
  fails when a public route, GA4 event, site admin page or site Edge Function is
  not in it. What you learn goes back into it in the same task. Its first rule:
  an agent's change to the site must be an editor operation — reopenable,
  visible and editable in its control by a person without any agent — never a
  parallel implementation (no hardcoded content, renderer-only branches, hidden
  JSON keys or direct SQL as the content path). If the owner asks for something
  the editor cannot represent yet, the agent is free — no separate permission
  needed (owner, 2026-10-04) — to build the missing reusable capability in the
  editor first (block, layer, inspector control, function, theme field, with all
  its consumers) and then apply the request through it.
- For bike workshop architecture work (catalog, bike sheet, diagnosis, product specs, compatibility, bike memory), read `BIKE_WORKSHOP_MASTER_SCHEMA.md` first. It was rewritten on 2026-12-22 (from ~12,000 lines to under 1,000) and carries no diary: edit the sentence when a layer, a rule or a contract it names changes, and log progress in `docs/development/AGENT_ROOT_FIX_PLAN.md`. Its §12 says where every older section went. Guard: `test/unit/master_schema_contract_test.dart`.
- **Lo mal hecho se arregla de raíz (dueño, 2026-12-04).** Antes de tocar
  rendimiento, guardados, avisos, caché, cargas de listas, funciones, la base
  o la tienda, lee `docs/development/AGENT_ROOT_FIX_PLAN.md`: el registro vivo
  de lo que está mal hecho, con su arreglo. Lo que encuentres se mide, se
  anota ahí en la misma tarea y se arregla si cabe; nunca un caché, un límite
  o una máquina más grande encima. Lo terminado y probado se publica a
  cualquier hora, sin esperar la palabra del dueño (2026-12-12 y 2026-12-23;
  compuertas en §3 de ese archivo), con varios cambios por versión y
  gradualmente (2026-12-28: «acumúlalos un poquito»; 2026-12-30: «te dije que fueras
  publicando los cambios gradualmente»). Fuera del horario del taller queda sólo lo
  que le para el trabajo: reiniciar la base, una migración que bloquea una
  tabla en uso, un relleno masivo. El mismo archivo define la revisión
  periódica y lo que hace un modelo nuevo en su primera sesión.
- For an implementation that will ship, author its reviewed release change in
  `docs/releases/changes/` alongside the verified source. Follow
  `docs/development/RELEASES.md`: concrete before/after behavior, actual
  platforms, explicit Release/Debug/internal scope, and exact source hashes.
  Publication assembles these records verbatim; filenames or green tests do
  not establish a user benefit. Each release record says its `kind`: a
  `feature` moves the second number of the visible version and a `fix` the
  third (owner, 2026-12-22); internal native build counters are separate.
- For Supabase/database work, follow `docs/development/AGENT_DATABASE_CONTRACT.md`.
  It is the single entry point for every agent and points to the two
  authoritative documents. Do not restate database policy or command paths in
  this file.
- Several Claude sessions may work in this checkout at the same time. Read
  `docs/development/AGENT_SESSIONS.md` before committing or pushing from the
  shared tree: commit with `git commit --only`, never `--amend`, and do not
  push `main` while another session's commit still waits for its own deploy.
