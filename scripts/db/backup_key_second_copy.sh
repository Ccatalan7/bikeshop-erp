#!/usr/bin/env bash
# Second copy of the key that opens the database backups (2026-12-31).
#
# The key lived only in the Keychain of one Mac: losing that Mac made every
# backup unreadable, and the plan was that the owner copied it by hand into a
# password manager. It never happened, and it does not need a person. The copy
# goes to the project's vault, which covers the two losses that can happen
# apart:
#   - the Mac is lost, the project is alive: the vault still opens the backups;
#   - the project is lost, the Mac is alive: the Keychain opens them.
# It opens nothing new to anyone: whoever can read the vault already reads the
# database the backups are made of. The vault itself is not in the backups
# (MANAGED_SCHEMAS in backup_database.sh).
#
#   backup_key_second_copy.sh save    Keychain -> vault, once; checks it after
#   backup_key_second_copy.sh check   does the vault's copy open the backups?
#   backup_key_second_copy.sh read F  vault -> file F (0600), for the drill
#
# The key is never printed, never in a process argument, and the only file it
# touches on the way is 0600 and unlinked.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly BACKUP_KEY_SERVICE="${BACKUP_KEY_SERVICE:-Vinabike ERP respaldo de la base v1}"
readonly VAULT_NAME="respaldo_de_la_base_llave_v1"
readonly BACKUP_CERT="$DB_ROOT/scripts/db/backup/recipient.pem"

require_command openssl
umask 077
work="$(mktemp -d)"
trap 'for f in key.b64 key.pem save.sql; do [[ ! -e "$work/$f" ]] || unlink "$work/$f"; done; rmdir "$work" 2>/dev/null || true' EXIT

sql() { VINABIKE_DB_WRITE_CONFIRM=production bash "$DB_ROOT/scripts/db/query.sh" production --write "$@"; }

# The value leaves the database straight into a 0600 file.
from_vault() {
  sql --format csv --max-rows 0 --sql "select decrypted_secret from vault.decrypted_secrets where name = '$VAULT_NAME'" 2>/dev/null |
    tail -1 | tr -d '"\r\n' >"$work/key.b64"
  [[ "$(wc -c <"$work/key.b64")" -gt 1000 ]] || die "The vault has no '$VAULT_NAME' (run: backup_key_second_copy.sh save)"
  openssl base64 -d -A -in "$work/key.b64" -out "$work/key.pem"
}

# A key opens the backups when its public half is the certificate's.
opens_the_backups() {
  [[ "$(openssl pkey -in "$1" -pubout 2>/dev/null | shasum -a 256)" == "$(openssl x509 -in "$BACKUP_CERT" -pubkey -noout | shasum -a 256)" ]]
}

case "${1:-}" in
  save)
    require_command security
    security find-generic-password -w -s "$BACKUP_KEY_SERVICE" -a "$USER" 2>/dev/null | tr -d '\n' >"$work/key.b64" ||
      die "No private key in the Keychain ('$BACKUP_KEY_SERVICE')"
    openssl base64 -d -A -in "$work/key.b64" -out "$work/key.pem"
    opens_the_backups "$work/key.pem" || die "The Keychain's key is not the one of ${BACKUP_CERT#"$DB_ROOT/"}"
    {
      printf "select vault.create_secret('"
      cat "$work/key.b64"
      printf "', '%s', 'Segunda copia de la llave que abre los respaldos de la base (scripts/db/backup_key_second_copy.sh)') is not null as guardada where not exists (select 1 from vault.secrets where name = '%s');\n" "$VAULT_NAME" "$VAULT_NAME"
    } >"$work/save.sql"
    sql --format csv --file "$work/save.sql" >/dev/null
    from_vault
    opens_the_backups "$work/key.pem" || die "The vault's copy does not open the backups"
    echo "Second copy in the vault as '$VAULT_NAME'; it opens the backups."
    ;;
  check)
    from_vault
    opens_the_backups "$work/key.pem" || die "The vault's copy does not open the backups"
    echo "The vault's copy opens the backups."
    ;;
  read)
    [[ -n "${2:-}" ]] || die "Usage: backup_key_second_copy.sh read <file>"
    from_vault
    cp "$work/key.pem" "$2"
    ;;
  *) die "Usage: backup_key_second_copy.sh save | check | read <file>" ;;
esac
