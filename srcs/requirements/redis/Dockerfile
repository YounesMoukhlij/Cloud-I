# Cloud-1 Redis image (WordPress object cache), ported from Inception's bonus
# (srcs/requirements/redis).
#
# Changes from Inception: runs as the redis user, pure cache (no persistence,
# bounded memory). protected-mode stays off because Redis is only reachable on
# the internal "backend" Docker network.
FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends redis-server \
    && rm -rf /var/lib/apt/lists/*

COPY conf/redis.conf /etc/redis/cloud1.conf
RUN chmod 0644 /etc/redis/cloud1.conf

USER redis
EXPOSE 6379

CMD ["redis-server", "/etc/redis/cloud1.conf"]
