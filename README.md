# encortomx/php

A hardened base image for Laravel apps that run on FrankenPHP and Octane.

- **Distroless runtime.** Built `FROM scratch` with Debian 13 packages and their
  dpkg metadata, so a scanner sees every library in the image. No package
  manager, no coreutils, no bash. The only shell is `dash`, because Laravel's
  scheduler and `Concurrency` run their commands through `/bin/sh`.
- **Patched daily.** Every image is rebuilt each day from the current Debian
  security archive and the current FrankenPHP release, scanned with Trivy, and
  published only when no HIGH or CRITICAL vulnerability with a fix remains.
- **Drop-in for `serversideup/php` (FrankenPHP variation).** Same environment
  variables, defaults, roles and health checks. Differences are listed in
  `docs/compat.md`.

## Status

The repository is being built. No image has been published yet, and the tags
below do not exist until the first release.

## Images and tags

| Tag | Moves | Contents |
| --- | --- | --- |
| `ghcr.io/encortomx/php:8.5` | daily | PHP 8.5 runtime |
| `ghcr.io/encortomx/php:8.5-builder` | daily | Matching build stage: composer, extension installer |
| `ghcr.io/encortomx/php:<php>-<YYYYMMDD>.<run>` | never | One build of the runtime |
| `ghcr.io/encortomx/php:<php>-builder-<YYYYMMDD>.<run>` | never | The builder from that same build |

The same tags exist for PHP 8.4. Pin images by digest. A runtime and a builder
from the same build share `/etc/image-build-id`; use them as a pair.

## Debugging

The runtime has no interactive shell tools. Attach an ephemeral container
instead of `kubectl exec`:

```sh
kubectl debug -it <pod> --image=debian:13-slim --target=<container>
```

## License

The code in this repository is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE). You may use it for any
noncommercial purpose. Commercial use requires a separate written license from
encortomx.

The published images also contain third-party software (PHP, FrankenPHP and
Debian packages) under their own licenses. Those licenses are included in the
images under `/usr/share/licenses` and `/usr/share/doc/*/copyright`.

## Contributing

Pull requests from forks cannot run the privacy check in CI, so they are not
accepted. Report issues instead.
