# A generic Laravel app with Octane, built on top of the image under test.
ARG RUNTIME
ARG BUILDER=composer:2

FROM ${BUILDER} AS app
WORKDIR /app
ARG LARAVEL_VERSION=^13.0
RUN composer create-project --no-interaction --no-progress --prefer-dist --no-scripts --ignore-platform-reqs \
      laravel/laravel:${LARAVEL_VERSION} . \
 && composer require --no-interaction --no-progress --update-no-dev --ignore-platform-reqs \
      laravel/octane:^2 laravel/horizon:^5 laravel/reverb:^1 laravel/nightwatch:^1 \
 && composer install --no-dev --no-interaction --no-progress --optimize-autoloader --ignore-platform-reqs \
 && cp vendor/laravel/octane/src/Commands/stubs/frankenphp-worker.php public/frankenphp-worker.php \
 && mkdir -p storage/framework/cache storage/framework/sessions storage/framework/views storage/logs bootstrap/cache
COPY overlay/ /app/
# What an app with a read-only rootfs does at build time: public/ is not writable later.
RUN ln -s /var/www/html/storage/app/public /app/public/storage

FROM ${RUNTIME}
COPY --from=app --chown=0:0 /app /var/www/html
# The code stays root's; only the dirs Laravel writes to belong to the app user.
COPY --from=app --chown=33:33 /app/storage /var/www/html/storage
COPY --from=app --chown=33:33 /app/bootstrap/cache /var/www/html/bootstrap/cache
ENV APP_ENV=production \
    APP_DEBUG=false \
    LOG_CHANNEL=stderr \
    SESSION_DRIVER=array \
    CACHE_STORE=array \
    QUEUE_CONNECTION=sync \
    DB_CONNECTION=sqlite
