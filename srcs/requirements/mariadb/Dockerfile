# Cloud-1 MariaDB image, ported from Inception (srcs/requirements/mariadb).
#
# Changes from Inception:
#   * one process: the entrypoint initialises the database on the very first
#     start only, then replaces itself with mariadbd (no mysqld_safe wrapper,
#     no "service mariadb start")
#   * the server runs as the mysql user, not root
#   * passwords come from Docker secrets, nothing is baked into the image
FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends mariadb-server \
    && rm -rf /var/lib/apt/lists/* /var/lib/mysql/* \
    && mkdir -p /run/mysqld \
    && chown mysql:mysql /run/mysqld

COPY conf/50-server.cnf /etc/mysql/mariadb.conf.d/50-server.cnf
COPY tools/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0644 /etc/mysql/mariadb.conf.d/50-server.cnf \
    && chmod 0755 /usr/local/bin/entrypoint.sh

EXPOSE 3306

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["mariadbd"]
