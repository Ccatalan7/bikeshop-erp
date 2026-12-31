#!/usr/bin/env bash

# `flutter` con otro reloj, para encontrar las pruebas que sólo caen a cierta hora
# (`.github/workflows/clock-edges.yml`). Cada proceso parte a esa hora, así que toda
# prueba corre en los primeros minutos del día. Sólo en Linux: usa libfaketime.
#
#   FLUTTER_TEST_CLOCK='2027-01-01 03:02:00'   en UTC; sin ella, el próximo primero
#                                              de enero a las 00:02 de Chile.

set -euo pipefail

at="${FLUTTER_TEST_CLOCK:-}"
[[ -n "$at" ]] || at="$(($(date -u +%Y) + 1))-01-01 03:02:00"
if [[ ! "$at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]; then
  echo "La hora va como 2027-01-01 03:02:00: $at" >&2
  exit 64
fi

library="$(find /usr/lib -name 'libfaketimeMT.so.1' 2>/dev/null | head -n 1 || true)"
if [[ -z "$library" ]]; then
  echo 'Falta libfaketime (sudo apt-get install faketime).' >&2
  exit 127
fi

echo "Reloj de la suite: $at UTC" >&2
# El tiempo que pasa sigue siendo el de verdad: sólo cambia la hora que se lee.
export TZ=UTC LD_PRELOAD="$library" FAKETIME="@$at" FAKETIME_DONT_FAKE_MONOTONIC=1
exec flutter "$@"
