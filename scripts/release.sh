#!/usr/bin/env bash
# Publishes the GitHub Release for this build when something changed since the
# previous release; scripts/release-notes.py decides and writes the notes.
# Usage: release.sh LINES_DIR SIGNING_IDENTITY   (GH_TOKEN and GITHUB_SHA in the env)
set -euo pipefail
lines="${1:?}" identity="${2:?}"
commit="${GITHUB_SHA:?GITHUB_SHA is required}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

previous=none
: > "$work/log"
latest="$(gh release list --limit 1 --exclude-drafts --json tagName --jq '.[0].tagName // ""')"
if [ -n "$latest" ]; then
  gh release download "$latest" --pattern manifest.json --dir "$work/previous"
  previous="$work/previous/manifest.json"
  since="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["commit"])' "$previous")"
  git log --format='%h %s' "$since..$commit" > "$work/log"
fi

mkdir -p "$work/out"
rc=0
scripts/release-notes.py --lines "$lines" --previous "$previous" --commit "$commit" --log "$work/log" \
  --identity "$identity" --out "$work/out" || rc=$?
case "$rc" in
  0)
    tag="$(< "$work/out/tag")"
    gh release create "$tag" --target "$commit" --title "$tag" --notes-file "$work/out/notes.md" \
      "$work/out/manifest.json"
    ;;
  10) ;;
  *) exit "$rc" ;;
esac
