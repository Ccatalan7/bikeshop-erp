#!/usr/bin/env bash
#
# Apaga la máquina virtual de la base de pruebas (Colima) cuando nadie la usa.
#
# Desde la primera prueba hasta el próximo reinicio se quedaba con 3 a 6 GB de un
# Mac de 16. El 2026-12-30, con otras dos apps compilando, eran 14 GB de memoria
# pasada al disco y una hora sin que la base recibiera una consulta. Quien la
# necesita la prende de nuevo (`ensure_docker`): un minuto, con sus bases intactas.
#
#   local_rest.sh used    la van a usar: anota la hora y deja a uno vigilando
#   local_rest.sh watch   vigila y la apaga; lo lanza `used`
#
# VINABIKE_LOCAL_DB_IDLE_SECONDS dice cuánto sin uso (900; 0, no la apaga nunca).

set -euo pipefail

idle="${VINABIKE_LOCAL_DB_IDLE_SECONDS:-900}"
every="${VINABIKE_LOCAL_DB_POLL_SECONDS:-60}"
# Una para todas las copias del repositorio: la máquina es la misma.
state="${VINABIKE_LOCAL_DB_STATE:-$HOME/.cache/vinabike}"
used="$state/local-db-used"
stopping="$state/local-db-stopping"
self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# En GitHub no hay Colima: ahí no hay nada que apagar.
command -v colima >/dev/null 2>&1 || exit 0

# Segundos desde el último uso: el que anotó un script o el que se ve en la base
# (una prueba larga, o alguien mirando la app contra ella). El servicio de
# archivos le pregunta solo cada pocos segundos y no cuenta.
since_use() {
  local noted seen container
  noted=$(($(date +%s) - $(date -r "$used" +%s 2>/dev/null || echo 0)))
  container="$(docker ps --format '{{.Names}}' 2>/dev/null | grep -m1 '^supabase_db_' || true)"
  seen="$noted"
  if [[ -n "$container" ]]; then
    seen="$(docker exec "$container" psql -U postgres -d postgres -XAtqc "
      select coalesce(min(case when state = 'active' then 0
                               else extract(epoch from clock_timestamp() - state_change) end), 999999)::int
        from pg_stat_activity
       where backend_type = 'client backend' and pid <> pg_backend_pid()
         and usename is distinct from 'supabase_storage_admin'" 2>/dev/null || echo "$noted")"
    [[ "$seen" =~ ^[0-9]+$ ]] || seen="$noted"
  fi
  echo $((seen < noted ? seen : noted))
}

# Un contenedor que no es de la base de pruebas es de otro proyecto.
someone_else() { docker ps --format '{{.Names}}' 2>/dev/null | grep -qv '^supabase_'; }

case "${1:-}" in
  used)
    mkdir -p "$state"
    touch "$used"
    # La están apagando justo ahora: se espera, y quien llama la prende.
    for _ in {1..90}; do
      [[ -e "$stopping" ]] || break
      [[ -n "$(find "$stopping" -mmin -3 2>/dev/null)" ]] || { rm -f "$stopping"; break; }
      sleep 1
    done
    [[ "$idle" != 0 ]] || exit 0
    pgrep -f 'local_rest\.sh watch' >/dev/null 2>&1 && exit 0
    nohup bash "$self" watch >/dev/null 2>&1 </dev/null &
    ;;
  watch)
    while sleep "$every"; do
      # Apagada por otra mano, o todavía prendiéndose.
      colima status >/dev/null 2>&1 || { (($(since_use) < idle)) && continue; exit 0; }
      someone_else && continue
      (($(since_use) >= idle)) || continue
      touch "$stopping"
      # Se vuelve a mirar con la marca puesta: nadie la empieza a usar entre medio.
      if (($(since_use) >= idle)); then
        colima stop >/dev/null 2>&1 || true
        rm -f "$stopping"
        exit 0
      fi
      rm -f "$stopping"
    done
    ;;
  *)
    sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 64
    ;;
esac
