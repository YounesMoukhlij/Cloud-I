# Cloud-1: defense guide

How to demonstrate each point of the subject during the evaluation, and the
questions you should be able to answer. Every command runs from the
repository root on your machine unless written `(server)`.

## Before the evaluation

- [ ] A **fresh** instance is ready (Ubuntu 22.04, SSH key access), ideally two
      to show parallel deployment. Cloud firewall / security group: 22, 80, 443 only.
- [ ] `inventory/hosts.ini` points to it, `make secrets` was run, `.vault_pass` is on your machine.
- [ ] `make ping` answers `pong`.
- [ ] (Optional) a DuckDNS name with `letsencrypt_enabled=true` for a trusted certificate.
- [ ] Remember to **stop / delete the instances after the evaluation**.

## Live demonstration

| # | What to show | How |
|---|---|---|
| 1 | No secret in the repository | `git grep -nIiE 'password\|passwd\|secret' -- ':!*.md'`: only variable names and secret *file paths*, no values. `git check-ignore -v .vault_pass inventory/group_vars/all/vault.yml`. `head -1 inventory/group_vars/all/vault.yml` shows `$ANSIBLE_VAULT;1.1;AES256` |
| 2 | Fully automated deployment on a fresh server | `make deploy`: from bare Ubuntu to the site, ends with the URLs |
| 3 | Several servers in parallel | Two hosts in `[cloud1]`, `make deploy` deploys both at the same time |
| 4 | Idempotency | `make deploy` again: the recap shows `changed=0` for every host |
| 5 | The site works, same as Inception | `https://<domain>/`, log in at `/wp-admin/` as `youmoukh` (`make vault-view` for the password), the user `younes` exists, upload an image, write a post |
| 6 | phpMyAdmin works with the same database | `https://<domain>/phpmyadmin/`, log in as `younesm`, open `wordpress_db`, the new post is in `wp_posts`. Root login is refused on purpose |
| 7 | Routing by URL | `curl -kI http://<ip>/` → 301 to HTTPS; `curl -kI https://<ip>/` (IP instead of the name) → 301 to the domain; `/phpmyadmin` → 301 to `/phpmyadmin/` |
| 8 | TLS | The padlock (Let's Encrypt) or the certificate details (self-signed fallback). `curl -kv https://<domain>/ 2>&1 \| grep -E 'TLSv\|subject'` |
| 9 | Only 22 / 80 / 443 reachable | `nmap -Pn -p- <ip>` from your machine (or `nmap -Pn -p 22,80,443,3306,6379,8080,9000 <ip>`). (server) `sudo ufw status verbose` |
| 10 | Database not reachable from the internet | `nc -vz -w3 <ip> 3306` fails. (server) `sudo docker compose -f /opt/cloud1/docker-compose.yml ps`: only nginx has published ports |
| 11 | 1 process = 1 container | (server) `cd /opt/cloud1 && for s in nginx wordpress mariadb redis phpmyadmin; do echo -n "$s: "; sudo docker compose exec -T $s cat /proc/1/cmdline \| tr '\0' ' '; echo; done` |
| 12 | Restart after reboot, data preserved | `make reboot`: counts posts/users/uploads, reboots, checks the site, compares the counts. Or reboot from the cloud console and reload the post / image you created in step 5 |
| 13 | Ansible roles | `ls roles/`, open `site.yml` |
| 14 | docker-compose.yml | `roles/stack/files/docker-compose.yml` (copied to `/opt/cloud1/` on the server) |

## Questions you should be able to answer

**Why Ansible, and how is it organised?**
Agentless (SSH + Python only, exactly what the subject guarantees), declarative,
idempotent modules. `site.yml` applies the roles in order: `common` (packages,
waits for cloud-init), `firewall` (UFW), `docker` (official Docker CE repo),
`duckdns` (optional), `tls` (self-signed certificate), `stack` (compose files,
secrets, build, start, Let's Encrypt, systemd unit), `wordpress` (wp-setup job),
`verify` (smoke tests). Parallelism comes from Ansible's forks: each task runs on
every host at the same time.

**What did you change from Inception, and why?** (README, "From Inception to Cloud-1")
- WordPress: Inception ran the installation and php-fpm in one container, with
  `sleep 30`. Now php-fpm is alone; the installation is `wp-setup.sh`, a one-shot
  container from the same image, idempotent so it can run at every deploy.
- MariaDB: Inception ran `service mariadb start` + SQL at every start, then
  `mysqld_safe` (a wrapper script + mysqld = 2 processes) as root. Now the
  entrypoint initialises only when the data directory is empty, using a temporary
  server on a private socket, then `exec mariadbd`: mariadbd becomes PID 1, as `mysql`.
- nginx: Inception baked the private key into the image (anyone with the image
  has the key). Now certificates are created on the server and mounted read-only.
- Secrets: clear-text files and `.env` in the repo → ansible-vault + Docker secrets.

**php-fpm and Apache have several processes. Is that "1 process per container"?**
Yes: one *service* per container. php-fpm, nginx and Apache are a master process
with workers they manage themselves; PID 1 is that master. What the rule forbids
is several services in one container (e.g. installing WordPress and running
php-fpm, or a supervisor running nginx + php).

**Why does `exec` matter in the entrypoints?**
`exec` replaces the shell with the server process, so it becomes PID 1, receives
the stop signals from Docker directly (clean shutdown) and is the only process left.

**How do the containers talk to each other?**
Two Docker networks. `frontend`: nginx, wordpress, phpmyadmin. `backend`
(`internal: true`, no route to the internet): wordpress, phpmyadmin, mariadb,
redis. Services find each other by name through Docker's DNS (`mariadb:3306`,
`wordpress:9000`, `redis:6379`).

**Why is the database not reachable from the internet?**
Three layers: no port of mariadb is published on the host; it's only on an internal
network; UFW drops everything except 22/80/443 (plus the cloud security group).

**Docker is known to bypass UFW. Is that a problem here?**
Docker writes its own iptables rules for *published* ports, so a published port
would be open even if UFW denies it. Only nginx publishes ports (80 and 443),
which must be open anyway, so nothing else is exposed.

**How are secrets handled?**
`make secrets` generates random passwords into `vault.yml`, encrypted with
ansible-vault (AES-256) and git-ignored, like `.vault_pass`. Ansible decrypts
them in memory and writes them on the server as files in `/opt/cloud1/secrets`
(directory readable by root only). Compose mounts them as Docker secrets in
`/run/secrets/` inside the containers that need them. They never appear in an
image, an environment variable or `docker inspect`. WordPress reads the DB
password from `/run/secrets/db_password` at run time: it isn't written in
`wp-config.php`. Tasks handling them use `no_log`.

**What makes the deployment idempotent?**
Declarative modules (apt, copy, template, ufw, systemd, docker_compose_v2) only
change what differs. Commands are guarded: the certificate with `creates:`,
`wp-setup.sh` checks before every action and prints whether it changed something.
Images are rebuilt only when their sources change, and compose only recreates a
container whose configuration or image changed.

**Why does the site come back after a reboot, with its data?**
Docker is enabled at boot, every container has `restart: unless-stopped`, and the
`cloud1.service` systemd unit runs `docker compose up` at boot as a second
safety net. nginx resolves upstreams per request (Docker DNS resolver), so start-up
order doesn't matter. Data lives in bind mounts in `/opt/cloud1/data` (database
files, WordPress files and uploads, certificates): containers are disposable,
the data isn't.

**How does routing by URL work?** (`roles/stack/templates/nginx.conf.j2`)
Port 80: answers Let's Encrypt challenges, redirects everything else to HTTPS.
Port 443, default server: any unknown host (raw IP, alias) → 301 to the canonical
domain. Port 443 for the domain: `/phpmyadmin/` is proxied to the phpMyAdmin
container, `.php` goes to php-fpm over FastCGI, static files are served directly
from the WordPress volume (read-only).

**How does TLS work?**
A self-signed certificate is always created first, so HTTPS works from the first
start. If `letsencrypt_enabled` and a real domain are set, certbot (one-shot
container) proves the domain through nginx (webroot), nginx switches to the
trusted certificate, and a cron job renews it. If Let's Encrypt fails, the site
keeps the self-signed certificate.

**Why build images instead of using official ones everywhere?**
The subject allows official images, but the project starts from my Inception
images; they're ported and fixed rather than replaced. phpMyAdmin and certbot
were not part of Inception and use official images.

**What does the instance cost / how did you size it?**
1 vCPU, 1 GB of RAM is enough (free-tier sized). The stack uses about
400–500 MB. Instances are stopped/deleted after use.

**How did you use AI?** (subject chapter II)
Be honest and specific: which parts were generated, what you reviewed, tested
and changed, and that you can explain every file.
