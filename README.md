# encortomx/php

A hardened base image for Laravel apps that run on FrankenPHP and Laravel Octane.
It works the same on Kubernetes, k3s, Docker and Docker Compose, and it behaves
like the FrankenPHP variation of `serversideup/php`: same environment variables,
same defaults, same roles and health checks.

## Status

Images for PHP 8.5 and PHP 8.4 are published to `ghcr.io/encortomx/php`. Every
example in this file is run by `test/readme.sh` against locally built images.

## What's inside

- **PHP and FrankenPHP.** PHP 8.5 and PHP 8.4 lines, thread-safe (ZTS), with
  FrankenPHP and Caddy from the official `dunglas/frankenphp` Debian 13 images.
- **A distroless runtime.** The runtime is built `FROM scratch` from whole Debian 13
  packages, each with its dpkg metadata, so scanners such as Trivy see every
  library. There is no package manager, no coreutils, no bash and no busybox.
- **Only five tools besides PHP:** `dash` as `/bin/sh` (Laravel's scheduler and
  `Concurrency` need a shell), `curl` (health checks), `procps` (`pgrep` for role
  health checks), `sleepenh` (waits between retries) and `tini` as PID 1, which
  reaps the background processes that `Concurrency::defer()` leaves behind.
- **PHP extensions:** the ones PHP ships with in the official image, plus `apcu`,
  `bcmath`, `exif`, `gd` (without AVIF), `intl`, `pcntl`, `pdo_mysql`, `pdo_pgsql`,
  `redis`, `sockets`, `uv` and `zip`. Add others with the builder (see below).
- **Caddy modules:** everything in the official FrankenPHP build, including the
  Mercure hub.
- **Patched daily.** Every image is rebuilt each day from the current Debian security
  archive, scanned, and published only when no HIGH or CRITICAL vulnerability with a
  fix remains. The runtime stays under 79 MB compressed.

## Tags and digests

| Tag | Changes | What it is |
| --- | --- | --- |
| `ghcr.io/encortomx/php:8.5` | every build | PHP 8.5 runtime |
| `ghcr.io/encortomx/php:8.5-builder` | every build | The matching build stage: Debian, composer, `install-php-extensions`, `pkg-closure`, `set-app-id` |
| `ghcr.io/encortomx/php:<php>-<YYYYMMDD>.<run>` | never | One build of the runtime, for example `8.5.14-20261218.42` |
| `ghcr.io/encortomx/php:<php>-builder-<YYYYMMDD>.<run>` | never | The builder from that same build |

The same tags exist for `8.4`. Pin images by digest in production and let a tool
such as Renovate move the digest. A runtime and a builder from the same build carry
the same `/etc/image-build-id`; use them as a pair when you add extensions.

A build that changes something (PHP, FrankenPHP, a Debian package or this
repository) gets a [GitHub Release](https://github.com/encortomx/php/releases)
named after the build, `<YYYYMMDD>.<run>`. Its notes list the dated tags and
digests of both lines, what changed since the previous release and how to verify
the signature. A daily rebuild that changes nothing publishes images but no release.

## Quick start with Docker

```sh
docker run --rm -p 8080:8080 -e APP_KEY="base64:$(head -c 32 /dev/urandom | base64)" \
  registry.example.com/my-app:1.0.0
```

The app listens on port 8080 (HTTP) and 8443 (HTTPS when enabled) and runs as
`www-data` (uid 33). Docker's health check calls `/healthcheck`, which Caddy answers
without touching your app.

## Building your app image

Install your dependencies in the builder and copy the app into the runtime. The code
stays owned by root; only `storage/` and `bootstrap/cache/` belong to the app user.

<!-- example: dockerfile -->
```dockerfile
FROM ghcr.io/encortomx/php:8.5-builder AS build
WORKDIR /var/www/html
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-interaction --no-scripts --no-autoloader --prefer-dist
COPY . .
RUN composer dump-autoload --optimize --no-dev \
 && cp vendor/laravel/octane/src/Commands/stubs/frankenphp-worker.php public/frankenphp-worker.php \
 && ln -sfn /var/www/html/storage/app/public public/storage

FROM ghcr.io/encortomx/php:8.5
COPY --from=build --chown=0:0 /var/www/html /var/www/html
COPY --from=build --chown=www-data:www-data /var/www/html/storage /var/www/html/storage
COPY --from=build --chown=www-data:www-data /var/www/html/bootstrap/cache /var/www/html/bootstrap/cache
```

Two things belong in the build because the runtime filesystem can be read-only:
the Octane worker file (`public/frankenphp-worker.php`) and the storage link
(`public/storage`).

The default command starts Octane with the image's Caddyfile:
`php artisan octane:start --server=frankenphp --host=0.0.0.0 --port=8080 --caddyfile=/etc/frankenphp/Caddyfile --admin-port=2019`.
Your app needs `laravel/octane`.

## Docker Compose

A web container, a migration run, a queue worker and the scheduler from the same
image, with Redis and Postgres. Each worker replaces the image's HTTP health check
with its role's.

<!-- example: compose -->
```yaml
services:
  app:
    image: registry.example.com/my-app:1.0.0
    ports:
      - "8080:8080"
    environment: &app-env
      APP_KEY: ${APP_KEY}
      DB_CONNECTION: pgsql
      DB_HOST: postgres
      DB_DATABASE: app
      DB_USERNAME: app
      DB_PASSWORD: ${DB_PASSWORD}
      REDIS_HOST: redis
      QUEUE_CONNECTION: redis
      CACHE_STORE: redis
      SESSION_DRIVER: redis
    volumes:
      - storage:/var/www/html/storage
    depends_on:
      migrate:
        condition: service_completed_successfully
      redis:
        condition: service_started

  migrate:
    image: registry.example.com/my-app:1.0.0
    command: ["php", "artisan", "migrate", "--force"]
    environment: *app-env
    restart: "no"
    healthcheck:
      disable: true
    depends_on:
      postgres:
        condition: service_healthy

  queue:
    image: registry.example.com/my-app:1.0.0
    command: ["php", "artisan", "queue:work"]
    environment: *app-env
    volumes:
      - storage:/var/www/html/storage
    healthcheck:
      test: ["CMD", "healthcheck-queue"]
    depends_on:
      app:
        condition: service_healthy

  scheduler:
    image: registry.example.com/my-app:1.0.0
    command: ["php", "artisan", "schedule:work"]
    environment: *app-env
    volumes:
      - storage:/var/www/html/storage
    healthcheck:
      test: ["CMD", "healthcheck-schedule"]
    depends_on:
      app:
        condition: service_healthy

  redis:
    image: redis:7-alpine

  postgres:
    image: postgres:17-alpine
    environment:
      POSTGRES_DB: app
      POSTGRES_USER: app
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "app", "-d", "app"]
      interval: 2s
      retries: 30

volumes:
  storage: {}
  pgdata: {}
```

Run it with your key and a database password in the environment:

```sh
export APP_KEY="base64:$(head -c 32 /dev/urandom | base64)" DB_PASSWORD="$(head -c 18 /dev/urandom | base64)"
docker compose up -d
```

A named volume on `storage` starts with the image's directories and owners. Docker
copies them in when the first container mounts the empty volume, and two containers
doing it at once can fail with `file exists`; that is why `queue` and `scheduler`
wait for `app`, and `app` waits for the migrations. If you bind-mount a host
directory instead, make it writable by uid 33 (or by the uid you choose with
`set-app-id`).

## Kubernetes and k3s

Run the web role with a read-only root filesystem, no capabilities and an
`emptyDir` wherever the app writes. Migrations run once per release in a Job. The
CPU limit also sizes Octane: FrankenPHP starts workers from the CPUs it can use.

<!-- example: kubernetes -->
```yaml
apiVersion: v1
kind: Service
metadata:
  name: my-app
spec:
  selector:
    app.kubernetes.io/name: my-app
    app.kubernetes.io/component: web
  ports:
    - name: http
      port: 80
      targetPort: 8080
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: my-app-web
spec:
  replicas: 2
  selector:
    matchLabels:
      app.kubernetes.io/name: my-app
      app.kubernetes.io/component: web
  template:
    metadata:
      labels:
        app.kubernetes.io/name: my-app
        app.kubernetes.io/component: web
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 33
        runAsGroup: 33
        fsGroup: 33
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: web
          image: registry.example.com/my-app:1.0.0
          ports:
            - name: http
              containerPort: 8080
          envFrom:
            - secretRef:
                name: my-app
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          readinessProbe:
            httpGet:
              path: /up
              port: http
          livenessProbe:
            httpGet:
              path: /healthcheck
              port: http
          resources:
            requests:
              cpu: 250m
              memory: 256Mi
            limits:
              cpu: "2"
              memory: 1Gi
          volumeMounts:
            - { name: tmp, mountPath: /tmp }
            - { name: storage, mountPath: /var/www/html/storage }
            - { name: bootstrap-cache, mountPath: /var/www/html/bootstrap/cache }
            - { name: caddy-data, mountPath: /data }
            - { name: caddy-config, mountPath: /config }
      volumes:
        - { name: tmp, emptyDir: {} }
        - { name: storage, emptyDir: {} }
        - { name: bootstrap-cache, emptyDir: {} }
        - { name: caddy-data, emptyDir: {} }
        - { name: caddy-config, emptyDir: {} }
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: my-app-horizon
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: my-app
      app.kubernetes.io/component: horizon
  template:
    metadata:
      labels:
        app.kubernetes.io/name: my-app
        app.kubernetes.io/component: horizon
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 33
        runAsGroup: 33
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: horizon
          image: registry.example.com/my-app:1.0.0
          command: ["php", "artisan", "horizon"]
          envFrom:
            - secretRef:
                name: my-app
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          livenessProbe:
            exec:
              command: ["healthcheck-horizon"]
            periodSeconds: 30
          resources:
            limits:
              cpu: "1"
              memory: 512Mi
          volumeMounts:
            - { name: tmp, mountPath: /tmp }
            - { name: storage, mountPath: /var/www/html/storage }
            - { name: bootstrap-cache, mountPath: /var/www/html/bootstrap/cache }
      volumes:
        - { name: tmp, emptyDir: {} }
        - { name: storage, emptyDir: {} }
        - { name: bootstrap-cache, emptyDir: {} }
---
apiVersion: batch/v1
kind: Job
metadata:
  name: my-app-migrate-1-0-0
spec:
  backoffLimit: 2
  template:
    spec:
      restartPolicy: Never
      securityContext:
        runAsNonRoot: true
        runAsUser: 33
        runAsGroup: 33
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: migrate
          image: registry.example.com/my-app:1.0.0
          command: ["php", "artisan", "migrate", "--force"]
          envFrom:
            - secretRef:
                name: my-app
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - { name: tmp, mountPath: /tmp }
            - { name: storage, mountPath: /var/www/html/storage }
            - { name: bootstrap-cache, mountPath: /var/www/html/bootstrap/cache }
      volumes:
        - { name: tmp, emptyDir: {} }
        - { name: storage, emptyDir: {} }
        - { name: bootstrap-cache, emptyDir: {} }
```

Kubernetes ignores Docker's `HEALTHCHECK`; the probes above replace it. An empty
`storage` volume is fine: the entrypoint creates Laravel's directories on start.

## Roles and health checks

One image runs every role; only the command changes.

| Role | Command | Health check |
| --- | --- | --- |
| Web (Octane) | default | `healthcheck` (Docker's HEALTHCHECK) or `/up` |
| Horizon | `php artisan horizon` | `healthcheck-horizon` |
| Queue | `php artisan queue:work` | `healthcheck-queue` |
| Scheduler | `php artisan schedule:work` | `healthcheck-schedule` |
| Reverb | `php artisan reverb:start` | `healthcheck-reverb` |
| Nightwatch | `php artisan nightwatch:agent` | `healthcheck-nightwatch` |

`healthcheck-horizon` reports Horizon's status from Redis, so it passes wherever
Horizon runs against the same Redis. Docker's `HEALTHCHECK` runs `healthcheck`
every 10 s (3 s timeout, 60 s start period, 3 retries) against `HEALTHCHECK_PATH`
(default `/healthcheck`); set `HEALTHCHECK_PATH=/up` to check your app instead.

## Adding PHP extensions

The runtime has no package manager. Compile the extension in the builder of the same
build and copy it with `pkg-closure`, which brings every Debian package the
extension needs, whole and with its metadata, so scanners still see them.

```dockerfile
FROM ghcr.io/encortomx/php:8.5 AS runtime

FROM ghcr.io/encortomx/php:8.5-builder AS ext
COPY --from=runtime /etc/image-build-id /tmp/runtime-build-id
COPY --from=runtime /var/lib/dpkg/status.d /tmp/runtime/var/lib/dpkg/status.d
RUN install-php-extensions imagick \
 && pkg-closure --base /tmp/runtime --runtime-build-id /tmp/runtime-build-id --out /out \
      "$(find /usr/local/lib/php/extensions -name imagick.so)" \
      /usr/local/etc/php/conf.d/docker-php-ext-imagick.ini \
      $(find /usr/lib/*-linux-gnu/ImageMagick-* -name '*.so')

FROM runtime
COPY --from=ext /out/ /
```

`pkg-closure` refuses to run when the runtime comes from another build
(`--runtime-build-id`), because package versions could differ: pin both images to
the dated tags of one build. Pass every shared library the extension loads at run
time (for ImageMagick, its coder modules), not only the extension itself.

## Running as another user

The app user is `www-data` with uid and gid 33. To use another id, generate the
user and its writable directories in the builder and copy them over the runtime:

```dockerfile
FROM ghcr.io/encortomx/php:8.5-builder AS id
RUN set-app-id 1000 1000 --out /out

FROM ghcr.io/encortomx/php:8.5
COPY --from=id /out/ /
```

Then run with the same uid in Kubernetes (`runAsUser: 1000`).

## Configuration

Every setting is an environment variable with serversideup's name and default.
[`docs/compat.md`](docs/compat.md) lists all 98 of them, with their defaults and
the test that covers each one. The most used:

| Variable | Default | Effect |
| --- | --- | --- |
| `PHP_MEMORY_LIMIT` | `256M` | `memory_limit` |
| `PHP_OPCACHE_ENABLE` | `0` | Turn on OPcache in production (`1`) |
| `PHP_UPLOAD_MAX_FILE_SIZE`, `PHP_POST_MAX_SIZE` | `100M` | Upload limits |
| `PHP_DATE_TIMEZONE` | `UTC` | `date.timezone` |
| `CADDY_HTTP_PORT`, `CADDY_HTTPS_PORT` | `8080`, `8443` | Listening ports |
| `CADDY_SERVER_ROOT` | `/var/www/html/public` | Document root |
| `TRUSTED_PROXY` | `cloudflare` | Proxies allowed to pass the client IP: `cloudflare`, `local`, `sucuri` or `off` |
| `LOG_OUTPUT_LEVEL` | `info` | Caddy's level; `debug` also shows PHP errors |
| `SHOW_WELCOME_MESSAGE` | `true` | Print the image and build on start |

PHP reads its defaults from `/usr/local/etc/php/conf.d/image-defaults.ini`; your own
`.ini` there overrides them when its name sorts after (for example `zzz-app.ini`).
Caddy snippets go in `/etc/frankenphp/caddyfile-server.d/` (site directives),
`caddyfile-global.d/` (global options) or `caddyfile.d/` (extra sites).

Every response carries `X-Frame-Options`, `X-Content-Type-Options` and
`Referrer-Policy`, and none carries `Server` or `X-Powered-By`. Requests for
dotfiles and for `*.bak`, `*.conf`, `*.ini`, `*.log`, `*.sh`, `*.sql` and similar
files get a 403, except under `/.well-known/`, and PHP files under `/storage/` never
run.

## HTTPS

| `SSL_MODE` | Port 8080 | Port 8443 |
| --- | --- | --- |
| `off` (default) | HTTP | not used |
| `mixed` | HTTP | HTTPS |
| `full` | redirects to `https://<host>/…` (port 443) | HTTPS |

The certificate comes from, in this order:

1. **Let's Encrypt**, with `CADDY_AUTO_HTTPS=on` and your domain in
   `CADDY_HTTPS_SERVER_ADDRESS`. `CADDY_ACME_PROFILE` picks `shortlived`,
   `tlsserver` or `classic`. Mount `/data` and `/config` on volumes so certificates
   survive restarts.
2. **Your files**, when both `SSL_CERTIFICATE_FILE` and `SSL_PRIVATE_KEY_FILE` exist
   (defaults `/etc/ssl/private/self-signed-web.crt` and `.key`). They must be
   readable by uid 33.
3. **A self-signed certificate** from Caddy's internal CA, when neither file
   exists. It is issued for `localhost` and served for any name, which suits local
   work and the hop behind a reverse proxy.

If only one of the two files exists, the container stops and names both paths.
`HEALTHCHECK_SSL_CERTIFICATE_FILE` and `HEALTHCHECK_SSL_PRIVATE_KEY_FILE` give
`localhost` its own certificate for the health check; without them it uses the
internal CA. With `SSL_MODE=full` the health check calls HTTPS directly.

Behind a load balancer or ingress, keep `SSL_MODE=off`, terminate TLS there and set
`TRUSTED_PROXY` so Laravel sees the visitor's address.

## Laravel automations

With `AUTORUN_ENABLED=true`, the container prepares Laravel before its command runs,
whatever the command is. A failing step stops the container, so a broken release
never serves traffic. Turn it on for one service only (the web role), or run
migrations in a Job as in the Kubernetes example.

| Variable | Default | Effect |
| --- | --- | --- |
| `AUTORUN_ENABLED` | `false` | Run the automations |
| `AUTORUN_LARAVEL_STORAGE_LINK` | `true` | `storage:link` when `public/storage` is missing |
| `AUTORUN_LARAVEL_MIGRATION` | `true` | Wait for the database, then migrate |
| `AUTORUN_LARAVEL_MIGRATION_DATABASE` | empty | Connections to migrate in turn, such as `pgsql,mysql` |
| `AUTORUN_LARAVEL_MIGRATION_TIMEOUT` | `30` | Seconds to wait for each database |
| `AUTORUN_LARAVEL_MIGRATION_SKIP_DB_CHECK` | `false` | Migrate without waiting |
| `AUTORUN_LARAVEL_MIGRATION_ISOLATION` | `false` | Add `--isolated` once the migrations table exists |
| `AUTORUN_LARAVEL_MIGRATION_SEED` | `false` | Add `--seed` |
| `AUTORUN_LARAVEL_MIGRATION_FORCE` | `true` | `false` drops `--force` |
| `AUTORUN_LARAVEL_MIGRATION_MODE` | `default` | `fresh` or `refresh` (development only) |
| `AUTORUN_LARAVEL_OPTIMIZE` | `true` | `php artisan optimize`, with `--except` for caches turned off |
| `AUTORUN_LARAVEL_CONFIG_CACHE`, `_ROUTE_CACHE`, `_VIEW_CACHE`, `_EVENT_CACHE` | `true` | Each cache |
| `AUTORUN_LARAVEL_SKIP_IF_NOT_FOUND` | `false` | Skip, instead of failing, when `artisan` or `vendor/` is missing |
| `AUTORUN_DEBUG` | `false` | Print the settings and each database attempt |
| `DISABLE_DEFAULT_CONFIG` | `false` | `true` turns the automations off |

With a read-only root filesystem, create `public/storage` at build time (see the
Dockerfile above): the storage step then only confirms it exists.

## Mercure

Set `MERCURE_ENABLED=true` to run the hub at `/.well-known/mercure`, with
`MERCURE_PUBLISHER_JWT_KEY` and `MERCURE_SUBSCRIBER_JWT_KEY` (and their `_ALG`,
default `HS256`), `MERCURE_TRUSTED_ISSUERS` and any extra hub directives in
`MERCURE_EXTRA_DIRECTIVES` (for example `anonymous`). Subscribers select topics
with the `match` query parameter.

## Debugging

The runtime has `sh` but no `ls`, `cat` or editors. Use the tools of a debug
container next to yours:

```sh
kubectl debug -it <pod> --image=debian:13-slim --target=<container>
docker run --rm -it --pid=container:<container> --network=container:<container> debian:13-slim
```

`LOG_OUTPUT_LEVEL=debug` raises Caddy's log level and shows PHP errors;
`AUTORUN_DEBUG=true` traces the automations. `docker exec <container> php artisan …`
works as usual.

## Verifying the image

Images are built only by this repository's GitHub Actions, signed with cosign
keyless signing, and carry an SPDX SBOM and SLSA provenance.

```sh
cosign verify ghcr.io/encortomx/php:8.5 \
  --certificate-identity-regexp '^https://github.com/encortomx/php/\.github/workflows/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
docker buildx imagetools inspect ghcr.io/encortomx/php:8.5 --format '{{ json .SBOM }}'
docker buildx imagetools inspect ghcr.io/encortomx/php:8.5 --format '{{ json .Provenance }}'
```

## Differences from serversideup/php

- Only the FrankenPHP variation; no FPM, NGINX or Apache images.
- No package manager, coreutils, bash or busybox in the runtime; the scripts are
  `dash`. Extensions are added at build time with `pkg-closure`.
- `tini` is PID 1, and there is no S6 Overlay.
- `gd` is built without AVIF.
- The self-signed certificate comes from Caddy's internal CA instead of a file
  generated with `openssl`, so nothing is written to `/etc/ssl` at start-up.
- `CADDY_AUTO_HTTPS=off` keeps Caddy's certificate management for the internal CA
  and your files, and only turns off ACME and automatic redirects.
- Writable paths are limited to `/tmp`, `storage/`, `bootstrap/cache/`, `/data` and
  `/config`.

## License

The code in this repository is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE). You may use it for any
noncommercial purpose. Commercial use requires a separate written license from
encortomx.

The published images also contain third-party software (PHP, FrankenPHP and Debian
packages) under their own licenses, included in the images under
`/usr/share/licenses` and `/usr/share/doc/*/copyright`.

## Contributing

Pull requests from forks cannot run the privacy check in CI, so they are not
accepted. Report issues instead.
