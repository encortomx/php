#!/usr/bin/env bash
# README contract: every section a user needs is there, and its examples work:
# the app Dockerfile builds against the images under test, the Compose example
# brings the app up healthy, and the Kubernetes manifests pass schema validation.
# Examples are the fenced blocks right after <!-- example: NAME --> markers.
# Usage: readme.sh RUNTIME_IMAGE BUILDER_IMAGE SOURCE_APP_IMAGE
# FIXTURE_BUILD overrides the build command, as in build-fixture.sh.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"
runtime="${1:?usage: readme.sh RUNTIME BUILDER SOURCE_APP}"
builder="${2:?usage: readme.sh RUNTIME BUILDER SOURCE_APP}"
source_app="${3:?usage: readme.sh RUNTIME BUILDER SOURCE_APP}"
readme="$(cd "$here/.." && pwd)/README.md"
kubeconform="ghcr.io/yannh/kubeconform:v0.7.0@sha256:85dbef6b4b312b99133decc9c6fc9495e9fc5f92293d4ff3b7e1b30f5611823c"
require_memory
remove_stale_containers

work="$(mktemp -d)"
project="php-readme-$$"
tag="$(fixture_tag php-readme-app:test)"
cleanup() {
  [ -f "$work/compose.yaml" ] && docker compose -p "$project" -f "$work/compose.yaml" -f "$work/override.yaml" down -v > /dev/null 2>&1
  remove_run_containers
  docker rmi -f "$tag" > /dev/null 2>&1
  rm -rf "$work"
}
trap cleanup EXIT

[ -f "$readme" ] || { fail "README.md is missing"; finish; }

for heading in "What's inside" "Tags and digests" "Quick start with Docker" "Building your app image" \
  "Docker Compose" "Kubernetes and k3s" "Roles and health checks" "Adding PHP extensions" \
  "Running as another user" "Configuration" "HTTPS" "Laravel automations" "Mercure" "Debugging" \
  "Verifying the image" "Differences from serversideup/php" "License"; do
  grep -qxF "## $heading" "$readme" || fail "README has no section '## $heading'"
done
grep -qF "docs/compat.md" "$readme" && pass "README links the variable matrix" || fail "README does not link docs/compat.md"

example() { # NAME FILE -> writes the block after <!-- example: NAME -->
  awk -v marker="<!-- example: $1 -->" '
    $0 == marker { armed = 1; next }
    armed && /^```/ && !inside { inside = 1; next }
    inside && /^```/ { exit }
    inside { print }
  ' "$readme" > "$2"
  [ -s "$2" ]
}
for name in dockerfile compose kubernetes; do
  example "$name" "$work/$name" || fail "README has no '$name' example"
done
[ "$failures" -gt 0 ] && finish

if docker run --rm -i "$kubeconform" -strict -summary - < "$work/kubernetes" > "$work/kubeconform.log" 2>&1; then
  pass "the Kubernetes example passes kubeconform -strict"
else
  fail "the Kubernetes example fails kubeconform: $(tail -n 3 "$work/kubeconform.log")"
fi

# Build the README's Dockerfile on a Laravel app, with the images under test.
mkdir -p "$work/ctx"
cid="$(docker create "$source_app" /none)"
docker cp "$cid:/var/www/html/." "$work/ctx/" > /dev/null 2>&1
docker rm -f "$cid" > /dev/null
rm -rf "$work/ctx/vendor" "$work/ctx/public/storage"
sed -e "s|ghcr.io/encortomx/php:8.5-builder|$builder|g" -e "s|ghcr.io/encortomx/php:8.5|$runtime|g" \
  "$work/dockerfile" > "$work/ctx/Dockerfile"
# shellcheck disable=SC2086
if ${FIXTURE_BUILD:-docker build --load} -q -t "$tag" "$work/ctx" > "$work/build.log" 2>&1; then
  pass "the README Dockerfile builds an app image"
else
  fail "the README Dockerfile does not build: $(tail -n 5 "$work/build.log")"; finish
fi

# Bring the Compose example up with this app, capped for the test machine.
# The README asks for these two in the environment.
export APP_KEY="base64:$(head -c 32 /dev/urandom | base64)" DB_PASSWORD="readme-$$"
sed "s|registry.example.com/my-app:1.0.0|$tag|g" "$work/compose" > "$work/compose.yaml"
{
  echo "services:"
  for service in $(docker compose -f "$work/compose.yaml" config --services); do
    printf '  %s:\n    cpus: 2\n    mem_limit: 1g\n    labels:\n      %s: "%s"\n' "$service" "$test_label" "$test_run"
    # A random local port instead of the example's 8080, which may be taken.
    [ "$service" = app ] && printf '    ports: !override\n      - "127.0.0.1::8080"\n'
  done
} > "$work/override.yaml"
if docker compose -p "$project" -f "$work/compose.yaml" -f "$work/override.yaml" up -d > "$work/compose.log" 2>&1; then
  ok_all=1
  for service in $(docker compose -f "$work/compose.yaml" config --services); do
    id="$(docker compose -p "$project" -f "$work/compose.yaml" -f "$work/override.yaml" ps -q "$service")"
    has_check="$(docker inspect -f '{{if .State.Health}}yes{{end}}' "$id" 2>/dev/null)"
    [ "$has_check" = yes ] || continue
    status=""
    for _ in $(seq 1 60); do
      status="$(docker inspect -f '{{.State.Health.Status}}' "$id" 2>/dev/null)"
      [ "$status" = healthy ] && break
      sleep 2
    done
    [ "$status" = healthy ] || { fail "compose service $service is $status"; ok_all=0; }
  done
  port="$(docker compose -p "$project" -f "$work/compose.yaml" -f "$work/override.yaml" port app 8080 | sed 's/.*://')"
  [ "$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$port/up")" = 200 ] || { fail "compose app /up does not answer"; ok_all=0; }
  [ "$ok_all" = 1 ] && pass "the Compose example comes up healthy and serves /up"
else
  fail "the Compose example does not start: $(tail -n 5 "$work/compose.log")"
fi

finish
