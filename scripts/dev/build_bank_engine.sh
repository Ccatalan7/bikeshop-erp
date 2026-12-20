#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ -n "${DART:-}" ]]; then
  compiler="$DART"
elif [[ -x .fvm/flutter_sdk/bin/dart ]]; then
  compiler=.fvm/flutter_sdk/bin/dart
else
  compiler=dart
fi
mkdir -p .dart_tool/bank_engine supabase/functions/bank-autopilot
target=.dart_tool/bank_engine/engine.js
"$compiler" compile js -O2 --csp --no-source-maps -o "$target" tool/bank_engine/main.dart
"$compiler" tool/bank_engine/manifest.dart "$target"
