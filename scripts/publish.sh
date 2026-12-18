#!/usr/bin/env bash
# Joins the per-architecture images of one line into multi-arch images, checks
# they hold exactly the tested manifests, signs them, verifies the signature, the
# platforms and the SBOM, and only then moves the line tags. Writes the line's
# manifest to RELEASE_DIR/LINE.json for scripts/release-notes.py.
# Usage: publish.sh DIGESTS_DIR LINE RUN_NUMBER SIGNING_IDENTITY RELEASE_DIR   (IMAGE in the env)
set -euo pipefail
dir="${1:?}" line="${2:?}" run="${3:?}" identity="${4:?}" release="${5:?}"
image="${IMAGE:?IMAGE is required, such as ghcr.io/encortomx/php}"
amd="$dir/digests-$line-amd64"
arm="$dir/digests-$line-arm64"

php="$(< "$amd/php-version")"
[ "$php" = "$(< "$arm/php-version")" ] || { echo "amd64 and arm64 built different PHP versions" >&2; exit 1; }
date="$(date -u +%Y%m%d)"

platform_manifests() {
  skopeo inspect --raw "docker://$1" | python3 -c '
import json, sys
m = json.load(sys.stdin)
print("\n".join(sorted(d["digest"] for d in m.get("manifests", []) if d.get("platform", {}).get("os") != "unknown")))'
}

for target in runtime builder; do
  suffix=""
  [ "$target" = builder ] && suffix="-builder"
  dated="$image:$php$suffix-$date.$run"

  docker buildx imagetools create -t "$dated" "$image@$(< "$amd/$target")" "$image@$(< "$arm/$target")"
  index="sha256:$(skopeo inspect --raw "docker://$dated" | sha256sum | cut -d' ' -f1)"

  expected="$( { platform_manifests "$image@$(< "$amd/$target")"; platform_manifests "$image@$(< "$arm/$target")"; } | sort)"
  [ "$expected" = "$(platform_manifests "$image@$index")" ] || { echo "$dated does not hold the tested manifests" >&2; exit 1; }

  docker buildx imagetools inspect --raw "$image@$index" | python3 -c '
import json, sys
platforms = {(d["platform"]["os"], d["platform"]["architecture"]) for d in json.load(sys.stdin)["manifests"]}
missing = {("linux", "amd64"), ("linux", "arm64")} - platforms
sys.exit(f"missing platforms: {missing}" if missing else 0)'

  cosign sign --yes "$image@$index"
  cosign verify "$image@$index" --certificate-identity "$identity" \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com > /dev/null

  docker buildx imagetools inspect "$image@$index" --format '{{ json .SBOM }}' | python3 -c '
import json, sys
sbom = json.load(sys.stdin)
sys.exit(0 if sbom and all(v.get("SPDX") for v in sbom.values()) else "no SPDX SBOM for every platform")'

  docker buildx imagetools create -t "$image:$line$suffix" "$image@$index"
  echo "published $dated and $image:$line$suffix ($index)"
  printf '%s %s %s\n' "$dated" "$image:$line$suffix" "$index" > "$dir/published-$target"
done

mkdir -p "$release"
python3 - "$dir" "$amd" "$line" "$php" "$date.$run" > "$release/$line.json" <<'PY'
import json, sys
from pathlib import Path
dir, amd, line, php, build = sys.argv[1:]
def published(target):
    tag, moving, digest = Path(f"{dir}/published-{target}").read_text().split()
    return {"tag": tag, "moving": moving, "digest": digest}
json.dump({
    "line": line, "php": php, "build": build,
    "frankenphp": Path(f"{amd}/frankenphp-version").read_text().strip(),
    "runtime": published("runtime"), "builder": published("builder"),
    "packages": {target: json.loads(Path(f"{amd}/packages-{target}.json").read_text()) for target in ("runtime", "builder")},
}, sys.stdout, indent=2)
PY
