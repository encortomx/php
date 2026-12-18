#!/usr/bin/env bash
# Installs a pre-push hook that runs the privacy guard over the whole history.
# The names list lives outside the repo; PRIVATE_NAMES_FILE overrides its path.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
hook="$(git rev-parse --git-path hooks)/pre-push"
cat > "$hook" <<'HOOK'
#!/bin/sh
root="$(git rev-parse --show-toplevel)"
exec "$root/test/privacy.sh" --names "${PRIVATE_NAMES_FILE:-$HOME/.config/encortomx-php/private-names}"
HOOK
chmod 755 "$hook"
echo "pre-push hook installed in $hook (repo: $root)"
