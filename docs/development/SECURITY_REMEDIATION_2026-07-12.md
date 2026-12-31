# Credential Exposure Remediation — 2026-07-12

**Status:** every exposed credential that still opened something is closed (2026-12-31). What is left is the coordinated history rewrite, which needs the owner's decision.

## Evidence snapshot

- Repository visibility: public.
- GitHub secret-scanning alerts at discovery: 9 open (7 Google API-key alerts, 2 legacy Supabase service-key alerts).
- Redacted Gitleaks baseline: 111 historical findings and 105 working-tree findings.
- Literal consumer inventory: 19 distinct fingerprints across 54 current occurrences. No value is recorded in this document.
- Recoverable offline baseline: owner-only Git bundle, worktree/index patches, untracked archive, manifest, and checksums under `/Users/Claudio/Dev/bikeshop-erp-secure-backups/phase0-20260712-133941`.
- After containment: zero Gitleaks findings in tracked working-tree files. The remaining local-only finding is the ignored `.env` Supabase anonymous/publishable value.
- Alert classification: the three Google keys reported only in generated Firebase web/iOS/Android client configuration were resolved as intentional public client identifiers. Six alerts remain open: four historical `GEMINI_API_KEY` exposures and two legacy Supabase service-key exposures. They were closed on 2026-12-31 with their proof: the two service keys answer 401 in REST, Auth and Storage, and Google answers «The provided API key is expired» to the four others.

## Completed containment

- Installed Gitleaks 8.30.1 and added redacted repository scanning configuration, exact public-client-key exceptions, a local check script, and a required GitHub workflow for new commits.
- Removed tracked token outputs, scratch diagnostics, temporary data exports, and local VS Code credentials; the local ignored launch configuration remains available on this machine.
- Removed plaintext production fallback credentials from `.github/copilot-instructions.md` and replaced them with operating-system credential-store procedures.
- Converted legacy Zoho/Odoo/Notion/Supabase import and maintenance scripts to environment-only credentials.
- Removed hardcoded shared-login credentials from seed scripts and required dedicated environment variables.
- Removed hardcoded Supabase elevated keys from maintenance/SEO scripts and the historical SQL baseline.
- Moved the Cloudflare worker's Supabase key to a worker binding. Updated Wrangler from 4.60.0 to 4.110.0: npm audit improved from 4 high vulnerabilities to 0, and the worker dry-run passes.
- Verified the existing independently managed Supabase `sb_secret_...` key with REST HTTP 200, stored it in macOS Keychain, and installed it as protected GitHub secret `SUPABASE_SECRET_KEY`.
- Stored the existing independently managed Supabase publishable key in macOS Keychain.
- Rotated the production database password through the Management API after proving there was no runtime consumer. Management API returned 200; direct PostgreSQL login and linked-CLI tenant count (10) passed afterward.
- On 2026-07-25, found that Supabase CLI telemetry traces had captured the
  then-current modern secret key in request metadata. Disabled CLI telemetry
  globally, added the tracked `scripts/supabase_cli.sh` no-telemetry boundary,
  split the shared key into independently named local-maintenance and GitHub
  storefront keys, validated both through read-only production REST requests,
  updated macOS Keychain and the protected GitHub secret, revoked the exposed
  `default` key as compromised, and permanently removed the seven affected
  local trace files. The Supabase CLI home and trace directories are now
  owner-only. No secret values are recorded here.

## Rotation matrix

| Credential family | Current state | Required completion |
|---|---|---|
| Supabase database password | Rotated and verified | Copy to other authorized machines through the approved credential manager only when direct PostgreSQL is required. |
| Supabase new secret keys | Rotated and split by consumer on 2026-07-25 | Keep local maintenance and GitHub storefront credentials independent; use guarded credential stores only, never CLI key-list output or trace logs. |
| Legacy Supabase `service_role` JWT | Disabled 2026-12-31 and its HS256 secret revoked; 401 in REST, Auth and Storage | Done. Undo exists (`legacy?enabled=true`, key back to `previously_used`), and `public.api_request_gate` would still refuse this key. |
| Legacy Supabase `anon` JWT | Disabled with the other one; every client uses the publishable key | Done. No device entered with it in the hours watched after the change. |
| Zoho OAuth clients/refresh tokens | Dead: the provider answers `invalid_client` to the exposed pairs (2026-12-30) | Nothing reads `zoho_tokens`; drop the table with the owner's word. |
| Odoo API keys | Two exposed fingerprints removed from source | Identify the owning Odoo users, create least-privilege replacements, verify read/import tasks, revoke both old keys. |
| ERP shared debug login | Rotated 2026-12-30: the exposed password opens nothing | The shop's account enters with Google, or sets a password from «Olvidé mi contraseña». |
| Google/Firebase client keys | Expected in generated client configuration | Verify both API and application restrictions; retain only keys needed by the corresponding web/iOS/Android app. |
| Historical Gemini/Google server key | The four exposed keys are expired (checked 2026-12-31) | Done. AI runs server-side. |
| Historical WhatsApp token | Present in historical documentation | Compare with the active Supabase secret fingerprint, stage a replacement, verify messaging/webhook operations, then revoke if matched or still valid. |

## Rotation protocol

For each pending provider:

1. Record all consumers and the current non-secret health check.
2. Create the replacement without revoking the old value.
3. Store the replacement in Keychain/credential manager and protected CI/provider secret stores.
4. Update code/configuration to the replacement variable and test locally.
5. Deploy one controlled consumer group and run functional before/after checks.
6. Move remaining consumers, confirm provider usage/logs, then revoke the old value.
7. Re-run Gitleaks and provider-specific smoke tests; record evidence here.

The order that worked for the legacy Supabase keys (2026-12-30 and 31), without anybody noticing: move every client to the publishable key and every server to its own secret key; watch who still enters with the old one; disable the legacy keys; add an ES256 signing key and make it the one in use; wait an hour and a quarter, the life of a session token plus its margin; revoke the HS256 secret. The two logs to watch are `edge_logs` and `function_edge_logs`, by status 401 and user agent. What was left calling was a Cloudflare worker nobody reads (R-199).

## Final security gate

Phase 0 is complete only when:

- every provider row above is either rotated/revoked or proven intentionally public and restricted;
- all nine GitHub alerts are resolved with evidence;
- redacted full-history Gitleaks passes after the coordinated history rewrite;
- all authorized machines use fresh clones and credential stores;
- ERP login, Firebase sites, Supabase Auth/REST/Realtime/Storage/Functions, Cloudflare worker, Zoho/Odoo import tools, messaging, inventory, and accounting smoke checks pass.

## Official references

- [Supabase API key types and new-key rotation](https://supabase.com/docs/guides/getting-started/api-keys)
- [Supabase legacy key migration guidance](https://supabase.com/docs/guides/troubleshooting/rotating-anon-service-and-jwt-secrets-1Jq6yd)
- [Supabase database password reset](https://supabase.com/docs/guides/troubleshooting/how-do-i-reset-my-supabase-database-password-oTs5sB)
- [Google API-key restrictions](https://docs.cloud.google.com/docs/authentication/api-keys)
- [Zoho OAuth token revocation](https://www.zoho.com/accounts/protocol/oauth/revoke-refresh-token.html)
- [GitHub sensitive-data remediation](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository)
