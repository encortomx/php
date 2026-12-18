#!/usr/bin/env bash
# Builds the test app on top of a runtime image.
# Usage: build-fixture.sh RUNTIME_IMAGE BUILDER_IMAGE TAG
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
docker build --load -q \
  --build-arg RUNTIME="${1:?usage: build-fixture.sh RUNTIME BUILDER TAG}" \
  --build-arg BUILDER="${2:?usage: build-fixture.sh RUNTIME BUILDER TAG}" \
  -t "${3:?usage: build-fixture.sh RUNTIME BUILDER TAG}" "$here/fixture" > /dev/null
echo "built $3"
