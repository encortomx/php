#!/usr/bin/env bash
# Proves scripts/release-notes.py writes a release only when something changed
# since the previous one, and that its notes name what changed: PHP, FrankenPHP,
# Debian packages and the repository's commits. Needs python3, no images.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
notes_tool="$here/../scripts/release-notes.py"
versions_tool="$here/../scripts/dpkg-versions.py"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

identity="https://github.com/encortomx/php/.github/workflows/line.yml@refs/heads/main"

# line DIR LINE PHP BUILD LIBSSL [FRANKENPHP]
line() {
  python3 - "$@" <<'EOF'
import json, sys
out, line, php, build, libssl = sys.argv[1:6]
frankenphp = sys.argv[6] if len(sys.argv) > 6 else "1.14.2"
image = "ghcr.io/encortomx/php"
manifest = {
    "line": line, "php": php, "frankenphp": frankenphp, "build": build,
    "runtime": {"tag": f"{image}:{php}-{build}", "moving": f"{image}:{line}", "digest": "sha256:" + "a" * 64},
    "builder": {"tag": f"{image}:{php}-builder-{build}", "moving": f"{image}:{line}-builder", "digest": "sha256:" + "b" * 64},
    "packages": {
        "runtime": {"base-files": "13.8+deb13u8", "libssl3t64": libssl},
        "builder": {"base-files": "13.8+deb13u8", "gcc-14": "14.2.0-19"},
    },
}
with open(f"{out}/{line}.json", "w") as f:
    json.dump(manifest, f)
EOF
}

# run NAME PREVIOUS COMMIT LOG: runs the tool into $work/NAME/out, echoes its exit code
run() {
  mkdir -p "$work/$1/out"
  python3 "$notes_tool" --lines "$work/$1/lines" --previous "$2" --commit "$3" --log "$4" \
    --identity "$identity" --out "$work/$1/out" > "$work/$1/stdout" 2>&1
  echo $?
}

has() { grep -qsF -- "$2" "$1"; }

# First release: no previous manifest.
mkdir -p "$work/first/lines"
line "$work/first/lines" 8.5 8.5.14 20261218.5 3.5.1-1
line "$work/first/lines" 8.4 8.4.29 20261218.5 3.5.1-1
: > "$work/empty.log"
if [ "$(run first none c0ffee1 "$work/empty.log")" = 0 ]; then pass "the first build is released"; else fail "the first build is not released: $(cat "$work/first/stdout")"; fi
notes="$work/first/out/notes.md"
[ "$(cat "$work/first/out/tag" 2>/dev/null)" = 20261218.5 ] && pass "the release tag is the build id" || fail "the release tag is not 20261218.5"
has "$notes" "ghcr.io/encortomx/php:8.5.14-20261218.5" && has "$notes" "ghcr.io/encortomx/php:8.4.29-builder-20261218.5" \
  && pass "the notes list every dated tag" || fail "the notes miss a dated tag"
has "$notes" "sha256:$(printf 'a%.0s' $(seq 64))" && pass "the notes carry the digests" || fail "the notes miss the digests"
has "$notes" "PHP 8.5.14" && has "$notes" "FrankenPHP 1.14.2" && pass "the notes name PHP and FrankenPHP" || fail "the notes miss PHP or FrankenPHP"
has "$notes" "--certificate-identity $identity" && pass "the notes show how to verify the signature" || fail "the notes miss the cosign command"
python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if m["commit"]=="c0ffee1" and set(m["lines"])=={"8.4","8.5"} else 1)' \
  "$work/first/out/manifest.json" 2>/dev/null && pass "the manifest records the commit and both lines" || fail "the manifest is wrong"
previous="$work/first/out/manifest.json"

# Nothing changed: same commit, versions and packages, new build id.
mkdir -p "$work/same/lines"
line "$work/same/lines" 8.5 8.5.14 20261219.6 3.5.1-1
line "$work/same/lines" 8.4 8.4.29 20261219.6 3.5.1-1
[ "$(run same "$previous" c0ffee1 "$work/empty.log")" = 10 ] && pass "a rebuild with no change is not released" || fail "a rebuild with no change exits $(run same "$previous" c0ffee1 "$work/empty.log")"
[ -e "$work/same/out/notes.md" ] && fail "an unchanged build still wrote notes" || pass "an unchanged build writes no notes"

# A Debian security update in the 8.5 runtime.
mkdir -p "$work/pkg/lines"
line "$work/pkg/lines" 8.5 8.5.14 20261220.7 3.5.1-2
line "$work/pkg/lines" 8.4 8.4.29 20261220.7 3.5.1-1
[ "$(run pkg "$previous" c0ffee1 "$work/empty.log")" = 0 ] && pass "a package update is released" || fail "a package update is not released"
has "$work/pkg/out/notes.md" "libssl3t64 3.5.1-1 → 3.5.1-2" && pass "the notes name the updated package and both versions" || fail "the notes miss the package update"
has "$work/pkg/out/notes.md" "Changes since 20261218.5" && pass "the notes say which release they compare with" || fail "the notes miss the previous release"

# PHP and FrankenPHP move.
mkdir -p "$work/php/lines"
line "$work/php/lines" 8.5 8.5.15 20261221.8 3.5.1-1 1.14.3
line "$work/php/lines" 8.4 8.4.29 20261221.8 3.5.1-1
[ "$(run php "$previous" c0ffee1 "$work/empty.log")" = 0 ] && pass "a PHP update is released" || fail "a PHP update is not released"
has "$work/php/out/notes.md" "PHP 8.5.14 → 8.5.15" && has "$work/php/out/notes.md" "FrankenPHP 1.14.2 → 1.14.3" \
  && pass "the notes name the PHP and FrankenPHP updates" || fail "the notes miss the PHP or FrankenPHP update"

# Only the repository changed.
mkdir -p "$work/code/lines"
line "$work/code/lines" 8.5 8.5.14 20261222.9 3.5.1-1
line "$work/code/lines" 8.4 8.4.29 20261222.9 3.5.1-1
printf 'd00d123 fix(runtime): keep tini as pid 1\n' > "$work/code.log"
[ "$(run code "$previous" d00d123 "$work/code.log")" = 0 ] && pass "a new commit is released" || fail "a new commit is not released"
has "$work/code/out/notes.md" "fix(runtime): keep tini as pid 1 (d00d123)" && pass "the notes list the new commits" || fail "the notes miss the commits"

# One line failed to publish.
mkdir -p "$work/half/lines"
line "$work/half/lines" 8.5 8.5.14 20261223.10 3.5.1-2
[ "$(run half "$previous" c0ffee1 "$work/empty.log")" = 0 ] && pass "a build where one line published is still released" || fail "a half build is not released"
has "$work/half/out/notes.md" "PHP 8.4 did not publish in this build" && pass "the notes say which line did not publish" || fail "the notes hide the missing line"
python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); sys.exit(0 if m["lines"]["8.4"]["build"]=="20261218.5" and m["lines"]["8.5"]["build"]=="20261223.10" else 1)' \
  "$work/half/out/manifest.json" 2>/dev/null && pass "the manifest keeps the last published 8.4 for the next comparison" || fail "the manifest drops the line that did not publish"

# The two lines published on either side of midnight UTC.
mkdir -p "$work/midnight/lines"
line "$work/midnight/lines" 8.5 8.5.14 20261225.12 3.5.1-2
line "$work/midnight/lines" 8.4 8.4.29 20261226.12 3.5.1-1
[ "$(run midnight "$previous" c0ffee1 "$work/empty.log")" = 0 ] && pass "lines published across midnight are one release" || fail "lines published across midnight are not released"
[ "$(cat "$work/midnight/out/tag" 2>/dev/null)" = 20261226.12 ] && pass "that release takes the later build id" || fail "that release does not take the later build id"

# Bad input fails closed.
mkdir -p "$work/none/lines"
[ "$(run none "$previous" c0ffee1 "$work/empty.log")" = 2 ] && pass "no published line is an error" || fail "no published line does not exit 2"
printf 'not json' > "$work/broken.json"
mkdir -p "$work/broken/lines"
line "$work/broken/lines" 8.5 8.5.14 20261224.11 3.5.1-1
[ "$(run broken "$work/broken.json" c0ffee1 "$work/empty.log")" = 2 ] && pass "an unreadable previous manifest is an error" || fail "an unreadable previous manifest does not exit 2"

# dpkg-versions.py turns dpkg status stanzas into the manifest's package map.
printf 'Package: base-files\nStatus: install ok installed\nVersion: 13.8+deb13u8\n\nPackage: libssl3t64\nArchitecture: amd64\nVersion: 3.5.1-1\n' \
  | python3 "$versions_tool" > "$work/versions.json" 2> "$work/versions.err"
python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))=={"base-files":"13.8+deb13u8","libssl3t64":"3.5.1-1"} else 1)' \
  "$work/versions.json" 2>/dev/null && pass "dpkg stanzas become a package map" || fail "dpkg stanzas do not become the expected package map"
if printf 'Package: half\n' | python3 "$versions_tool" > /dev/null 2>&1; then fail "a package without a version is accepted"; else pass "a package without a version is an error"; fi
if printf '' | python3 "$versions_tool" > /dev/null 2>&1; then fail "an empty package list is accepted"; else pass "an empty package list is an error"; fi

# release.sh against a fake gh: it answers the latest release from $FAKE_LATEST,
# serves $FAKE_MANIFEST as that release's manifest.json and records every call.
repo="$work/repo"
git init -q "$repo"
gitc() { git -C "$repo" -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false "$@"; }
gitc commit -q --allow-empty -m "chore: start"
first_commit="$(git -C "$repo" rev-parse HEAD)"
mkdir -p "$repo/scripts" "$work/bin"
cp "$here/../scripts/release.sh" "$notes_tool" "$repo/scripts/"
cat > "$work/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$FAKE_CALLS"
case "$1 $2" in
  "release list") echo "${FAKE_LATEST:-}" ;;
  "release download") shift 2; while [ $# -gt 0 ]; do [ "$1" = --dir ] && dir="$2"; shift; done
    mkdir -p "$dir" && cp "$FAKE_MANIFEST" "$dir/manifest.json" ;;
  "release create") cp "$(eval echo "\${$#}")" "$FAKE_CALLS.manifest" ;;
esac
GH
chmod +x "$work/bin/gh"
release() { # LATEST MANIFEST COMMIT: runs release.sh in the fake repo, echoes its exit code
  : > "$work/calls"
  (cd "$repo" && PATH="$work/bin:$PATH" FAKE_CALLS="$work/calls" FAKE_LATEST="$1" FAKE_MANIFEST="$2" \
    GITHUB_SHA="$3" scripts/release.sh "$work/first/lines" "$identity") > "$work/release.out" 2>&1
  echo $?
}
if [ "$(release "" none "$first_commit")" = 0 ] && grep -q "^gh release create 20261218.5 --target $first_commit --title 20261218.5 --notes-file " "$work/calls"; then
  pass "release.sh creates the first release on this commit"
else
  fail "release.sh did not create the first release: $(cat "$work/release.out")"
fi
cp "$work/calls.manifest" "$work/released.json"
if [ "$(release 20261218.5 "$work/released.json" "$first_commit")" = 0 ] && ! grep -q "release create" "$work/calls"; then
  pass "release.sh creates nothing when nothing changed"
else
  fail "release.sh released an unchanged build: $(cat "$work/release.out")"
fi
gitc commit -q --allow-empty -m "fix(runtime): keep tini as pid 1"
if [ "$(release 20261218.5 "$work/released.json" "$(git -C "$repo" rev-parse HEAD)")" = 0 ] \
  && grep -q "release create" "$work/calls" && grep -q '"commit"' "$work/calls.manifest"; then
  pass "release.sh releases a new commit"
else
  fail "release.sh did not release a new commit: $(cat "$work/release.out")"
fi

finish
