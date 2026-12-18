#!/usr/bin/env bash
# The release gate: fails when the image has a HIGH or CRITICAL vulnerability
# that already has a fix. Exit codes: 0 clean, 1 vulnerable, 2 could not scan.
# Usage: trivy.sh IMAGE
set -uo pipefail
image="${1:?usage: trivy.sh IMAGE}"
trivy_image="aquasec/trivy:0.74.0@sha256:62b1e65e8869bc4b4c6aa4fa2b21595256c7c2f6018a9d9ad61caf87187c1969"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
docker image inspect "$image" > /dev/null 2>&1 || docker pull -q "$image" > /dev/null || exit 2
docker save "$image" -o "$work/image.tar" || exit 2
docker run --rm -v "$work":/scan:Z "$trivy_image" image --quiet --input /scan/image.tar \
  --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --format table
rc=$?
case "$rc" in
  0|1) exit "$rc" ;;
  *) echo "trivy could not scan $image (exit $rc)" >&2; exit 2 ;;
esac
