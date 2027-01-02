#!/usr/bin/env bash
# Publish the exported web build to the GitHub Pages source folder.
#
# Pages is deployed by .github/workflows/pages.yml from docs/, so the folder
# name is not negotiable: GitHub's Pages action serves exactly what is there.
# Everything in docs/ is generated; never hand-edit it.
#
# After copying, index.html is post-processed to inject cache-busting. That is
# done here rather than in the engine export because iPhone Safari and the
# GitHub Pages CDN (max-age=600) both hold onto index.wasm/index.pck hard, and
# Godot's loader builds those filenames from the project name with no way to
# append a version query.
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
python3 - "$SITE/index.html" "$BUILD_ID" <<'PY'
import sys

path, build = sys.argv[1], sys.argv[2]
html = open(path, encoding="utf-8").read()

inject = """<meta http-equiv="Cache-Control" content="no-cache, must-revalidate">
<meta http-equiv="Expires" content="0">
<script>
window.BUILD_ID = "%(build)s";
(function () {
  // Godot names its engine files after the project (index.js/.wasm/.pck) and
  // loads them via fetch/XHR/audioWorklet, so patch all three to carry the
  // build id. A changed ?v= makes Safari and the Pages CDN treat it as a new
  // resource instead of serving a stale 32 MB wasm.
  var q = "?v=" + window.BUILD_ID;
  function bust(u) {
    u = String(u);
    var p = u.split("?")[0].split("#")[0];
    return /\\.(js|wasm|pck)$/.test(p) ? p + q : u;
  }
  var of = window.fetch;
  if (of) {
    window.fetch = function (a, b) {
      return (typeof a === "string") ? of.call(this, bust(a), b) : of.call(this, a, b);
    };
  }
  var oo = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function () {
    var a = [].slice.call(arguments);
    if (typeof a[1] === "string") a[1] = bust(a[1]);
    return oo.apply(this, a);
  };
  if (window.AudioWorklet && window.AudioWorklet.prototype.addModule) {
    var am = window.AudioWorklet.prototype.addModule;
    window.AudioWorklet.prototype.addModule = function (u, o) {
      return am.call(this, bust(u), o);
    };
  }
})();
</script>""" % {"build": build}

if "window.BUILD_ID" in html:
    sys.exit("index.html already carries a BUILD_ID injection")
assert "</head>" in html, "unexpected Godot shell: no </head>"
# Rewriting a loaded <script>'s src attribute re-executes it, so the loader tag is
# versioned here at publish time instead of from page JavaScript.
html = html.replace('<script src="index.js"></script>', '<script src="index.js?v=%s"></script>' % build, 1)
html = html.replace("<title>London on Explore</title>", "<title>London on Explore \u00b7 %s</title>" % build, 1)
html = html.replace("</head>", inject + "\n\t</head>", 1)
open(path, "w", encoding="utf-8").write(html)
print("injected cache-bust build %s into %s" % (build, path))
PY

echo "pages payload -> $SITE ($(du -sh "$SITE" | cut -f1)) build $BUILD_ID"
