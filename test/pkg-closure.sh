#!/usr/bin/env bash
# Runs the pkg-closure cases inside the builder image, where the tool lives.
# Usage: pkg-closure.sh BUILDER_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
builder="${1:?usage: pkg-closure.sh BUILDER_IMAGE}"
docker run --rm --user 0 -v "$here":/t:ro,Z --entrypoint bash "$builder" /t/pkg-closure-cases.sh
