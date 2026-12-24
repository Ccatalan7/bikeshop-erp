#!/usr/bin/env bash
# Lo que le falló a alguien en la tienda: los 5xx de su servidor por ruta, y lo que el
# servidor anotó. Sólo lee. El 2026-12-24 la firma desde el WhatsApp fallaba y nadie lo
# supo hasta que el dueño la probó: el registro lo decía desde la primera vez.
#
#   scripts/dev/store_failures.sh [horas]    # 24 si no se dice
set -euo pipefail

hours="${1:-24}"
[[ "$hours" =~ ^[0-9]{1,3}$ ]] || { echo "uso: store_failures.sh [horas]" >&2; exit 2; }
service='resource.type="cloud_run_revision" AND resource.labels.service_name="storefront-html"'
read_log() {
  gcloud logging read "$service AND $1" --project project-vinabike \
    --freshness="${hours}h" --limit 2000 --format="$2"
}

echo "5xx de la tienda en ${hours} h, por ruta (sin lo que va después de «?»):"
read_log 'httpRequest.status>=500' \
  'csv[no-heading,separator=" "](httpRequest.status,httpRequest.requestMethod,httpRequest.requestUrl)' |
  sed -E 's/\?.*$//; s#https?://[^/]+##; s#/[0-9a-f-]{36}#/<id>#g; s#/[A-Za-z0-9_-]{40,}#/<código>#g' |
  sort | uniq -c | sort -rn | head -20
echo "Lo que anotó el servidor:"
read_log 'logName:"stderr"' 'value(textPayload)' |
  grep -E 'failed|→ [45]' | sed -E 's/[0-9a-f-]{36}/<id>/g' | sort | uniq -c | sort -rn | head -15 || true
