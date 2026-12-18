#!/usr/bin/env bash
# Compatibility with serversideup/php, driven by docs/compat.md: every supported
# variable has its default and produces its documented effect, and every row
# covered by another test is named in that test.
# Usage: compat.sh RUNTIME_IMAGE BUILDER_IMAGE APP_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
runtime="${1:?usage: compat.sh RUNTIME BUILDER APP}"
builder="${2:?usage: compat.sh RUNTIME BUILDER APP}"
app="${3:?usage: compat.sh RUNTIME BUILDER APP}"
root="$(cd "$here/.." && pwd)"
matrix="$root/docs/compat.md"

declare -A asserted=()
note() { asserted["$1"]=1; }

work="$(mktemp -d)"
containers=()
cleanup() {
  [ "${#containers[@]}" -gt 0 ] && docker rm -f "${containers[@]}" > /dev/null 2>&1
  rm -rf "$work"
}
trap cleanup EXIT

# name|default|status|covered|notes, with backticks and padding removed.
grep '^| `' "$matrix" | awk -F'|' '{
  for (i = 2; i <= 6; i++) { gsub(/`/, "", $i); gsub(/^ +| +$/, "", $i) }
  print $2 "|" $3 "|" $4 "|" $5 "|" $6
}' > "$work/rows"
[ -s "$work/rows" ] || { echo "cannot read $matrix" >&2; exit 2; }

env_value() { docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$1" | awk -F= -v k="$2" '$1 == k { sub(/^[^=]*=/, ""); print; found = 1 } END { exit !found }'; }

# --- defaults: the image environment matches the matrix
while IFS='|' read -r name default status covered notes; do
  [ "$covered" = test/compat.sh ] || continue
  image="$runtime"
  [ "$status" = "builder only" ] && image="$builder"
  case "$default" in
    "(unset)") env_value "$image" "$name" > /dev/null && fail "$name must not be set by default" ;;
    "(set by Octane)") ;;
    *) [ "$default" = '""' ] && default=""
       value="$(env_value "$image" "$name")" || value="<missing>"
       [ "$value" = "$default" ] || fail "$name defaults to '$value', expected '$default'" ;;
  esac
done < "$work/rows"
# These have no behaviour the image adds beyond carrying the value.
for name in APP_BASE_DIR GODEBUG XDG_CONFIG_HOME XDG_DATA_HOME COMPOSER_ALLOW_SUPERUSER COMPOSER_HOME COMPOSER_MAX_PARALLEL_HTTP; do note "$name"; done
pass "image defaults compared with the matrix"

# --- helpers to run the app
key="base64:$(head -c 32 /dev/urandom | base64)"
tm="rw,mode=1777"
start() { # ENV/DOCKER ARGS... [-- COMMAND...] -> container id
  local args=() cid
  while [ $# -gt 0 ] && [ "$1" != -- ]; do args+=("$1"); shift; done
  [ "${1-}" = -- ] && shift
  cid="$(docker run -d --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:$tm" --tmpfs "/var/www/html/storage:$tm" --tmpfs "/var/www/html/bootstrap/cache:$tm" \
    --tmpfs "/data:$tm" --tmpfs "/config:$tm" -e APP_KEY="$key" -p 127.0.0.1::8080 -p 127.0.0.1::8081 \
    "${args[@]}" "$app" "$@")"
  containers+=("$cid")
  echo "$cid"
}
port_of() { docker port "$1" "${2:-8080}/tcp" | head -n1 | sed 's/.*://'; }
wait_up() { # CID [PORT] [PATH]
  local port; port="$(port_of "$1" "${2:-8080}")"
  for _ in $(seq 1 60); do
    [ "$(curl -s -o /dev/null -m 3 -w '%{http_code}' "http://127.0.0.1:$port${3:-/up}")" = 200 ] && return 0
    sleep 1
  done
  return 1
}
headers() { curl -s -m 5 -D - -o /dev/null "$@"; }
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$@"; }

# --- PHP settings: defaults, then overrides, read back through ini_get()
awk -F'|' '$1 ~ /^PHP_/ && $5 != "" { print $1 "|" $5 "|" $2 }' "$work/rows" > "$work/php"
php_read() { # ENV_ARGS... -> key=value lines, read through the web server
  local cid keys
  keys="$(cut -d'|' -f2 "$work/php" | paste -sd, -)"
  cid="$(start "$@")"
  wait_up "$cid" || { docker logs --tail 20 "$cid" >&2; return 1; }
  curl -s -m 10 "http://127.0.0.1:$(port_of "$cid")/ini?keys=$keys" \
    | python3 -c 'import json, sys; [print(f"{k}={v!r}") for k, v in json.load(sys.stdin).items()]'
}
php_read > "$work/php-defaults" || fail "cannot read PHP defaults"
python3 - "$work/php" "$work/php-defaults" > "$work/php-default-report" <<'PY'
import sys
def norm(v):
    v = v.strip().strip("'")
    low = v.lower()
    if low in ("", "0", "off", "false", "no"): return "false"
    if low in ("1", "on", "true", "yes"): return "true"
    return v
rows = [l.rstrip("\n").split("|") for l in open(sys.argv[1])]
got = dict(l.rstrip("\n").split("=", 1) for l in open(sys.argv[2]) if "=" in l)
for var, key, default in rows:
    if norm(got.get(key, "<missing>")) != norm(default if default != '""' else ""):
        print(f"FAIL {var}: {key} is {got.get(key)!r}, expected {default!r}")
    else:
        print(f"OK {var}")
PY
overrides=(
  -e PHP_DATE_TIMEZONE=America/Mexico_City -e PHP_DISABLE_FUNCTIONS=exec -e PHP_DISPLAY_ERRORS=On
  -e PHP_DISPLAY_STARTUP_ERRORS=On -e PHP_ERROR_LOG=/tmp/php-error.log -e PHP_ERROR_REPORTING=32767
  -e PHP_FILE_UPLOADS=Off -e PHP_HTML_ERRORS=Off -e PHP_MAX_EXECUTION_TIME=33 -e PHP_MAX_FILE_UPLOADS=7
  -e PHP_MAX_INPUT_TIME=44 -e PHP_MAX_INPUT_VARS=2222 -e PHP_MEMORY_LIMIT=333M -e PHP_OPCACHE_ENABLE=1
  -e PHP_OPCACHE_ENABLE_CLI=0 -e PHP_OPCACHE_ENABLE_FILE_OVERRIDE=1 -e PHP_OPCACHE_FORCE_RESTART_TIMEOUT=55
  -e PHP_OPCACHE_INTERNED_STRINGS_BUFFER=16 -e PHP_OPCACHE_JIT=tracing -e PHP_OPCACHE_JIT_BUFFER_SIZE=32M
  -e PHP_OPCACHE_MAX_ACCELERATED_FILES=10007 -e PHP_OPCACHE_MEMORY_CONSUMPTION=128
  -e PHP_OPCACHE_PRELOAD=/var/www/html/vendor/autoload.php -e PHP_OPCACHE_PRELOAD_USER=www-data
  -e PHP_OPCACHE_REVALIDATE_FREQ=9 -e PHP_OPCACHE_SAVE_COMMENTS=0 -e PHP_OPCACHE_VALIDATE_TIMESTAMPS=1
  -e PHP_OPEN_BASEDIR=/var/www/html:/tmp:/usr/local:/etc/frankenphp -e PHP_POST_MAX_SIZE=77M -e PHP_REALPATH_CACHE_SIZE=8M
  -e PHP_REALPATH_CACHE_TTL=66 -e PHP_SESSION_COOKIE_HTTPONLY=Off -e PHP_SESSION_COOKIE_SECURE=1
  -e PHP_SESSION_UPLOAD_PROGRESS_ENABLED=1 -e PHP_UPLOAD_MAX_FILE_SIZE=55M -e PHP_ZEND_DETECT_UNICODE=1
  -e PHP_ZEND_MULTIBYTE=On
)
php_read "${overrides[@]}" > "$work/php-overrides" || fail "cannot read PHP overrides"
printf '%s\n' "${overrides[@]}" | grep -v '^-e$' | sed 's/^/E /' > "$work/php-override-values"
python3 - "$work/php" "$work/php-overrides" "$work/php-override-values" > "$work/php-override-report" <<'PY'
import sys
def norm(v):
    v = v.strip().strip("'"); low = v.lower()
    if low in ("", "0", "off", "false", "no"): return "false"
    if low in ("1", "on", "true", "yes"): return "true"
    return v
rows = [l.rstrip("\n").split("|") for l in open(sys.argv[1])]
got = dict(l.rstrip("\n").split("=", 1) for l in open(sys.argv[2]) if "=" in l)
want = dict(l[2:].rstrip("\n").split("=", 1) for l in open(sys.argv[3]))
for var, key, _ in rows:
    if var not in want:
        print(f"FAIL {var}: no override value in compat.sh"); continue
    if norm(got.get(key, "<missing>")) != norm(want[var]):
        print(f"FAIL {var}: {key} is {got.get(key)!r} with the variable set to {want[var]!r}")
    else:
        print(f"OK {var}")
PY
for report in "$work/php-default-report" "$work/php-override-report"; do
  grep '^FAIL ' "$report" | sed 's/^FAIL /FAIL: /'
  failures=$((failures + $(grep -c '^FAIL ' "$report")))
done
while read -r _ var; do
  grep -qx "OK $var" "$work/php-override-report" && note "$var"
done < <(grep '^OK ' "$work/php-default-report")
pass "PHP settings checked through ini_get()"


web="$(start -e SHOW_WELCOME_MESSAGE=true)"
if wait_up "$web"; then
  p="$(port_of "$web")"
  h="$(headers "http://127.0.0.1:$p/up")"
  grep -qi '^x-frame-options: SAMEORIGIN' <<< "$h" && grep -qi '^x-content-type-options: nosniff' <<< "$h" \
    && grep -qi '^referrer-policy: strict-origin-when-cross-origin' <<< "$h" \
    && pass "security headers" || fail "security headers missing"
  grep -qiE '^(server|x-powered-by):' <<< "$h" && fail "Server or X-Powered-By header present" || pass "no server identification headers"
  for path in /.env /app.log /dump.sql /index.php.bak /storage/evil.php; do
    [ "$(code "http://127.0.0.1:$p$path")" = 403 ] || fail "$path is not refused with 403"
  done
  [ "$(code "http://127.0.0.1:$p/.well-known/missing")" = 403 ] && fail "/.well-known/ is refused"
  pass "sensitive paths refused, /.well-known/ allowed"
  logs="$(docker logs "$web" 2>&1)"
  grep -q 'encortomx/php' <<< "$logs" && { pass "welcome banner shown"; note SHOW_WELCOME_MESSAGE; } || fail "no welcome banner with SHOW_WELCOME_MESSAGE=true"
else
  fail "the app did not start"
fi

quiet="$(start -e SHOW_WELCOME_MESSAGE=false)"
wait_up "$quiet" && ! grep -q 'encortomx/php' <<< "$(docker logs "$quiet" 2>&1)" && pass "no banner with SHOW_WELCOME_MESSAGE=false" || fail "banner shown with SHOW_WELCOME_MESSAGE=false"

remote_addr() { curl -s -m 5 -H 'X-Forwarded-For: 203.0.113.7' "http://127.0.0.1:$(port_of "$1")/whoami" | python3 -c 'import json,sys; print(json.load(sys.stdin)["remote_addr"])'; }
for tp in cloudflare local; do
  c="$(start -e TRUSTED_PROXY=$tp)"
  wait_up "$c" && [ "$(remote_addr "$c")" = 203.0.113.7 ] && pass "TRUSTED_PROXY=$tp trusts the private peer" || fail "TRUSTED_PROXY=$tp does not pass the forwarded address"
done
c="$(start -e TRUSTED_PROXY=off)"
wait_up "$c" && [ "$(remote_addr "$c")" != 203.0.113.7 ] && pass "TRUSTED_PROXY=off ignores X-Forwarded-For" || fail "TRUSTED_PROXY=off trusted X-Forwarded-For"
c="$(start -e TRUSTED_PROXY=sucuri)"
wait_up "$c" && pass "TRUSTED_PROXY=sucuri starts" || fail "TRUSTED_PROXY=sucuri does not start"
note TRUSTED_PROXY

c="$(start -e CADDY_HTTP_PORT=8081 -- php artisan octane:start --server=frankenphp --host=0.0.0.0 --port=8081 --caddyfile=/etc/frankenphp/Caddyfile --admin-port=2019)"
wait_up "$c" 8081 && pass "CADDY_HTTP_PORT moves the listener" && note CADDY_HTTP_PORT || fail "CADDY_HTTP_PORT=8081 is not served"

c="$(start -e CADDY_SERVER_ROOT=/tmp)"
if wait_up "$c" 8080 /healthcheck; then
  [ "$(code "http://127.0.0.1:$(port_of "$c")/robots.txt")" = 404 ] && pass "CADDY_SERVER_ROOT changes the document root" && note CADDY_SERVER_ROOT || fail "CADDY_SERVER_ROOT is ignored"
else fail "the app did not start with CADDY_SERVER_ROOT"; fi

c="$(start -e LOG_OUTPUT_LEVEL=debug)"
if wait_up "$c"; then
  curl -s -m 5 "http://127.0.0.1:$(port_of "$c")/ini?keys=display_errors" | grep -qE '"display_errors":"(1|On|on)"' \
    && pass "LOG_OUTPUT_LEVEL=debug shows PHP errors" && note LOG_OUTPUT_LEVEL || fail "LOG_OUTPUT_LEVEL=debug does not change PHP"
fi
# Octane sets its own CADDY_SERVER_LOG_LEVEL (from --log-level), so the logging
# variables are checked with FrankenPHP serving the app directly.
c="$(start -e CADDY_SERVER_LOG_LEVEL=INFO -e CADDY_LOG_FORMAT=json -- frankenphp run --config /etc/frankenphp/Caddyfile)"
if wait_up "$c" 8080 /robots.txt; then
  curl -s -o /dev/null "http://127.0.0.1:$(port_of "$c")/robots.txt?compat=json"; sleep 1
  line="$(grep -F 'compat=json' <<< "$(docker logs "$c" 2>&1)" | head -n1)"
  python3 -c 'import json, sys; json.loads(sys.argv[1])' "$line" 2>/dev/null \
    && pass "CADDY_SERVER_LOG_LEVEL=INFO logs requests as JSON (CADDY_LOG_FORMAT)" && note CADDY_SERVER_LOG_LEVEL && note CADDY_LOG_FORMAT \
    || fail "no JSON access log with CADDY_SERVER_LOG_LEVEL=INFO and CADDY_LOG_FORMAT=json"
fi
c="$(start -e CADDY_SERVER_LOG_LEVEL=INFO -e CADDY_LOG_OUTPUT=discard -- frankenphp run --config /etc/frankenphp/Caddyfile)"
if wait_up "$c" 8080 /robots.txt; then
  curl -s -o /dev/null "http://127.0.0.1:$(port_of "$c")/robots.txt?compat=discard"; sleep 1
  grep -qF 'compat=discard' <<< "$(docker logs "$c" 2>&1)" && fail "CADDY_LOG_OUTPUT=discard still logs" || { pass "CADDY_LOG_OUTPUT routes the log"; note CADDY_LOG_OUTPUT; }
fi

snippet="$work/snippet.caddyfile"
printf 'header X-Snippet yes\n' > "$snippet"
c="$(start -v "$snippet:/etc/frankenphp/caddyfile-server.d/test.caddyfile:ro,Z")"
wait_up "$c" && grep -qi '^x-snippet: yes' <<< "$(headers "http://127.0.0.1:$(port_of "$c")/up")" && pass "caddyfile-server.d snippets apply" || fail "caddyfile-server.d snippet ignored"

# Without Octane: FrankenPHP serves the app with the image's Caddyfile directly.
plain=(-- frankenphp run --config /etc/frankenphp/Caddyfile)
c="$(start -e CADDY_ADMIN=localhost:2019 -e CADDY_GLOBAL_OPTIONS='grace_period 7s' -e 'FRANKENPHP_CONFIG=num_threads 3' \
  -e 'CADDY_SERVER_EXTRA_DIRECTIVES=header X-Extra yes' -e 'CADDY_PHP_SERVER_OPTIONS=env COMPAT_VAR from-php-server' "${plain[@]}")"
if wait_up "$c" 8080 /whoami; then
  cfg="$(docker exec "$c" curl -s -m 5 http://localhost:2019/config/)"
  grep -q '"grace_period":7000000000' <<< "$cfg" && pass "CADDY_ADMIN and CADDY_GLOBAL_OPTIONS" && note CADDY_ADMIN && note CADDY_GLOBAL_OPTIONS || fail "admin API or global options missing"
  grep -q '"num_threads":3' <<< "$cfg" && pass "FRANKENPHP_CONFIG" && note FRANKENPHP_CONFIG || fail "FRANKENPHP_CONFIG ignored"
  p="$(port_of "$c")"
  grep -qi '^x-extra: yes' <<< "$(headers "http://127.0.0.1:$p/up")" && pass "CADDY_SERVER_EXTRA_DIRECTIVES" && note CADDY_SERVER_EXTRA_DIRECTIVES || fail "CADDY_SERVER_EXTRA_DIRECTIVES ignored"
  curl -s "http://127.0.0.1:$p/whoami" | grep -q '"compat_var":"from-php-server"' && pass "CADDY_PHP_SERVER_OPTIONS" && note CADDY_PHP_SERVER_OPTIONS || fail "CADDY_PHP_SERVER_OPTIONS ignored"
else fail "FrankenPHP without Octane did not start"; fi
c="$(start "${plain[@]}")"
wait_up "$c" 8080 /whoami && docker exec "$c" curl -s -m 3 http://localhost:2019/config/ > /dev/null && fail "admin API answers with CADDY_ADMIN=off" || pass "admin API off by default"

c="$(start -e CADDY_HTTP_SERVER_ADDRESS=http://localhost "${plain[@]}")"
if wait_up "$c" 8080 /healthcheck; then :; fi
p="$(port_of "$c")"
# Caddy answers an unknown host with an empty 200, so compare the bodies.
[ -n "$(curl -s -m 5 -H 'Host: localhost' "http://127.0.0.1:$p/robots.txt")" ] && [ -z "$(curl -s -m 5 -H 'Host: example.test' "http://127.0.0.1:$p/robots.txt")" ] \
  && pass "CADDY_HTTP_SERVER_ADDRESS limits the site address" && note CADDY_HTTP_SERVER_ADDRESS || fail "CADDY_HTTP_SERVER_ADDRESS ignored"

c="$(start -e MERCURE_ENABLED=true -e MERCURE_PUBLISHER_JWT_KEY=compat-publisher-key-at-least-256-bits-long!! \
  -e MERCURE_SUBSCRIBER_JWT_KEY=compat-subscriber-key-at-least-256-bits-long! -e MERCURE_PUBLISHER_JWT_ALG=HS256 \
  -e MERCURE_SUBSCRIBER_JWT_ALG=HS256 -e 'MERCURE_EXTRA_DIRECTIVES=anonymous' -e MERCURE_TRUSTED_ISSUERS=https://localhost)"
if wait_up "$c"; then
  [ "$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://127.0.0.1:$(port_of "$c")/.well-known/mercure?match=https://example.test/compat")" = 200 ] \
    && { pass "Mercure hub with MERCURE_* settings"; for v in MERCURE_ENABLED MERCURE_PUBLISHER_JWT_KEY MERCURE_SUBSCRIBER_JWT_KEY MERCURE_PUBLISHER_JWT_ALG MERCURE_SUBSCRIBER_JWT_ALG MERCURE_EXTRA_DIRECTIVES MERCURE_TRUSTED_ISSUERS; do note "$v"; done; } \
    || fail "Mercure hub does not answer with MERCURE_ENABLED=true"
fi

# --- coverage: every supported row has a test
while IFS='|' read -r name default status covered notes; do
  [ "$status" = supported ] || [ "$status" = "builder only" ] || { fail "$name has an unknown status '$status'"; continue; }
  if [ "$covered" = test/compat.sh ]; then
    [ -n "${asserted[$name]-}" ] || fail "$name has no assertion in test/compat.sh"
  elif [ ! -f "$root/$covered" ]; then
    fail "$name is covered by $covered, which does not exist"
  elif ! grep -qF "$name" "$root/$covered"; then
    fail "$name is not named in $covered"
  fi
done < "$work/rows"

finish
