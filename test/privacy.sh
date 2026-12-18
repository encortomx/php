#!/usr/bin/env bash
# Fails when a private name appears anywhere in the git history (content, paths,
# commit metadata) or in an image's config and labels.
# It reports where, never what: neither the matched text nor the names list is printed.
# Exit codes: 0 clean, 1 leak found, 2 the guard could not run.
set -uo pipefail

usage() { echo "usage: privacy.sh --names FILE [--image REF]" >&2; exit 2; }

names_file=""
image=""
while [ $# -gt 0 ]; do
  case "$1" in
    --names) [ $# -ge 2 ] || usage; names_file="$2"; shift 2 ;;
    --image) [ $# -ge 2 ] || usage; image="$2"; shift 2 ;;
    *) usage ;;
  esac
done

if [ -z "$names_file" ] || [ ! -f "$names_file" ] || [ ! -r "$names_file" ]; then
  echo "privacy guard: names file is missing or unreadable" >&2
  exit 2
fi

patterns="$(mktemp)"
trap 'rm -f "$patterns"' EXIT
grep -vE '^[[:space:]]*(#|$)' "$names_file" > "$patterns" || true
if [ ! -s "$patterns" ]; then
  echo "privacy guard: names file has no names" >&2
  exit 2
fi

leaks=0
report() { leaks=$((leaks + 1)); echo "leak: $1"; }
matches() { grep -qiF -f "$patterns"; }

if git rev-parse --verify -q HEAD >/dev/null 2>&1; then
  while read -r commit; do
    short="$(git rev-parse --short "$commit")"
    if git show -s --format='%an%n%ae%n%cn%n%ce%n%B' "$commit" | matches; then
      report "commit $short: author, committer or message"
    fi
    while IFS= read -r path; do
      [ -n "$path" ] || continue
      if printf '%s\n' "$path" | matches; then
        report "commit $short: a file path (not shown)"
      elif git show --format= "$commit" -- "$path" | matches; then
        report "commit $short: $path"
      fi
    done < <(git show --format= --name-only "$commit")
  done < <(git rev-list --all)
fi

if [ -n "$image" ]; then
  if ! config="$(docker image inspect "$image" --format '{{json .Config}}' 2>/dev/null)"; then
    echo "privacy guard: cannot inspect image" >&2
    exit 2
  fi
  if printf '%s\n' "$config" | matches; then
    report "image config or labels"
  fi
fi

if [ "$leaks" -gt 0 ]; then
  echo "privacy guard: $leaks leak(s) found" >&2
  exit 1
fi
echo "privacy guard: clean"
