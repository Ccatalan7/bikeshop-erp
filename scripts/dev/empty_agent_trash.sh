#!/usr/bin/env bash
# Vacía de la Papelera sólo lo que dejaron los agentes: las carpetas ~/.Trash/limpieza-*.
#
# El dueño lo autorizó el 2026-12-30: a «¿vacío yo mismo lo que dejo en la Papelera, a los dos
# días?» respondió «Sí, sólo lo que puso Claude». Lo demás que haya en la Papelera es de una
# persona y no se toca. Mover a la Papelera no libera nada: ese día había 60 GB esperando.
#
#   scripts/dev/empty_agent_trash.sh                 muestra las carpetas y cuánto pesan
#   scripts/dev/empty_agent_trash.sh --empty         borra las que llevan dos días sin cambios
#   scripts/dev/empty_agent_trash.sh --empty --now   las borra todas. Sólo lo corre una persona
set -euo pipefail

trash="$HOME/.Trash"
days=2
empty=false
now=false
for option in "$@"; do
  case "$option" in
    --empty) empty=true ;;
    --now) now=true ;;
    *) echo "No conozco «$option»." >&2; exit 2 ;;
  esac
done
if $now && [[ ! -t 1 && "${VINABIKE_TRASH_NOW:-}" != "person" ]]; then
  echo "--now es para una persona, en su terminal." >&2
  exit 2
fi
if [[ ! -d "$trash" || -L "$trash" ]]; then
  echo "No hay Papelera en $trash." >&2
  exit 1
fi
# macOS cierra la Papelera a los programas sin «Acceso total al disco», y ahí la lista llega vacía.
# El 2026-12-30 el panel Terminal dijo «no hay nada nuestro» con 60 GB adentro.
if ! ls "$trash" >/dev/null 2>&1; then
  echo "Este terminal no tiene permiso para ver la Papelera: vacíala desde el Finder." >&2
  exit 1
fi

gigas() { awk -v kb="$1" 'BEGIN { printf "%.1f", kb / 1048576 }'; }
libre() { df -k "$trash" | awk 'NR == 2 { print $4 }'; }

before="$(libre)"
found=false
for folder in "$trash"/limpieza-*; do
  # Una carpeta de verdad, con nuestro nombre y nuestra: nunca un enlace a otra parte.
  [[ -d "$folder" && ! -L "$folder" && -O "$folder" ]] || continue
  [[ "$(basename "$folder")" =~ ^limpieza-[A-Za-z0-9._-]+$ ]] || continue
  found=true
  # Cada cosa que se le agrega le cambia la fecha, así que los dos días parten de la última.
  age=$(( ($(date +%s) - $(stat -f %m "$folder")) / 86400 ))
  size="$(du -xsk "$folder" 2>/dev/null | cut -f1 || true)"
  if ! $empty; then
    echo "$(basename "$folder") · $(gigas "${size:-0}") GB · hace $age días"
  elif $now || (( age >= days )); then
    chmod -R u+rwX "$folder" 2>/dev/null || true
    if rm -rf -- "$folder"; then
      echo "Borrada: $(basename "$folder") · $(gigas "${size:-0}") GB"
    else
      echo "No salió entera: $(basename "$folder")" >&2
    fi
  else
    echo "Queda: $(basename "$folder") · $(gigas "${size:-0}") GB · hace $age días"
  fi
done
$found || echo "No hay nada nuestro en la Papelera."
if $empty; then
  after="$(libre)"
  echo "Se liberaron $(gigas $(( after - before ))) GB. Quedan $(gigas "$after") GB libres."
fi
