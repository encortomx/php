#!/usr/bin/env bash
# set-app-id contract: passwd and group with www-data at the given uid:gid, the
# Laravel writable dirs and Caddy's /data and /config owned by it, bad ids
# refused, and an app that adopts the output running as that uid and writing
# to storage, /data and /config.
# Usage: set-app-id.sh BUILDER_IMAGE APP_IMAGE
# FIXTURE_BUILD overrides the build command, as in build-fixture.sh.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
builder="${1:?usage: set-app-id.sh BUILDER APP}"
app="${2:?usage: set-app-id.sh BUILDER APP}"

docker run --rm --user 0 --entrypoint bash "$builder" -c '
  command -v set-app-id >/dev/null || { echo "FAIL: set-app-id not found in the builder"; exit 1; }
  fails=0; bad() { echo "FAIL: $*"; fails=$((fails + 1)); }
  set-app-id 1001 1001 --out /tmp/o || bad "set-app-id 1001 1001 exited $?"
  grep -qx "www-data:x:1001:1001:www-data:/var/www:/usr/sbin/nologin" /tmp/o/etc/passwd || bad "passwd line for www-data"
  grep -qx "root:x:0:0:root:/root:/usr/sbin/nologin" /tmp/o/etc/passwd || bad "root changed in passwd"
  grep -qx "www-data:x:1001:" /tmp/o/etc/group || bad "group line for www-data"
  for d in storage storage/logs storage/framework/views bootstrap/cache; do
    [ "$(stat -c %u:%g /tmp/o/var/www/html/$d 2>/dev/null)" = 1001:1001 ] || bad "$d not owned by 1001:1001"
  done
  [ "$(stat -c %u:%g /tmp/o/var/www/html/bootstrap 2>/dev/null)" = 0:0 ] || bad "bootstrap/ itself must stay root"
  for d in data config; do
    [ "$(stat -c %u:%g /tmp/o/$d 2>/dev/null)" = 1001:1001 ] || bad "/$d not owned by 1001:1001"
  done
  for id in 0 70000 abc; do
    set-app-id "$id" 1001 --out "/tmp/bad-$id" 2>/dev/null; rc=$?
    [ "$rc" = 2 ] || bad "uid $id: expected exit 2, got $rc"
    [ -e "/tmp/bad-$id" ] && bad "uid $id: output written"
  done
  exit "$fails"
' && pass "set-app-id contract inside the builder" || fail "set-app-id contract inside the builder"

tag="$(fixture_tag php-fixture:uid1001)"
# shellcheck disable=SC2086
if ${FIXTURE_BUILD:-docker build --load} -q -f "$here/fixture/Dockerfile.uid" \
     --build-arg BUILDER="$builder" --build-arg APP="$app" -t "$tag" "$here/fixture" > /dev/null 2>&1 \
   && local_image "$tag"; then
  trap 'docker rmi -f "$tag" > /dev/null 2>&1' EXIT
  out="$(docker run --rm --entrypoint php "$tag" -r 'echo posix_getuid(); foreach (["/var/www/html/storage/logs", "/data", "/config"] as $d) echo " ", file_put_contents("$d/probe", "x") === 1 ? "ok" : "failed:$d";' 2>&1)"
  if [ "$out" = "1001 ok ok ok" ]; then pass "the app runs as 1001 and writes to storage, /data and /config"; else fail "app with uid 1001: ${out:0:200}"; fi
else
  fail "cannot build the app with set-app-id"
fi

finish
