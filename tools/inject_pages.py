#!/usr/bin/env python3
"""Stamp the exported Godot web build so deploys are verifiable and self-updating.

    python3 tools/inject_pages.py docs <build_id>

Writes docs/build.txt and docs/sw.js from the templates in tools/, and rewrites
docs/index.html to carry the build id, bypass the caches that keep an iPhone on an
old build, and show an on-screen build badge.

Kept in a real file rather than a shell heredoc: the injected JavaScript contains
enough nested quotes that heredoc delimiters eventually collide with it.
"""
import sys

TEMPLATE_HEAD = "tools/head.inject.html"
TEMPLATE_SW = "tools/sw.template.js"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    site, build = sys.argv[1], sys.argv[2]
    if not build.replace("-", "").replace(".", "").replace("_", "").isalnum():
        sys.exit("build id %r must be URL-safe" % build)

    # 1. probe file: lets "which bytes are served?" be answered with one URL
    with open("%s/build.txt" % site, "w") as fh:
        fh.write(build + "\n")

    # 2. worker
    with open(TEMPLATE_SW) as fh:
        sw = fh.read()
    if "__BUILD__" not in sw:
        sys.exit("%s has no __BUILD__ placeholder" % TEMPLATE_SW)
    with open("%s/sw.js" % site, "w") as fh:
        fh.write(sw.replace("__BUILD__", build))

    # 3. index.html
    path = "%s/index.html" % site
    with open(path, encoding="utf-8") as fh:
        html = fh.read()
    if "window.BUILD_ID" in html:
        sys.exit("%s is already stamped - refusing to inject twice" % path)
    if "</head>" not in html:
        sys.exit("unexpected Godot shell in %s: no </head>" % path)

    with open(TEMPLATE_HEAD, encoding="utf-8") as fh:
        inject = fh.read()
    if "__BUILD__" not in inject:
        sys.exit("%s has no __BUILD__ placeholder" % TEMPLATE_HEAD)
    inject = (
        '<meta http-equiv="Cache-Control" content="no-cache, must-revalidate">\n'
        '<meta http-equiv="Expires" content="0">\n'
        + inject.replace("__BUILD__", build)
    )

    # Rewriting a loaded <script>'s src re-executes it, so the loader tag is
    # versioned here at publish time instead of from page JavaScript.
    html = html.replace(
        '<script src="index.js"></script>',
        '<script src="index.js?v=%s"></script>' % build,
        1,
    )
    html = html.replace(
        "<title>London on Explore</title>",
        "<title>London on Explore \u00b7 %s</title>" % build,
        1,
    )
    html = html.replace("</head>", inject + "\t</head>", 1)

    with open(path, "w", encoding="utf-8") as fh:
        fh.write(html)
    print("stamped %s with build %s (build.txt, sw.js, badge, worker)" % (path, build))


if __name__ == "__main__":
    main()
