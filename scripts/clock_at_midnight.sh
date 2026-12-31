#!/usr/bin/env bash

# Pone el reloj de un corredor de GitHub un minuto después de la próxima medianoche
# del taller, y lo devuelve. Es para encontrar las pruebas que sólo caen a esa hora
# (`.github/workflows/clock-edges.yml`). Nunca en un equipo de alguien.
#
#   clock_at_midnight.sh set ['2027-01-01 03:01:00']   en UTC; sin hora, la próxima medianoche
#   clock_at_midnight.sh back
#
# Con libfaketime la suite se quedó pegada veinte minutos sin una línea (2026-12-30):
# se cambia el reloj entero, y nunca más de un día, para que los certificados sirvan.

set -euo pipefail

if [[ -z "${GITHUB_ACTIONS:-}" ]]; then
  echo 'Cambia la hora del equipo: sólo corre en GitHub.' >&2
  exit 64
fi
kept="${RUNNER_TEMP:?}/clock-before"
uptime_seconds() { cut -d. -f1 /proc/uptime; }

case "${1:-}" in
  set)
    at="${2:-}"
    if [[ -n "$at" ]]; then
      to="$(date -u -d "$at" +%s)"
    else
      to="$(date -d 'TZ="America/Santiago" tomorrow 00:01:00' +%s)"
    fi
    echo "$(date +%s) $(uptime_seconds)" > "$kept"
    # Sin esto la hora de internet lo devuelve solo a los segundos.
    sudo timedatectl set-ntp false 2>/dev/null || true
    sudo systemctl stop chrony systemd-timesyncd 2>/dev/null || true
    sudo date -s "@$to" >/dev/null
    echo "Reloj: $(date -u '+%Y-%m-%d %H:%M:%S') UTC, $(TZ=America/Santiago date '+%Y-%m-%d %H:%M') en el taller."
    ;;
  back)
    [[ -f "$kept" ]] || exit 0
    read -r real up < "$kept"
    sudo date -s "@$((real + $(uptime_seconds) - up))" >/dev/null
    sudo timedatectl set-ntp true 2>/dev/null || true
    echo "Reloj: $(date -u '+%Y-%m-%d %H:%M:%S') UTC."
    ;;
  *)
    echo 'clock_at_midnight.sh set [hora UTC] | back' >&2
    exit 64
    ;;
esac
