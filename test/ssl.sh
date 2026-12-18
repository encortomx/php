#!/usr/bin/env bash
# SSL and health check contract (docs/compat.md): SSL_MODE off, mixed and full;
# SSL_CERTIFICATE_FILE and SSL_PRIVATE_KEY_FILE; a self-signed certificate when
# neither exists; an error when only one does; CADDY_HTTPS_PORT; Let's Encrypt
# settings (CADDY_AUTO_HTTPS, CADDY_HTTPS_SERVER_ADDRESS, CADDY_ACME_PROFILE);
# the health check certificate (HEALTHCHECK_SSL_CERTIFICATE_FILE,
# HEALTHCHECK_SSL_PRIVATE_KEY_FILE); HEALTHCHECK_PATH; Docker's HEALTHCHECK timing.
# Usage: ssl.sh APP_IMAGE BUILDER_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: ssl.sh APP BUILDER}"
builder="${2:?usage: ssl.sh APP BUILDER}"

require_memory
remove_stale_containers
work="$(mktemp -d)"
chmod 755 "$work"
trap 'remove_run_containers; rm -rf "$work"' EXIT

key="base64:$(head -c 32 /dev/urandom | base64)"
tm="rw,mode=1777"
# One app at a time: starting a container removes the previous one of this run.
start() {
  remove_run_containers
  run_container --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:$tm" --tmpfs "/var/www/html/storage:$tm" --tmpfs "/var/www/html/bootstrap/cache:$tm" \
    --tmpfs "/data:$tm" --tmpfs "/config:$tm" -e APP_KEY="$key" "$@" "$app"
}
# curl from inside the container, so no host port mapping is needed.
in_curl() { local cid="$1"; shift; docker exec "$cid" curl -s -m 5 "$@"; }
wait_http() { # CID URL
  for _ in $(seq 1 60); do
    [ "$(in_curl "$1" -k -o /dev/null -w '%{http_code}' "$2")" = 200 ] && return 0
    sleep 1
  done
  return 1
}
# Subject of the certificate served for a name, read with the builder's openssl.
subject() { # CID PORT SERVERNAME
  docker run --rm --network "container:$1" --entrypoint sh "$builder" -c \
    "openssl s_client -connect 127.0.0.1:$2 -servername $3 </dev/null 2>/dev/null | openssl x509 -noout -subject 2>/dev/null"
}
make_cert() { # NAME CN
  # chmod inside the container: with rootful Docker the files belong to root on
  # the host, and www-data must read the key.
  docker run --rm --user 0 -v "$work":/w:Z --entrypoint sh "$builder" -c \
    "openssl req -x509 -newkey rsa:2048 -nodes -keyout /w/$1.key -out /w/$1.crt -days 2 -subj /CN=$2 \
     && chmod 644 /w/$1.key /w/$1.crt" > /dev/null 2>&1
}

hc="$(docker image inspect -f '{{json .Config.Healthcheck}}' "$app" 2>/dev/null)"
# Podman keeps HEALTHCHECK (with --format docker) but reports it outside Docker's field.
if [ "$hc" = null ] && command -v podman > /dev/null; then
  hc="$(podman image inspect --format '{{json .HealthCheck}}' "$app" 2>/dev/null)"
fi
python3 - "$hc" <<'PY' && pass "HEALTHCHECK runs healthcheck with serversideup's timing" || fail "HEALTHCHECK missing or with other timing: $hc"
import json, sys
h = json.loads(sys.argv[1] or "null") or {}
s = 1_000_000_000
ok = "healthcheck" in " ".join(h.get("Test") or []) and h.get("Interval") == 10 * s and h.get("Timeout") == 3 * s \
     and h.get("StartPeriod") == 60 * s and h.get("StartInterval") == 3 * s and h.get("Retries") == 3
sys.exit(0 if ok else 1)
PY

c="$(start -e HEALTHCHECK_PATH=/ping)"
if wait_http "$c" http://127.0.0.1:8080/up; then
  [ "$(in_curl "$c" http://127.0.0.1:8080/ping)" = OK ] && [ "$(in_curl "$c" -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/healthcheck)" = 404 ] \
    && pass "HEALTHCHECK_PATH moves the health route" || fail "HEALTHCHECK_PATH ignored"
  docker exec -e HEALTHCHECK_PATH=/ping "$c" healthcheck > /dev/null 2>&1 && pass "healthcheck follows HEALTHCHECK_PATH" || fail "healthcheck fails with HEALTHCHECK_PATH=/ping"
else fail "app did not start with HEALTHCHECK_PATH"; fi

c="$(start)"
wait_http "$c" http://127.0.0.1:8080/up && [ "$(in_curl "$c" -k -o /dev/null -w '%{http_code}' https://127.0.0.1:8443/up)" = 000 ] \
  && pass "SSL_MODE=off serves HTTP only" || fail "SSL_MODE=off serves HTTPS or not HTTP"

c="$(start -e SSL_MODE=mixed)"
if wait_http "$c" https://localhost:8443/up; then
  [ "$(in_curl "$c" -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/up)" = 200 ] && pass "SSL_MODE=mixed serves HTTP and HTTPS" || fail "SSL_MODE=mixed does not serve HTTP"
  subject "$c" 8443 localhost | grep -q . && pass "a self-signed certificate is served without certificate files" || fail "no certificate served without files"
else fail "SSL_MODE=mixed does not serve HTTPS"; fi

c="$(start -e SSL_MODE=full)"
if wait_http "$c" https://localhost:8443/up; then
  loc="$(in_curl "$c" -o /dev/null -w '%{http_code} %{redirect_url}' -H 'Host: example.test' http://127.0.0.1:8080/up)"
  case "$loc" in 30[18]" https://example.test/up") pass "SSL_MODE=full redirects HTTP to HTTPS without a port" ;; *) fail "SSL_MODE=full redirect: $loc" ;; esac
  docker exec "$c" healthcheck > /dev/null 2>&1 && pass "healthcheck passes with SSL_MODE=full" || fail "healthcheck fails with SSL_MODE=full"
else fail "SSL_MODE=full does not serve HTTPS"; fi

make_cert site example.test
c="$(start -e SSL_MODE=full -e SSL_CERTIFICATE_FILE=/certs/site.crt -e SSL_PRIVATE_KEY_FILE=/certs/site.key -v "$work:/certs:ro,Z")"
wait_http "$c" https://localhost:8443/up && subject "$c" 8443 example.test | grep -q 'CN *= *example.test' \
  && pass "SSL_CERTIFICATE_FILE and SSL_PRIVATE_KEY_FILE are served" || fail "own certificate not served"

remove_run_containers
c="$(run_container -e APP_KEY="$key" -e SSL_MODE=full -e SSL_CERTIFICATE_FILE=/certs/site.crt -e SSL_PRIVATE_KEY_FILE=/certs/missing.key -v "$work:/certs:ro,Z" "$app")"
sleep 5
state="$(docker inspect -f '{{.State.Running}} {{.State.ExitCode}}' "$c")"
logs="$(docker logs "$c" 2>&1)"
if [ "${state%% *}" = false ] && [ "${state##* }" != 0 ] && grep -q '/certs/site.crt' <<< "$logs" && grep -q '/certs/missing.key' <<< "$logs"; then
  pass "only one certificate file stops the container and names both paths"
else
  fail "only one certificate file: state '$state'"
fi

c="$(start -e SSL_MODE=mixed -e CADDY_HTTPS_PORT=9443)"
wait_http "$c" https://localhost:9443/up && pass "CADDY_HTTPS_PORT moves the HTTPS listener" || fail "CADDY_HTTPS_PORT=9443 not served"

make_cert health health.local
c="$(start -e SSL_MODE=full -e HEALTHCHECK_SSL_CERTIFICATE_FILE=/certs/health.crt -e HEALTHCHECK_SSL_PRIVATE_KEY_FILE=/certs/health.key -v "$work:/certs:ro,Z")"
wait_http "$c" https://localhost:8443/up && subject "$c" 8443 localhost | grep -q 'CN *= *health.local' \
  && pass "HEALTHCHECK_SSL_* certificate serves localhost" || fail "health check certificate not used for localhost"

c="$(start -e SSL_MODE=full -e CADDY_AUTO_HTTPS=on -e CADDY_HTTPS_SERVER_ADDRESS=example.test -e CADDY_ACME_PROFILE=shortlived)"
for _ in $(seq 1 30); do in_curl "$c" -o /dev/null http://127.0.0.1:2019/config/ && break; sleep 1; done
cfg="$(in_curl "$c" http://127.0.0.1:2019/config/)"
grep -q '"shortlived"' <<< "$cfg" && grep -q 'example.test' <<< "$cfg" && ! grep -q '"disable":true' <<< "$cfg" \
  && pass "CADDY_AUTO_HTTPS, CADDY_HTTPS_SERVER_ADDRESS and CADDY_ACME_PROFILE reach Caddy" \
  || fail "Let's Encrypt settings missing from Caddy's config"

finish
