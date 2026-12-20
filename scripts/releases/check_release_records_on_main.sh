#!/usr/bin/env bash
# Every change a version ships needs its reviewed record in
# docs/releases/changes (docs/development/RELEASES.md, «Qué lleva registro y
# qué no»). Until 2026-12-18 nothing looked at a push: the omission surfaced in
# the next prepare_erp_update.sh, run by whoever published next, who then wrote
# records for changes that were not theirs. It happened four times (2026-10-29,
# 2026-12-06, 2026-12-08 and 2026-12-18, three commits at once).
#
# This runs the check preparation runs, from the notes base the publishers use
# (the last version macOS and Android received). The workflow «Release
# records» runs it on every push to main and never gates a deploy: it turns red
# naming the files, for the session that pushed. Run it before pushing, too.
#
# Usage: check_release_records_on_main.sh   (`gh` signed in, or GH_TOKEN set)
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
head_sha="$(git rev-parse HEAD)"

fail() {
  if [[ "${GITHUB_ACTIONS:-}" == 'true' ]]; then
    printf '::error title=Release records::%s\n' "$1"
  fi
  printf '%s\n' "$1" >&2
  exit 1
}

# The command's own message, which names the files; stdout is the notes.
check() {
  local message
  if ! message="$("$@" 2>&1 >/dev/null)"; then
    fail "${message:-$* failed}"
  fi
}

plan="$(node scripts/releases/release_version.mjs --prepare --macos --branch=main)" ||
  fail 'Could not read the last version macOS and Android received.'
notes_base="$(jq -er '.notes_base' <<<"$plan")" ||
  fail 'The release plan has no notes base.'
printf 'Reviewed records for %s..%s\n' "$notes_base" "$head_sha"

# Right after a version, a push that only carries a migration or documents
# takes no record (the same section says so) and used to turn this red with
# «No reviewed release changes exist in this range» (2026-12-19).
ships="$(node --input-type=module -e '
  import { rangeShipsInAnApp } from "./scripts/releases/reviewed_release_changes.mjs";
  process.stdout.write(String(rangeShipsInAnApp({ fromCommit: process.argv[1] })));
' "$notes_base")" || fail 'Could not read what changed since the last version.'
if [[ "$ships" == 'false' ]]; then
  echo 'Nothing since the last version ships in an app: no record is due.'
  exit 0
fi

check node scripts/releases/generate_release_notes.mjs \
  --check-index --from-commit "$notes_base"
for platform in macos android; do
  notes="$(mktemp)"
  check node scripts/releases/generate_release_notes.mjs \
    --from-commit "$notes_base" --to-commit "$head_sha" \
    --platform "$platform" --output "$notes"
  rm -f "$notes"
done
echo 'Every change since the last version has its reviewed record.'
