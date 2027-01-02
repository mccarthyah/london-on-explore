#!/usr/bin/env bash
# Publish the exported web build to the GitHub Pages source folder.
#
# Pages is deployed by .github/workflows/pages.yml from docs/, so the folder
# name is not negotiable: GitHub's Pages action serves exactly what is there.
# Everything in docs/ is generated; never hand-edit it.
#
# After copying, tools/inject_pages.py stamps the payload: build.txt, sw.js and a
# rewritten index.html. That post-processing lives here rather than in the engine
# export because iPhone Safari and the Pages CDN (max-age=600) both hold onto
# index.wasm/index.pck hard, Godot builds those filenames from the project name
# with no version hook, and an iOS Home Screen app will not revalidate its launch
# URL at all without a service worker.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

SITE=docs
# .gdignore BEFORE the export: docs/ holds the previous build's PNGs, and without
# this Godot's importer packs them into the game (the .pck crept 469 KB -> 485 KB
# exactly this way).
mkdir -p "$SITE"
: > "$SITE/.gdignore"
bash tools/export_web.sh

rm -rf "$SITE"
mkdir -p "$SITE"
: > "$SITE/.gdignore"
cp build/web/index.html build/web/index.js build/web/index.wasm build/web/index.pck "$SITE/"
cp build/web/index.png build/web/index.icon.png build/web/index.apple-touch-icon.png "$SITE/" 2>/dev/null || true
cp build/web/index.audio.worklet.js build/web/index.audio.position.worklet.js "$SITE/" 2>/dev/null || true
: > "$SITE/.nojekyll"          # skip Jekyll: the wasm/pck must pass through byte-exact

# The id must describe the BYTES being shipped, not the commit that is about to
# be made: HEAD is still the previous commit while this script runs, and what an
# iPhone needs to answer is "did I really get the new pack?".
GIT_ID="$(git rev-parse --short HEAD 2>/dev/null || echo dev)"
DIRTY=""
git diff --quiet -- scripts shaders 2>/dev/null || DIRTY="d"
PKG_ID="$(sha256sum "$SITE/index.pck" | cut -c1-6)"
WASM_ID="$(sha256sum "$SITE/index.wasm" | cut -c1-4)"
# only URL-safe characters: a "+" inside a query string decodes as a space
BUILD_ID="${GIT_ID}${DIRTY}-${PKG_ID}w${WASM_ID}"
python3 tools/inject_pages.py "$SITE" "$BUILD_ID"

echo "pages payload -> $SITE ($(du -sh "$SITE" | cut -f1)) build $BUILD_ID"
