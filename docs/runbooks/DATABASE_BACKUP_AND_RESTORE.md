# Database Backup and Restore

## Backup

1. Confirm the project reference and environment aloud in the terminal output; never infer it from a stale link.
2. Record schema version/commit and before invariants.
3. Create an encrypted logical dump with the owner-only database credential from the platform credential store.
4. Store the dump outside the repository with SHA-256, timestamp, project ref and retention metadata.
5. Verify the dump is readable without printing data or credentials.

## Restore drill

1. Create an isolated disposable project/database.
2. Refuse the production project ref in the restore command.
3. Restore roles/schema/data in the documented order.
4. Run schema fingerprint, tenant counts, ledger continuity, journal balance and critical pgTAP checks.
5. Delete the disposable environment only after recording the result.

Production restoration requires an incident record, confirmed backup, explicit before/after invariants and a second human confirmation. Never test restoration against production.

## Own full-database backup (2026-11-01)

Supabase's daily backups come with the Pro plan only; the free plan has none,
and the ERP's accounting lives in that database. This copy lives outside
Supabase on any plan.

- **What.** `scripts/db/backup_database.sh production <dir>` streams a
  `pg_dump` custom archive of the ERP schemas (`BACKUP_SCHEMAS`: public,
  private, assistant_runtime, auth, storage, supabase_migrations; without the
  data of `auth.audit_log_entries`) into `openssl cms -encrypt -aes-256-gcm`
  for `scripts/db/backup/recipient.pem`. The plain dump never touches disk. A
  schema in neither `BACKUP_SCHEMAS` nor `MANAGED_SCHEMAS` stops the backup:
  the first drill restored without `private`, whose functions the access
  policies call (26 errors). Not in the archive: pg_cron jobs and the realtime
  publication (they come from the migrations), Vault and function secrets,
  and Storage files (product images, ~0.45 GB; Supabase's backups leave them
  out too).
- **Where and when.** The `Database Backup` workflow runs every three days at
  07:23 UTC (GitHub's cron starts late in this repository), and
  `scripts/db/backup_store_release.sh` keeps the newest 10 in the draft
  release `respaldos-base`. A draft is visible only to people who can push to
  the repository; the encryption is on top of that. The job declares
  `environment: Production`: `SUPABASE_DB_PASSWORD` is a secret of that
  environment, not of the repository, and without it the secret arrives
  empty (caught before the first run, 2026-11-01).
- **What the ERP says of it** (2026-12-30, R-328). The workflow's last step
  runs `scripts/db/backup_note.sh`, which writes when the copy was kept and
  its size, or that it did not come out, in `public.whole_base_copies`
  (20261231227000); never where it is or how it opens. The step runs also
  when an earlier one failed, and with `continue-on-error`: a failed note
  does not fail a copy that was kept. Configuración and its Respaldo page
  read it with `whole_base_copies_v1` and show the newest of this copy and
  the ones made in the ERP, in orange only after five days without a good
  one (`WholeBaseCopies.lateAfter`). Until that day they looked only at the
  ones made in the ERP, and said «hace 10 días · sin respaldo automático»
  over a copy two days old. Changing the cron means changing
  `WholeBaseCopies.everyDays`: `test/unit/whole_base_copy_workflow_test.dart`
  compares them. The note is written after the dump, so in the restore drill
  that table always differs by a row.
- **The key.** `scripts/db/backup_create_key.sh`, once: the RSA-4096 private
  key goes only to the Keychain of the Mac that runs it (service `Vinabike ERP
  respaldo de la base v1`, base64 in one line) and the public certificate is
  committed. GitHub can make backups but cannot open them. Losing the key
  makes every backup unreadable, so there are two copies, in two places that
  are not lost together (2026-12-31): that Keychain, and the project's vault
  as `respaldo_de_la_base_llave_v1`. If the Mac is lost, the vault opens the
  backups; if the project is lost, the Mac does. Whoever reads the vault
  already reads the database the backups are made of, so the copy opens
  nothing new, and the vault is not inside the backups.
  `scripts/db/backup_key_second_copy.sh save` makes the copy, `check` proves
  that it opens them against `recipient.pem`, and `read` hands it to the
  drill; none of the three prints it. Until that day the second copy was a
  task for the owner (Keychain Access, by hand), pending since 1 November.
  Created on the owner's Mac on 2026-11-01 (certificate sha256 `1380ac61…`),
  after the owner wrote «crea la llave del respaldo en mi llavero»: without
  that phrase the agent's safety classifier refuses the Keychain write
  (unauthorized persistence), and a dump of production to the Mac
  (production reads). A change record cannot cite `recipient.pem` as
  evidence: release notes refuse key and certificate files, and Android
  refused to publish 1.0.44 for it. Cite the script that creates it.
- **Size.** Each run reads ~160 MB of row text from production (2026-11-01,
  `sum(octet_length(row::text))`: public 139 MB, supabase_migrations 16 MB,
  auth 4 MB, storage 3 MB), so ~1.6 GB a month at one run every three days.
  Nothing against Pro's 250 GB of egress; a third of the free plan's 5 GB,
  which is why it is not daily. The first copy, `base-20261101T054626Z`, was
  39 MB encrypted and took 377 s on GitHub's runner.
- **Restore drill.** `scripts/db/backup_restore_drill.sh <archive or its
  folder> [production|local]` checks the `.sha256`, decrypts with
  `BACKUP_PRIVATE_KEY_FILE`, the Keychain key or, without one, the vault's
  copy, restores into a disposable database of
  the local Supabase container with the extensions production has, compares
  the exact rows of every public table with the source and drops the
  disposable database. Download the archive first with
  `gh release download respaldos-base --pattern 'base-<stamp>.dump.cms*'`.
  2026-11-01, on the first production copy: 385 of 385 public tables
  identical, 28 s; the only error left is `schema "public" already exists`.
  The first pass said 200 of 200: a hosted read stops at 200 rows unless
  given `--max-rows 0`, and the comparison only walks the source's rows.
- **Disaster restore (not rehearsed against a new project).** New project on
  Postgres 17 in sa-east-1; `pg_restore --no-owner --no-privileges` of the
  archive's public, private, assistant_runtime and supabase_migrations
  schemas; `pg_restore --data-only -n auth -n storage` with
  `PGOPTIONS='-c session_replication_role=replica'`; then the cron jobs from
  the migrations, the function secrets and the Storage files.

## Product-specification legacy baseline (2026-09-06)

A product-ficha rollback must not rewind later sales, purchases, prices, stock,
accounting or user accounts. Keep a **domain-scoped** encrypted recovery bundle
in addition to provider backups. This is not a replacement for the full ERP
backup procedure above.

`scripts/inventory/product_spec_legacy.py create` reads one MVCC snapshot through
`scripts/db/query.sh production`, using its project check, read-only transaction
and Keychain database credential. It captures all tenant product identities,
normalized facts/option links/readings, the legacy mirror, category mappings,
templates/definitions/vocabulary, references, set composition and receipts.
Products are an explicit projection; commercial and stock fields are only an
irreversible comparison fingerprint, never a restore payload. Schema catalogs
record the version but are **not an executable PostgreSQL restore script**.

The same encrypted archive includes the Git HEAD archive and an overlay of
tracked changes plus non-ignored untracked files. Ignored credentials, build
outputs and the running app's unsaved drafts are excluded. Shared checkout
changes are copied, never stashed, cleaned, staged or committed.

Use the workspace Python with `cryptography`, discovered from the bundled
runtime. On the verified Mac:

```bash
/Users/Claudio/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 scripts/inventory/product_spec_legacy.py create
```

The output directory is outside the repository, under
`~/Vinabike Backups/Product Specs Legacy/`. Its timestamped `manifest.json`
records scope, counts, SHA-256, project ref, retention and key location.
AES-256-GCM authenticates the encrypted archive; the key is stored in the macOS
Keychain, service `Vinabike ERP product specs legacy backup v1`, account of the
current OS user. The tool never overwrites an existing key. Preserve the keychain
when migrating the backup to another machine; copying the ciphertext alone does
not transfer the key.

Each copy contains `Abrir estado legacy.command`, `LEEME.md` and an independent
copy of the reader. The launcher opens a private local, read-only product viewer.
It does not connect to the ERP. The HTML view is a decrypted local consultation
copy with owner-only permissions; the authoritative archive remains encrypted.
`verify <folder>` checks authenticated decryption, member hashes, counts,
references and a row/field recovery roundtrip into a disposable private folder.
`export-local <folder> --output <new-folder>` recovers the snapshot and code
archives locally without a database write or overwriting an existing directory.
This verification proves archive/data recovery, **not** a successful PostgreSQL
restore; that stronger claim requires the separate restore drill above.

Before any selective production reversal, prepare a reviewed compensating
command with explicit before/after images and operation receipts. Revert only
fields whose current value, provenance and readings still match the operation's
after-image. A later edit is a conflict to reconcile. Never delete facts based
on `created_at`, decrement `spec_revision`, restore an old `updated_at` over
later activity, replace complete product rows, or restore old idempotency
receipts. Restore to a synthetic local tenant and test the actual compensating
command before requesting production restoration. The backup tool intentionally
does not implement a production apply command.

### Format 2: component profiles (2026-09-14)

Once the member-profile framework is published, a product may own component
observations stored under `member:<profile id>` in `spec_facts`. Format 1
already captured those rows but had no owner for them, so the same tool now
produces **format 2**: the identical snapshot plus `product_spec_member_profiles`
(confirmed identity, bound row, template, reference, `archived_at`, with the
generated `scope` and `active_template_guard` columns) and
`product_spec_member_profile_events` (append-only history with actor and row
images), read in the same MVCC statement as the facts they own.

- `create` produces format 2 and fails closed before the framework exists, since
  the export references the new relations. The copy taken before this rollout,
  `~/Vinabike Backups/Product Specs Legacy/20260914T213727Z-pre-fill`, is
  format 1 and must stay untouched, key included.
- `verify`, `view` and `export-local` read both formats with one tool. A
  format 1 copy that carried member facts is rejected instead of being read
  as root facts. Format 2 verification also checks that every profile owns its
  scope, that each member fact has an owner of the same product and tenant,
  that archived state and identity shape are consistent, that no row has two
  active profiles, and that events point at their profile. The manifest's
  `format_version` must match the snapshot.
- The viewer never flattens member facts onto the product: each piece appears
  under `piezas` with its identity, sources, archive state, observations with
  their readings, and history. Readings are shown by quote, model, time and
  digest; the product text they were read from is not repeated.
- `spec_member_graph_revisions` is internal concurrency coordination and is
  not captured; a recovery does not need to restore it.

The reversal discipline above applies unchanged to profiles: identity and
archived evidence are immutable on the server, history is append-only, and a
compensating command must archive or re-create profiles explicitly rather than
rewrite them. Nothing in the bundle is a production applier.
