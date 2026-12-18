#!/usr/bin/env bash
# Every role runs from the same image by changing only the command, and its
# healthcheck-<role> passes while the role runs and fails where it does not.
# Roles run one at a time next to two small Redis containers.
# Usage: roles.sh APP_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: roles.sh APP_IMAGE}"
require_memory
remove_stale_containers

net="php-roles-$$"
key="base64:$(head -c 32 /dev/urandom | base64)"
tm="rw,mode=1777"
trap 'remove_run_containers; docker network rm "$net" > /dev/null 2>&1' EXIT

docker network create "$net" > /dev/null || exit 2
# horizon:status reads the cluster state in Redis, not a local process, so its
# negative case points at a Redis where no Horizon runs.
for alias in redis redis-empty; do
  TEST_CONTAINER_MEMORY=64m run_container --network "$net" --network-alias "$alias" docker.io/library/redis:7-alpine > /dev/null || exit 2
done

start_role() {
  run_container --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:$tm" --tmpfs "/var/www/html/storage:$tm" --tmpfs "/var/www/html/bootstrap/cache:$tm" \
    --tmpfs "/data:$tm" --tmpfs "/config:$tm" \
    -e APP_KEY="$key" -e REDIS_HOST=redis -e QUEUE_CONNECTION=redis \
    -e REVERB_APP_ID=1 -e REVERB_APP_KEY=roles-key -e REVERB_APP_SECRET=roles-secret \
    -e NIGHTWATCH_TOKEN=roles-test-token \
    "$app" "$@"
}

# Waits up to 60 s for the role's health check to pass.
healthy() {
  for _ in $(seq 1 60); do
    docker exec "$1" "healthcheck-$2" > /dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

check_negative() { # CID ROLE [EXEC ARGS...]
  local cid="$1" role="$2"; shift 2
  if docker exec "$@" "$cid" "healthcheck-$role" > /dev/null 2>&1; then
    fail "healthcheck-$role passes where $role does not run"
  else
    pass "healthcheck-$role fails where $role does not run"
  fi
}

# role | command | role whose check must fail in this container
while IFS='|' read -r role command other; do
  # shellcheck disable=SC2086
  cid="$(start_role $command)"
  if healthy "$cid" "$role"; then
    pass "healthcheck-$role passes while $role runs"
  else
    fail "healthcheck-$role never passed"
    docker logs --tail 8 "$cid" 2>&1 | sed 's/^/  log: /'
  fi
  check_negative "$cid" "$other"
  if [ "$role" = horizon ]; then
    check_negative "$cid" horizon -e REDIS_HOST=redis-empty
  fi
  if [ "$role" = reverb ]; then
    # The upgraded connection stays open until curl's timeout (exit 28), so keep the
    # response and read its status line instead of trusting curl's exit code.
    handshake="$(docker exec "$cid" curl -s -i -m 4 \
      -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
      -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
      'http://127.0.0.1:8081/app/roles-key?protocol=7' 2>/dev/null)"
    if grep -q '^HTTP/1.1 101 ' <<< "$handshake"; then
      pass "reverb answers the WebSocket handshake (101)"
    else
      fail "reverb did not answer the WebSocket handshake"
    fi
  fi
  stop_container "$cid"
done <<'ROLES'
octane||queue
queue|php artisan queue:work|schedule
horizon|php artisan horizon|octane
schedule|php artisan schedule:work|reverb
reverb|php artisan reverb:start --host=0.0.0.0 --port=8081|nightwatch
nightwatch|php artisan nightwatch:agent|octane
ROLES

finish
