#!/usr/bin/env bash
# Every role runs from the same image by changing only the command, and its
# healthcheck-<role> passes while the role runs and fails while it does not.
# Usage: roles.sh APP_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: roles.sh APP_IMAGE}"

net="php-roles-$$"
key="base64:$(head -c 32 /dev/urandom | base64)"
tm="rw,mode=1777"
containers=()
cleanup() {
  [ "${#containers[@]}" -gt 0 ] && docker rm -f "${containers[@]}" > /dev/null 2>&1
  docker network rm "$net" > /dev/null 2>&1
}
trap cleanup EXIT

docker network create "$net" > /dev/null || exit 2
containers+=("$(docker run -d --network "$net" --network-alias redis docker.io/library/redis:7-alpine)")
# horizon:status reads the cluster state in Redis, not a local process, so its
# negative case needs a Redis where no Horizon runs.
containers+=("$(docker run -d --network "$net" --network-alias redis-empty docker.io/library/redis:7-alpine)")

start_role() {
  local cid redis_host="redis"
  if [ "${1-}" = "--redis" ]; then redis_host="$2"; shift 2; fi
  cid="$(docker run -d --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:$tm" --tmpfs "/var/www/html/storage:$tm" --tmpfs "/var/www/html/bootstrap/cache:$tm" \
    --tmpfs "/data:$tm" --tmpfs "/config:$tm" \
    -e APP_KEY="$key" -e REDIS_HOST="$redis_host" -e QUEUE_CONNECTION=redis \
    -e REVERB_APP_ID=1 -e REVERB_APP_KEY=roles-key -e REVERB_APP_SECRET=roles-secret \
    -e NIGHTWATCH_TOKEN=roles-test-token \
    "$app" "$@")"
  containers+=("$cid")
  echo "$cid"
}

# Waits up to 60 s for the role's health check to pass.
healthy() {
  local cid="$1" role="$2"
  for _ in $(seq 1 60); do
    docker exec "$cid" "healthcheck-$role" > /dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

octane="$(start_role)"
queue="$(start_role php artisan queue:work)"
horizon="$(start_role php artisan horizon)"
schedule="$(start_role php artisan schedule:work)"
reverb="$(start_role php artisan reverb:start --host=0.0.0.0 --port=8081)"
nightwatch="$(start_role php artisan nightwatch:agent)"
no_horizon="$(start_role --redis redis-empty php artisan schedule:work)"

for pair in "octane $octane" "queue $queue" "horizon $horizon" "schedule $schedule" "reverb $reverb" "nightwatch $nightwatch"; do
  set -- $pair
  if healthy "$2" "$1"; then
    pass "healthcheck-$1 passes while $1 runs"
  else
    fail "healthcheck-$1 never passed"
    docker logs --tail 8 "$2" 2>&1 | sed 's/^/  log: /'
  fi
done

# Each check must fail in a container that runs another role.
for pair in "octane $queue" "queue $octane" "horizon $no_horizon" "schedule $octane" "reverb $octane" "nightwatch $octane"; do
  set -- $pair
  if docker exec "$2" "healthcheck-$1" > /dev/null 2>&1; then
    fail "healthcheck-$1 passes where $1 does not run"
  else
    pass "healthcheck-$1 fails where $1 does not run"
  fi
done

# The upgraded connection stays open until curl's timeout (exit 28), so keep the
# response and read its status line instead of trusting curl's exit code.
handshake="$(docker exec "$reverb" curl -s -i -m 4 \
  -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
  -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
  'http://127.0.0.1:8081/app/roles-key?protocol=7' 2>/dev/null)"
if grep -q '^HTTP/1.1 101 ' <<< "$handshake"; then
  pass "reverb answers the WebSocket handshake (101)"
else
  fail "reverb did not answer the WebSocket handshake"
fi

finish
