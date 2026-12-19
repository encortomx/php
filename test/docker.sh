#!/usr/bin/env bash
# The image outside Kubernetes: a plain `docker run -p` with no hardening flags
# and no volumes, and Docker Compose with a named volume on storage. Both serve the
# app, run Concurrency and reach Docker's "healthy" state.
# Usage: docker.sh APP_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: docker.sh APP_IMAGE}"
require_memory
remove_stale_containers

work="$(mktemp -d)"
project="php-docker-$$"
key="base64:$(head -c 32 /dev/urandom | base64)"
cleanup() {
  [ -f "$work/compose.yaml" ] && docker compose -p "$project" -f "$work/compose.yaml" down -v > /dev/null 2>&1
  remove_run_containers
  rm -rf "$work"
}
trap cleanup EXIT

healthy() { # CID -> waits up to 120 s for Docker's health status
  for _ in $(seq 1 60); do
    [ "$(docker inspect -f '{{.State.Health.Status}}' "$1" 2>/dev/null)" = healthy ] && return 0
    sleep 2
  done
  return 1
}
check_app() { # CID LABEL
  local port
  port="$(docker port "$1" 8080/tcp | head -n1 | sed 's/.*://')"
  if healthy "$1"; then pass "$2: Docker reports healthy"; else fail "$2: never healthy"; return; fi
  [ "$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$port/up")" = 200 ] && pass "$2: /up answers 200" || fail "$2: /up does not answer"
  [ "$(curl -s -m 10 "http://127.0.0.1:$port/concurrency" | tr -d ' \n')" = '{"a":1,"b":2}' ] && pass "$2: Concurrency::run works" || fail "$2: Concurrency::run fails"
  out="$(docker exec "$1" php -r 'echo file_put_contents("/var/www/html/storage/logs/docker-probe.log", "x") === 1 ? "ok" : "no";' 2>&1)"
  [ "$out" = ok ] && pass "$2: the app writes to storage" || fail "$2: cannot write to storage: ${out:0:120}"
  out="$(docker exec "$1" php -r 'foreach (["/data", "/config"] as $d) echo is_writable($d) ? "" : "$d ";' 2>&1)"
  [ -z "$out" ] && pass "$2: Caddy can write to /data and /config" || fail "$2: not writable: ${out:0:120}"
}

# Plain docker run, as on a single server: no flags beyond the port.
cid="$(run_container -p 127.0.0.1::8080 -e APP_KEY="$key" "$app")"
check_app "$cid" "docker run"
stop_container "$cid"

# Docker Compose with a named volume on storage.
cat > "$work/compose.yaml" <<YAML
services:
  app:
    image: $app
    environment:
      APP_KEY: "$key"
    ports:
      - "127.0.0.1::8080"
    volumes:
      - storage:/var/www/html/storage
    labels:
      $test_label: "$test_run"
    cpus: 2
    mem_limit: 1g
volumes:
  storage: {}
YAML
if docker compose -p "$project" -f "$work/compose.yaml" up -d > "$work/compose.log" 2>&1; then
  check_app "$(docker compose -p "$project" -f "$work/compose.yaml" ps -q app)" "compose"
else
  fail "docker compose up failed: $(tail -n 3 "$work/compose.log")"
fi

finish
