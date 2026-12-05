# Cloud-1: automated deployment of Inception

Deploys the **Inception** site (WordPress + MariaDB + nginx + Redis cache),
plus phpMyAdmin, on one or more remote servers with a single command.
Everything is automated with **Ansible**, and every service runs in its own
Docker container (1 process = 1 container).

The nginx, WordPress, MariaDB and Redis images are the ones from the Inception
project, **ported** to the Cloud-1 rules (see
[From Inception to Cloud-1](#from-inception-to-cloud-1)). They are built on
each server from [`srcs/requirements/`](srcs/requirements). The original
Inception project is kept for reference in [`inception/`](inception).

```
                       Internet
                          │  only 22 / 80 / 443 are open (UFW)
                          ▼
             ┌──────────────────────────┐
             │ nginx  (TLS, routing)    │  80 → 301 to HTTPS, 443
             └───────┬──────────┬───────┘
         /  (php)    │          │  /phpmyadmin/
                     ▼          ▼
          ┌────────────────┐ ┌──────────────┐          "frontend" network
          │ wordpress      │ │ phpmyadmin   │
          │ (php-fpm)      │ │              │
          └──┬──────────┬──┘ └──────┬───────┘
             │          │           │                  "backend" network
             ▼          ▼           ▼                  (internal: no internet)
       ┌──────────┐ ┌──────────────────────┐
       │ redis    │ │ mariadb              │  never reachable from outside
       └──────────┘ └──────────────────────┘

  one-shot jobs:  wp-setup (wp-cli, installs WordPress)   certbot (Let's Encrypt)
```

## Quick start

On your machine (the "control node"):

```bash
pip install ansible                         # ansible-core >= 2.15
make deps                                   # community.docker, community.general
cp inventory/hosts.ini.example inventory/hosts.ini
$EDITOR inventory/hosts.ini                 # put the IP of your server(s)
make secrets                                # random passwords in an encrypted vault
make deploy                                 # deploy on every server in parallel
```

The server only needs **Ubuntu 22.04 LTS (or similar), an SSH daemon and
Python 3**, plus your SSH key for `root` or a sudo user. The first deployment
builds the images on the server and takes a few minutes; later runs only change
what changed.

At the end, the playbook prints the URLs:

| URL                              | What                                    |
|----------------------------------|-----------------------------------------|
| `https://<domain>/`              | WordPress                               |
| `https://<domain>/wp-admin/`     | WordPress admin (`wp_admin_user`)       |
| `https://<domain>/phpmyadmin/`   | phpMyAdmin (log in as `mariadb_user`)   |
| `http://<anything>`              | 301 redirect to `https://<domain>`      |
| `https://<ip or other name>`     | 301 redirect to `https://<domain>`      |

Passwords: `make vault-view`.

## Make targets

| Target            | Description                                                         |
|-------------------|---------------------------------------------------------------------|
| `make deps`       | Install the Ansible collections from `requirements.yml`            |
| `make secrets`    | Create `.vault_pass` and an encrypted `vault.yml` of random secrets |
| `make vault-view` / `make vault-edit` | Read / change the secrets                       |
| `make ping`       | Check that the servers are reachable                                |
| `make deploy`     | Deploy or update (idempotent, all servers in parallel)              |
| `make status`     | `docker compose ps` on every server                                 |
| `make reboot`     | Reboot the servers and prove the site and its data come back        |
| `make down`       | Stop and remove the containers, **keep** the data                   |
| `make purge`      | Stop everything and **delete** the data                             |
| `make syntax` / `make lint` | Syntax check / ansible-lint + yamllint                    |

Options: `LIMIT=server1` (one host only), `ARGS='-v --diff'`, `INVENTORY=...`.
Force a rebuild of the images: `make deploy ARGS='-e stack_force_build=true'`.

## From Inception to Cloud-1

The subject forbids deploying the Inception images unchanged. This is what was
changed in each one:

| Service | Inception | Cloud-1 |
|---|---|---|
| **wordpress** | One container ran `sleep 30`, `wp core download`, `wp config create`, `wp core install`, the Redis plugin setup **and** php-fpm. Not idempotent (a restart re-ran the install) | Runs **php-fpm only**. WordPress and wp-cli are downloaded at build time, and the installation moved to `wp-setup.sh`, an **idempotent one-shot job** (`wp-setup` service, same image). The DB password is read from the Docker secret at run time and never written to `wp-config.php`. No `chmod 777`, no `sudo` |
| **mariadb** | `service mariadb start` + `CREATE …` at **every** start, then `mysqld_safe` (wrapper + mysqld = 2 processes), `user = root` | The entrypoint initialises the database **once** (temporary server on a private socket), then `exec mariadbd`: one process, running as `mysql`. Options removed from recent MariaDB versions are dropped |
| **nginx** | TLS key and certificate **baked into the image**, TLSv1.3 only, `server_name localhost`, port 443 only | No secret in the image. The certificate is created on the server (self-signed, or Let's Encrypt), the configuration is generated by Ansible (routing by URL, redirects, hardening) and mounted read-only. Port 80 redirects to HTTPS |
| **redis** (Inception bonus) | `--protected-mode no` on the shared network | Same cache, but on the internal network only, runs as `redis`, no persistence, memory capped |
| **phpmyadmin** | not in Inception | Official `phpmyadmin` image (the subject allows official images) |
| **secrets** | Clear-text files in `secrets/`, a `.env` in the repository | Random values in an **ansible-vault** file that is git-ignored, delivered as Docker secrets |
| **paths** | Hard-coded `/home/youmoukh/data` | Variables (`project_dir`, `data_dir`), works on any server |
| **base image** | Debian 11, PHP 7.4 (end of life) | Debian 12, PHP 8.2 |

The site itself is the same: title, admin `youmoukh`, a second user `younes`
(contributor), database `wordpress_db` / user `younesm`, Redis object cache.

## How each requirement is met

| Subject requirement | Implementation |
|---|---|
| Fully automated deployment | `site.yml`: one command from a bare Ubuntu to a working site |
| Restarts automatically after a reboot | Docker enabled at boot, every container has `restart: unless-stopped`, and the `cloud1.service` systemd unit runs `docker compose up` at boot. nginx resolves upstreams at request time, so start-up order doesn't matter |
| Data kept across reboots | Database and WordPress files (uploads, themes, plugins) are bind mounts in `/opt/cloud1/data`. `make reboot` counts posts, users and uploads, reboots, then checks they are the same |
| Several servers in parallel | Every host in the `[cloud1]` group is deployed at the same time (`forks = 20`); each can have its own `domain_name` |
| Works on a fresh Ubuntu 22.04 with SSH + Python | The roles install everything (Docker from the official repository, UFW...) and wait for cloud-init on first boot |
| 1 process = 1 container | nginx, wordpress (php-fpm), mariadb, redis, phpmyadmin; wp-cli and certbot are one-shot jobs |
| Limited and secure public access | Only nginx publishes ports. MariaDB and Redis are on an `internal` Docker network with no route out, phpMyAdmin refuses the MariaDB root account, and nginx blocks `xmlrpc.php`, dotfiles and PHP in uploads |
| WordPress components installed by ourselves | Our own images for nginx, php-fpm/WordPress, MariaDB and Redis; `wp-setup` installs the site, the users and the cache plugin |
| `docker-compose.yml` | [`srcs/docker-compose.yml`](srcs/docker-compose.yml) |
| SQL database works with WordPress and phpMyAdmin | Both talk to `mariadb` over the backend network; each deployment checks both pages and the Redis cache |
| TLS when possible | Self-signed certificate at all times, replaced by Let's Encrypt when a real domain is configured (renewed by cron); HTTP → HTTPS redirect |
| Redirect to the right site depending on the URL | `/` → WordPress, `/phpmyadmin/` → phpMyAdmin, unknown host / IP / alias → canonical domain, HTTP → HTTPS |
| Only 22, 80, 443 open | `firewall` role: UFW denies all incoming traffic except 22, 80, 443. The deployment checks from your machine that 443 is open and 3306/9000/8080 are closed |
| Ansible organised into roles | `common`, `firewall`, `docker`, `duckdns`, `tls`, `stack`, `wordpress`, `verify` |
| Portable | Nothing depends on the development machine: the inventory and secrets are per user, all host-specific values are variables |
| Docker images | Built from `srcs/requirements/` (Debian 12 based, from Inception); official images for phpMyAdmin and certbot |
| Idempotent | Only declarative modules, plus commands guarded by `creates:` or by explicit change detection. Images are rebuilt only when their sources change. A second `make deploy` reports `changed=0` |
| No hard-coded secrets | Secrets are generated randomly into `vault.yml`, encrypted with ansible-vault and git-ignored. On the server they are Docker secrets (`/opt/cloud1/secrets`, root-only), never environment variables or image layers |

## Configuration

All settings are in [`inventory/group_vars/all/main.yml`](inventory/group_vars/all/main.yml)
and can be overridden per host (inventory line or `inventory/host_vars/<host>.yml`).

### Domain name and HTTPS

Without a domain, the site is served on the server IP with a self-signed
certificate (the browser will warn about it). To get a trusted certificate:

1. Create a free name, for example on [DuckDNS](https://www.duckdns.org), and
   put the token in the vault (`make vault-edit` → `vault_duckdns_token`).
2. In the inventory:

   ```ini
   server1 ansible_host=203.0.113.10 domain_name=my-cloud1.duckdns.org duckdns_enabled=true letsencrypt_enabled=true letsencrypt_email=me@example.com
   ```

3. `make deploy`. The `duckdns` role points the name at the server (and again
   after every reboot, since the public IP may change). The stack then gets a
   Let's Encrypt certificate with certbot (webroot) and switches nginx to it.
   If Let's Encrypt fails, the site keeps working with the self-signed
   certificate. Use `letsencrypt_staging=true` while testing to avoid rate limits.

### Secrets

`make secrets` creates:

* `.vault_pass`: the vault password (git-ignored, keep it safe),
* `inventory/group_vars/all/vault.yml`: the encrypted secrets (git-ignored).

The database passwords are only applied when the database is first
initialised. Changing them later in the vault does not change them in an
existing database (`make purge` then `make deploy` starts from scratch).

## Repository layout

```
├── Makefile
├── site.yml            deployment playbook
├── reboot.yml          reboot + persistence check
├── destroy.yml         stop / purge
├── ansible.cfg
├── requirements.yml    Ansible collections
├── srcs/               what runs on the servers (same layout as Inception)
│   ├── docker-compose.yml
│   └── requirements/   images ported from Inception
│       ├── mariadb/    Dockerfile, conf/50-server.cnf, tools/entrypoint.sh
│       ├── nginx/      Dockerfile, conf/nginx.conf
│       ├── redis/      Dockerfile, conf/redis.conf
│       └── wordpress/  Dockerfile, conf/www.conf, conf/cloud1.ini,
│                       tools/entrypoint.sh, tools/wp-setup.sh
├── inventory/
│   ├── hosts.ini.example
│   └── group_vars/all/
│       ├── main.yml            settings
│       └── vault.yml.example   secret names (the real vault.yml is generated)
├── roles/
│   ├── common      base packages, automatic security updates, waits for cloud-init
│   ├── firewall    UFW: 22/80/443 only
│   ├── docker      Docker CE + compose plugin, log rotation, enabled at boot
│   ├── duckdns     (optional) dynamic DNS record + cron
│   ├── tls         fallback self-signed certificate
│   ├── stack       copies srcs/ to the server, .env, Docker secrets,
│   │               nginx/phpMyAdmin configuration, build + start,
│   │               Let's Encrypt, systemd unit
│   ├── wordpress   runs the idempotent wp-setup job
│   └── verify      HTTPS/phpMyAdmin/Redis checks, open/closed ports from outside
├── scripts/gen-secrets.sh
└── inception/          the original Inception project, for reference (not deployed;
                        its password files are replaced by *.txt.example)
```

On the server everything is under `/opt/cloud1`:

```
/opt/cloud1/
├── docker-compose.yml   .env
├── requirements/        image sources
├── secrets/             (0700) Docker secrets
├── config/              nginx site, phpMyAdmin settings
└── data/                persistent: mariadb/, wordpress/, certs/, letsencrypt/
```

## Costs and cleanup

The servers are real, paid resources. Use a small instance (1 vCPU / 1–2 GB of
RAM is enough, e.g. a free-tier eligible one), and run `make down` / delete the
instance when you are done. Also open only ports 22, 80 and 443 in the cloud
provider's security group / firewall: it adds a layer on top of UFW.

## Notes on AI usage

This project was written with the help of an AI assistant (Claude), starting
from my Inception project. The code was reviewed, and every design choice
(container split, networks, secrets handling, TLS strategy, idempotency) is
explained above and in the comments, so that each part can be explained and
defended during evaluation.
