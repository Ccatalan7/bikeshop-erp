#!/usr/bin/env bash

# Qué código probó la última suite completa en este equipo.
#
#   full_suite_receipt.sh --write    la suite terminó en verde: anota el árbol
#   full_suite_receipt.sh --check    ¿ese árbol es el que se va a publicar?
#
# «Antes de preparar se corre la suite completa» vivía sólo en RELEASES.md y en
# la memoria de quien publica. Se olvidó dos veces; la segunda (1.0.141,
# 2026-12-19) cayó en GitHub por una pantalla que no nombraba el archivo
# cambiado y costó unos 25 minutos.
#
# Se compara el contenido, con o sin commit. `pubspec.yaml` y los registros los
# escribe la misma preparación, y ninguna prueba de la suite los lee: no cuentan.

set -euo pipefail

root="$(git rev-parse --show-toplevel)"
cd "$root"
receipt="${FULL_SUITE_RECEIPT:-$root/.dart_tool/vinabike/full_suite_tree}"

# El árbol del commit, o el de lo que hay en el disco, sin tocar el índice de
# la persona.
tree_of() {
  local index
  index="$(mktemp "${TMPDIR:-/tmp}/vinabike-suite-index.XXXXXX")"
  (
    export GIT_INDEX_FILE="$index"
    git read-tree HEAD
    if [[ "$1" == 'disk' ]]; then git add -A; fi
    git rm -q --cached --ignore-unmatch -- \
      pubspec.yaml 'docs/releases/changes/*.json'
    git write-tree
  )
  rm -f -- "$index"
}

# GitHub ya corrió la misma suite sobre este commit exacto. Repetir una
# preparación rechazada encuentra en el disco la versión que ella misma
# escribió: no es otro código (2026-12-20).
gate_passed_here() {
  [[ "$now" == "$(tree_of commit)" ]] || return 1
  command -v gh >/dev/null 2>&1 || return 1
  local passed
  passed="$(
    gh run list --workflow erp-integrity-gate.yml \
      --commit "$(git rev-parse HEAD)" --json conclusion \
      --jq '[.[] | select(.conclusion == "success")] | length' 2>/dev/null
  )" || return 1
  [[ "${passed:-0}" -gt 0 ]]
}

case "${1:-}" in
  --write)
    mkdir -p "$(dirname "$receipt")"
    tree_of disk >"$receipt"
    ;;
  --check)
    now="$(tree_of disk)"
    before="$(cat "$receipt" 2>/dev/null || true)"
    if [[ "$now" == "$before" ]]; then
      echo 'La suite completa pasó con este mismo código.'
      exit 0
    fi
    if gate_passed_here; then
      echo 'La suite completa pasó en GitHub con este mismo commit.'
      exit 0
    fi
    if [[ -z "$before" ]] || ! git cat-file -e "$before^{tree}" 2>/dev/null; then
      echo 'En este equipo no hay una suite completa en verde.' >&2
    else
      echo 'Cambió esto desde la última suite completa en verde:' >&2
      git diff --name-only "$before" "$now" | sed -n '1,20s/^/  /p' >&2
    fi
    if [[ -n "${FULL_SUITE_ACKNOWLEDGED:-}" ]]; then
      echo "Se prepara igual: $FULL_SUITE_ACKNOWLEDGED" >&2
      exit 0
    fi
    echo 'Córrela antes de preparar. En GitHub, unos 7 minutos sin cargar el Mac:' >&2
    echo '  bash scripts/releases/gate_candidate.sh' >&2
    echo 'Aquí, unos 12 minutos y sólo si nadie más está compilando o probando:' >&2
    echo '  bash scripts/run_flutter_test_gate.sh .fvm/flutter_sdk/bin/flutter' >&2
    echo 'O di por qué no hace falta en FULL_SUITE_ACKNOWLEDGED.' >&2
    exit 1
    ;;
  *)
    echo 'Uso: full_suite_receipt.sh --write | --check' >&2
    exit 64
    ;;
esac
