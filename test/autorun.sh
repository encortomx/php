#!/usr/bin/env bash
# Laravel automations, as in serversideup/php: off by default (AUTORUN_ENABLED);
# storage link, migrations and caches when on; each step's variable; a failing
# step stops the container before its command runs.
# Usage: autorun.sh APP_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
app="${1:?usage: autorun.sh APP_IMAGE}"
require_memory
remove_stale_containers

net="php-autorun-$$"
key="base64:$(head -c 32 /dev/urandom | base64)"
tm="rw,mode=1777"
trap 'remove_run_containers; docker network rm "$net" > /dev/null 2>&1' EXIT
docker network create "$net" > /dev/null || exit 2

TEST_CONTAINER_MEMORY=256m run_container --network "$net" --network-alias postgres \
  -e POSTGRES_USER=app -e POSTGRES_PASSWORD=app -e POSTGRES_DB=app docker.io/library/postgres:17-alpine > /dev/null || exit 2
TEST_CONTAINER_MEMORY=384m run_container --network "$net" --network-alias mariadb \
  -e MARIADB_USER=app -e MARIADB_PASSWORD=app -e MARIADB_DATABASE=app -e MARIADB_ROOT_PASSWORD=root \
  docker.io/library/mariadb:11 > /dev/null || exit 2
pg() { docker exec "$(docker ps -q --filter "label=$test_label=$test_run" --filter ancestor=docker.io/library/postgres:17-alpine)" psql -U app -d app -tAc "$1" 2>/dev/null; }
my() { docker exec "$(docker ps -q --filter "label=$test_label=$test_run" --filter ancestor=docker.io/library/mariadb:11)" mariadb -uapp -papp app -sNe "$1" 2>/dev/null; }
reset_databases() {
  pg 'DROP SCHEMA public CASCADE; CREATE SCHEMA public;' > /dev/null
  my 'DROP DATABASE IF EXISTS app; CREATE DATABASE app;' > /dev/null
}

# Runs the app with a short command after the automations; sets $rc and $logs.
run_app() {
  local cid
  cid="$(run_container --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:$tm" --tmpfs "/var/www/html/storage:$tm" --tmpfs "/var/www/html/bootstrap/cache:$tm" \
    -e APP_KEY="$key" -e DB_CONNECTION=pgsql "$@" "$app" php -r 'echo "command-ran\n";')"
  rc="$(timeout 120 docker wait "$cid" 2>/dev/null || echo timeout)"
  logs="$(docker logs "$cid" 2>&1)"
  stop_container "$cid"
}
ran() { grep -q '^command-ran$' <<< "$logs"; }
says() { grep -qF -- "$1" <<< "$logs"; }

# Default: nothing runs.
run_app
ran && [ -z "$(pg 'SELECT 1 FROM migrations LIMIT 1')" ] && pass "AUTORUN_ENABLED defaults to off" || fail "automations ran without AUTORUN_ENABLED"

# A Postgres created together with the app is still initialising when the
# automations reach it, so they must wait.
late="$(TEST_CONTAINER_MEMORY=256m run_container --network "$net" --network-alias postgres-late \
  -e POSTGRES_USER=app -e POSTGRES_PASSWORD=app -e POSTGRES_DB=app docker.io/library/postgres:17-alpine)"
run_app -e AUTORUN_ENABLED=true -e AUTORUN_DEBUG=true -e DB_HOST=postgres-late
migrated="$(docker exec "$late" psql -U app -d app -tAc 'SELECT count(*) FROM migrations' 2>/dev/null)"
stop_container "$late"
if ran && [ "${migrated:-0}" -gt 0 ] 2>/dev/null; then
  pass "AUTORUN_ENABLED waits for the database and migrates"
else
  fail "AUTORUN_ENABLED=true did not migrate (exit $rc)"; sed 's/^/  log: /' <<< "$logs" | tail -8
fi
says "is not ready" && pass "the automations waited while the database started" || fail "the automations did not wait for the database"
says "AUTORUN_LARAVEL_MIGRATION_TIMEOUT" && pass "AUTORUN_DEBUG prints the settings" || fail "AUTORUN_DEBUG printed nothing"

run_app -e AUTORUN_ENABLED=true
ran && [ "$(pg 'SELECT count(*) FROM migrations')" -gt 0 ] 2>/dev/null && pass "the main database is migrated" || fail "the main database was not migrated (exit $rc)"
says "php artisan optimize" && pass "AUTORUN_LARAVEL_OPTIMIZE runs optimize by default" || fail "optimize did not run"
says "storage link" && pass "AUTORUN_LARAVEL_STORAGE_LINK handles the existing link" || fail "no storage link step"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_ISOLATION=true
ran && says "--isolated" && pass "AUTORUN_LARAVEL_MIGRATION_ISOLATION adds --isolated once the migrations table exists" || fail "no --isolated on the second start"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_DATABASE=pgsql,mysql
ran && [ "$(my 'SELECT count(*) FROM migrations')" -gt 0 ] 2>/dev/null && pass "AUTORUN_LARAVEL_MIGRATION_DATABASE migrates every listed connection" || fail "mysql was not migrated (exit $rc)"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_SEED=true
ran && [ "$(pg 'SELECT count(*) FROM compat_seeds')" -ge 1 ] 2>/dev/null && pass "AUTORUN_LARAVEL_MIGRATION_SEED seeds" || fail "AUTORUN_LARAVEL_MIGRATION_SEED did not seed"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_MODE=fresh
ran && says "migrate:fresh" && [ "$(pg 'SELECT count(*) FROM compat_seeds')" = 0 ] && pass "AUTORUN_LARAVEL_MIGRATION_MODE=fresh" || fail "migrate:fresh did not run"
run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_MODE=refresh
ran && says "migrate:refresh" && pass "AUTORUN_LARAVEL_MIGRATION_MODE=refresh" || fail "migrate:refresh did not run"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_FORCE=false
! ran && ! grep -qE 'artisan migrate.*--force' <<< "$logs" && pass "AUTORUN_LARAVEL_MIGRATION_FORCE=false drops --force (production refuses)" || fail "AUTORUN_LARAVEL_MIGRATION_FORCE=false still forced"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION=false
ran && ! says "artisan migrate" && pass "AUTORUN_LARAVEL_MIGRATION=false skips migrations" || fail "migrations ran with AUTORUN_LARAVEL_MIGRATION=false"

# From empty databases, so the failing migration is still pending.
reset_databases
run_app -e AUTORUN_ENABLED=true -e COMPAT_FAIL_MIGRATION=1
! ran && [ "$rc" != 0 ] && pass "a failing migration stops the container before its command" || fail "a failing migration did not stop the container (exit $rc)"
reset_databases

started="$(date +%s)"
run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_TIMEOUT=3 -e DB_HOST=nowhere
elapsed=$(( $(date +%s) - started ))
! ran && [ "$elapsed" -lt 60 ] && pass "AUTORUN_LARAVEL_MIGRATION_TIMEOUT gives up on an unreachable database" || fail "timeout not honoured (${elapsed}s, exit $rc)"
run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_MIGRATION_SKIP_DB_CHECK=true -e DB_HOST=nowhere
! ran && ! says "Waiting for" && pass "AUTORUN_LARAVEL_MIGRATION_SKIP_DB_CHECK migrates without waiting" || fail "AUTORUN_LARAVEL_MIGRATION_SKIP_DB_CHECK still waited"

run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_VIEW_CACHE=false
ran && says "optimize --except=views" && pass "a cache turned off is excepted from optimize" || fail "AUTORUN_LARAVEL_VIEW_CACHE=false not excepted"
run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_OPTIMIZE=false -e AUTORUN_LARAVEL_ROUTE_CACHE=false \
  -e AUTORUN_LARAVEL_VIEW_CACHE=false -e AUTORUN_LARAVEL_EVENT_CACHE=false -e AUTORUN_LARAVEL_CONFIG_CACHE=true
ran && says "config:cache" && ! says "route:cache" && ! says "view:cache" && ! says "event:cache" \
  && pass "without optimize, each cache follows its variable" || fail "individual caches did not follow their variables"
run_app -e AUTORUN_ENABLED=true -e AUTORUN_LARAVEL_STORAGE_LINK=false -e AUTORUN_LARAVEL_MIGRATION=false
ran && ! says "storage link" && pass "AUTORUN_LARAVEL_STORAGE_LINK=false skips the link" || fail "storage link step ran when turned off"

run_app -e AUTORUN_ENABLED=true -e DISABLE_DEFAULT_CONFIG=true
ran && ! says "artisan" && pass "DISABLE_DEFAULT_CONFIG turns the automations off" || fail "automations ran with DISABLE_DEFAULT_CONFIG=true"

run_app -e AUTORUN_ENABLED=true -e APP_BASE_DIR=/tmp
! ran && says "artisan" && pass "a missing Laravel app stops the automations" || fail "no error without a Laravel app (exit $rc)"
run_app -e AUTORUN_ENABLED=true -e APP_BASE_DIR=/tmp -e AUTORUN_LARAVEL_SKIP_IF_NOT_FOUND=true
ran && pass "AUTORUN_LARAVEL_SKIP_IF_NOT_FOUND skips a missing app" || fail "AUTORUN_LARAVEL_SKIP_IF_NOT_FOUND did not skip"

finish
