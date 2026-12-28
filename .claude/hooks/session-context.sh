#!/usr/bin/env bash
set -euo pipefail

# Consume the hook payload even though this hook needs no event fields.
cat >/dev/null

project_dir="${CLAUDE_PROJECT_DIR:-$(pwd)}"
if ! git -C "$project_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  exit 0
fi

branch="$(git -C "$project_dir" branch --show-current 2>/dev/null || true)"
head="$(git -C "$project_dir" rev-parse --short HEAD 2>/dev/null || true)"
changed_count="$(
  git -C "$project_dir" status --porcelain=v1 2>/dev/null |
    awk 'END { print NR + 0 }'
)"
# A worktree made by the app has no .fvm/ nor .dart_tool/ (both git-ignored);
# the pinned SDK lives in the main checkout.
main_checkout="$(
  dirname "$(git -C "$project_dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || echo "$project_dir/.git")"
)"

printf '%s\n' \
  "Shared checkout context: branch=${branch:-detached}, HEAD=${head:-unknown}, pre-existing changed paths=$changed_count." \
  "Preserve every unrelated change; never reset or clean the shared tree." \
  "Claude is the only agent (owner, 2026-12-06): it decides and does everything, accounting and money fixes included, with no second agent, dual diagnosis or cross-review. A money fix needs proof, not permission: reproduce with real data, rehearse inside begin/rollback against production comparing balances before and after, deploy with its --verify and read back; correct a bad ledger entry with its reversal, never by deleting it. Publishing does not wait for the owner's word (owner, 2026-12-12: stop waiting for him to say \"publícalo\"): finished, tested work ships through docs/development/RELEASES.md with several changes gathered in one version, about one a day (owner, 2026-12-28: not one version per small change; what has someone stopped, or what the owner asks to see, does not wait). There is no accountant: Claude decides accounting criteria with proof. Still the owner's: moving real money, writing to a customer in his name, irreversible deletion. See CLAUDE.md «Claude es el único agente»." \
  "UI design (owner, 2026-12-06): there are no UI rule documents any more (the GUI guides, palette and component contracts, Design handoff, design lead and look-pinning tests were deleted). Claude creates the ERP look freely, measured against the owner's Driver Earnings and LifeVault apps: modern, serious, with personality. Existing screens are not a look reference: take what they show, not how they look; one idea per chart. Visible changes go first to a Claude Design canvas with real data. Still binding because they prevent bugs: navigation return, light/dark via theme roles, shared controls changed in their owner, accessibility, correctness, and real screenshots as proof. Public website brand still comes from the website editor. See CLAUDE.md «El diseño del ERP: sin reglas de aspecto»." \
  "Use .fvm/flutter_sdk/bin/dart and .fvm/flutter_sdk/bin/flutter for Dart/Flutter commands. In a worktree without .fvm/, use $main_checkout/.fvm/flutter_sdk/bin/dart and .../flutter, and run 'flutter pub get --offline' once before the first test (.dart_tool/ is missing too)." \
  "Part compatibility, spec sheets, the bike sheet or the compatibility engine: use the compatibilidad skill (docs/wiki/compatibilidad/index.md) first, and write back what you learn in the same task." \
  "vinabike.cl, the site editor, SEO, checkout, Merchant or Analytics: use the sitio-web skill (docs/wiki/sitio-web/index.md) first, check the live state (release.json, production reads) and write back what you learn in the same task. Rule 1: an agent's change to the site must be an editor operation a person can reopen and edit without any agent, never a parallel implementation; if the editor cannot do it yet, the agent is free to build that reusable capability in the editor first, then apply the change." \
  "Other Claude sessions may share this checkout: commit with 'git commit --only -- <your files>', never --amend, and before pushing main check that no other session's commit still waits for its own deploy (docs/development/AGENT_SESSIONS.md)."
