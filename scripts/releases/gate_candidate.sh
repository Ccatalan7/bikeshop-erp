#!/usr/bin/env bash

# Corre la suite completa en GitHub sobre el commit actual, antes de que llegue
# a `main`.
#
#   bash scripts/releases/gate_candidate.sh
#
# El 2026-12-20 dos sesiones corrieron su suite en el Mac a la vez: 21 GB de
# intercambio llenaron el disco, la corrida murió y hubo que reiniciar. Sin ese
# resultado se empujó igual, y una línea frenó en `main` la web, la tienda, Mac
# y Windows. GitHub la parte en seis: unos 7 minutos contra 12, y el Mac queda
# libre.
#
# El commit viaja en una etiqueta temporal. Los flujos que publican sólo miran
# `main`, así que no despliega nada. `full_suite_receipt.sh --check` acepta el
# resultado porque pregunta por el commit y no por la rama.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$(git rev-parse --show-toplevel)"
workflow='erp-integrity-gate.yml'
poll="${GATE_CANDIDATE_POLL_SECONDS:-20}"

for required in gh git gitleaks jq; do
  command -v "$required" >/dev/null 2>&1 || {
    echo "Falta $required." >&2
    exit 127
  }
done

if [[ -n "$(git status --porcelain)" ]]; then
  echo 'GitHub prueba un commit: guarda antes lo que está a medias.' >&2
  exit 64
fi
head_sha="$(git rev-parse HEAD)"

runs() {
  gh run list --workflow "$workflow" --commit "$head_sha" --limit 20 \
    --json databaseId,status,conclusion
}

# Termina bien si la corrida pasó. Un corte de internet no la da por fallida.
wait_for() {
  local state deadline=$((SECONDS + 3600))
  while ((SECONDS < deadline)); do
    state="$(
      gh run view "$1" --json status,conclusion 2>/dev/null |
        jq -r '"\(.status) \(.conclusion)"' 2>/dev/null || true
    )"
    case "$state" in
      'completed success') return 0 ;;
      completed*) return 1 ;;
    esac
    sleep "$poll"
  done
  echo 'La corrida no terminó en una hora.' >&2
  return 1
}

# Un push sin `prepare_erp_update.sh` no publica el servidor HTML de la tienda:
# la cuenta de GitHub no tiene permiso, su paso falla callado y la corrida sale
# en rojo 13 minutos después (1.0.127, y otra vez el 2026-12-24).
say_store_server() {
  local source live
  source="$(bash services/storefront_html/tool/source_id.sh 2>/dev/null || true)"
  live="$(
    curl -fsSI --max-time 20 https://vinabike.cl/cuenta 2>/dev/null |
      awk 'tolower($1) == "x-storefront-source:" { gsub("\r", "", $2); print $2 }' || true
  )"
  if [[ -n "$source" && -n "$live" && "$source" != "$live" ]]; then
    echo 'Cambió el servidor de la tienda. Antes de empujar: bash services/storefront_html/deploy_cloud_run.sh'
  fi
}

known="$(runs)"
if jq -e 'any(.[]; .conclusion == "success")' <<<"$known" >/dev/null; then
  echo "La suite completa ya pasó en GitHub con ${head_sha:0:9}."
  say_store_server
  exit 0
fi

run_id="$(jq -r '[.[] | select(.status != "completed")][0].databaseId // empty' <<<"$known")"
if [[ -z "$run_id" ]]; then
  # El repositorio es público: lo que sube la etiqueta ya no se esconde.
  git fetch --quiet --no-tags origin main
  base="$(git merge-base FETCH_HEAD HEAD)"
  if [[ "$base" != "$head_sha" ]]; then
    bash "$here/check_public_history.sh" "$base..$head_sha"
    gitleaks git --no-banner --redact --log-opts="$base..$head_sha"
    bash "$here/check_personal_data.sh"
  fi

  tag="candidate-${head_sha:0:12}"
  trap 'git push --quiet origin ":refs/tags/$tag" >/dev/null 2>&1 || true' EXIT
  git push --quiet origin "$head_sha:refs/tags/$tag"
  newest="$(jq '[.[].databaseId] | max // 0' <<<"$known")"
  gh workflow run "$workflow" --ref "$tag" -f "expected_commit=$head_sha"
  for _ in {1..40}; do
    run_id="$(
      runs | jq -r --argjson newest "$newest" \
        '[.[] | select(.databaseId > $newest)][0].databaseId // empty'
    )"
    [[ -n "$run_id" ]] && break
    sleep "$poll"
  done
  if [[ -z "$run_id" ]]; then
    echo 'GitHub no mostró la corrida que se le pidió.' >&2
    exit 1
  fi
fi

echo "GitHub corre la suite completa de ${head_sha:0:9}: corrida $run_id."
if wait_for "$run_id"; then
  echo "La suite completa pasó en GitHub con ${head_sha:0:9}."
  say_store_server
  exit 0
fi

echo "No pasó. No la empujes a main todavía: gh run view $run_id" >&2
log="$(gh run view "$run_id" --log-failed 2>/dev/null | cut -f3- || true)"
failures="$(grep -A3 'FAILED: ' <<<"$log" || true)"
if [[ -n "$failures" ]]; then
  printf '%s\n' "$failures" >&2
else
  tail -n 30 <<<"$log" >&2
fi
exit 1
