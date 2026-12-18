#!/usr/bin/env python3
"""Writes the GitHub Release for one build, or decides there is nothing to release.

The daily rebuild republishes the images even when nothing changed. A release
is written only when PHP, FrankenPHP, a Debian package or the repository's
commit differs from the previous release, and its notes say exactly what.

Usage:
  release-notes.py --lines DIR --previous FILE|none --commit SHA --log FILE
                   --identity URL --out DIR

--lines holds one JSON manifest per published line (publish.sh writes them).
--previous is the manifest.json attached to the previous release, or none.
--log holds `git log --format='%h %s'` from the previous release's commit.
--identity is the signing identity cosign verifies.

Writes OUT/notes.md, OUT/manifest.json and OUT/tag.
Exit codes: 0 release written, 10 nothing changed, 2 bad input.
"""

import argparse
import json
import sys
from pathlib import Path

LINES = ("8.5", "8.4")
NOTHING_CHANGED = 10
BAD_INPUT = 2


class BadInput(Exception):
    pass


def load_json(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError) as error:
        raise BadInput(f"cannot read {path}: {error}") from error


def load_lines(directory):
    lines = {}
    for path in sorted(Path(directory).glob("*.json")):
        manifest = load_json(path)
        lines[manifest["line"]] = manifest
    if not lines:
        raise BadInput(f"no line manifest in {directory}")
    return lines


def release_tag(lines):
    """Each line dates its tags when it publishes, so a run that crosses midnight
    UTC gives the two lines different days; the release takes the later one."""
    return max((manifest["build"] for manifest in lines.values()), key=lambda build: build.split("."))


def package_changes(before, after):
    changes = []
    for name in sorted(set(before) | set(after)):
        old, new = before.get(name), after.get(name)
        if old == new:
            continue
        if old is None:
            changes.append(f"added {name} {new}")
        elif new is None:
            changes.append(f"removed {name} {old}")
        else:
            changes.append(f"{name} {old} → {new}")
    return changes


def line_changes(previous, current):
    if previous is None:
        return ["First release of this line."]
    changes = []
    for key, label in (("php", "PHP"), ("frankenphp", "FrankenPHP")):
        if previous[key] != current[key]:
            changes.append(f"{label} {previous[key]} → {current[key]}")
    for target in ("runtime", "builder"):
        changes += [
            f"Debian package ({target}): {change}"
            for change in package_changes(previous["packages"][target], current["packages"][target])
        ]
    return changes


def line_section(manifest, changes, compared_with):
    lines = [
        f"## PHP {manifest['line']}",
        "",
        f"PHP {manifest['php']}, FrankenPHP {manifest['frankenphp']}.",
        "",
        "| Image | Also tagged | Digest |",
        "| --- | --- | --- |",
    ]
    for target in ("runtime", "builder"):
        image = manifest[target]
        lines.append(f"| `{image['tag']}` | `{image['moving']}` | `{image['digest']}` |")
    lines.append("")
    if compared_with is not None:
        lines.append(f"Changes since {compared_with}:")
        lines.append("")
    lines += [f"- {change}" for change in changes] or ["- No change in this line."]
    lines.append("")
    return lines


def notes(build, lines, previous, log, identity):
    compared_with = previous["build"] if previous else None
    previous_lines = previous["lines"] if previous else {}
    body = [f"Images built from Debian 13 on {build_date(build)}, signed with cosign.", ""]
    changed = previous is None
    for line in LINES:
        manifest = lines.get(line)
        if manifest is None:
            body += [f"## PHP {line}", "", f"PHP {line} did not publish in this build.", ""]
            continue
        changes = line_changes(previous_lines.get(line), manifest)
        changed = changed or bool(changes)
        body += line_section(manifest, changes, compared_with)
    if previous is not None and log:
        changed = True
        body += ["## Repository changes", ""]
        body += [f"- {subject} ({sha})" for sha, subject in log]
        body.append("")
    any_line = next(iter(lines.values()))
    body += [
        "## Verify",
        "",
        "```sh",
        f"cosign verify {any_line['runtime']['tag']} \\",
        f"  --certificate-identity {identity} \\",
        "  --certificate-oidc-issuer https://token.actions.githubusercontent.com",
        "```",
        "",
    ]
    return changed, "\n".join(body)


def build_date(build):
    day = build.split(".", 1)[0]
    return f"{day[:4]}-{day[4:6]}-{day[6:8]}"


def read_log(path):
    entries = []
    for raw in Path(path).read_text().splitlines():
        if raw.strip():
            sha, _, subject = raw.partition(" ")
            entries.append((sha, subject))
    return entries


def main():
    parser = argparse.ArgumentParser()
    for option in ("--lines", "--previous", "--commit", "--log", "--identity", "--out"):
        parser.add_argument(option, required=True)
    args = parser.parse_args()

    try:
        lines = load_lines(args.lines)
        previous = None if args.previous == "none" else load_json(args.previous)
        log = read_log(args.log)
    except (BadInput, OSError, KeyError) as error:
        print(f"release-notes: {error}", file=sys.stderr)
        return BAD_INPUT

    build = release_tag(lines)
    changed, text = notes(build, lines, previous, log, args.identity)
    if previous is not None and previous.get("commit") != args.commit:
        changed = True
    if not changed:
        print(f"release-notes: nothing changed since {previous['build']}")
        return NOTHING_CHANGED

    out = Path(args.out)
    (out / "notes.md").write_text(text)
    (out / "tag").write_text(build)
    # A line that did not publish keeps its last release, so the next build
    # compares against what is really in the registry.
    published = {**(previous["lines"] if previous else {}), **lines}
    (out / "manifest.json").write_text(json.dumps({"build": build, "commit": args.commit, "lines": published}, indent=2))
    print(f"release-notes: release {build}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
