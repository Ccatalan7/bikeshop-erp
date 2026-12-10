#!/bin/bash
# HTML storefront on http://localhost:4325 against production, read-only: the
# publishable key from the macOS Keychain (or SUPABASE_PUBLISHABLE_KEY), and the
# repository's assets/ served the way Firebase Hosting serves them.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# A worktree has no .fvm of its own: the main checkout's SDK serves it.
DART="$REPO/.fvm/flutter_sdk/bin/dart"
if [[ ! -x "$DART" ]]; then
  MAIN="$(cd "$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
  DART="$MAIN/.fvm/flutter_sdk/bin/dart"
fi
KEY="${SUPABASE_PUBLISHABLE_KEY:-$(security find-generic-password -w -s 'Vinabike ERP Supabase publishable key' -a supabase)}"
cd "$REPO/services/storefront_html"
"$DART" pub get --offline >/dev/null 2>&1 || "$DART" pub get >/dev/null
SUPABASE_PUBLISHABLE_KEY="$KEY" STOREFRONT_ASSETS_DIR="$REPO" PORT="${PORT:-4325}" \
  exec "$DART" run bin/server.dart
