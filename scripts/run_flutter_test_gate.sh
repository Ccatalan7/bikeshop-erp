#!/bin/bash

set -euo pipefail

# El gate de GitHub corre en UTC y un Mac, en la hora de quien lo usa: una
# prueba que dependía de la zona pasó aquí y cayó allá («llega el dom 20» por
# «lun 21»; la 1.0.132 no salió a la primera, 2026-12-17). La suite corre en
# UTC en todas partes; FLUTTER_TEST_TZ elige otra para buscar esas pruebas.
export TZ="${FLUTTER_TEST_TZ:-UTC}"

flutter_bin="${1:-flutter}"
# Reparto opcional de la suite entre varios corredores. Sin estas variables el
# script corre todo, que es lo que hace un desarrollador en su máquina; el gate
# de CI las usa para partir las pruebas en trabajos paralelos.
#
# Se reparten ARCHIVOS, no pruebas (2026-12-16). `flutter test --total-shards`
# corta dentro de cada archivo (`_shardSuite` de test_core): cada parte compilaba
# los 1.143 y corría una tajada de cada uno. Compilar es casi todo el tiempo, así
# que cuatro partes tardaban de 16 a 25 minutos cada una, lo mismo que una sola.
shard_index="${FLUTTER_TEST_SHARD_INDEX:-}"
shard_total="${FLUTTER_TEST_SHARD_TOTAL:-}"
shard_files=()
shard_label='la suite completa'
if [[ -n "$shard_total" ]]; then
  if [[ ! "$shard_total" =~ ^[0-9]+$ ]] || (( shard_total < 1 )); then
    echo "FLUTTER_TEST_SHARD_TOTAL invalido: $shard_total" >&2
    exit 64
  fi
  if [[ ! "$shard_index" =~ ^[0-9]+$ ]] || (( shard_index >= shard_total )); then
    echo "FLUTTER_TEST_SHARD_INDEX invalido: $shard_index de $shard_total" >&2
    exit 64
  fi
  # De a uno por turno sobre la lista ordenada: los archivos vecinos son del
  # mismo módulo y pesan parecido, así cada parte recibe un poco de todos.
  while IFS= read -r test_file; do
    shard_files+=("$test_file")
  done < <(
    find test -type f -name '*_test.dart' | LC_ALL=C sort |
      awk -v total="$shard_total" -v own="$shard_index" '(NR - 1) % total == own'
  )
  if (( ${#shard_files[@]} == 0 )); then
    echo "La parte $((shard_index + 1)) de $shard_total no tiene pruebas." >&2
    exit 64
  fi
  shard_label="la parte $((shard_index + 1)) de $shard_total (${#shard_files[@]} archivos)"
fi
# Sólo la lista, para comprobar que ningún archivo queda fuera ni se repite.
if [[ "${FLUTTER_TEST_SHARD_LIST:-}" == '1' ]]; then
  if [[ -z "$shard_total" ]]; then
    find test -type f -name '*_test.dart' | LC_ALL=C sort
  else
    printf '%s\n' "${shard_files[@]}"
  fi
  exit 0
fi
test_log="$(mktemp "${TMPDIR:-/tmp}/vinabike-flutter-test.XXXXXX")"
diagnostics="$(mktemp "${TMPDIR:-/tmp}/vinabike-flutter-test-diagnostics.XXXXXX")"

trap 'rm -f -- "$test_log" "$diagnostics"' EXIT

# Una parte que se cuelga la corta GitHub al pasar su tiempo máximo, y hasta el
# 2026-12-05 no quedaba ni un nombre: el registro de `--machine` vive en este
# archivo temporal, que se borra al salir, y el corte llegaba antes del
# resumen. Ese día la parte 0 de la 1.0.76 pasó de 45 minutos (las otras
# tardaban 17), Mac y Android se negaron a publicar y no hubo cómo saber qué
# prueba la retuvo. Ahora `flutter test` corre en segundo plano: así la señal
# de la cancelación llega a este script, que nombra las pruebas que empezaron
# y nunca terminaron antes de salir.
test_pid=''
report_unfinished_tests() {
  jq -Rrs '
    [
      split("\n")[]
      | fromjson?
      | if type == "array" then .[] else . end
      | select(type == "object")
    ] as $events
    | (reduce ($events[] | select(.type == "testDone")) as $event
        ({}; .[($event.testID | tostring)] = true)) as $done
    | [
        $events[]
        | select(.type == "testStart")
        | .test
        | select($done[(.id | tostring)] | not)
      ] as $running
    | "Terminadas: \($done | length). Empezadas sin terminar: \($running | length).",
      ($running[]
        | "STILL RUNNING: \(.name // "Unknown test")\n"
          + "  File: \((.root_url // .url // "unknown") | sub("^file://"; "")):"
          + "\(.root_line // .line // "?")")
  ' "$test_log" >&2 || true
}
on_cancel() {
  trap - INT TERM
  printf '\n[flutter-test-gate] Se cortó %s antes de terminar. Pruebas en curso:\n\n' \
    "$shard_label" >&2
  report_unfinished_tests
  if [[ -n "$test_pid" ]]; then
    kill -TERM "$test_pid" 2>/dev/null || true
  fi
  printf '\n[flutter-test-gate] Nothing was published.\n' >&2
  exit 130
}
trap on_cancel INT TERM

printf '\n[flutter-test-gate] Corriendo %s de pruebas Flutter\n' "$shard_label"
if [[ -z "${GITHUB_ACTIONS:-}" && -z "$shard_total" ]]; then
  echo '[flutter-test-gate] En GitHub tarda menos y no carga este equipo: bash scripts/releases/gate_candidate.sh'
fi

set +e
"$flutter_bin" test --machine "${shard_files[@]+"${shard_files[@]}"}" >"$test_log" 2>&1 &
test_pid=$!
wait "$test_pid"
test_status=$?
test_pid=''
set -e
trap - INT TERM

if [[ "$test_status" -eq 0 ]]; then
  if [[ -z "$shard_total" || "$shard_index" == "0" ]]; then
    printf '\n[flutter-test-gate] Running browser-only tests in Chrome\n'
    "$flutter_bin" test --platform chrome \
      test/unit/cart_lock_web_test.dart \
      test/unit/phone_browser_web_test.dart \
      test/unit/workshop_outbox_web_lock_test.dart
  fi
  echo '[flutter-test-gate] All Flutter and browser-only tests passed.'
  # Entera y en este equipo: es lo que pide la preparación de una versión.
  if [[ -z "${GITHUB_ACTIONS:-}" && ( -z "$shard_total" || "$shard_total" == '1' ) ]]; then
    bash "$(dirname "${BASH_SOURCE[0]}")/releases/full_suite_receipt.sh" --write ||
      echo '[flutter-test-gate] No se pudo anotar la suite completa.' >&2
  fi
  exit 0
fi

jq -Rrs '
  [
    split("\n")[]
    | fromjson?
    | if type == "array" then .[] else . end
    | select(type == "object")
  ] as $events
  | (reduce ($events[] | select(.type == "testStart")) as $event
      ({}; .[($event.test.id | tostring)] = $event.test)) as $tests
  | [
      $events[]
      | select(.type == "error" and (.isFailure // true))
    ]
  | unique_by(.testID)
  | .[]
  | . as $failure
  | ($tests[($failure.testID | tostring)] // {}) as $test
  | (($test.root_url // $test.url // "unknown") | sub("^file://"; "")) as $path
  | ([
      $events[]
      | select(.type == "print")
      | select((.testID | tostring) == ($failure.testID | tostring))
      | select((.message // "") | contains("EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK"))
      | .message
    ] | last // "") as $framework_exception
  | (if (($failure.error // "") | startswith("Test failed. See exception logs above"))
      and $framework_exception != ""
    then $framework_exception
    else ($failure.error // "Unknown failure")
    end) as $diagnostic_source
  | ($diagnostic_source
      | gsub("═+╡?"; " ")
      | gsub("[\\r\\n\\t ]+"; " ")
      | .[0:1200]) as $expected
  | ((($failure.stackTrace // "") + "\n" + $framework_exception)
      | split("\n")
      | map(select(test("(^|/)test/")))
      | .[0] // "") as $location
  | "FAILED: \($test.name // "Unknown test")\n"
    + "  File: \($path):\($test.root_line // $test.line // "?"):\($test.root_column // $test.column // "?")\n"
    + "  \($expected)"
    + (if $location == "" then "" else "\n  At: \($location)" end)
' "$test_log" >"$diagnostics" || true

printf '\n[flutter-test-gate] Flutter tests failed. Exact failure summary:\n\n' >&2
if [[ -s "$diagnostics" ]]; then
  cat "$diagnostics" >&2
else
  echo 'The machine-readable result could not be summarized; showing the final test output.' >&2
  tail -n 120 "$test_log" >&2
fi
printf '\n[flutter-test-gate] Nothing was published. Fix the failure above and run the task again.\n' >&2

exit "$test_status"
