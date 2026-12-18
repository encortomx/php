#!/usr/bin/env python3
"""Reads dpkg status stanzas on stdin and prints {package: version} as JSON.

The runtime keeps one stanza per package in /var/lib/dpkg/status.d, the
builder answers dpkg-query; both feed this, and the release notes compare
the maps of two builds. Exits 2 on a stanza without a version or no package.
"""

import json
import sys


def main():
    versions = {}
    for stanza in sys.stdin.read().split("\n\n"):
        fields = dict(
            line.split(": ", 1) for line in stanza.splitlines() if ": " in line and not line.startswith(" ")
        )
        if "Package" not in fields:
            continue
        if "Version" not in fields:
            print(f"dpkg-versions: {fields['Package']} has no version", file=sys.stderr)
            return 2
        versions[fields["Package"]] = fields["Version"]
    if not versions:
        print("dpkg-versions: no package on stdin", file=sys.stderr)
        return 2
    json.dump(versions, sys.stdout, indent=1, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
