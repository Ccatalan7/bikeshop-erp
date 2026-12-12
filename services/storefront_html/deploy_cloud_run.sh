#!/bin/bash
# Deploys the HTML storefront to Cloud Run in southamerica-east1, the region
# of the Supabase database (sa-east-1), so each page's reads stay in São Paulo.
#
# Runs in two places: the store's GitHub workflow, on every push, in the job
# that uploads the store and before it (`firebase-hosting-store.yml`,
# `build_and_deploy`; 2026-12-12: the store no longer waits for the owner's
# Mac or a cloud session), and by hand, with the Google Cloud CLI signed in
# as an owner of the Firebase project or through
# `.github/workflows/storefront-html-server.yml`. The image is built by Cloud
# Build from a staged context: this service plus the shared core, nothing
# else from the repository.
#
#   bash services/storefront_html/deploy_cloud_run.sh            # only if the source changed
#   bash services/storefront_html/deploy_cloud_run.sh --force    # publish the same source again
#
# The publishable key is public by design (it ships in every page of the
# Flutter store); it is set as a plain environment variable. It comes from
# SUPABASE_PUBLISHABLE_KEY, the Mac's Keychain or, failing both, the live
# service, so a key rotated on the Mac travels with its next deploy.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT="${GCP_PROJECT:-project-vinabike}"
REGION="southamerica-east1"
SERVICE="storefront-html"
FORCE=false
case "${1:-}" in
  "") ;;
  --force) FORCE=true ;;
  *) echo "Uso: deploy_cloud_run.sh [--force]" >&2; exit 64 ;;
esac

if ! command -v gcloud >/dev/null 2>&1; then
  echo "Falta la CLI de Google Cloud (gcloud)." >&2
  exit 2
fi

# The store publication checks that Cloud Run answers with the source of the
# commit it publishes; this stops on uncommitted changes in the service or
# the core.
SOURCE="$("$REPO/services/storefront_html/tool/source_id.sh")"
# Only an explicit «Cannot find service» means a first deploy; any other
# failure to read it stops here instead of guessing.
DESCRIBE_ERR="$(mktemp "${TMPDIR:-/tmp}/storefront-describe-XXXXXX")"
if ! LIVE="$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" --format=json 2>"$DESCRIBE_ERR")"; then
  if grep -q 'Cannot find service' "$DESCRIBE_ERR"; then
    LIVE=""
  else
    cat "$DESCRIBE_ERR" >&2
    rm -f "$DESCRIBE_ERR"
    echo "No se pudo leer el servicio $SERVICE en Cloud Run." >&2
    exit 1
  fi
fi
rm -f "$DESCRIBE_ERR"
live_value() {
  [[ -n "$LIVE" ]] || return 0
  node -e '
    const service = JSON.parse(require("fs").readFileSync(0, "utf8"));
    if (process.argv[1] === "url") { process.stdout.write(service.status?.url ?? ""); process.exit(0); }
    const env = service.spec?.template?.spec?.containers?.[0]?.env ?? [];
    process.stdout.write(env.find((entry) => entry.name === process.argv[1])?.value ?? "");
  ' "$1" <<<"$LIVE"
}
if [[ "$FORCE" != true && -n "$LIVE" && "$(live_value STOREFRONT_SOURCE)" == "$SOURCE" ]]; then
  echo "Cloud Run ya sirve esta fuente ($SOURCE): no se publica de nuevo (--force para hacerlo igual)."
  exit 0
fi
# The header's search box asks this service directly, not through Firebase
# Hosting's relay (~200 ms per suggestion, 2026-10-25). Its URL is stable;
# on a first deploy it is still unknown and the box asks its page's origin.
SEARCH_ORIGIN="$(live_value url)"
KEY="${SUPABASE_PUBLISHABLE_KEY:-}"
if [[ -z "$KEY" ]] && command -v security >/dev/null 2>&1; then
  KEY="$(security find-generic-password -w -s 'Vinabike ERP Supabase publishable key' -a supabase 2>/dev/null || true)"
fi
[[ -n "$KEY" ]] || KEY="$(live_value SUPABASE_PUBLISHABLE_KEY)"
[[ -n "$KEY" ]] || { echo "Falta la llave publicable de Supabase (SUPABASE_PUBLISHABLE_KEY)." >&2; exit 2; }
# Public access is granted once, when the service is created. A redeploy that
# omits the flag leaves it as it is, and the workflow's account cannot change
# IAM (Cloud Run Source Developer has no setIamPolicy).
ACCESS=()
[[ -n "$LIVE" ]] || ACCESS=(--allow-unauthenticated)

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/storefront-html-XXXXXX")"
cleanup() { rm -r "$STAGE"; }
trap cleanup EXIT

mkdir -p "$STAGE/packages" "$STAGE/services"
rsync -a --exclude .dart_tool --exclude build --exclude pubspec.lock \
  "$REPO/packages/vinabike_public_core" "$STAGE/packages/"
rsync -a --exclude .dart_tool --exclude build \
  "$REPO/services/storefront_html" "$STAGE/services/"
cp "$REPO/services/storefront_html/Dockerfile" "$STAGE/Dockerfile"

# min-instances 0: the owner's requirement is a free site (2026-10-04). An
# always-warm instance costs ~US$10–15 a month whether anyone visits or not;
# at zero, Cloud Run bills only while it answers, inside its monthly free
# allowance, at the price of a cold start for the first visit after a quiet
# spell. Change it only with the owner's explicit decision.
#
# max-instances 2: each instance sends the database its own four reads at
# once and builds its own crawler's page, so more instances are more work
# for a database that has no more room; when it slowed down on 2026-12-03,
# Cloud Run answered by starting more of them. Two serve 160 visits at once,
# far above the store's busiest hour.
gcloud run deploy "$SERVICE" \
  --project "$PROJECT" \
  --region "$REGION" \
  --source "$STAGE" \
  ${ACCESS[@]+"${ACCESS[@]}"} \
  --port 8080 \
  --cpu 1 \
  --memory 512Mi \
  --concurrency 80 \
  --min-instances 0 \
  --max-instances 2 \
  --cpu-boost \
  --set-env-vars "SUPABASE_PUBLISHABLE_KEY=$KEY,STOREFRONT_SOURCE=$SOURCE,STOREFRONT_SEARCH_ORIGIN=$SEARCH_ORIGIN" \
  --labels "app=vinabike,part=storefront-html" \
  --quiet

gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --format 'value(status.url)'
echo "Fuente publicada: $SOURCE"
