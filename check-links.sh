#!/usr/bin/env bash
# Every PDF published under `assets/files/` must be the target of a `download`
# anchor that resolves on disk, and no internal link may start with `/` —
# this repo is served from a project subpath (`/<repo>/`), where a site-root
# path is a 404 even though it is right for the apex site.
#
# `--live` adds the half the checkout cannot see: every internal link is fetched
# from the deployed Pages site and must answer 200 with bytes identical to the
# file here (sha256). A stale Pages deploy serves the old PDF at 200, so status
# alone would pass it.
#
# Usage: ./check-links.sh [--live [--base URL]] [dir] [files]
#   --live      also fetch each link from Pages (needs network)
#   --base URL  site root to fetch against (default: Pages URL of `origin`)
#   dir         checkout to inspect (default `.`)
#   files       published PDFs, relative to dir (default `assets/files`)
#
# EXIT: 0 pass · 1 problem · 2 cannot tell.
set -uo pipefail

live=0
base=${PAGES_BASE:-}
positional=()
while [ $# -gt 0 ]; do
  case $1 in
    --live) live=1 ;;
    --base)
      [ $# -ge 2 ] || { echo "check-links: --base needs a URL" >&2; exit 2; }
      base=$2
      shift
      ;;
    --base=*) base=${1#--base=} ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --) shift; positional+=("$@"); break ;;
    -*) echo "check-links: unknown flag $1" >&2; exit 2 ;;
    *) positional+=("$1") ;;
  esac
  shift
done

site=${positional[0]:-.}
files=${positional[1]:-assets/files}
[ -d "$site" ] || { echo "check-links: no directory $site" >&2; exit 2; }
[ -d "$site/$files" ] || { echo "check-links: no $site/$files — run from the repo root" >&2; exit 2; }

exec python3 - "$site" "$files" "$live" "$base" <<'PY'
import hashlib, os, posixpath, re, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

site, files, live, base = sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[4]
HTML = re.compile(r"\.html?$", re.I)
ANCHOR = re.compile(r"<a\b[^>]*>", re.I)
HREF = re.compile(r'\bhref\s*=\s*"([^"]*)"', re.I)
HAS_DOWNLOAD = re.compile(r"(?<![-_\w])download(?![\w-])", re.I)
SKIP = ("#", "mailto:", "tel:", "javascript:", "http://", "https://", "//")
# Build output is a copy of the page: walking it would check `_site/assets/...`,
# which is exactly what the deploy job stages before it runs this.
PRUNE = {".git", "_site"}


def pages_base_from_origin():
    """`git@github.com:owner/repo.git` or any remote URL -> the Pages root."""
    try:
        url = subprocess.run(["git", "-C", site, "remote", "get-url", "origin"],
                             capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return None
    match = re.search(r"[:/]([^/:]+)/([^/]+?)(?:\.git)?/?$", url)
    if not match:
        return None
    owner, repo = match.groups()
    return f"https://{owner}.github.io/{repo}/"


def digest(path):
    sha = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            sha.update(chunk)
    return sha.hexdigest()


published = sorted(f for f in os.listdir(os.path.join(site, files)) if f.lower().endswith(".pdf"))
anchors, root_abs = [], []
for dirpath, dirs, names in os.walk(site):
    dirs[:] = sorted(d for d in dirs if d not in PRUNE)
    for name in sorted(names):
        if not HTML.search(name):
            continue
        page = os.path.join(dirpath, name)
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

fetched = []
if live and not problems:
    base = base or pages_base_from_origin()
    if not base:
        print("check-links: --live needs --base URL or a git origin naming owner/repo", file=sys.stderr)
        sys.exit(2)
    base = base if base.endswith("/") else base + "/"
    shown = base.rstrip("/")
    targets = sorted({a[1] for a in anchors})
    stamp = int(time.time())
    for target in targets:
        url = base + target.lstrip("/") + f"?v={stamp}"
        req = urllib.request.Request(url, headers={"User-Agent": "check-links/--live",
                                                   "Cache-Control": "no-cache"})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                status, body = resp.status, resp.read()
        except urllib.error.HTTPError as err:
            problems.append(f"{target} -> HTTP {err.code} at {url}")
            continue
        except (urllib.error.URLError, OSError) as err:
            print(f"check-links: cannot reach {url}: {err}", file=sys.stderr)
            sys.exit(2)
        if status != 200:
            problems.append(f"{target} -> HTTP {status} at {url}")
            continue
        local = os.path.join(site, target.lstrip("/"))
        if not os.path.isfile(local):
            problems.append(f"{target} is served but missing from the checkout")
            continue
        live_sha, local_sha = hashlib.sha256(body).hexdigest(), digest(local)
        if live_sha != local_sha:
            problems.append(f"{target} sha256 {live_sha[:12]} on Pages != {local_sha[:12]} here "
                            f"({len(body)} B live, {os.path.getsize(local)} B here) — the deploy is stale")
            continue
        fetched.append((target, status, len(body)))

if problems:
    for line in problems:
        print(f"FAIL {line}")
    print(f"check-links: {len(problems)} problem(s)")
    sys.exit(1)

print(f"check-links: {len(published)} CV(s) linked as downloads and resolving ({', '.join(published)}); "
      f"{len(anchors)} internal link(s) checked, none site-root")
if live:
    print(f"check-links --live: {len(fetched)} link(s) 200 and byte-identical on {shown}")
PY
