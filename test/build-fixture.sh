#!/usr/bin/env bash
# Builds the test app on top of a runtime image.
# Usage: build-fixture.sh RUNTIME_IMAGE BUILDER_IMAGE TAG
# FIXTURE_BUILD overrides the build command, e.g. "podman build" when the default
# buildx builder cannot see images that exist only in the local store.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
# shellcheck disable=SC2086
${FIXTURE_BUILD:-docker build --load} -q \
  --build-arg RUNTIME="${1:?usage: build-fixture.sh RUNTIME BUILDER TAG}" \
  --build-arg BUILDER="${2:?usage: build-fixture.sh RUNTIME BUILDER TAG}" \
  -t "${3:?usage: build-fixture.sh RUNTIME BUILDER TAG}" "$here/fixture" > /dev/null
local_image "$3"
echo "built $3"
