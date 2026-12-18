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

# ---- containers started by the tests
# Every container carries a label with this run's id and is removed by that label,
# never through a shell array: a container started inside $(...) runs in a
# subshell whose arrays the caller never sees. Each container also gets CPU, memory
# and process caps (two CPUs keep Octane at a few workers instead of one per host
# core), and a run refuses to start when the machine is short of memory.
test_label="encortomx-php-test"
test_run="$$-$(date +%s)"
container_memory="${TEST_CONTAINER_MEMORY:-1g}"
container_cpus="${TEST_CONTAINER_CPUS:-2}"
min_available_kib="${TEST_MIN_AVAILABLE_KIB:-4194304}"

require_memory() {
  local available
  available="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)"
  [ -n "$available" ] || return 0
  if [ "$available" -lt "$min_available_kib" ]; then
    echo "not enough free memory to run containers: $((available / 1024)) MiB available, $((min_available_kib / 1024)) MiB required" >&2
    exit 2
  fi
}

# Removes containers left by earlier runs that died before their cleanup.
remove_stale_containers() {
  local ids
  ids="$(docker ps -aq --filter "label=$test_label" 2>/dev/null)"
  [ -n "$ids" ] && docker rm -f $ids > /dev/null 2>&1
  return 0
}

remove_run_containers() {
  local ids
  ids="$(docker ps -aq --filter "label=$test_label=$test_run" 2>/dev/null)"
  [ -n "$ids" ] && docker rm -f $ids > /dev/null 2>&1
  return 0
}

# docker run -d with this run's label and the resource caps; prints the id.
run_container() {
  docker run -d --label "$test_label=$test_run" --cpus "$container_cpus" --memory "$container_memory" --pids-limit 512 "$@"
}

stop_container() { [ -n "${1-}" ] && docker rm -f "$1" > /dev/null 2>&1; return 0; }

# Tag for an image a test builds. In CI the images live in a local registry
# (FIXTURE_REGISTRY=localhost:5000) because buildx builders cannot see the
# Docker daemon's images; locally the plain name is used.
fixture_tag() { echo "${FIXTURE_REGISTRY:+$FIXTURE_REGISTRY/}$1"; }

# An image pushed straight to that registry is not in the daemon until pulled,
# and docker image inspect, save and run --rm output all need it there.
local_image() { docker image inspect "$1" > /dev/null 2>&1 || docker pull -q "$1" > /dev/null; }
