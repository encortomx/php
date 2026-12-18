#!/usr/bin/env bash
# Builds the test app with imagick added through the extension contract.
# Usage: build-ext-fixture.sh RUNTIME_IMAGE BUILDER_IMAGE APP_IMAGE TAG
# FIXTURE_BUILD overrides the build command, as in build-fixture.sh.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
usage="usage: build-ext-fixture.sh RUNTIME BUILDER APP TAG"
# shellcheck disable=SC2086
${FIXTURE_BUILD:-docker build --load} -q -f "$here/fixture/Dockerfile.ext" \
  --build-arg RUNTIME="${1:?$usage}" --build-arg BUILDER="${2:?$usage}" --build-arg APP="${3:?$usage}" \
  -t "${4:?$usage}" "$here/fixture" > /dev/null
local_image "$4"
echo "built $4"
