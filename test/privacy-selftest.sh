#!/usr/bin/env bash
# Proves the privacy guard finds a leak without printing it, passes a clean history,
# and fails closed when the names list is missing, empty or unreadable.
set -euo pipefail

guard="$(cd "$(dirname "$0")" && pwd)/privacy.sh"
fake_name="Zorblax-Internal"
work="$(mktemp -d)"
trap 'chmod -R u+rwx "$work" 2>/dev/null; rm -rf "$work"' EXIT

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -x "$guard" ] || fail "guard not found or not executable: $guard"

names="$work/names"
printf '# comment line\n%s\n' "$fake_name" > "$names"

repo="$work/repo"
git init -q "$repo"
git -C "$repo" -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false \
  commit -q --allow-empty -m "chore: start"
echo "hello" > "$repo/clean.txt"
git -C "$repo" add clean.txt
git -C "$repo" -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false \
  commit -q -m "feat: add clean file"

run_guard() { (cd "$repo" && "$guard" --names "$1") > "$work/out" 2>&1; echo $?; }

[ "$(run_guard "$names")" = 0 ] || fail "clean history must exit 0"

echo "uses zorblax-internal here" > "$repo/leak.txt"
git -C "$repo" add leak.txt
git -C "$repo" -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false \
  commit -q -m "feat: add file"
[ "$(run_guard "$names")" = 1 ] || fail "a leaked name in a file must exit 1"
grep -qi "zorblax" "$work/out" && fail "guard output must never contain the matched name"
grep -q "leak.txt" "$work/out" || fail "guard must report the file path"

git -C "$repo" rm -q leak.txt
git -C "$repo" -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false \
  commit -q -m "chore: remove file"
[ "$(run_guard "$names")" = 1 ] || fail "a name that only lives in history must still exit 1"

meta="$work/meta"
git init -q "$meta"
git -C "$meta" -c user.name=tester -c user.email=zorblax-internal@example.invalid -c commit.gpgsign=false \
  commit -q --allow-empty -m "chore: start"
out=$( (cd "$meta" && "$guard" --names "$names") 2>&1 ) && rc=0 || rc=$?
[ "$rc" = 1 ] || fail "a name in commit metadata must exit 1"
echo "$out" | grep -qi "zorblax" && fail "metadata report must not contain the name"

[ "$(run_guard "$work/missing")" = 2 ] || fail "a missing names file must exit 2"
printf '# only comments\n\n' > "$work/empty"
[ "$(run_guard "$work/empty")" = 2 ] || fail "an empty names file must exit 2"
cp "$names" "$work/unreadable"; chmod 000 "$work/unreadable"
[ "$(run_guard "$work/unreadable")" = 2 ] || fail "an unreadable names file must exit 2"

echo "privacy selftest: ok"
