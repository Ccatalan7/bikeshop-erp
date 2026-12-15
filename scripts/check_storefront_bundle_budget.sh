#!/bin/bash
set -euo pipefail

BUILD_DIR="${1:-build/web_store}"
BUNDLE="$BUILD_DIR/main.dart.js"
# These are regression canaries, not a requirement that every legitimate
# feature fit inside an old snapshot forever. The defaults intentionally keep
# roughly 8-14% runway over the current storefront while still catching
# accidental ERP imports and package-scale jumps.
#
# 2026-09-15 re-base. The July 2026 ceilings (raw 6 000 000, gzip 1 700 000)
# were set over a 5 467 276 / 1 541 073 bundle with 31 deferred chunks. The
# first build of `main` after the cutover (dc1e609) measured 6 687 239 /
# 1 775 132 with 23 chunks, identically on the Mac and on the CI runner: the
# storefront shell now imports the website editor host
# (persistent_editor_shell, contextual dock, block sheet, command scope, draft
# recovery) and the customer chat (messaging service, chat provider,
# attachments) eagerly, so eight chunks that used to load on demand merged
# into main.dart.js. Nobody saw it grow because the store workflow never
# reached this step between 2026-08-10 and 2026-09-15 (see
# docs/runbooks/MAIN_BRANCH_CUTOVER.md §0.3, paso 5). Putting the editor host
# and the chat behind the existing `deferred as` seams is backlog (§17.1);
# until then the ceilings keep ~9% runway over dc1e609.
#
# 2026-10-14, not a re-base: the store had failed this step on every push for
# 20 hours (21 builds; the site stayed on 13 October). Three imports, none
# a feature the visitor uses: `timezone/data/latest.dart` (the whole world's
# zone table, ~0.8 MB) loaded by five callers to read America/Santiago; the
# Dart HTML widget (~0.6 MB) for the shipment email preview; and the phone's
# messages screen, the whole chat (~0.5 MB), imported by the web orders page.
# The fixes: one Santiago-only `shopLocation()` in the public core, the
# browser's own frame for the preview on the web, and a deferred import. A
# chunk over its ceiling is read per source file (`--source-maps` and
# `scripts/dev/web_bundle_attribution.py`) before any ceiling moves.
#
# Measured on the Mac with the three fixes (2026-10-14): main 6 256 248 /
# 1 774 297 gzip (134 KB gzip less for every visitor), 46 chunks, deferred
# total 3 674 523, largest 1 283 514. The total alone stays over 3 600 000:
# a month of editor features (orders sheet, shipping label PDF, shipping
# zones, presence) plus the split itself (~105 KB of part overhead when the
# chat left the editor chunk). Re-based with the ~9% runway of 2026-09-15:
# 4 000 000. The CI runner then measured the same commit (8a24a4f5) at
# 1 776 317 gzip, deferred total 3 574 133 and largest 1 283 940: the Mac and
# the runner no longer split the parts identically, so a number taken on the
# Mac is a bound, and the runner's log is the measurement.
#
# 2026-12-15, lowered: 1.0.114 was not published to the store, with one part
# at 1 631 177. It was the third time with the same cause (10 and 14 October):
# the ERP frame (`MainLayout`: menu, trays, chat) came in with the pages the
# site editor opens, and the chat again with the orders page. Both are out
# through `ErpFrame`, and `test/unit/storefront_without_erp_frame_test.dart`
# fails if any of them is imported again. Measured on the Mac: main 6 213 112 /
# 1 785 574 gzip, 32 parts, deferred total 2 984 540, largest 1 459 785.
MAX_RAW_BYTES="${STOREFRONT_MAX_RAW_BYTES:-6900000}"
MAX_GZIP_BYTES="${STOREFRONT_MAX_GZIP_BYTES:-1950000}"
MAX_DEFERRED_TOTAL_BYTES="${STOREFRONT_MAX_DEFERRED_TOTAL_BYTES:-3500000}"
MAX_DEFERRED_CHUNK_BYTES="${STOREFRONT_MAX_DEFERRED_CHUNK_BYTES:-1600000}"

for budget in \
    "$MAX_RAW_BYTES" \
    "$MAX_GZIP_BYTES" \
    "$MAX_DEFERRED_TOTAL_BYTES" \
    "$MAX_DEFERRED_CHUNK_BYTES"; do
    if [[ ! "$budget" =~ ^[1-9][0-9]*$ ]]; then
        echo "Storefront bundle budgets must be positive integers." >&2
        exit 64
    fi
done

if [ ! -f "$BUNDLE" ]; then
    echo "Storefront bundle not found: $BUNDLE" >&2
    exit 66
fi

RAW_BYTES=$(wc -c < "$BUNDLE" | tr -d '[:space:]')
GZIP_BYTES=$(gzip -9 -c "$BUNDLE" | wc -c | tr -d '[:space:]')
PART_COUNT=0
PART_TOTAL_BYTES=0
PART_MAX_BYTES=0
# Only the parts this bundle loads. Flutter copies to the output the parts of
# the earlier builds of the same checkout too: on 2026-12-15 the Mac counted 59
# parts and 4 188 697 bytes where the bundle used 32 and 2 984 540.
while IFS= read -r part_name; do
    part="$BUILD_DIR/$part_name"
    if [ ! -f "$part" ]; then
        echo "The storefront bundle loads a part that is not in the build: $part_name" >&2
        exit 66
    fi
    part_bytes=$(wc -c < "$part" | tr -d '[:space:]')
    PART_COUNT=$((PART_COUNT + 1))
    PART_TOTAL_BYTES=$((PART_TOTAL_BYTES + part_bytes))
    if [ "$part_bytes" -gt "$PART_MAX_BYTES" ]; then
        PART_MAX_BYTES="$part_bytes"
    fi
done < <(grep -oE 'main\.dart\.js_[0-9]+\.part\.js' "$BUNDLE" | sort -u)

echo "Storefront bundle budget:"
echo "  main.dart.js raw:  $RAW_BYTES / $MAX_RAW_BYTES bytes"
echo "  main.dart.js gzip: $GZIP_BYTES / $MAX_GZIP_BYTES bytes"
echo "  deferred chunks:   $PART_COUNT"
echo "  deferred raw total: $PART_TOTAL_BYTES / $MAX_DEFERRED_TOTAL_BYTES bytes"
echo "  largest deferred:   $PART_MAX_BYTES / $MAX_DEFERRED_CHUNK_BYTES bytes"

if [ "$RAW_BYTES" -gt "$MAX_RAW_BYTES" ]; then
    echo "Storefront raw bundle exceeds its budget." >&2
    exit 1
fi

if [ "$GZIP_BYTES" -gt "$MAX_GZIP_BYTES" ]; then
    echo "Storefront gzip bundle exceeds its budget." >&2
    exit 1
fi

if [ "$PART_TOTAL_BYTES" -gt "$MAX_DEFERRED_TOTAL_BYTES" ]; then
    echo "Storefront deferred bundle total exceeds its budget." >&2
    exit 1
fi

if [ "$PART_MAX_BYTES" -gt "$MAX_DEFERRED_CHUNK_BYTES" ]; then
    echo "A storefront deferred chunk exceeds its budget." >&2
    exit 1
fi
