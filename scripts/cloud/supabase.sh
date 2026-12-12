#!/usr/bin/env bash
# Instala, en una sesión en la nube de Claude Code (Linux), el CLI de Supabase
# de la misma versión que el Mac y lo deja en ~/.local/bin, donde lo busca
# scripts/supabase_cli.sh en la nube. En el Mac no hace nada: ahí está el de
# Homebrew. docs/development/PROBLEM_REPORTS.md, «En la nube».
#
# Allá el CLI no tiene llave propia: el envoltorio le da una de mentira con el
# formato del CLI y el proxy de la sesión la reemplaza por el secreto de red
# del entorno para api.supabase.com.
set -euo pipefail

version="2.114.0"
if [[ "$(uname -s)" != Linux ]]; then
  echo "Sólo para la máquina Linux de la nube; en el Mac el CLI viene de Homebrew." >&2
  exit 0
fi
case "$(uname -m)" in
  x86_64 | amd64) arch=amd64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) echo "Arquitectura sin CLI de Supabase: $(uname -m)" >&2; exit 1 ;;
esac

bin="$HOME/.local/bin/supabase"
if [[ -x "$bin" ]] && [[ "$("$bin" --version 2>/dev/null)" == "$version" ]]; then
  echo "CLI de Supabase $version listo en $bin"
  exit 0
fi

base="https://github.com/supabase/cli/releases/download/v${version}"
archive="supabase_linux_${arch}.tar.gz"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 3 "$base/$archive" -o "$work/$archive"
curl -fsSL --retry 3 "$base/supabase_${version}_checksums.txt" -o "$work/checksums.txt"
expected="$(awk -v file="$archive" '$2 == file { print $1 }' "$work/checksums.txt")"
actual="$(sha256sum "$work/$archive" | awk '{ print $1 }')"
[[ -n "$expected" && "$expected" == "$actual" ]] || {
  echo "El archivo del CLI no coincide con la suma publicada; no se instala." >&2
  exit 1
}
tar -xzf "$work/$archive" -C "$work"
mkdir -p "$HOME/.local/bin"
mv "$work/supabase" "$bin"
chmod +x "$bin"
echo "CLI de Supabase $("$bin" --version) listo en $bin"
