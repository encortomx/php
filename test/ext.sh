#!/usr/bin/env bash
# Checks an extension added through the extension contract: it loads, it works
# under the hardened run, and its Debian packages are visible to the scanner.
# Usage: ext.sh APP_WITH_IMAGICK_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: ext.sh APP_WITH_IMAGICK_IMAGE}"

run() { docker run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp:rw,mode=1777 --entrypoint php "$app" "$@"; }

if run -m 2>/dev/null | grep -qx imagick; then pass "imagick is loaded"; else fail "imagick is not loaded"; fi
out="$(run -r '$i = new Imagick(); $i->newImage(4, 4, "red"); $i->setImageFormat("png"); echo strlen($i->getImageBlob()) > 0 ? "png-ok" : "png-empty";' 2>&1)"
if [ "$out" = png-ok ]; then pass "imagick writes a PNG"; else fail "imagick could not write a PNG: ${out:0:200}"; fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export_rootfs "$app" "$work/rootfs.tar" || exit 2
tar -tf "$work/rootfs.tar" > "$work/paths"
if grep -qE '^var/lib/dpkg/status.d/libmagickcore-[^/]+$' "$work/paths"; then
  pass "ImageMagick packages are in status.d"
else
  fail "ImageMagick packages are not in status.d"
fi

finish
