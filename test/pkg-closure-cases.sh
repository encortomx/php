#!/usr/bin/env bash
# pkg-closure contract, checked inside the builder. Run through test/pkg-closure.sh.
set -uo pipefail
failures=0
fail() { failures=$((failures + 1)); echo "FAIL: $*"; }

command -v pkg-closure >/dev/null || { echo "FAIL: pkg-closure not found in the builder"; exit 1; }

w="$(mktemp -d)"
sd=var/lib/dpkg/status.d

pkg-closure --keep-bin curl --out "$w/a" /usr/bin/curl > /dev/null || fail "curl closure exited $?"
[ -f "$w/a/$sd/curl" ] || fail "no status.d entry for curl"
[ -f "$w/a/$sd/libcurl4t64" ] || fail "no status.d entry for libcurl4t64"
[ -f "$w/a/$sd/libcurl4t64.md5sums" ] || fail "no md5sums for libcurl4t64"
[ -x "$w/a/usr/bin/curl" ] || fail "curl binary not copied"
[ -f "$w/a/usr/share/doc/curl/copyright" ] || fail "copyright file dropped"
[ -d "$w/a/usr/share/man" ] && fail "man pages copied"
[ -e "$w/a/$sd/diversion" ] && fail "a dpkg diversion line was read as a package"

pkg-closure --out "$w/b" /usr/bin/curl > /dev/null || fail "closure without --keep-bin exited $?"
[ -e "$w/b/usr/bin/curl" ] && fail "binary of a package outside --keep-bin was copied"
[ -f "$w/b/$sd/curl" ] || fail "metadata must stay even when the binary is dropped"

pkg-closure --out "$w/c" /usr/local/bin/frankenphp > /dev/null || fail "frankenphp closure exited $?"
[ -x "$w/c/usr/local/bin/frankenphp" ] || fail "/usr/local ELF not copied"
[ -f "$w/c/usr/local/lib/libphp.so" ] || fail "/usr/local library libphp.so not copied"
[ -n "$(getcap "$w/c/usr/local/bin/frankenphp" 2>/dev/null)" ] && fail "file capabilities kept on frankenphp"
ls "$w/c/$sd" | grep -qi frankenphp && fail "/usr/local ELF got a status.d entry"

for control in "$w/c/$sd"/*; do
  case "$control" in *.md5sums) continue ;; esac
  pkg="$(basename "$control")"
  [ -f "$w/c/usr/share/doc/$pkg/copyright" ] || fail "no copyright file reachable for $pkg"
done

mkdir -p /opt/fake && cp /usr/lib/*-linux-gnu/libcurl.so.4 /opt/fake/
LD_LIBRARY_PATH=/opt/fake pkg-closure --keep-bin curl --out "$w/d" /usr/bin/curl > /dev/null 2>&1
rc=$?
[ "$rc" = 3 ] || fail "library without a package: expected exit 3, got $rc"
[ -e "$w/d" ] && fail "output written despite an unresolved library"

mkdir -p "$w/base/$sd"
printf 'Package: curl\nStatus: install ok installed\nVersion: 0.0-fake\nArchitecture: %s\n' "$(dpkg --print-architecture)" > "$w/base/$sd/curl"
pkg-closure --base "$w/base" --keep-bin curl --out "$w/e" /usr/bin/curl > /dev/null 2>&1
rc=$?
[ "$rc" = 4 ] || fail "base with another version: expected exit 4, got $rc"
[ -e "$w/e" ] && fail "output written despite a version mismatch"

dpkg-query -s curl > "$w/base/$sd/curl"
pkg-closure --base "$w/base" --keep-bin curl --out "$w/f" /usr/bin/curl > /dev/null || fail "closure with a matching base exited $?"
[ -e "$w/f/$sd/curl" ] && fail "a package already in --base was copied again"

pkg-closure --keep-bin curl --out "$w/g" /usr/bin/curl > /dev/null
diff -r "$w/a" "$w/g" > /dev/null || fail "same input gave a different output"

pkg-closure --pkg tzdata,netbase --out "$w/h" /usr/bin/curl > /dev/null || fail "closure with --pkg exited $?"
[ -f "$w/h/$sd/tzdata" ] || fail "--pkg did not add tzdata"
[ -f "$w/h/$sd/netbase" ] || fail "--pkg did not add netbase"
[ -d "$w/h/usr/share/zoneinfo" ] || fail "--pkg did not copy the files of tzdata"

[ -s /etc/image-build-id ] || fail "the builder has no /etc/image-build-id"
cp /etc/image-build-id "$w/same-id"
pkg-closure --runtime-build-id "$w/same-id" --keep-bin curl --out "$w/i" /usr/bin/curl > /dev/null || fail "matching build id exited $?"
echo "another-build" > "$w/other-id"
pkg-closure --runtime-build-id "$w/other-id" --keep-bin curl --out "$w/j" /usr/bin/curl > /dev/null 2>&1
rc=$?
[ "$rc" = 5 ] || fail "different build id: expected exit 5, got $rc"
[ -e "$w/j" ] && fail "output written despite a different build id"

rm -rf "$w" /opt/fake
if [ "$failures" -gt 0 ]; then echo "$failures check(s) failed"; exit 1; fi
echo "pkg-closure: all checks passed"
