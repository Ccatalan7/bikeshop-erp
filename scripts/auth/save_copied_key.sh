#!/usr/bin/env bash
# Guarda en Supabase la llave que el dueño acaba de copiar, sin que pase por el
# chat ni por la pantalla. Él aprieta play en el comando:
#
#   bash scripts/auth/save_copied_key.sh ALIEXPRESS_APP_SECRET <app key>
#
# Da lo mismo copiar antes o después: espera hasta diez minutos. Lo copiado se
# lee al empezar y cada vez que cambia. Antes de guardarla la prueba con quien la
# entregó, y al terminar compara la huella y borra lo copiado. La CLI de Supabase
# no la recibe por la entrada estándar: va en un archivo que sólo lee este usuario
# y que se borra al tiro.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
project=xzdvtzdqjeyqxnkqprtf
name="${1:-}"
app="${2:-}"
# Las pruebas usan otra pizarra, para no tocar lo que la persona tiene copiado.
board="${VINABIKE_COPY_BOARD:-general}"

case "$name" in
  ALIEXPRESS_APP_SECRET)
    what="el «App Secret» de AliExpress"
    [[ "$app" =~ ^[0-9]+$ ]] || { echo "Falta el App Key." >&2; exit 64; }
    ;;
  *)
    echo "No conozco esa llave: ${name:-ninguna}." >&2
    exit 64
    ;;
esac

changes() {
  osascript -l JavaScript -e "ObjC.import('AppKit');
    ('$board' === 'general' ? \$.NSPasteboard.generalPasteboard
      : \$.NSPasteboard.pasteboardWithName(\$.NSPasteboardNameFind)).changeCount"
}

copied() {
  LC_ALL=en_US.UTF-8 pbpaste -pboard "$board" -Prefer txt 2>/dev/null | tr -d '[:space:]'
}

works() {
  command -v deno >/dev/null || return 0
  printf '%s' "$1" | deno run --quiet --no-lock --node-modules-dir=none \
    --allow-env --allow-net=api-sg.aliexpress.com \
    "$root/scripts/auth/aliexpress_key_works.ts" "$app"
}

fingerprint() {
  bash "$root/scripts/supabase_cli.sh" secrets list --project-ref "$project" --output json 2>/dev/null |
    python3 -I -c '
import json, sys
text = sys.stdin.read()
rows = json.loads(text[min(i for i in (text.find("["), text.find("{")) if i >= 0):])
rows = rows if isinstance(rows, list) else rows.get("secrets", [])
print(next((r.get("value") or r.get("digest") or "" for r in rows if r.get("name") == sys.argv[1]), ""))' "$name"
}

echo "Copia $what. Si ya lo copiaste, no hagas nada."
seen=-1
key=""
for ((second = 0; second < 600; second++)); do
  now="$(changes)"
  if [[ "$now" != "$seen" ]]; then
    seen="$now"
    key="$(copied)"
    if [[ "$key" =~ ^[A-Za-z0-9]{24,64}$ ]]; then
      echo "Probando lo que copiaste…"
      if works "$key"; then break; fi
      echo "Eso no es $what. Cópialo de nuevo, sigo esperando."
    fi
    key=""
  fi
  sleep 1
done
[[ -n "$key" ]] || { echo "Pasaron diez minutos sin copiarlo. Aprieta play otra vez."; exit 1; }

echo "Sirve. Guardándolo en Supabase…"
umask 077
file="$(mktemp)"
trap 'unlink "$file" 2>/dev/null || true' EXIT
printf '%s=%s\n' "$name" "$key" >"$file"
bash "$root/scripts/supabase_cli.sh" secrets set --env-file "$file" --project-ref "$project" >/dev/null || {
  echo "Supabase no la recibió. Avísame por el chat."
  exit 1
}
unlink "$file"
if [[ "$(fingerprint)" != "$(printf '%s' "$key" | shasum -a 256 | cut -d' ' -f1)" ]]; then
  echo "Supabase no confirmó que quedara guardado. Avísame por el chat."
  exit 1
fi
[[ "$(changes)" != "$seen" ]] || printf '' | pbcopy -pboard "$board"

echo "Listo: guardado, comprobado y borrado de lo copiado."
echo "Ahora, en la app de prueba: «Conectar» y después «Buyer login»."
app_path="$root/build/macos/Build/Products/Debug/vinabike_erp.app"
if [[ "$board" == general ]] && pgrep -qf "$app_path/Contents/MacOS/"; then
  open -a "$app_path"
fi
