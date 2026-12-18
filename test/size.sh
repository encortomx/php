#!/usr/bin/env bash
# Fails when an image's compressed size for one architecture is over the limit.
# A registry image is measured from its manifest. A local-only image falls back to
# gzip of `docker save`, an estimate that the output labels as such.
# Usage: size.sh IMAGE ARCH LIMIT_BYTES
set -uo pipefail
image="${1:?usage: size.sh IMAGE ARCH LIMIT_BYTES}"
arch="${2:?usage: size.sh IMAGE ARCH LIMIT_BYTES}"
limit="${3:?usage: size.sh IMAGE ARCH LIMIT_BYTES}"

registry_size() {
  local raw digest
  raw="$(docker buildx imagetools inspect --raw "$image" 2>/dev/null)" || return 1
  digest="$(printf '%s' "$raw" | python3 -c '
import json, sys
m = json.load(sys.stdin)
arch = sys.argv[1]
for d in m.get("manifests", []):
    p = d.get("platform", {})
    if p.get("os") == "linux" and p.get("architecture") == arch:
        print(d["digest"]); break
' "$arch")"
  [ -n "$digest" ] || return 1
  docker buildx imagetools inspect --raw "${image%@*}@$digest" 2>/dev/null \
    | python3 -c 'import json, sys; print(sum(l["size"] for l in json.load(sys.stdin)["layers"]))'
}

if bytes="$(registry_size)" && [ -n "$bytes" ]; then
  method="registry manifest"
elif docker image inspect "$image" >/dev/null 2>&1; then
  local_arch="$(docker image inspect -f '{{.Architecture}}' "$image")"
  [ "$local_arch" = "$arch" ] || { echo "local image is $local_arch, not $arch" >&2; exit 2; }
  bytes="$(docker save "$image" | gzip -6 -c | wc -c)"
  method="local gzip estimate"
else
  echo "cannot find $image for $arch" >&2
  exit 2
fi

echo "$image ($arch): $bytes bytes, $method; limit $limit"
if [ "$bytes" -gt "$limit" ]; then
  echo "FAIL: over the limit by $((bytes - limit)) bytes"
  exit 1
fi
echo "ok: within the limit"
