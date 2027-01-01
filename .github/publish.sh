#!/bin/bash
# publish.sh <folder>: makes a release from a folder with
#   release.env   TAG=, TITLE=
#   notes.md      the text of the release. The launcher shows it up to a line with ---
#   SHA256SUMS    of the finished files
#   the files, or x.part00, x.part01 ... (GitHub takes no file over 100 MB in an ordinary branch)
# The launcher needs manifest.json, and every part in the release that the manifest names for it.
set -euo pipefail
cd "$1"
get() { sed -n "s/^$1=//p" release.env; }
TAG=$(get TAG); TITLE=$(get TITLE)
[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[a-z0-9.]+)?$ && -n "$TITLE" ]] || { echo "release.env is not right"; exit 1; }
for first in *.part00; do
  [ -e "$first" ] || continue
  cat "${first%00}"* > "${first%.part00}"; rm "${first%00}"[0-9][0-9]
done
sha256sum --check --strict SHA256SUMS
mapfile -t FILES < <(awk '{print $2}' SHA256SUMS)
python3 - "$TAG" "$GITHUB_REPOSITORY" <<'P'
import json, os, sys, urllib.request
tag, repo = sys.argv[1:]; m = json.load(open("manifest.json"))["m"]; assert m["tag"] == tag, "manifest.json is for another version"
for k, p in m["parts"].items():
    if p["at"] == tag: assert os.path.getsize(k + ".pck") == p["size"], k
    else: assert int(urllib.request.urlopen(urllib.request.Request(f"https://github.com/{repo}/releases/download/{p['at']}/{k}.pck", method="HEAD")).headers["Content-Length"]) == p["size"], k
print("every part is there")
P
if [ "$(gh release view "$TAG" --json isDraft --jq .isDraft 2>/dev/null || true)" = true ]; then gh release delete "$TAG" --yes; fi   # left over from a run that broke off
gh release create "$TAG" "${FILES[@]}" --title "$TITLE" --notes-file notes.md --draft
gh release view "$TAG" --json assets --jq '.assets[] | "\(.size) \(.name)"' | sort > /tmp/there; for f in "${FILES[@]}"; do echo "$(stat -c %s "$f") $f"; done | sort > /tmp/here
diff /tmp/here /tmp/there || { echo "Not everything arrived whole, the release stays a draft"; exit 1; }
gh release edit "$TAG" --draft=false --latest
gh api -X DELETE "repos/$GH_REPO/git/refs/heads/builds"
echo "Published: $TITLE"
