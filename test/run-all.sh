#!/usr/bin/env bash
# Runs every suite against one runtime/builder pair, one suite at a time, and
# prints a summary. Builds the test apps first. Stops if the machine runs short
# of memory between suites.
# Usage: run-all.sh RUNTIME_IMAGE BUILDER_IMAGE ARCH
# FIXTURE_BUILD overrides the build command, as in build-fixture.sh.
# SIMULATE_FAILURE=true is the release drill: the release gate scans the runtime
# with an old libexpat1 added (test/blindspot), so Trivy is what fails.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
runtime="${1:?usage: run-all.sh RUNTIME BUILDER ARCH}"
builder="${2:?usage: run-all.sh RUNTIME BUILDER ARCH}"
arch="${3:?usage: run-all.sh RUNTIME BUILDER ARCH}"
app="$(fixture_tag "php-fixture:run-all-$$")"
app_ext="$(fixture_tag "php-fixture:run-all-ext-$$")"
trap 'docker rmi -f "$app" "$app_ext" > /dev/null 2>&1' EXIT

results=()
suite() { # NAME COMMAND...
  local name="$1" started rc
  shift
  require_memory
  started="$(date +%s)"
  echo "==> $name"
  "$@"
  rc=$?
  results+=("$(printf '%-12s %s (%ss)' "$name" "$([ "$rc" = 0 ] && echo pass || echo "FAIL ($rc)")" "$(( $(date +%s) - started ))")")
  [ "$rc" = 0 ]
}

suite static "$here/static.sh" "$runtime" "$builder"
suite size "$here/size.sh" "$runtime" "$arch" 79000000
suite pkg-closure "$here/pkg-closure.sh" "$builder"
if [ "${SIMULATE_FAILURE:-false}" = true ]; then
  simulated="$(fixture_tag "php-simulated:run-all-$$")"
  # shellcheck disable=SC2086
  ${FIXTURE_BUILD:-docker build --load} -q --build-arg RUNTIME="$runtime" --build-arg BUILDER="$builder" \
    -t "$simulated" "$here/blindspot" > /dev/null
  suite trivy "$here/trivy.sh" "$simulated"
  docker rmi -f "$simulated" > /dev/null 2>&1
else
  suite trivy "$here/trivy.sh" "$runtime"
fi
suite blindspot "$here/blindspot.sh" "$runtime" "$builder"
if suite fixture "$here/build-fixture.sh" "$runtime" docker.io/library/composer:2 "$app"; then
  suite e2e "$here/e2e.sh" "$app"
  suite set-app-id "$here/set-app-id.sh" "$builder" "$app"
  suite ext-build "$here/build-ext-fixture.sh" "$runtime" "$builder" "$app" "$app_ext" && suite ext "$here/ext.sh" "$app_ext"
  suite roles "$here/roles.sh" "$app"
  suite compat "$here/compat.sh" "$runtime" "$builder" "$app"
  suite ssl "$here/ssl.sh" "$app" "$builder"
  suite autorun "$here/autorun.sh" "$app"
  suite docker "$here/docker.sh" "$app"
  suite readme "$here/readme.sh" "$runtime" "$builder" "$app"
fi

echo
printf '%s\n' "${results[@]}"
printf '%s\n' "${results[@]}" | grep -q FAIL && exit 1
exit 0
