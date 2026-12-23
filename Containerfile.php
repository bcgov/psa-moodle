# Containerfile.php — PHP-FPM runtime for Moodle 4.5
#
# This image is also the source-of-truth for Moodle code: web and cron images
# COPY --from=this image so we clone Moodle exactly once per build cycle.
#
# Built non-root, on an arbitrary UID friendly to OpenShift's restricted SCC.

# =============================================================================
# Stage 1 — source builder: clones Moodle, layers plugins + theme + config.
# =============================================================================
FROM docker.io/library/debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS src

ARG MOODLE_BRANCH=MOODLE_405_STABLE
ARG HVP_BRANCH=master
ARG MOODLE_CONFIG_VARIANT=local

ENV MOODLE_SRC=/opt/moodle/html
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install --no-install-recommends -y \
      git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Moodle core
RUN git clone --depth=1 --branch ${MOODLE_BRANCH} --single-branch \
      https://github.com/moodle/moodle.git ${MOODLE_SRC}

# HVP plugin (upstream); subtrees include the h5p-php-library submodule.
# Pin via HVP_BRANCH or by mounting a SHA file in CI.
RUN git clone --recurse-submodules --depth=1 --branch ${HVP_BRANCH} --single-branch \
      https://github.com/h5p/moodle-mod_hvp ${MOODLE_SRC}/mod/hvp

# First-party PSA plugins — cloned from GitHub at build time.
RUN git clone --depth=1 --single-branch \
      https://github.com/bcgov/moodle-course-search.git ${MOODLE_SRC}/blocks/course_search \
 && git clone --depth=1 --single-branch \
      https://github.com/PSA-Corporate-Learning-Branch/moodle-local_githubsync.git ${MOODLE_SRC}/local/githubsync \
 && git clone --depth=1 --single-branch \
      https://github.com/PSA-Corporate-Learning-Branch/psaelmsync.git ${MOODLE_SRC}/local/psaelmsync \
 && git clone --depth=1 --single-branch \
      https://github.com/itr8tech/pathcurator-moodle.git ${MOODLE_SRC}/mod/pathcurator

# BC Gov PSA child theme
RUN git clone --depth=1 --single-branch \
      https://github.com/bcgov/bcgovpsa-moodle.git ${MOODLE_SRC}/theme/bcgovpsa

# Moodle config: local (Podman compose) or openshift (Helm).
COPY config/moodle/config.${MOODLE_CONFIG_VARIANT}.php ${MOODLE_SRC}/config.php

# Strip git metadata to keep the runtime image lean.
RUN find ${MOODLE_SRC} -name '.git' -type d -prune -exec rm -rf {} + \
 && find ${MOODLE_SRC} -name '.gitignore' -delete \
 && find ${MOODLE_SRC} -name '.DS_Store' -delete

# =============================================================================
# Stage 2 — runtime: php-fpm 8.3.38 with Moodle's required extensions, no Moodle code.
# Build it alone with `--target runtime`: the replatform's exact-code images (ops/replatform/Containerfile.php-exact)
# start from it and add the code copied from legacy (runbook C10), so both kinds of image share one runtime.
# =============================================================================
# 8.3.38 is a security release (https://www.php.net/releases/8_3_38.php, 2026-12-17). None of its critical fixes
# applies here (FPM, JIT off, pgsql, C locales only); two denial-of-service fixes do (aborted-upload temp files, an
# OPcache race). 8.3.37 fixed a critical CVE in 8.3.36.
# (8.3.36, 2026-10-21, fixed CVE-2026-109618 and CVE-2026-109619.)
# Keep in sync with Containerfile.cron; Moodle 4.5 supports PHP through 8.3.
# Base images are pinned by digest; Dependabot (.github/dependabot.yml) proposes new versions and new digests
# (upstream rebuilds with OS security fixes) as one grouped PR.
FROM docker.io/library/php:8.3.38-fpm-bookworm@sha256:9fb1ae5da3e6593cf37d1194317f3334325f5fbd8f75f7c6d9dba6467e1ceba5 AS runtime

ENV DEBIAN_FRONTEND=noninteractive

# OS deps for the PHP extensions we install below. `upgrade` first: the pinned base image's own packages (its compiler
# toolchain included) are otherwise frozen at the digest, so a rebuild never picks up Debian security fixes and the
# image scan keeps failing (2026-11-28: linux-libc-dev, CVE-2026-99362). Same in Containerfile.cron.
RUN apt-get update \
 && apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade \
 && apt-get install --no-install-recommends -y \
      libfreetype-dev libjpeg62-turbo-dev libpng-dev libwebp-dev \
      libzip-dev libxml2-dev libxslt-dev libldap-dev \
      libonig-dev libicu-dev libpq-dev libfcgi-bin \
      libcurl4-openssl-dev \
      ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Extra trusted roots from config/ca/, added to the system bundle that PHP's curl and OpenSSL use. Same in
# Containerfile.cron.
# - SwissSign RSA TLS Root CA 2022 - 1: Mozilla added it in 2025, after Debian 12's ca-certificates (20250419).
#   From 2026-12-14, analytics-api.psa.gov.bc.ca (psaelmsync's ELM completions) chains to it, and its direct curl calls
#   failed with "self-signed certificate in certificate chain". Remove it once Debian's ca-certificates carries it.
# The build stops unless the file is that root (SHA-256 of the DER, the fingerprint Mozilla and SwissSign publish).
COPY --chmod=0644 config/ca/SwissSign_RSA_TLS_Root_CA_2022_-_1.crt /usr/local/share/ca-certificates/
RUN test "$(openssl x509 -in /usr/local/share/ca-certificates/SwissSign_RSA_TLS_Root_CA_2022_-_1.crt -outform DER | sha256sum | cut -d' ' -f1)" \
      = 193144f431e0fddb740717d4de926a571133884b4360d30e272913cbe660ce41 \
 && update-ca-certificates

# install-php-extensions (mlocati) handles GD configure flags, pecl quirks, etc.
# timezonedb (PECL) replaces PHP's built-in time-zone data. PHP 8.3.37's own copy (2026.1) still moves America/Vancouver
# to UTC-8 in winter, so Moodle showed BC times an hour behind (found 2026-12-02 on soak night 1). The check
# after the install stops the build if Vancouver isn't UTC-7 in December. Same in Containerfile.cron.
# redis (phpredis, the client for Valkey) is pinned to 6.3.0, what test and prod run: PECL's 6.4.0 (out by 23 Dec 2026) fails
# to build here ("Cannot find php_phpser_api.h"). Same pin in Containerfile.cron; lift it once a later release builds.
ADD https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/
RUN chmod +x /usr/local/bin/install-php-extensions \
 && install-php-extensions \
      gd \
      intl \
      ldap \
      exif \
      mbstring \
      opcache \
      pdo_pgsql \
      pgsql \
      soap \
      xsl \
      zip \
      redis-6.3.0 \
      timezonedb
RUN php -m | grep -qx timezonedb \
 && php -r 'exit((new DateTime("2026-12-16 12:00", new DateTimeZone("America/Vancouver")))->format("P") === "-07:00" ? 0 : 1);' \
 || { echo "PHP's time-zone data still puts America/Vancouver at UTC-8 in winter (BC is on UTC-7 all year)" >&2; exit 1; }

# php-fpm-healthcheck for liveness/readiness probes.
# `chmod 755` (not `+x`): ADD downloads with mode 600, so `+x` alone would only
# add the execute bit, leaving the file unreadable to non-root. Shell scripts
# need read permission to execute (the kernel reads the shebang line).
ADD https://raw.githubusercontent.com/renatomefi/php-fpm-healthcheck/master/php-fpm-healthcheck /usr/local/bin/php-fpm-healthcheck
RUN chmod 755 /usr/local/bin/php-fpm-healthcheck

# Use the production php.ini as base and overlay our tuning.
RUN mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"
COPY config/php/php.ini      $PHP_INI_DIR/conf.d/zz-moodle.ini
# Overwrite the upstream www.conf so only our pool is loaded — otherwise both
# [www] (from the base image) and [moodle] try to bind 0.0.0.0:9000 and FPM
# fails to start with exit 78.
COPY config/php/php-fpm.conf /usr/local/etc/php-fpm.d/www.conf
COPY --chmod=0644 config/php/opcache-blacklist.txt /usr/local/etc/php/opcache-blacklist.txt
# Moodle's cache configuration (Valkey as the application cache), run at every php start by the chart (runbook §0.11).
# Outside the web root, so nginx can never serve it.
COPY --chmod=0644 scripts/ops/configure-cache.php /usr/local/share/psa/configure-cache.php

# moodledata, localcachedir mount points (mode 02775 so root-group writes work
# under OpenShift's arbitrary-UID SCC).
RUN mkdir -p /var/www/moodledata /var/local-cache \
 && chown -R www-data:0 /var/www/moodledata /var/local-cache \
 && chmod -R g+rwX /var/www/moodledata /var/local-cache

# =============================================================================
# Stage 3 — the image: the runtime plus the code from the src stage.
# =============================================================================
FROM runtime

# Application code from the src stage.
COPY --from=src --chown=www-data:0 /opt/moodle/html /var/www/html
RUN chmod -R g+rwX /var/www/html

WORKDIR /var/www/html
USER www-data
EXPOSE 9000
CMD ["php-fpm", "-F"]
