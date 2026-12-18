# Shared helpers for the test scripts. Source it; do not run it.
failures=0

fail() { failures=$((failures + 1)); echo "FAIL: $*"; }
pass() { echo "ok: $*"; }

finish() {
  if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed" >&2
    exit 1
  fi
  echo "all checks passed"
}

# Writes the image's filesystem as a tar. The runtime has no ls or find, so every
# filesystem check reads this tar from outside the image.
export_rootfs() {
  local image="$1" tar="$2" cid rc
  cid="$(docker create "$image" /none 2>/dev/null)" || { echo "cannot create a container from $image" >&2; return 1; }
  docker export "$cid" > "$tar"
  rc=$?
  docker rm -f "$cid" >/dev/null 2>&1
  return "$rc"
}
