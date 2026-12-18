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
    cp /usr/share/licenses/this-image /usr/share/licenses/php /usr/share/licenses/frankenphp /out/usr/share/licenses/; \
    set-app-id 33 33 --out /tmp/app-id; \
    cp -a /tmp/app-id/etc/passwd /tmp/app-id/etc/group /out/etc/; \
    cp -a /rootfs-static/. /out/; \
    find /out/etc/frankenphp -name .keep -delete; \
    mkdir -p /out/tmp /out/data /out/config /out/var/www/html; \
    chmod 1777 /out/tmp; \
    find /out -xdev -type f -perm /6000 -exec chmod a-s {} +

# ---- runtime: what gets deployed.
FROM scratch AS runtime
COPY --from=rootfs /out/ /
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PHP_INI_DIR=/usr/local/etc/php \
    PHP_BINARY=/usr/local/bin/php \
    APP_BASE_DIR=/var/www/html \
    CADDY_HTTP_PORT=8080 \
    CADDY_HTTPS_PORT=8443 \
    XDG_CONFIG_HOME=/config \
    XDG_DATA_HOME=/data \
    PHP_DISPLAY_ERRORS=Off \
    PHP_DISPLAY_STARTUP_ERRORS=Off \
    PHP_ERROR_LOG=/dev/stderr \
    PHP_ERROR_REPORTING=22527
WORKDIR /var/www/html
USER www-data
EXPOSE 8080 8443
ENTRYPOINT ["tini", "--", "entrypoint"]
CMD ["php", "artisan", "octane:start", "--server=frankenphp", "--host=0.0.0.0", "--port=8080", "--caddyfile=/etc/frankenphp/Caddyfile", "--admin-port=2019"]
