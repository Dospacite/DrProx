#!/usr/bin/env bash
# Packs the proxmark3 client's runtime data into a single zip asset.
#
# The client resolves dictionaries, scripts and lookup tables from
# ~/.proxmark3/, so the app extracts this zip into its private HOME on first
# run. One zip beats hundreds of individually declared Flutter assets.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/../native/src/proxmark3/client"
OUT="$HERE/../app/assets/pm3"
ZIP="$OUT/pm3-resources.zip"

[ -d "$SRC" ] || { echo "FAIL: client tree not found at $SRC" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

for dir in dictionaries resources luascripts lualibs cmdscripts; do
  [ -d "$SRC/$dir" ] || { echo "FAIL: missing $dir" >&2; exit 1; }
  cp -r "$SRC/$dir" "$STAGE/"
done

# 28 of the 29 MB of dictionaries are community wordlists that belong on the
# device only if the operator wants them. The defaults that commands reach for
# without being asked stay.
rm -rf "$STAGE/dictionaries/extras"

mkdir -p "$OUT"
rm -f "$ZIP"
(cd "$STAGE" && zip -qr9 "$ZIP" .)

[ -s "$ZIP" ] || { echo "FAIL: zip not produced" >&2; exit 1; }
COUNT=$(unzip -l "$ZIP" | tail -1 | awk '{print $2}')
echo "PASS: $(du -h "$ZIP" | cut -f1) across $COUNT files -> ${ZIP#"$HERE/../"}"
