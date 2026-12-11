#!/usr/bin/env bash
# Instala, en una sesión en la nube de Claude Code (Linux), el Flutter fijado
# en .fvmrc y lo deja donde lo buscan los comandos del repositorio:
# .fvm/flutter_sdk. En el Mac no hace nada: ahí lo maneja fvm.
# docs/development/PROBLEM_REPORTS.md, «En la nube».
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ "$(uname -s)" != Linux ]]; then
  echo "Sólo para la máquina Linux de la nube; en el Mac el Flutter fijado lo pone fvm." >&2
  exit 0
fi

version="$(node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).flutter)' "$root/.fvmrc")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "No se pudo leer la versión de .fvmrc" >&2; exit 1; }
sdk="$HOME/flutter-$version"

if [[ ! -x "$sdk/bin/flutter" ]]; then
  url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${version}-stable.tar.xz"
  work="$(mktemp -d)"
  echo "Bajando Flutter $version (unos 700 MB)…" >&2
  curl -fsSL --retry 3 "$url" -o "$work/flutter.tar.xz"
  mkdir -p "$work/unpacked"
  tar -xJf "$work/flutter.tar.xz" -C "$work/unpacked"
  mv "$work/unpacked/flutter" "$sdk"
  rm -rf "$work"
fi

# El SDK es un checkout de git que pertenece a este usuario.
git config --global --add safe.directory "$sdk" >/dev/null 2>&1 || true
mkdir -p "$root/.fvm"
ln -sfn "$sdk" "$root/.fvm/flutter_sdk"
"$root/.fvm/flutter_sdk/bin/flutter" config --no-analytics >/dev/null 2>&1 || true
"$root/.fvm/flutter_sdk/bin/flutter" --version
(cd "$root" && .fvm/flutter_sdk/bin/flutter pub get)
echo "Flutter $version listo en .fvm/flutter_sdk"
