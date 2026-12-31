#!/usr/bin/env bash
# Publish the exported web build to the GitHub Pages source folder.
#
# Pages is configured as "Deploy from a branch" -> <this branch> -> /docs,
# so the folder name is not negotiable: GitHub only offers "/" or "/docs".
# Everything in docs/ is generated; never hand-edit it.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

bash tools/export_web.sh

SITE=docs
rm -rf "$SITE"
mkdir -p "$SITE"
cp build/web/index.html build/web/index.js build/web/index.wasm build/web/index.pck "$SITE/"
cp build/web/index.png build/web/index.icon.png build/web/index.apple-touch-icon.png "$SITE/" 2>/dev/null || true
cp build/web/index.audio.worklet.js build/web/index.audio.position.worklet.js "$SITE/" 2>/dev/null || true
: > "$SITE/.nojekyll"          # skip Jekyll: the wasm/pck must pass through byte-exact

echo "pages payload -> $SITE ($(du -sh "$SITE" | cut -f1))"
