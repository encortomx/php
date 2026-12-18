#!/usr/bin/env bash
# Deletes old package versions: dated tags after 12 months and staging tags after
# 2 days. Never touches a version that carries a line tag (8.5, 8.4, …-builder),
# nor untagged versions, which multi-arch images reference.
# Usage: cleanup-tags.sh   (GH_TOKEN, ORG and PACKAGE in the env; DRY_RUN=true lists only)
set -euo pipefail
org="${ORG:-encortomx}"
package="${PACKAGE:-php}"
dry_run="${DRY_RUN:-true}"

gh api --paginate "/orgs/$org/packages/container/$package/versions" > /tmp/versions.json
python3 - "$dry_run" > /tmp/cleanup-plan.txt <<'PY'
import json, re, sys
from datetime import datetime, timedelta, timezone
now = datetime.now(timezone.utc)
line = re.compile(r"^\d+\.\d+(-builder)?$")
dated = re.compile(r"-(\d{8})\.\d+$")
versions = json.load(open("/tmp/versions.json"))
for v in versions:
    tags = v["metadata"]["container"]["tags"]
    if not tags:
        continue
    if any(line.match(t) for t in tags):
        print(f"keep {v['name']} {' '.join(tags)} (line tag)")
        continue
    created = datetime.fromisoformat(v["created_at"].replace("Z", "+00:00"))
    old_dated = all(dated.search(t) for t in tags) and now - created > timedelta(days=365)
    old_staging = all(t.startswith("staging-") for t in tags) and now - created > timedelta(days=2)
    if old_dated or old_staging:
        print(f"delete {v['id']} {v['name']} {' '.join(tags)}")
PY
cat /tmp/cleanup-plan.txt
[ "$dry_run" = true ] && exit 0
grep '^delete ' /tmp/cleanup-plan.txt | while read -r _ id _; do
  gh api -X DELETE "/orgs/$org/packages/container/$package/versions/$id"
done
