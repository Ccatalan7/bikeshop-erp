#!/usr/bin/env bash

set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The folder's real path: the publishers compare it with what git says, and
# from a symlinked folder the Mac one refused the state (2026-12-30).
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
MESSAGE=''
STATE_FILE_REQUEST='auto'
CANONICAL_RELEASE_BRANCH="${VINABIKE_ERP_RELEASE_BRANCH:-main}"
CHECK_RELEASE_BRANCH_ONLY='NO'
state_temp_file=''
release_notes_from_commit=''
release_notes_candidate_b64=''
release_notes_candidate_sha256=''

# shellcheck source=scripts/releases/erp_update_state.sh
source "$SCRIPT_DIR/erp_update_state.sh"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --message)
      MESSAGE="${2:?--message requires a value}"
      shift
      ;;
    --state-file)
      STATE_FILE_REQUEST="${2:?--state-file requires a value}"
      shift
      ;;
    --check-release-branch)
      CHECK_RELEASE_BRANCH_ONLY='YES'
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 64
      ;;
  esac
  shift
done

step() {
  printf '\n[erp-update] %s\n' "$1"
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Required command '$1' was not found." >&2
    exit 127
  fi
}

ensure_safe_production_branch() {
  local current_branch="$1"
  local boundary_output

  if boundary_output="$(
    bash scripts/publish_macos_update.sh --check-release-branch 2>&1
  )"; then
    printf '%s\n' "$boundary_output"
    branch="$current_branch"
    return
  fi

  if [[ "$current_branch" == "$CANONICAL_RELEASE_BRANCH" ]]; then
    printf '%s\n' "$boundary_output" >&2
    exit 1
  fi

  step "Checking a safe handoff from $current_branch to $CANONICAL_RELEASE_BRANCH"
  if ! git fetch --quiet --no-tags origin \
    "refs/heads/${CANONICAL_RELEASE_BRANCH}:refs/remotes/origin/${CANONICAL_RELEASE_BRANCH}"; then
    printf '%s\n' "$boundary_output" >&2
    echo "Could not read origin/$CANONICAL_RELEASE_BRANCH." >&2
    exit 1
  fi

  local current_head
  local canonical_remote_head
  current_head="$(git rev-parse HEAD)"
  canonical_remote_head="$(
    git rev-parse "refs/remotes/origin/${CANONICAL_RELEASE_BRANCH}"
  )"
  if [[ "$current_head" != "$canonical_remote_head" ]]; then
    printf '%s\n' "$boundary_output" >&2
    echo "Automatic branch handoff was not attempted because $current_branch" >&2
    echo "does not point to the exact live origin/$CANONICAL_RELEASE_BRANCH commit." >&2
    echo 'Review or integrate that history first; the publisher will not merge it.' >&2
    exit 1
  fi

  if git show-ref --verify --quiet "refs/heads/${CANONICAL_RELEASE_BRANCH}"; then
    local canonical_local_head
    canonical_local_head="$(git rev-parse "refs/heads/${CANONICAL_RELEASE_BRANCH}")"
    if [[ "$canonical_local_head" != "$canonical_remote_head" ]]; then
      if ! git merge-base --is-ancestor \
        "$canonical_local_head" "$canonical_remote_head"; then
        echo "Local $CANONICAL_RELEASE_BRANCH contains history not present on origin." >&2
        echo 'The publisher will not move or discard that branch automatically.' >&2
        exit 1
      fi
      git branch -f "$CANONICAL_RELEASE_BRANCH" "$canonical_remote_head"
    fi
  else
    git branch --track \
      "$CANONICAL_RELEASE_BRANCH" "origin/$CANONICAL_RELEASE_BRANCH"
  fi

  step "Switching safely to $CANONICAL_RELEASE_BRANCH at the same source commit"
  git switch "$CANONICAL_RELEASE_BRANCH"
  branch="$CANONICAL_RELEASE_BRANCH"
  bash scripts/publish_macos_update.sh --check-release-branch
}

cleanup_state_temp_file() {
  if [[ -n "$state_temp_file" && -f "$state_temp_file" ]]; then
    rm -f -- "$state_temp_file"
  fi
}

cleanup() {
  cleanup_state_temp_file
}

prepare_shared_release_notes() {
  local head_commit="$1"
  local desktop_release_notes_from_commit

  release_notes_candidate_b64=''
  release_notes_candidate_sha256=''
  desktop_release_notes_from_commit="$(
    GH_REPO='Ccatalan7/bikeshop-erp' \
      bash scripts/releases/resolve_previous_release_commit.sh \
        macos-v \
        macos-release-manifest.json \
        "$head_commit"
  )"
  release_notes_from_commit="$(
    node scripts/releases/resolve_paired_release_notes_base.mjs \
      --branch "$branch" \
      --head-commit "$head_commit" \
      --desktop-commit "$desktop_release_notes_from_commit"
  )"
  if [[
    ! "$release_notes_from_commit" =~ ^[0-9a-f]{40}$ ||
    "$release_notes_from_commit" == "$head_commit"
  ]]; then
    echo 'Could not resolve a safe release-note range.' >&2
    exit 1
  fi
  echo 'Protected CI will assemble the committed reviewed release changes.'
}

for required in awk bash chmod curl date git gh jq mktemp mv node; do
  require_command "$required"
done

cd "$PROJECT_ROOT"
trap cleanup EXIT

branch="$(git branch --show-current)"
if [[ -z "$branch" ]]; then
  echo 'Could not determine the current branch.' >&2
  exit 1
fi

step 'Checking the macOS Production branch boundary'
ensure_safe_production_branch "$branch"

if [[ "$CHECK_RELEASE_BRANCH_ONLY" == 'YES' ]]; then
  echo 'Shared ERP release branch preflight passed.'
  exit 0
fi

step "Checking live source history for $branch"
git fetch --quiet --no-tags origin "refs/heads/${branch}:refs/remotes/origin/${branch}"
remote_before="$(git rev-parse "refs/remotes/origin/${branch}")"
if ! git merge-base --is-ancestor "$remote_before" HEAD; then
  if git merge-base --is-ancestor HEAD "$remote_before"; then
    step "Fast-forwarding $branch to the live origin before publication"
    if ! git merge --ff-only "$remote_before"; then
      echo 'The live branch could not be applied without disturbing local work.' >&2
      echo 'Resolve the reported files, then run the combined task again.' >&2
      exit 1
    fi
  else
    echo "Local $branch and origin/$branch have diverged." >&2
    echo 'The shared publisher will not overwrite or bypass either history.' >&2
    exit 1
  fi
fi

# 1.0.141 was prepared on the changed files' own tests, and a screen that never
# names the shared bar failed in the gate: nothing shipped (2026-12-19).
step 'Checking that the full suite passed on this source'
bash scripts/releases/full_suite_receipt.sh --check

step 'Refreshing the pinned Flutter dependency lock before the shared commit'
if [[ -x .fvm/flutter_sdk/bin/flutter ]]; then
  .fvm/flutter_sdk/bin/flutter pub get
elif command -v fvm >/dev/null 2>&1; then
  fvm flutter pub get
else
  echo 'The pinned Flutter toolchain is unavailable.' >&2
  exit 127
fi

# A version that calls a function production lacks ships a broken screen: on
# 2026-10-14 four RPCs had been missing since July because their migrations
# sat in git, never deployed. Every name the app calls must exist first.
step 'Checking that production has every function and table the app calls'
python3 -I scripts/db/client_schema_drift.py

# 2026-10-14 vinabike.cl had not published for 20 hours and 21 builds while
# releases kept going out. A release waits for the store to be green.
step 'Checking that the storefront publishes from main'
node scripts/releases/check_storefront_publication_health.mjs

step 'Preparing the next visible release version'
release_version_plan="$(node scripts/releases/release_version.mjs --prepare --write --macos)"
review_from_commit="$(jq -er '.notes_base' <<< "$release_version_plan")"
printf 'Visible version: %s\n' "$(jq -er '.version' <<< "$release_version_plan")"

step 'Staging all reviewed Source Control changes once'
git add -A
staged_files="$(git diff --cached --name-only)"

if [[ -n "$staged_files" ]]; then
  step 'Verifying reviewed release changes before creating the commit'
  node scripts/releases/generate_release_notes.mjs \
    --check-index --from-commit "$review_from_commit"
  if [[ -z "$MESSAGE" ]]; then
    MESSAGE="chore: publish ERP update $(date '+%Y-%m-%d %H:%M')"
  fi
  printf 'Commit message: %s\nFiles to commit and publish:\n%s\n' \
    "$MESSAGE" \
    "$staged_files"
  step 'Creating the shared ERP update commit'
  git commit -m "$MESSAGE"
else
  echo 'No uncommitted Source Control changes found.'
  echo 'Both publishers will use the current branch HEAD.'
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo 'The worktree changed while the shared ERP update commit was being prepared.' >&2
  exit 1
fi

head_sha="$(git rev-parse HEAD)"

prepare_shared_release_notes "$head_sha"

# The publishers assemble the notes in CI from the notes base, which is the
# last version macOS and Android received, not the last commit pushed. On
# 2026-11-01 1.0.44 had been pushed without them, so its range began at
# 1.0.43. The check above runs only with uncommitted changes: Android
# refused in CI after the push (a .pem cited as evidence), and the range
# also held four items in one module. Each target is assembled here, before
# main moves.
step "Assembling the release notes of $release_notes_from_commit..$head_sha"
for platform in macos android; do
  notes_check="$(mktemp)"
  node scripts/releases/generate_release_notes.mjs \
    --from-commit "$release_notes_from_commit" --to-commit "$head_sha" \
    --platform "$platform" --output "$notes_check" >/dev/null
  rm -f "$notes_check"
done

if [[ -n "$(git status --porcelain)" || "$(git rev-parse HEAD)" != "$head_sha" ]]; then
  echo 'The source changed while shared release notes were being prepared.' >&2
  echo 'Review the new changes, then run the combined task again.' >&2
  exit 1
fi

# What is pushed goes to a public repository. A clone without the repository
# identity signs with this computer's name, and a merge fetched from the
# shared checkout writes its disk path; the 1.0.94 was rebuilt for both
# before its push (2026-12-10).
step "Checking $remote_before..$head_sha for this computer's name and disk paths"
bash "$SCRIPT_DIR/check_public_history.sh" "$remote_before..$head_sha"

# Secret Scan judges exactly the pushed commits, after the push. On
# 2026-10-25 be5a9b6e went red for a synthetic test key, the third time for
# the same value; scanning the range here stops before main moves.
if command -v gitleaks >/dev/null 2>&1; then
  step "Scanning $remote_before..$head_sha for committed credentials"
  gitleaks git --no-banner --redact --log-opts="$remote_before..$head_sha"
else
  echo 'gitleaks is not installed: Secret Scan will judge this push only after it lands.' >&2
fi

# GitHub's account cannot publish the store's HTML server (it lacks actAs on
# the project's compute account): that step fails quietly, the store's check
# turns red and the customer keeps getting the old documents. 1.0.127 was pushed
# that way (2026-12-17). From this Mac it can, and before main moves.
step 'Publishing the HTML store server if its source changed'
html_server_source="$(bash services/storefront_html/tool/source_id.sh)"
html_server_live="$(
  curl -fsSI --max-time 20 https://vinabike.cl/cuenta 2>/dev/null |
    awk 'tolower($1) == "x-storefront-source:" { gsub("\r", "", $2); print $2 }' || true
)"
if [[ "$html_server_source" == "$html_server_live" ]]; then
  echo "Cloud Run already serves $html_server_source."
elif [[ "${VINABIKE_SKIP_HTML_SERVER:-}" == 'YES' ]]; then
  echo "Skipped: Cloud Run serves ${html_server_live:-an unknown source}, not $html_server_source." >&2
else
  bash services/storefront_html/deploy_cloud_run.sh
fi

step "Pushing the shared source commit $head_sha"
git push origin "$branch"

remote_after="$(
  git ls-remote --heads origin "refs/heads/${branch}" |
    awk 'NR == 1 { print $1 }'
)"
if [[ "$remote_after" != "$head_sha" ]]; then
  echo 'The live remote branch does not identify the shared ERP update commit.' >&2
  exit 1
fi

created_epoch="$(date +%s)"

state_file="$(erp_update_resolve_state_file "$STATE_FILE_REQUEST")"
state_temp_file="$(mktemp "${state_file}.tmp.XXXXXX")"
chmod 600 "$state_temp_file"
jq -n \
  --arg repository_root "$PROJECT_ROOT" \
  --arg branch "$branch" \
  --arg head_sha "$head_sha" \
  --argjson created_epoch "$created_epoch" \
  --arg release_notes_from_commit "$release_notes_from_commit" \
  --arg release_notes_candidate_b64 "$release_notes_candidate_b64" \
  --arg release_notes_candidate_sha256 "$release_notes_candidate_sha256" \
  '{
    schema_version: 2,
    targets: ["macos", "android"],
    repository_root: $repository_root,
    remote: "origin",
    branch: $branch,
    head_sha: $head_sha,
    created_epoch: $created_epoch,
    release_notes: {
      from_commit: $release_notes_from_commit,
      candidate_b64: $release_notes_candidate_b64,
      candidate_sha256: $release_notes_candidate_sha256
    }
  }' > "$state_temp_file"
mv -f -- "$state_temp_file" "$state_file"
state_temp_file=''

printf '\nPrepared one shared ERP update commit:\n'
printf '  Source: %s\n' "$head_sha"
printf '  Notes base: %s\n' "$release_notes_from_commit"
echo 'VS Code can now start the macOS and Android publishers in parallel.'
