# syntax=docker/dockerfile:1
# Hardened FrankenPHP + Laravel base image. See README.md.
ARG FRANKENPHP_IMAGE

# ---- builder: Debian with PHP, FrankenPHP, the base extensions and the build tools.
FROM ${FRANKENPHP_IMAGE} AS builder
# A new day reruns the upgrade instead of reusing yesterday's packages.
ARG BUILD_DATE=unset
# Identifies one build; the builder and the runtime of a build carry the same id.
ARG BUILD_ID
RUN test -n "$BUILD_ID" || { echo "BUILD_ID is required" >&2; exit 1; }; \
    printf '%s\n' "$BUILD_ID" > /etc/image-build-id
RUN apt-get update \
 && apt-get -y upgrade \
 && apt-get install -y --no-install-recommends \
      curl procps sleepenh tini netbase media-types tzdata ca-certificates libcap2-bin \
 && rm -rf /var/lib/apt/lists/*
COPY --chmod=755 bin/pkg-closure bin/set-app-id /usr/local/bin/
COPY --from=composer:2@sha256:d301f89c4b4af25be5c735b80cac42e3caaa06c638006b10fa81ab39c4d92646 /usr/bin/composer /usr/local/bin/composer
ENV COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_HOME=/composer \
    COMPOSER_MAX_PARALLEL_HTTP=24
# gd without AVIF: its AV1 codecs weigh ~21 MB installed and the runtime has a
# 79 MB budget. --with-avif is only added when asked for.
RUN apt-get update \
 && apt-get install -y --no-install-recommends libfreetype-dev libjpeg62-turbo-dev libpng-dev libwebp-dev \
 && docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp \
 && docker-php-ext-install -j"$(nproc)" gd \
 && install-php-extensions pcntl pdo_mysql pdo_pgsql redis zip apcu bcmath sockets exif uv intl \
 && rm -rf /var/lib/apt/lists/*

# ---- rootfs: the runtime filesystem, assembled from whole Debian packages.
FROM builder AS rootfs
COPY rootfs/ /rootfs-static/
COPY LICENSE /usr/share/licenses/this-image
COPY licenses/php /usr/share/licenses/php
COPY licenses/frankenphp /usr/share/licenses/frankenphp
RUN set -eu; \
    pkg-closure \
      --keep-bin dash,curl,procps,sleepenh,tini \
      --pkg base-files,netbase,tzdata,ca-certificates,media-types,openssl \
      --out /out \
      /usr/local/bin/frankenphp /usr/local/bin/php /usr/local/lib/libphp.so \
      $(find /usr/local/lib/php/extensions -name '*.so') \
      /usr/bin/dash /usr/bin/curl /usr/bin/pgrep /usr/bin/sleepenh /usr/bin/tini; \
    mkdir -p /out/usr/local/etc /out/etc/ssl/certs /out/usr/share/licenses; \
    cp -a /usr/local/etc/php /out/usr/local/etc/; \
    cp -a /etc/ld.so.conf /etc/ld.so.conf.d /out/etc/; \
    ldconfig -r /out; \
    cp -L /etc/ssl/certs/ca-certificates.crt /out/etc/ssl/certs/; \
    cp /etc/image-build-id /out/etc/image-build-id; \
    printf 'PHP %s, FrankenPHP %s, build %s\n' \
      "$(php -r 'echo PHP_VERSION;')" "$(frankenphp version | awk '{print $2}' | tr -d v)" "$(cat /etc/image-build-id)" \
      > /out/etc/image-info; \
    printf 'PHP %s, FrankenPHP %s, build %s\n' \
      "$(php -r 'echo PHP_VERSION;')" "$(frankenphp version | awk '{print $2}' | tr -d v)" "$(cat /etc/image-build-id)" \
      > /out/etc/image-info; \
    cp /usr/share/licenses/this-image /usr/share/licenses/php /usr/share/licenses/frankenphp /out/usr/share/licenses/; \
    set-app-id 33 33 --out /tmp/app-id; \
    cp -a /tmp/app-id/etc/passwd /tmp/app-id/etc/group /out/etc/; \
    cp -a /tmp/app-id/data /tmp/app-id/config /out/; \
    cp -a /rootfs-static/. /out/; \
    find /out/etc/frankenphp -name .keep -delete; \
    mkdir -p /out/tmp /out/var/www/html; \
    chmod 1777 /out/tmp; \
    find /out -xdev -type f -perm /6000 -exec chmod a-s {} +

# ---- runtime: what gets deployed.
FROM scratch AS runtime
COPY --from=rootfs /out/ /
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PHP_INI_DIR=/usr/local/etc/php \
    PHP_BINARY=/usr/local/bin/php \
    APP_BASE_DIR=/var/www/html \
    CADDY_HTTPS_PORT=8443 \
    XDG_CONFIG_HOME=/config \
    XDG_DATA_HOME=/data
# serversideup's defaults for every variable in docs/compat.md that test/compat.sh covers.
ENV CADDY_ADMIN=off \
    CADDY_GLOBAL_OPTIONS="" \
    CADDY_HTTP_PORT=8080 \
    CADDY_HTTP_SERVER_ADDRESS=http:// \
    CADDY_LOG_FORMAT=auto \
    CADDY_LOG_OUTPUT=stderr \
    CADDY_PHP_SERVER_OPTIONS="" \
    CADDY_SERVER_EXTRA_DIRECTIVES="" \
    CADDY_SERVER_ROOT=/var/www/html/public \
    FRANKENPHP_CONFIG="" \
    GODEBUG=cgocheck=0 \
    LOG_OUTPUT_LEVEL=info \
    MERCURE_ENABLED=false \
    MERCURE_EXTRA_DIRECTIVES="" \
    MERCURE_PUBLISHER_JWT_ALG=HS256 \
    MERCURE_SUBSCRIBER_JWT_ALG=HS256 \
    MERCURE_TRUSTED_ISSUERS=https://localhost \
    PHP_DATE_TIMEZONE=UTC \
    PHP_DISABLE_FUNCTIONS="" \
    PHP_DISPLAY_ERRORS=Off \
    PHP_DISPLAY_STARTUP_ERRORS=Off \
    PHP_ERROR_LOG=/dev/stderr \
    PHP_ERROR_REPORTING=22527 \
    PHP_FILE_UPLOADS=On \
    PHP_HTML_ERRORS=On \
    PHP_MAX_EXECUTION_TIME=99 \
    PHP_MAX_FILE_UPLOADS=20 \
    PHP_MAX_INPUT_TIME=-1 \
    PHP_MAX_INPUT_VARS=1000 \
    PHP_MEMORY_LIMIT=256M \
    PHP_OPCACHE_ENABLE=0 \
    PHP_OPCACHE_ENABLE_CLI=1 \
    PHP_OPCACHE_ENABLE_FILE_OVERRIDE=0 \
    PHP_OPCACHE_FORCE_RESTART_TIMEOUT=180 \
    PHP_OPCACHE_INTERNED_STRINGS_BUFFER=32 \
    PHP_OPCACHE_JIT=off \
    PHP_OPCACHE_JIT_BUFFER_SIZE=0 \
    PHP_OPCACHE_MAX_ACCELERATED_FILES=32531 \
    PHP_OPCACHE_MEMORY_CONSUMPTION=256 \
    PHP_OPCACHE_PRELOAD="" \
    PHP_OPCACHE_PRELOAD_USER="" \
    PHP_OPCACHE_REVALIDATE_FREQ=2 \
    PHP_OPCACHE_SAVE_COMMENTS=1 \
    PHP_OPCACHE_VALIDATE_TIMESTAMPS=0 \
    PHP_OPEN_BASEDIR="" \
    PHP_POST_MAX_SIZE=100M \
    PHP_REALPATH_CACHE_SIZE=4096K \
    PHP_REALPATH_CACHE_TTL=600 \
    PHP_SESSION_COOKIE_HTTPONLY=On \
    PHP_SESSION_COOKIE_SECURE=false \
    PHP_SESSION_UPLOAD_PROGRESS_ENABLED=0 \
    PHP_UPLOAD_MAX_FILE_SIZE=100M \
    PHP_ZEND_DETECT_UNICODE="" \
    PHP_ZEND_MULTIBYTE=Off \
    SHOW_WELCOME_MESSAGE=true \
    TRUSTED_PROXY=cloudflare
# SSL and health check defaults (docs/compat.md, covered by test/ssl.sh).
ENV SSL_MODE=off \
    SSL_CERTIFICATE_FILE=/etc/ssl/private/self-signed-web.crt \
    SSL_PRIVATE_KEY_FILE=/etc/ssl/private/self-signed-web.key \
    HEALTHCHECK_PATH=/healthcheck \
    HEALTHCHECK_SSL_CERTIFICATE_FILE=/etc/ssl/healthcheck/localhost.crt \
    HEALTHCHECK_SSL_PRIVATE_KEY_FILE=/etc/ssl/healthcheck/localhost.key \
    CADDY_AUTO_HTTPS=off \
    CADDY_ACME_PROFILE=off \
    CADDY_HTTPS_SERVER_ADDRESS=https://
WORKDIR /var/www/html
USER www-data
EXPOSE 8080 8443
HEALTHCHECK --interval=10s --timeout=3s --start-period=60s --start-interval=3s --retries=3 CMD ["healthcheck"]
ENTRYPOINT ["tini", "--", "entrypoint"]
CMD ["php", "artisan", "octane:start", "--server=frankenphp", "--host=0.0.0.0", "--port=8080", "--caddyfile=/etc/frankenphp/Caddyfile", "--admin-port=2019"]
