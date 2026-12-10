#!/bin/bash
# Refuses commits that would publish this Mac in a public repository.
#
# Usage: check_public_history.sh <from>..<to>
#
# A clone made with `git clone --shared` or `--reference` does not copy the
# repository's `user.name` and `user.email`, so git signs with the macOS user
# and the computer's name as mail («…@<equipo>.lan»). A merge of a branch
# fetched from the shared checkout writes the disk path in its message
# («Merge branch '…' of /Users/…»). On 2026-12-10 the 1.0.94 was assembled
# like that, with 14 commits and a merge message of each kind; it was caught
# before the push and rebuilt with the repository identity.
set -euo pipefail

range="${1:-}"
if [[ "$range" != *..* ]]; then
  echo 'Usage: check_public_history.sh <from>..<to>' >&2
  exit 2
fi

status=0

machine="$(
  git log --format='%h %ae %ce' "$range" |
    awk '{
      for (i = 2; i <= 3; i++) {
        if ($i !~ /@/ || $i ~ /\.(lan|local|localdomain|home|internal)$/) { print $1; next }
      }
    }'
)"
if [[ -n "$machine" ]]; then
  echo "These commits are signed with this computer's own name instead of the repository identity:" >&2
  echo "$machine" | sed 's/^/  /' >&2
  echo 'Set user.name and user.email from the shared checkout in this clone and redo them.' >&2
  status=1
fi

# An absolute path starts a word: «vinabike.cl/home/…» is a route, not a disk.
disk_path=$'(^|[[:space:]\'"(=<`])/(Users|home|private/var|private/tmp)/'
paths=""
while read -r commit; do
  [[ -z "$commit" ]] && continue
  if git log -1 --format='%B' "$commit" | grep -Eq "$disk_path"; then
    paths+="${commit:0:9} "
  fi
done < <(git log --format='%H' "$range")
if [[ -n "$paths" ]]; then
  echo "These commit messages carry a path of this disk: $paths" >&2
  echo 'Merge with -m and a message of your own; redo them before publishing.' >&2
  status=1
fi

exit "$status"
