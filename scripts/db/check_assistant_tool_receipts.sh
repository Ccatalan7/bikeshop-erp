#!/usr/bin/env bash
#
# ¿Puede la base anotar el recibo de cada herramienta que el gateway del
# asistente ofrece?
#
# La base guarda su propia lista de herramientas, con riesgo, política y tope
# de resultados (assistant_runtime.assistant_tool_receipt_contract_internal_v1),
# y rechaza el recibo de lo que no cuadra con ella: la herramienta corre bien y
# el turno muere igual. Pasó el 2026-08-16, el 2026-08-23 y el 2026-12-13, las
# tres con la regla escrita en un documento. scripts/supabase_cli.sh corre este
# chequeo antes de cada `functions deploy ai-agent-gateway` y no despliega si
# falla.
#
#   1. La última migración que define la lista tiene una fila para cada
#      herramienta del registro (prueba Deno, sin red).
#   2. La base de producción la tiene instalada. Si la base no se puede leer
#      desde esta máquina, avisa y sigue: la parte 1 ya pasó.
#
# Uso: scripts/db/check_assistant_tool_receipts.sh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FUNCTIONS_DIR="$ROOT_DIR/supabase/functions"
AGENT_DIR="_shared/ai_agent"

# Sin deno no hay cómo leer el registro (una sesión de la nube puede no
# tenerlo): avisa y deja pasar, porque una regla que no se puede evaluar no
# detiene el trabajo. En el Mac, donde se despliega el gateway, sí está.
command -v deno >/dev/null 2>&1 || {
  echo "check_assistant_tool_receipts: AVISO: falta deno; NO se comprobó que la base conozca cada herramienta del gateway." >&2
  echo "Si agregaste una herramienta, revisa su fila en assistant_tool_receipt_contract_internal_v1 antes de usarla." >&2
  exit 0
}

if ! test_output="$(
  cd "$FUNCTIONS_DIR" &&
    NO_COLOR=1 deno test --allow-read --quiet "$AGENT_DIR/tool_receipt_contract_test.ts" 2>&1
)"; then
  printf '%s\n' "$test_output" >&2
  echo "check_assistant_tool_receipts: el registro del gateway y la última migración de la lista de recibos no cuadran." >&2
  echo "Agrega la fila que falta en una migración nueva (riesgo, política y tope) antes de desplegar." >&2
  exit 1
fi

query_file="$(mktemp "${TMPDIR:-/tmp}/vinabike-tool-receipts.XXXXXX")"
trap 'rm -f -- "$query_file"' EXIT
(cd "$FUNCTIONS_DIR" && NO_COLOR=1 deno run --allow-read "$AGENT_DIR/tool_receipt_expectations.ts") \
  >"$query_file"

set +e
installed="$(bash "$ROOT_DIR/scripts/db/query.sh" production --format csv --file "$query_file" 2>/dev/null)"
read_status=$?
set -e

if [[ "$read_status" -ne 0 || "$installed" != tool_name,problema* ]]; then
  echo "check_assistant_tool_receipts: AVISO: no se pudo leer la lista instalada en producción." >&2
  echo "La última migración sí cuadra con el registro; comprueba que esté aplicada antes de usar una herramienta nueva." >&2
  exit 0
fi

problems="$(printf '%s\n' "$installed" | tail -n +2 | sed '/^[[:space:]]*$/d')"
if [[ -n "$problems" ]]; then
  echo "check_assistant_tool_receipts: producción no puede anotar el recibo de:" >&2
  printf '%s\n' "$problems" | sed 's/^/  /; s/,/: /' >&2
  echo "Aplica primero la migración de la lista de recibos (scripts/db/deploy_migration.sh) y vuelve a desplegar." >&2
  exit 1
fi

echo "Recibos del asistente: cada herramienta del gateway tiene su fila instalada."
