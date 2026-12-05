#!/bin/sh
# Cloud-1 WordPress installation, ported from Inception's wp_script.sh.
#
# Runs as a one-shot container (never next to php-fpm):
#     docker compose --profile tools run --rm wp-setup
# and is idempotent: it only does what is missing or different, so it can run
# at every deployment. The last line is WP_SETUP_CHANGED if something was
# modified, WP_SETUP_OK otherwise (Ansible uses it to report changes).
set -eu

cd /var/www/html
secret() { cat "/run/secrets/$1"; }
changed=0

# The wordpress container copies the WordPress files on its first start
tries=0
until [ -e .cloud1-wordpress-copied ]; do
    tries=$((tries + 1))
    if [ "$tries" -ge 90 ]; then
        echo "WordPress files did not show up in /var/www/html" >&2
        exit 1
    fi
    sleep 2
done

if [ ! -f wp-config.php ]; then
    wp config create \
        --dbname="$WORDPRESS_DB_NAME" \
        --dbuser="$WORDPRESS_DB_USER" \
        --dbhost="$WORDPRESS_DB_HOST" \
        --dbpass=read-from-docker-secret \
        --dbcharset=utf8mb4 \
        --skip-check
    # The database password is read from the Docker secret at run time:
    # it is never written into wp-config.php or anywhere on disk.
    wp config set DB_PASSWORD "trim(file_get_contents('/run/secrets/db_password'))" --raw
    wp config set WP_REDIS_HOST "$REDIS_HOST"
    wp config set WP_REDIS_PORT "$REDIS_PORT" --raw
    wp config set FS_METHOD direct
    chmod 0640 wp-config.php
    changed=1
fi

if ! wp core is-installed >/dev/null 2>&1; then
    # Not installed yet, or the database is unreachable: in the latter case the
    # install fails and the script stops with an error.
    wp core install \
        --url="$SITE_URL" \
        --title="$WP_TITLE" \
        --admin_user="$WP_ADMIN_USER" \
        --admin_password="$(secret wp_admin_password)" \
        --admin_email="$WP_ADMIN_EMAIL" \
        --skip-email
    wp rewrite structure '/%postname%/'
    changed=1
fi

if ! wp user get "$WP_USER" --field=ID >/dev/null 2>&1; then
    wp user create "$WP_USER" "$WP_USER_EMAIL" \
        --role="$WP_USER_ROLE" \
        --user_pass="$(secret wp_user_password)" \
        --porcelain
    changed=1
fi

# Redis object cache (the Inception bonus)
if ! wp plugin is-installed redis-cache; then
    wp plugin install redis-cache
    changed=1
fi
if ! wp plugin is-active redis-cache; then
    wp plugin activate redis-cache
    changed=1
fi
if [ ! -f wp-content/object-cache.php ]; then
    wp redis enable
    changed=1
fi

# Keep the site address in step with the deployed domain name
for option in home siteurl; do
    if [ "$(wp option get "$option")" != "$SITE_URL" ]; then
        wp option update "$option" "$SITE_URL"
        changed=1
    fi
done

if [ "$changed" -eq 1 ]; then
    echo "WP_SETUP_CHANGED"
else
    echo "WP_SETUP_OK"
fi
