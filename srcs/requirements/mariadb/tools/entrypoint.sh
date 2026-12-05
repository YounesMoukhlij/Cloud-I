#!/bin/sh
# Cloud-1 MariaDB entrypoint (replaces Inception's script.sh).
#
# First start (empty data directory): creates the system tables, the WordPress
# database and user, and sets the root password, using a temporary server that
# only listens on a private socket. Every start: hands over to the real server
# with exec, so mariadbd is the one and only process of the container.
set -eu

DATADIR=/var/lib/mysql
INIT_SOCKET=/run/mysqld/init.sock

: "${MARIADB_DATABASE:?MARIADB_DATABASE is not set}"
: "${MARIADB_USER:?MARIADB_USER is not set}"

mkdir -p /run/mysqld
chown mysql:mysql /run/mysqld
# The data directory is a bind mount from the host: mysql must own it
find "$DATADIR" ! -user mysql -exec chown mysql:mysql {} +

if [ ! -d "$DATADIR/mysql" ]; then
    echo "[entrypoint] First start: initialising the database"
    db_password="$(cat /run/secrets/db_password)"
    root_password="$(cat /run/secrets/db_root_password)"

    mariadb-install-db --user=mysql --datadir="$DATADIR" --skip-test-db >/dev/null

    mariadbd --user=mysql --datadir="$DATADIR" --skip-networking --socket="$INIT_SOCKET" &
    pid=$!

    tries=0
    until mariadb-admin --socket="$INIT_SOCKET" ping >/dev/null 2>&1; do
        tries=$((tries + 1))
        if [ "$tries" -ge 60 ]; then
            echo "[entrypoint] The temporary server did not start" >&2
            exit 1
        fi
        sleep 1
    done

    mariadb --socket="$INIT_SOCKET" --user=root <<SQL
CREATE DATABASE IF NOT EXISTS \`${MARIADB_DATABASE}\`
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${MARIADB_USER}'@'%' IDENTIFIED BY '${db_password}';
GRANT ALL PRIVILEGES ON \`${MARIADB_DATABASE}\`.* TO '${MARIADB_USER}'@'%';
DROP USER IF EXISTS ''@'localhost';
ALTER USER 'root'@'localhost' IDENTIFIED BY '${root_password}';
FLUSH PRIVILEGES;
SQL

    kill "$pid"
    wait "$pid"
    echo "[entrypoint] Database initialised"
fi

exec "$@"
