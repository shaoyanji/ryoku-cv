#!/usr/bin/env bash
# Every PDF published under `assets/files/` must be the target of a `download`
# anchor that resolves on disk, and no internal link may start with `/` —
# this repo is served from a project subpath (`/<repo>/`), where a site-root
# path is a 404 even though it is right for the apex site.
#
# Usage: ./check-links.sh [dir] [files]     EXIT: 0 pass · 1 problem · 2 cannot tell.
set -uo pipefail
site=${1:-.}
files=${2:-assets/files}
[ -d "$site" ] || { echo "check-links: no directory $site" >&2; exit 2; }
[ -d "$site/$files" ] || { echo "check-links: no $site/$files — run from the repo root" >&2; exit 2; }

exec python3 - "$site" "$files" <<'PY'
import os, posixpath, re, sys

site, files = sys.argv[1:3]
HTML = re.compile(r"\.html?$", re.I)
ANCHOR = re.compile(r"<a\b[^>]*>", re.I)
HREF = re.compile(r'\bhref\s*=\s*"([^"]*)"', re.I)
HAS_DOWNLOAD = re.compile(r"(?<![-_\w])download(?![\w-])", re.I)
SKIP = ("#", "mailto:", "tel:", "javascript:", "http://", "https://", "//")

published = sorted(f for f in os.listdir(os.path.join(site, files)) if f.lower().endswith(".pdf"))
anchors, root_abs = [], []
for base, _, names in os.walk(site):
    if os.sep + ".git" in base:
        continue
    for name in sorted(names):
        if not HTML.search(name):
            continue
        page = os.path.join(base, name)
        rel = os.path.relpath(page, site)
        here = "/" + posixpath.dirname(rel.replace(os.sep, "/"))
        with open(page, encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        for tag in ANCHOR.findall(text):
            m = HREF.search(tag)
            if m is None:
                continue
            href = m.group(1)
            if href.startswith(SKIP) or not href:
                continue
            bare = href.split("#")[0].split("?")[0]
            if not bare:
                continue
            if bare.startswith("/"):
                root_abs.append((rel, bare))
            target = bare if bare.startswith("/") else posixpath.join(here, bare)
            anchors.append((rel, posixpath.normpath(target), bare,
                            HAS_DOWNLOAD.search(tag) is not None))

problems = [f"{p} links site-root {h} — 404 under /<repo>/" for p, h in root_abs]
if not published:
    problems.append(f"no PDFs in {files}")
for name in published:
    mine = [a for a in anchors if posixpath.basename(a[1]) == name]
    if not mine:
        problems.append(f"no page links {name}")
        continue
    if not any(a[3] for a in mine):
        problems.append(f"{name} is linked without download (the click would navigate)")
    dead = sorted({a[2] for a in mine if not os.path.isfile(os.path.join(site, a[1].lstrip("/")))})
    if dead:
        problems.append(f"{name} is linked as {dead[0]} but that resolves nowhere")

if problems:
    for line in problems:
        print(f"FAIL {line}")
    print(f"check-links: {len(problems)} problem(s)")
    sys.exit(1)
print(f"check-links: {len(published)} CV(s) linked as downloads and resolving ({', '.join(published)}); "
      f"{len(anchors)} internal link(s) checked, none site-root")
PY
