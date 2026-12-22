#!/usr/bin/env bash
# Pasa la llave de OpenAI del llavero del Mac al secreto OPENAI_API_KEY de
# Supabase, sin mostrarla. La corre el dueño: la llave es suya. Con ella
# `bike-portrait` hace la imagen de catálogo de las bicis
# (docs/architecture/bike-photo-intake-contract.md).
#
# Va por un archivo privado que queda vacío al salir, y no por una tubería:
# node lee `--env-file` antes que el CLI de Supabase y la deja sin nada
# (2026-12-21).
set -euo pipefail
umask 077

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
key="$(security find-generic-password -s vinabike-openai-api -a imagenes -w 2>/dev/null)" || {
  echo "La llave no está en el llavero (vinabike-openai-api, cuenta imagenes)." >&2
  exit 1
}
file="$(mktemp)"
trap ': >"$file"' EXIT
printf 'OPENAI_API_KEY=%s\n' "$key" >"$file"
bash "$here/../supabase_cli.sh" secrets set --env-file "$file" \
  --project-ref xzdvtzdqjeyqxnkqprtf >/dev/null
echo "Listo: la llave quedó en Supabase."
