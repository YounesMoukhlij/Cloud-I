#!/bin/sh
# Cloud-1 WordPress entrypoint.
# On the first start, copies WordPress into the (empty) persistent volume, then
# runs php-fpm in the foreground as the only process of the container.
# The marker is written last, so an interrupted copy is simply done again.
set -eu

MARKER=/var/www/html/.cloud1-wordpress-copied

if [ ! -e "$MARKER" ]; then
    echo "[entrypoint] Copying WordPress into /var/www/html"
    cp -a /usr/src/wordpress/. /var/www/html/
    chown www-data:www-data /var/www/html
    touch "$MARKER"
fi

exec "$@"
