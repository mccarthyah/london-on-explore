#!/usr/bin/env bash
# Serve the exported web build. Godot's nothreads web export needs plain
# http:// (never file://) and no special COOP/COEP headers.
cd "$(dirname "$0")/.." || exit 1
PORT="${1:-8060}"
exec python3 -m http.server "$PORT" --bind 0.0.0.0 --directory build/web
