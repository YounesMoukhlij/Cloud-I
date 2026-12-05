# Cloud-1 WordPress image, ported from Inception (srcs/requirements/wordpress).
#
# Changes from Inception:
#   * the container runs php-fpm and nothing else. The installation (wp-cli:
#     wp-config, site, users, Redis cache) moved to wp-setup.sh, run as a
#     separate one-shot container (the wp-setup service) from this same image
#   * WordPress and wp-cli are downloaded at build time, not at every start
#   * Debian 12 / PHP 8.2 instead of Debian 11 / PHP 7.4 (end of life)
#   * no chmod 777, no sudo, no sleep
FROM debian:bookworm-slim

ARG PHP_VERSION=8.2
ARG WP_CLI_VERSION=2.11.0

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates curl \
        php${PHP_VERSION}-fpm php${PHP_VERSION}-cli php${PHP_VERSION}-mysql \
        php${PHP_VERSION}-gd php${PHP_VERSION}-curl php${PHP_VERSION}-xml \
        php${PHP_VERSION}-mbstring php${PHP_VERSION}-zip php${PHP_VERSION}-intl \
        php-redis \
    && rm -rf /var/lib/apt/lists/*

# WordPress sources, copied into the volume by the entrypoint on the first start
RUN curl -fsSL -o /tmp/wordpress.tar.gz https://wordpress.org/latest.tar.gz \
    && tar -xzf /tmp/wordpress.tar.gz -C /usr/src \
    && rm /tmp/wordpress.tar.gz \
    && chown -R www-data:www-data /usr/src/wordpress

# wp-cli, used by the wp-setup job
RUN curl -fsSL -o /usr/local/bin/wp \
        "https://github.com/wp-cli/wp-cli/releases/download/v${WP_CLI_VERSION}/wp-cli-${WP_CLI_VERSION}.phar" \
    && chmod 0755 /usr/local/bin/wp \
    && wp --info --allow-root >/dev/null

COPY conf/www.conf /etc/php/${PHP_VERSION}/fpm/pool.d/www.conf
COPY conf/cloud1.ini /etc/php/${PHP_VERSION}/fpm/conf.d/90-cloud1.ini
COPY tools/entrypoint.sh tools/wp-setup.sh /usr/local/bin/

RUN chmod 0644 /etc/php/${PHP_VERSION}/fpm/pool.d/www.conf /etc/php/${PHP_VERSION}/fpm/conf.d/90-cloud1.ini \
    && chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/wp-setup.sh \
    && sed -i 's|^;\?error_log = .*|error_log = /proc/self/fd/2|' /etc/php/${PHP_VERSION}/fpm/php-fpm.conf \
    && ln -s /usr/sbin/php-fpm${PHP_VERSION} /usr/local/sbin/php-fpm \
    && mkdir -p /run/php /var/www/html \
    && chown www-data:www-data /var/www/html

WORKDIR /var/www/html
EXPOSE 9000

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["php-fpm", "--nodaemonize"]
