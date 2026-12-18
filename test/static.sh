#!/usr/bin/env bash
# Static checks on the runtime filesystem: minimal tool set, no setuid, nothing
# writable outside the allowed paths, every Debian package visible, current and
# carrying its copyright file.
# Usage: static.sh RUNTIME_IMAGE BUILDER_IMAGE
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/lib.sh"

runtime="${1:?usage: static.sh RUNTIME_IMAGE BUILDER_IMAGE}"
builder="${2:?usage: static.sh RUNTIME_IMAGE BUILDER_IMAGE}"

allowed_tool_packages="dash curl procps sleepenh tini"
allowed_local_bin='^(frankenphp|php|entrypoint|healthcheck|healthcheck-[a-z]+|laravel-automations)$'
forbidden="apt apt-get dpkg bash busybox ls cat"
writable_ok='^(tmp|var/www/html/storage|var/www/html/bootstrap/cache|data|config)(/|$)'

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export_rootfs "$runtime" "$work/rootfs.tar" || exit 2
tar --numeric-owner -tvf "$work/rootfs.tar" > "$work/listing" || exit 2
mkdir -p "$work/fs"
tar -xf "$work/rootfs.tar" -C "$work/fs" --wildcards 'etc/passwd' 'var/lib/dpkg/status.d/*' 2>/dev/null

# listing columns: mode owner/group size date time path [-> target | link to target]
awk '{ path=$6; for (i=7; i<=NF; i++) path=path" "$i; print $1 "\t" $2 "\t" path }' "$work/listing" > "$work/entries"
# grep -q on a file, never at the end of a pipe: with pipefail, an early exit of
# grep -q kills the writer with SIGPIPE and the match reads as a failure.
cut -f3 "$work/entries" > "$work/paths"

bin_re='^(usr/)?(local/)?s?bin/'
for b in $forbidden; do
  if grep -qE "${bin_re}${b}( |$)" "$work/paths"; then fail "forbidden binary present: $b"; else pass "no $b"; fi
done

if grep -qE $'\t''(usr/)?bin/sh -> dash$' "$work/entries"; then pass "/bin/sh is dash"; else fail "/bin/sh is not a link to dash"; fi

status_dir="$work/fs/var/lib/dpkg/status.d"
owned="$work/owned"
: > "$owned"
if [ -d "$status_dir" ]; then
  for pkg in $allowed_tool_packages; do
    [ -f "$status_dir/$pkg.md5sums" ] && awk '{print $2}' "$status_dir/$pkg.md5sums" >> "$owned"
  done
else
  fail "no var/lib/dpkg/status.d: packages are invisible to the scanner"
fi

while IFS=$'\t' read -r mode owner path; do
  name="${path%% *}"
  case "$mode" in d*) continue ;; esac
  echo "$name" | grep -qE "$bin_re" || continue
  base="${name##*/}"
  if echo "$name" | grep -qE '^usr/local/bin/'; then
    echo "$base" | grep -qE "$allowed_local_bin" || fail "unexpected executable in usr/local/bin: $base"
    continue
  fi
  case "$mode" in l*|h*) target="${path##* }"; base="${target##*/}" ;; esac
  grep -qE "(^|/)s?bin/${base}$" "$owned" || fail "executable outside the allowed tool packages: $name"
done < "$work/entries"

while IFS=$'\t' read -r mode owner path; do
  case "${mode:3:1}${mode:6:1}" in *s*|*S*) fail "setuid or setgid file: ${path%% *}" ;; esac
done < "$work/entries"
pass "setuid/setgid scan done"

while IFS=$'\t' read -r mode owner path; do
  name="${path%% *}"
  case "$mode" in l*) continue ;; esac
  uid="${owner%%/*}"
  if [ "$uid" = 33 ] || { [ "${mode:8:1}" = w ] && [ "${mode:9:1}" != t ]; }; then
    echo "$name" | grep -qE "$writable_ok" || fail "writable by the app user outside the allowed paths: $name"
  fi
done < "$work/entries"
pass "writable-path scan done"

if grep -qE '^www-data:x:33:33:[^:]*:[^:]*:/usr/sbin/nologin$' "$work/fs/etc/passwd" 2>/dev/null; then
  pass "www-data is 33:33 with nologin"
else
  fail "www-data is not 33:33 with shell /usr/sbin/nologin"
fi

for f in etc/ld.so.cache etc/ssl/certs/ca-certificates.crt usr/share/licenses/php usr/share/licenses/frankenphp usr/share/licenses/this-image; do
  if grep -qx "$f" "$work/paths"; then pass "$f present"; else fail "$f missing"; fi
done

if [ -d "$status_dir" ]; then
  : > "$work/versions"
  for control in "$status_dir"/*; do
    case "$control" in *.md5sums) continue ;; esac
    pkg="$(awk -F': ' '/^Package:/{print $2; exit}' "$control")"
    ver="$(awk -F': ' '/^Version:/{print $2; exit}' "$control")"
    echo "$pkg $ver" >> "$work/versions"
    doc="usr/share/doc/$pkg"
    if grep -qx "$doc/copyright" "$work/paths"; then
      :
    elif link="$(grep -F $'\t'"$doc -> " "$work/entries" | head -1)" && [ -n "$link" ]; then
      target="${link##* -> }"
      grep -qx "usr/share/doc/${target##*/}/copyright" "$work/paths" || fail "no copyright file for $pkg"
    else
      fail "no copyright file for $pkg"
    fi
  done
  pkgs="$(cut -d' ' -f1 "$work/versions" | tr '\n' ' ')"
  # shellcheck disable=SC2086
  if docker run --rm --entrypoint sh "$builder" -c "apt-get update -qq >/dev/null 2>&1 && apt-cache policy $pkgs" > "$work/policy" 2>/dev/null; then
    while read -r pkg ver; do
      cand="$(awk -v p="$pkg:" '$1==p {f=1; next} f && /Candidate:/ {print $2; exit}' "$work/policy")"
      [ "$cand" = "$ver" ] || fail "$pkg is $ver, the current candidate is ${cand:-unknown}"
    done < "$work/versions"
    pass "package versions compared with the builder's candidates"
  else
    fail "cannot read candidate versions from the builder"
  fi
fi

finish
