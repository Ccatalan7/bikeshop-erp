#!/usr/bin/env bash
# Saca la captura de una prueba de widget que llama a `captureFrame`
# (test/support/frame_capture.dart): el widget real, con el tema, las letras
# y los íconos de la app. Sirve en el Mac y en la nube, donde no hay app de
# Mac ni simulador. Deja los PNG en una carpeta fuera del repositorio.
# docs/development/AGENT_VISUAL_WORKFLOW.md.
#
#   bash scripts/dev/capture_widget.sh <prueba.dart> [--plain-name "<prueba>"] [--out <carpeta>] [--scale 2]
#
# Con --scale 2 sale al doble de puntos: es como se le muestra al dueño (a 1× se ve
# borrosa en su teléfono).
#
# Una prueba desechable con datos de producción se escribe en test/ (para que
# resuelva test/support) y se borra al terminar; no se commitea.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
flutter="$root/.fvm/flutter_sdk/bin/flutter"
[[ -x "$flutter" ]] || { echo "Falta Flutter en .fvm/flutter_sdk (en la nube: bash scripts/cloud/flutter.sh)." >&2; exit 2; }

file="${1:-}"
[[ -n "$file" && -f "$root/$file" ]] || { echo "Uso: capture_widget.sh <prueba.dart> [--plain-name \"<prueba>\"] [--out <carpeta>] [--scale 2]" >&2; exit 64; }
shift
name=()
out="${TMPDIR:-/tmp}/vinabike-captures"
scale=1
while (($#)); do
  case "$1" in
    --plain-name) name=(--plain-name "$2"); shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --scale) scale="$2"; shift 2 ;;
    *) echo "Opción desconocida: $1" >&2; exit 64 ;;
  esac
done
mkdir -p "$out"

cd "$root"
VINABIKE_CAPTURE_DIR="$out" VINABIKE_CAPTURE_SCALE="$scale" "$flutter" test --update-goldens "$file" ${name[@]+"${name[@]}"}
ls -1 "$out"/*.png 2>/dev/null || { echo "La prueba no llamó a captureFrame: no salió ningún PNG." >&2; exit 1; }
