#!/usr/bin/env bash
# Boots the test app as Kubernetes runs it (read-only rootfs, no capabilities,
# no-new-privileges, tmpfs where it writes) and checks Octane, the health check,
# Concurrency, the scheduler and that tini reaps background processes.
# Booting Octane also exercises the variables it sets for FrankenPHP: LARAVEL_OCTANE,
# CADDY_SERVER_ADMIN_HOST, CADDY_SERVER_ADMIN_PORT, CADDY_SERVER_WORKER_DIRECTIVE and
# CADDY_SERVER_WATCH_DIRECTIVES (see docs/compat.md).
# Booting Octane also exercises the variables it sets for FrankenPHP: LARAVEL_OCTANE,
# CADDY_SERVER_ADMIN_HOST, CADDY_SERVER_ADMIN_PORT, CADDY_SERVER_WORKER_DIRECTIVE and
# CADDY_SERVER_WATCH_DIRECTIVES (see docs/compat.md).
# Usage: e2e.sh APP_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: e2e.sh APP_IMAGE}"
require_memory
remove_stale_containers

user="$(docker image inspect -f '{{.Config.User}}' "$app" 2>/dev/null)" || exit 2
case "$user" in
  www-data|33|33:33|www-data:www-data) pass "image user is $user" ;;
  *) fail "image user is '${user:-root}', not www-data (33:33)" ;;
esac

work="$(mktemp -d)"
tm="rw,mode=1777"
key="base64:$(head -c 32 /dev/urandom | base64)"
cid="$(run_container --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs "/tmp:$tm" --tmpfs "/var/www/html/storage:$tm" --tmpfs "/var/www/html/bootstrap/cache:$tm" \
  --tmpfs "/data:$tm" --tmpfs "/config:$tm" \
  -e APP_KEY="$key" -p 127.0.0.1::8080 "$app" 2>/dev/null)"
trap 'remove_run_containers; rm -rf "$work"' EXIT
if [ -z "$cid" ]; then fail "container did not start"; finish; fi

port="$(docker port "$cid" 8080/tcp 2>/dev/null | head -1 | sed 's/.*://')"
get() { curl -s -m 10 -o "$work/body" -w '%{http_code}' "http://127.0.0.1:${port}$1"; }

code=000
for _ in $(seq 1 60); do
  code="$(get /up)"
  [ "$code" = 200 ] && break
  sleep 1
done
if [ "$code" = 200 ]; then
  pass "/up answers 200 under the hardened run"
else
  fail "/up answered $code after 60 s"
  docker logs --tail 20 "$cid" 2>&1 | sed 's/^/  log: /'
  finish
fi

code="$(get /healthcheck)"
if [ "$code" = 200 ] && [ "$(cat "$work/body")" = OK ]; then pass "/healthcheck answers OK"; else fail "/healthcheck answered $code"; fi

if curl -s -m 10 -D - -o /dev/null "http://127.0.0.1:${port}/up" | grep -qi '^x-powered-by:'; then
  fail "responses carry X-Powered-By (expose_php is on)"
else
  pass "no X-Powered-By header"
fi
if docker exec "$cid" php -r 'exit(filter_var(ini_get("display_errors"), FILTER_VALIDATE_BOOLEAN) || filter_var(ini_get("display_startup_errors"), FILTER_VALIDATE_BOOLEAN) || !filter_var(ini_get("log_errors"), FILTER_VALIDATE_BOOLEAN) ? 1 : 0);'; then
  pass "production error settings (display off, log on)"
else
  fail "PHP shows errors to clients or does not log them"
fi

if docker exec "$cid" php -r '$f = openssl_get_cert_locations()["default_cert_file"]; exit(is_file($f) && filesize($f) > 0 ? 0 : 1);'; then
  pass "PHP's OpenSSL finds the CA bundle (TLS from streams works)"
else
  fail "PHP's OpenSSL default CA file is missing: TLS from PHP streams fails"
fi

code="$(get /concurrency)"
if [ "$code" = 200 ] && [ "$(tr -d ' \n' < "$work/body")" = '{"a":1,"b":2}' ]; then
  pass "Concurrency::run returns both results"
else
  fail "/concurrency answered $code: $(head -c 200 "$work/body")"
fi

if docker exec "$cid" php artisan schedule:run > /dev/null 2>&1; then pass "schedule:run exits 0"; else fail "schedule:run failed"; fi
if docker exec "$cid" php -r 'echo @file_get_contents("/var/www/html/storage/logs/ping.log");' | grep -q pong; then
  pass "the scheduled artisan command ran"
else
  fail "the scheduled artisan command did not run"
fi

for _ in 1 2 3 4 5; do get /defer > /dev/null; done
sleep 2
zombies="$(docker exec "$cid" ps -eo stat= 2>/dev/null | grep -c '^Z')"
if [ "$zombies" = 0 ]; then pass "no zombie processes after Concurrency::defer"; else fail "$zombies zombie process(es) after Concurrency::defer"; fi

finish
