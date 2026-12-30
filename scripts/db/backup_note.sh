#!/usr/bin/env bash
# Tells the ERP how the copy of the whole database went, so Configuración
# shows the newest one.
#
# Usage: backup_note.sh <production|local> <kept|failed> [dir with base-*.dump.cms]
#
# Writes when, whether it was kept and how much it weighs
# (whole_base_copy_note_internal, 20261231227000); never where it is. The
# Database Backup workflow runs it last, also when something before it failed.
# It can fail without changing how the copy went: its step has
# continue-on-error. `local` writes to the local Supabase database, or to
# BACKUP_NOTE_DATABASE in it, and exists to test this script.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

environment="${1:-}"
outcome="${2:-}"
dir="${3:-}"
[[ "$environment" =~ ^(production|local)$ && "$outcome" =~ ^(kept|failed)$ ]] ||
  die "Usage: backup_note.sh <production|local> <kept|failed> [dir with base-*.dump.cms]"

kept=false
kilobytes=null
if [[ "$outcome" == kept ]]; then
  kept=true
  for archive in "$dir"/base-*.dump.cms; do
    [[ -s "$archive" ]] || continue
    kilobytes=$((($(wc -c <"$archive") + 1023) / 1024))
  done
fi
sql="select public.whole_base_copy_note_internal($kept, $kilobytes)"

if [[ "$environment" == local ]]; then
  container="$(docker ps --format '{{.Names}}' 2>/dev/null | grep -m1 '^supabase_db_' || true)"
  [[ -n "$container" ]] || die "The local Supabase database is not running (scripts/db/ensure_local.sh)"
  docker exec "$container" psql -U postgres -d "${BACKUP_NOTE_DATABASE:-postgres}" -XAtq -v ON_ERROR_STOP=1 -c "$sql" >/dev/null
else
  require_command psql
  configure_remote_pg production
  export PGCONNECT_TIMEOUT=20 PGAPPNAME=vinabike_backup
  psql -XAtq -v ON_ERROR_STOP=1 -c "$sql" >/dev/null
fi

echo "Noted in the ERP ($environment): $outcome."
