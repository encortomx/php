#!/usr/bin/env bash
# Proves the release gate sees libraries added through pkg-closure: an old
# libexpat1 with fixed HIGH vulnerabilities must make test/trivy.sh fail.
# Usage: blindspot.sh RUNTIME_IMAGE BUILDER_IMAGE
# FIXTURE_BUILD overrides the build command, as in build-fixture.sh.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
runtime="${1:?usage: blindspot.sh RUNTIME BUILDER}"
builder="${2:?usage: blindspot.sh RUNTIME BUILDER}"
tag="$(fixture_tag php-blindspot:test)"

# shellcheck disable=SC2086
${FIXTURE_BUILD:-docker build --load} -q --build-arg RUNTIME="$runtime" --build-arg BUILDER="$builder" \
  -t "$tag" "$here/blindspot" > /dev/null || { echo "cannot build the blind-spot image" >&2; exit 2; }
trap 'docker rmi -f "$tag" > /dev/null 2>&1' EXIT

out="$("$here/trivy.sh" "$tag" 2>&1)"
rc=$?
if [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q libexpat1; then
  echo "ok: the gate flags libexpat1 2.7.1-2 added through pkg-closure"
  exit 0
fi
echo "FAIL: the gate did not flag the old libexpat1 (trivy exit $rc)"
printf '%s\n' "$out" | tail -15
exit 1
