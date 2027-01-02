#!/usr/bin/env python3
"""Regenerate docs/preview-city.png from the current model.

The committed render is the only way to see the whole map layout without running the web
build, so it is kept in the Pages payload and refreshed with the geography: python3
tools/dump_and_render.py after any change to scripts/city_data.gd.
"""
import shutil, subprocess, sys
subprocess.run([sys.executable, "tools/render_preview.py"], check=True)
shutil.copyfile("build/preview-city.png", "docs/preview-city.png")
print("docs/preview-city.png refreshed")
