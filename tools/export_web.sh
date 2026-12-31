#!/usr/bin/env bash
# Headless Web export for "London on Explore" (Godot 4.8, nothreads template).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-$ROOT/tools/godot/Godot_v4.8-stable_linux.x86_64}"
OUT="$ROOT/build/web/index.html"
[ -x "$GODOT" ] || { echo "Godot binary not found at $GODOT"; exit 1; }
mkdir -p "$(dirname "$OUT")"
"$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$ROOT" --export-release "Web" "$OUT"
echo "web build -> $OUT"
