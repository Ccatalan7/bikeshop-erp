#!/usr/bin/env bash
set -euo pipefail

payload="$(cat)"
tool_name="$(jq -r '.tool_name // ""' <<<"$payload")"
command_text="$(jq -r '.tool_input.command // ""' <<<"$payload")"

if [[ "$tool_name" != "Bash" || -z "$command_text" ]]; then
  exit 0
fi

deny() {
  local reason="$1"
  jq -n --arg reason "$reason" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

# Normalize quoting and line breaks for conservative command inspection. This
# intentionally also sees commands nested in `sh -c`/`bash -c`; the hook is the
# last safety boundary when Claude Desktop starts in bypassPermissions mode.
command_scan="$(
  printf '%s' "$command_text" |
    tr '\r\n\t' '   ' |
    sed "s/[\"']/ /g"
)"
tool_boundary='(^|[[:space:];|&()])([^[:space:];|&()]*/)?'
# Only documented Git global options may precede the top-level subcommand.
# An arbitrary "some tokens, then push" prefix confuses command arguments with
# the subcommand (for example, `git stash push` used to look like `git push`).
git_global_argument='(-[cC][[:space:]]+[^[:space:];|&()]+|-[cC][^[:space:];|&()]+|--(git-dir|work-tree|namespace|super-prefix|config-env|exec-path|attr-source)(=[^[:space:];|&()]+|[[:space:]]+[^[:space:];|&()]+)|--(bare|no-pager|paginate|no-replace-objects|no-lazy-fetch|no-optional-locks|no-advice|literal-pathspecs|glob-pathspecs|noglob-pathspecs|icase-pathspecs)|-[pP])'
git_command="${tool_boundary}git[[:space:]]+(${git_global_argument}[[:space:]]+)*"

command_matches() {
  printf '%s' "$command_scan" | grep -Eq -- "$1"
}

# The Claude Desktop local agent currently starts in bypassPermissions mode.
# PreToolUse hooks still execute in that mode, so this is the durable boundary
# for actions that require an explicit owner decision or a safer operator.
# 2026-07-31 · decisión del dueño: commit, push, PR y restore quedan en manos
# del agente. Sólo la reescritura de historia sigue siendo suya.
if command_matches "${git_command}(rebase)([[:space:]]|$)"; then
  deny "History rewrites are owner-controlled."
fi

# Deshacer una edición propia sobre archivos NOMBRADOS es recuperación, y por
# eso `restore` dejó de estar en la lista de arriba. Barrer el árbol entero no
# lo es: `git restore .` descarta el trabajo sin commitear de quien esté
# compartiendo el checkout, y `--staged`/`--source` traen contenido de otra
# revisión. Eso sigue siendo del dueño.
# El `=` cuenta como cierre del flag: `--source=HEAD~1` es la forma habitual.
if command_matches "${git_command}restore[[:space:]]+([^;|&()]*[[:space:]])?(--staged|--source|--pathspec-from-file|[.*]|:/)([[:space:]=]|$)"; then
  deny "Un restore de alcance abierto puede descartar el trabajo sin commitear de otro. Nombra las rutas: git restore -- <ruta> [<ruta>...]"
fi

# `git checkout name` is inherently ambiguous: when `name` is not a branch it
# can be a path restore, and `checkout TREE PATH` needs no `--` separator.
# Branch movement remains available through the unambiguous `git switch`.
if command_matches "${git_command}checkout([[:space:]]|$)"; then
  deny "Git checkout can restore paths and discard shared changes. Use git switch for branch changes."
fi

if command_matches "${git_command}stash([[:space:]]|$)" ||
   command_matches "${git_command}reset[[:space:]]+[^;|&()]*--hard([[:space:]]|$)" ||
   command_matches "${git_command}clean[[:space:]]+[^;|&()]*(-[^[:space:];|&()]*f[^[:space:];|&()]*|--force)([[:space:]]|$)" ||
   command_matches "${git_command}switch[[:space:]]+([^;|&()]*[[:space:]])?(-f|--force|--discard-changes|-C[^[:space:];|&()]*)([[:space:]]|$)" ||
   command_matches "${git_command}branch[[:space:]]+([^;|&()]*[[:space:]])?-D([[:space:]]|$)"; then
  deny "Destructive Git cleanup is forbidden in the shared checkout."
fi

if command_matches "${tool_boundary}rm([[:space:]]+[^[:space:];|&()]+)*[[:space:]]+(-[^[:space:];|&()]*[rR][^[:space:];|&()]*|--recursive)([[:space:]]|$)" ||
   command_matches "${tool_boundary}find[[:space:]]+[^;|&()]*[[:space:]]-delete([[:space:]]|$)" ||
   command_matches "${tool_boundary}(kill|killall|pkill)([[:space:]]|$)"; then
  deny "Recursive deletion and generic process signaling are blocked. Use the canonical preview owner or a recoverable, exact target."
fi

# 2026-08-19 · Estas dos reglas comparaban subcadenas contra el comando entero,
# el mismo defecto que `scripts/deploy.sh` ya pagó cinco veces en un día (ver el
# comentario del bloque de deploy). El costo aquí fue peor porque es silencioso:
# escribir *sobre* la regla —en un documento, un handoff, un mensaje de commit,
# un grep que la busca— quedaba denegado sin que existiera consulta alguna, y el
# agente lo reportaba como «estoy bloqueado mecánicamente» y devolvía el trabajo
# al dueño. Ahora el script se reconoce en POSICIÓN DE COMANDO y el entorno se
# lee del primer argumento posicional, no de un `production` suelto que puede
# venir dentro del SQL o de la prosa. El prefijo de asignaciones de entorno es
# parte de la forma canónica (`VINABIKE_DB_WRITE_CONFIRM=… bash …`); omitirlo
# dejaba un falso negativo.
env_assignment_prefix='([A-Za-z_][A-Za-z_0-9]*=[^[:space:];|&()]*[[:space:]]+)*'
interpreter_prefix='([^[:space:];|&()]*(bash|sh|zsh)[[:space:]]+)?'
command_position="(^|[;|&][[:space:]]*)${env_assignment_prefix}${interpreter_prefix}"
hosted_query_command="${command_position}([^[:space:];|&()]*scripts/db/query\\.sh|just[[:space:]]+db-query)[[:space:]]+(production|staging)([[:space:]]|$)"

if command_matches "$hosted_query_command" &&
   command_matches '(^|[[:space:]])--allow-pii([[:space:]]|$)'; then
  deny "Hosted PII override is not pre-approved. Name the exact columns the task needs; see scripts/db/sensitive_tables.txt."
fi

if command_matches "${command_position}[^[:space:];|&()]*scripts/db/production_validation\\.sh[[:space:]]+refresh([[:space:]]|$)"; then
  deny "Refreshing the production-derived database cache is an external read with operational impact; it stays with the owner."
fi

# 2026-11-04 · `dart format <directorio>` reescribió 55 pruebas ajenas en un
# checkout compartido (la vez anterior, 2026-08-01, fueron 32). Deshacerlo pidió
# probar archivo por archivo que el cambio era sólo de formato antes de poder
# devolverlos. Se formatea por archivo, los tuyos y sólo los tuyos: cada
# argumento que no es un flag tiene que ser un `.dart`. Una variable (`$f`) o
# lo que viene después de una redirección no se juzga: el guardia no lo ve.
# Se juzga cada formateo que está en POSICIÓN DE COMANDO, no la primera vez
# que el texto lo menciona: una nota en un heredoc que cita «dart format
# test/unit» no se ejecuta (el mismo día, la regla bloqueó así su propia nota).
dart_format_command="${command_position}[^[:space:];|&()]*dart[[:space:]]+format([[:space:]]|$)"
if command_matches "$dart_format_command"; then
  dart_format_invocations="$(
    printf '%s' "$command_scan" |
      grep -Eo -- "${command_position}[^[:space:];|&()]*dart[[:space:]]+format([[:space:]]+[^;|&()]*)?" |
      sed -E 's/^.*dart[[:space:]]+format//'
  )"
  set -f
  while IFS= read -r dart_format_args; do
    for token in $dart_format_args; do
      case "$token" in
        '>'*|'<'*|[0-9]'>'*) break ;;
        -*|'$'*|*.dart) ;;
        *) deny "Formatea por archivo y sólo los tuyos: dart format a.dart b.dart. «${token}» no es un .dart; una carpeta reescribe archivos de otros (docs/development/AGENT_VISUAL_WORKFLOW.md §3.b)." ;;
      esac
    done
  done <<<"$dart_format_invocations"
  set +f
fi

# 2026-09-16 · psql y `supabase db|migration` se reconocen en POSICIÓN DE
# COMANDO, como el resto. Antes la regla miraba la subcadena en todo el texto y
# denegó un parche de Python porque un comentario decía «psql -f»; el mismo
# defecto documentado arriba el 2026-08-19. Ejecutar psql o la CLI de Supabase
# contra la base sigue denegado; mencionarlos ya no.
if command_matches "${command_position}[^[:space:];|&()]*psql([[:space:]]|$)" ||
   command_matches "${command_position}[^[:space:];|&()]*supabase[[:space:]]+([^;|&()]+[[:space:]]+)*(db|migration)([[:space:]]|$)"; then
  deny "Raw SQL and Supabase database commands bypass the audited repository database contract."
fi

# 2026-08-01 · decisión del dueño: publicar la actualización del ERP es del
# agente. `scripts/publish_*` y `scripts/releases/*` salen de la lista — la
# tarea macOS+Android es UNA sola y el guard trataba sus dos mitades distinto
# (Android pasaba, macOS no), que fue lo que llevó a cancelar el run equivocado.
# Sigue siendo del dueño lo que toca infraestructura fuera del ciclo de release:
# desplegar funciones, migraciones y `scripts/deploy.sh`.
# El script se reconoce en POSICIÓN DE COMANDO, no como texto suelto. Un
# `==  *"scripts/deploy.sh"*` compara contra todo el comando, así que escribir
# la ruta dentro de un documento —un ledger, un mensaje de commit, un test que
# la lista— quedaba denegado por *mencionarla*. Pasó cinco veces en un día.
deploy_script='(^|[;|&][[:space:]]*)([^[:space:];|&()]*(bash|sh|zsh)[[:space:]]+)?[^[:space:];|&()]*scripts/deploy\.sh([[:space:]]|$)'
if command_matches "${tool_boundary}firebase[[:space:]]+([^;|&()]+[[:space:]]+)*deploy([[:space:]]|$)" ||
   command_matches "$deploy_script"; then
  if ! printf '%s' "$command_scan" | grep -Eq -- '(^|[;|&])[[:space:]]*(pgrep|grep|rg|ps)[[:space:]]'; then
    deny "Deployment, release, and publication are owner-controlled external mutations."
  fi
fi
