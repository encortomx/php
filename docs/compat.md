# Compatibility with serversideup/php (FrankenPHP variation)

Reference: the serversideup/php environment variable specification and the
`serversideup/php:8.5-frankenphp` image, both as of 2026-12-17. Every variable that
applies to the FrankenPHP variation is listed with this image's default and how it
is honoured. The behaviour is reimplemented here; no serversideup code is copied.

`test/compat.sh` reads this table and fails when a supported variable has no test.

| Variable | Default | Status | Covered by | Notes |
| --- | --- | --- | --- | --- |
| `APP_BASE_DIR` | `/var/www/html` | supported | test/compat.sh |  |
| `AUTORUN_DEBUG` | `false` | supported | test/autorun.sh |  |
| `AUTORUN_ENABLED` | `false` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_CONFIG_CACHE` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_EVENT_CACHE` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_DATABASE` | `""` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_FORCE` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_ISOLATION` | `false` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_MODE` | `default` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_SEED` | `false` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_SKIP_DB_CHECK` | `false` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_MIGRATION_TIMEOUT` | `30` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_OPTIMIZE` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_ROUTE_CACHE` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_SKIP_IF_NOT_FOUND` | `false` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_STORAGE_LINK` | `true` | supported | test/autorun.sh |  |
| `AUTORUN_LARAVEL_VIEW_CACHE` | `true` | supported | test/autorun.sh |  |
| `CADDY_ACME_PROFILE` | `off` | supported | test/ssl.sh |  |
| `CADDY_ADMIN` | `off` | supported | test/compat.sh |  |
| `CADDY_AUTO_HTTPS` | `off` | supported | test/ssl.sh |  |
| `CADDY_GLOBAL_OPTIONS` | `""` | supported | test/compat.sh |  |
| `CADDY_HTTPS_PORT` | `8443` | supported | test/ssl.sh |  |
| `CADDY_HTTPS_SERVER_ADDRESS` | `https://` | supported | test/ssl.sh |  |
| `CADDY_HTTP_PORT` | `8080` | supported | test/compat.sh |  |
| `CADDY_HTTP_SERVER_ADDRESS` | `http://` | supported | test/compat.sh |  |
| `CADDY_LOG_FORMAT` | `auto` | supported | test/compat.sh |  |
| `CADDY_LOG_OUTPUT` | `stderr` | supported | test/compat.sh |  |
| `CADDY_PHP_SERVER_OPTIONS` | `""` | supported | test/compat.sh |  |
| `CADDY_SERVER_ADMIN_HOST` | (set by Octane) | supported | test/e2e.sh | Octane sets it when it starts FrankenPHP. |
| `CADDY_SERVER_ADMIN_PORT` | (set by Octane) | supported | test/e2e.sh | Octane sets it when it starts FrankenPHP. |
| `CADDY_SERVER_EXTRA_DIRECTIVES` | `""` | supported | test/compat.sh |  |
| `CADDY_SERVER_LOG_LEVEL` | (unset) | supported | test/compat.sh |  |
| `CADDY_SERVER_ROOT` | `/var/www/html/public` | supported | test/compat.sh |  |
| `CADDY_SERVER_WATCH_DIRECTIVES` | (set by Octane) | supported | test/e2e.sh | Octane sets it when it starts FrankenPHP. |
| `CADDY_SERVER_WORKER_DIRECTIVE` | (set by Octane) | supported | test/e2e.sh | Octane sets it when it starts FrankenPHP. |
| `COMPOSER_ALLOW_SUPERUSER` | `1` | builder only | test/compat.sh | Composer runs only in the builder. |
| `COMPOSER_HOME` | `/composer` | builder only | test/compat.sh | Composer runs only in the builder. |
| `COMPOSER_MAX_PARALLEL_HTTP` | `24` | builder only | test/compat.sh | Composer runs only in the builder. |
| `DISABLE_DEFAULT_CONFIG` | `false` | supported | test/autorun.sh |  |
| `FRANKENPHP_CONFIG` | `""` | supported | test/compat.sh |  |
| `GODEBUG` | `cgocheck=0` | supported | test/compat.sh |  |
| `HEALTHCHECK_PATH` | `/healthcheck` | supported | test/ssl.sh |  |
| `HEALTHCHECK_SSL_CERTIFICATE_FILE` | `/etc/ssl/healthcheck/localhost.crt` | supported | test/ssl.sh |  |
| `HEALTHCHECK_SSL_PRIVATE_KEY_FILE` | `/etc/ssl/healthcheck/localhost.key` | supported | test/ssl.sh |  |
| `LARAVEL_OCTANE` | (set by Octane) | supported | test/e2e.sh | Octane sets it when it starts FrankenPHP. |
| `LOG_OUTPUT_LEVEL` | `info` | supported | test/compat.sh |  |
| `MERCURE_ENABLED` | `false` | supported | test/compat.sh |  |
| `MERCURE_EXTRA_DIRECTIVES` | `""` | supported | test/compat.sh |  |
| `MERCURE_PUBLISHER_JWT_ALG` | `HS256` | supported | test/compat.sh |  |
| `MERCURE_PUBLISHER_JWT_KEY` | (unset) | supported | test/compat.sh |  |
| `MERCURE_SUBSCRIBER_JWT_ALG` | `HS256` | supported | test/compat.sh |  |
| `MERCURE_SUBSCRIBER_JWT_KEY` | (unset) | supported | test/compat.sh |  |
| `MERCURE_TRUSTED_ISSUERS` | `https://localhost` | supported | test/compat.sh |  |
| `PHP_DATE_TIMEZONE` | `UTC` | supported | test/compat.sh | `date.timezone` |
| `PHP_DISABLE_FUNCTIONS` | `""` | supported | test/compat.sh | `disable_functions` |
| `PHP_DISPLAY_ERRORS` | `Off` | supported | test/compat.sh | `display_errors` |
| `PHP_DISPLAY_STARTUP_ERRORS` | `Off` | supported | test/compat.sh | `display_startup_errors` |
| `PHP_ERROR_LOG` | `/dev/stderr` | supported | test/compat.sh | `error_log` |
| `PHP_ERROR_REPORTING` | `22527` | supported | test/compat.sh | `error_reporting` |
| `PHP_FILE_UPLOADS` | `On` | supported | test/compat.sh | `file_uploads` |
| `PHP_HTML_ERRORS` | `On` | supported | test/compat.sh | `html_errors` |
| `PHP_MAX_EXECUTION_TIME` | `99` | supported | test/compat.sh | `max_execution_time` |
| `PHP_MAX_FILE_UPLOADS` | `20` | supported | test/compat.sh | `max_file_uploads` |
| `PHP_MAX_INPUT_TIME` | `-1` | supported | test/compat.sh | `max_input_time` |
| `PHP_MAX_INPUT_VARS` | `1000` | supported | test/compat.sh | `max_input_vars` |
| `PHP_MEMORY_LIMIT` | `256M` | supported | test/compat.sh | `memory_limit` |
| `PHP_OPCACHE_ENABLE` | `0` | supported | test/compat.sh | `opcache.enable` |
| `PHP_OPCACHE_ENABLE_CLI` | `1` | supported | test/compat.sh | `opcache.enable_cli` |
| `PHP_OPCACHE_ENABLE_FILE_OVERRIDE` | `0` | supported | test/compat.sh | `opcache.enable_file_override` |
| `PHP_OPCACHE_FORCE_RESTART_TIMEOUT` | `180` | supported | test/compat.sh | `opcache.force_restart_timeout` |
| `PHP_OPCACHE_INTERNED_STRINGS_BUFFER` | `32` | supported | test/compat.sh | `opcache.interned_strings_buffer` |
| `PHP_OPCACHE_JIT` | `off` | supported | test/compat.sh | `opcache.jit` |
| `PHP_OPCACHE_JIT_BUFFER_SIZE` | `0` | supported | test/compat.sh | `opcache.jit_buffer_size` |
| `PHP_OPCACHE_MAX_ACCELERATED_FILES` | `32531` | supported | test/compat.sh | `opcache.max_accelerated_files` |
| `PHP_OPCACHE_MEMORY_CONSUMPTION` | `256` | supported | test/compat.sh | `opcache.memory_consumption` |
| `PHP_OPCACHE_PRELOAD` | `""` | supported | test/compat.sh | `opcache.preload` |
| `PHP_OPCACHE_PRELOAD_USER` | `""` | supported | test/compat.sh | `opcache.preload_user` |
| `PHP_OPCACHE_REVALIDATE_FREQ` | `2` | supported | test/compat.sh | `opcache.revalidate_freq` |
| `PHP_OPCACHE_SAVE_COMMENTS` | `1` | supported | test/compat.sh | `opcache.save_comments` |
| `PHP_OPCACHE_VALIDATE_TIMESTAMPS` | `0` | supported | test/compat.sh | `opcache.validate_timestamps` |
| `PHP_OPEN_BASEDIR` | `""` | supported | test/compat.sh | `open_basedir` |
| `PHP_POST_MAX_SIZE` | `100M` | supported | test/compat.sh | `post_max_size` |
| `PHP_REALPATH_CACHE_SIZE` | `4096K` | supported | test/compat.sh | `realpath_cache_size` |
| `PHP_REALPATH_CACHE_TTL` | `600` | supported | test/compat.sh | `realpath_cache_ttl` |
| `PHP_SESSION_COOKIE_HTTPONLY` | `On` | supported | test/compat.sh | `session.cookie_httponly` |
| `PHP_SESSION_COOKIE_SECURE` | `false` | supported | test/compat.sh | `session.cookie_secure` |
| `PHP_SESSION_UPLOAD_PROGRESS_ENABLED` | `0` | supported | test/compat.sh | `session.upload_progress.enabled` |
| `PHP_UPLOAD_MAX_FILE_SIZE` | `100M` | supported | test/compat.sh | `upload_max_filesize` |
| `PHP_ZEND_DETECT_UNICODE` | `""` | supported | test/compat.sh | `zend.detect_unicode` |
| `PHP_ZEND_MULTIBYTE` | `Off` | supported | test/compat.sh | `zend.multibyte` |
| `SHOW_WELCOME_MESSAGE` | `true` | supported | test/compat.sh |  |
| `SSL_CERTIFICATE_FILE` | `/etc/ssl/private/self-signed-web.crt` | supported | test/ssl.sh |  |
| `SSL_MODE` | `off` | supported | test/ssl.sh |  |
| `SSL_PRIVATE_KEY_FILE` | `/etc/ssl/private/self-signed-web.key` | supported | test/ssl.sh |  |
| `TRUSTED_PROXY` | `cloudflare` | supported | test/compat.sh |  |
| `XDG_CONFIG_HOME` | `/config` | supported | test/compat.sh |  |
| `XDG_DATA_HOME` | `/data` | supported | test/compat.sh |  |

## Other differences

- The runtime has no package manager, coreutils, bash or busybox; scripts are `dash`.
- `gd` is built without AVIF (`imageavif()` is not available), to keep the runtime
  under its size budget. An app that needs it builds gd with AVIF in its own stage.
- Writable paths are limited to `/tmp`, `storage`, `bootstrap/cache`, `/data` and
  `/config`; the rootfs runs read-only.
