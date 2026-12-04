# Prometheus & Grafana Monitoring Stack

A lightweight, containerized monitoring solution featuring Prometheus for metrics collection, Grafana for visualization, and Node Exporter for system-level metrics.

## 🚀 Features

- **Prometheus**: Time-series database and monitoring system.
- **Grafana**: Data visualization and dashboarding tool.
- **Node Exporter**: Exposes hardware and OS metrics from the host.
- **Dockerized**: Easy to deploy and manage using Docker Compose.
- **Persistence**: Data is preserved across restarts using Docker volumes.

## 🛠️ Prerequisites

- [Docker](https://docs.docker.com/get-docker/)
- [Docker Compose](https://docs.docker.com/compose/install/)

## 🏃 Quick Start

1. **Spin up the stack:**
   ```bash
   docker compose up -d
   ```

2. **Verify containers are running:**
   ```bash
   docker compose ps
   ```

## 🌐 Accessing the Services

| Service | URL | Default Credentials |
| :--- | :--- | :--- |
| **Grafana** | [http://localhost:3007](http://localhost:3007) | `admin` / `admin` |
| **Prometheus** | [http://localhost:9097](http://localhost:9097) | None |
| **Node Exporter** | [http://localhost:9107](http://localhost:9107) | None |

## ⚙️ Configuration

### Prometheus
The `prometheus.yml` file defines the scrape targets. By default, it is configured to scrape:
- Prometheus itself (`localhost:9090`)
- Node Exporter (`node_exporter:9100`)

### Grafana
- **First Login**: Default credentials are `admin` / `admin` (override `GF_SECURITY_ADMIN_PASSWORD` in `docker-compose.override.yml` when exposing publicly).
- **Auto-Provisioned Data Source & Dashboards**: `docker-compose.yml` mounts `./grafana/provisioning` into `/etc/grafana/provisioning`, which automatically configures:
  - **Prometheus** data source (`http://prometheus:9090`, `uid: prometheus`, default)
  - **Node Exporter Full** (Grafana ID `1860`) — CPU, RAM, disk, network
  - **Better NVIDIA DCGM Dashboard** (Grafana ID `22515`) — GPU metrics (used with `--profile gpu`)

> **Note on `nvidia/dcgm-exporter:latest` (DCGM 4.x):** Newer `dcgm-exporter` images use OpenMetrics 4.x metric names (`DCGM_FI_DEV_GPU_TEMP_CELSIUS`, `DCGM_FI_DEV_BOARD_POWER_WATTS`, `DCGM_FI_DEV_FB_USED_BYTES`, `DCGM_FI_DEV_GPU_UTIL_RATIO`, `DCGM_FI_DEV_SM_CLOCK_HERTZ`, `DCGM_FI_DEV_GPU_ENERGY_JOULES_TOTAL`, `DCGM_FI_PROF_TENSOR_UTIL_RATIO`) and lowercase `hostname` instead of `Hostname`. The provisioned `nvidia-dcgm-exporter.json` is already patched for DCGM 4.x; if you import another older DCGM dashboard from grafana.com and it shows "No data", update those metric names and `Hostname` → `hostname`.

## 💓 Dead man's switch (server-down detection)

Every server monitors itself, so when a server dies its own Alertmanager dies too and nothing is sent.
To catch that, each stack sends a heartbeat to [healthchecks.io](https://healthchecks.io) every minute.
If the pings stop, **healthchecks.io** (not the server) posts "DOWN" to Telegram, and "UP" when they resume.

How it works:
1. `alert.rules.yml` has a `Watchdog` alert (`expr: vector(1)`) that is always firing.
2. `alertmanager.yml` routes `Watchdog` to the `heartbeat` webhook receiver (`repeat_interval: 1m`) — it never reaches Telegram.
3. The webhook URL comes from `HEARTBEAT_URL` in `.env`.

Setup (once per server):
1. On healthchecks.io create a check named after the server: **Period 2 min, Grace 3 min**.
2. Add the Telegram integration (same chat as the alerts) to the check.
3. Put the ping URL in `.env`: `HEARTBEAT_URL=https://hc-ping.com/<uuid>` and `docker compose up -d alertmanager`.
4. Test: `docker compose stop alertmanager` → Telegram "DOWN" after ~3 min → `docker compose start alertmanager` → "UP".

Hosts without the Docker stack (Raspberry Pi): `sudo deploy/heartbeat-cron/install.sh https://hc-ping.com/<uuid>` installs a 1-minute cron ping instead.

## 🌍 Public Grafana on a domain (own Cloudflare tunnel)

To put Grafana on `grafana-<server>.bhgroup.uz`, give it its **own** tunnel running as a container,
never a new hostname in the server's systemd `cloudflared` (that one carries SSH; breaking it locks us out).

1. On the Mac (bhgroup.uz cert is `~/.cloudflared/cert.pem`):
   `cloudflared --origincert ~/.cloudflared/cert.pem tunnel create <server>-grafana`, then
   `cloudflared --origincert ~/.cloudflared/cert.pem tunnel route dns <UUID> grafana-<server>.bhgroup.uz`.
2. Copy `~/.cloudflared/<UUID>.json` to the server as `~/.cloudflared-grafana/creds.json` and add
   `~/.cloudflared-grafana/config.yml`:
   ```yaml
   tunnel: <UUID>
   credentials-file: /etc/cloudflared/creds.json
   ingress:
     - hostname: grafana-<server>.bhgroup.uz
       service: http://grafana:3000
     - service: http_status:404
   ```
3. In that server's (gitignored) `docker-compose.override.yml`:
   ```yaml
   services:
     grafana:
       environment:
         - GF_SECURITY_ADMIN_PASSWORD=<strong password>   # public now: never admin/admin
         - GF_SERVER_ROOT_URL=https://grafana-<server>.bhgroup.uz
     cloudflared-grafana:
       image: cloudflare/cloudflared:latest
       container_name: cloudflared_grafana
       command: tunnel --no-autoupdate --config /etc/cloudflared/config.yml run
       user: "1000:1000"
       volumes:
         - /home/<user>/.cloudflared-grafana:/etc/cloudflared:ro
       depends_on: [grafana]
       restart: unless-stopped
   ```
4. `docker compose up -d` → `docker logs cloudflared_grafana | grep Registered` → open the URL.

`GF_SECURITY_ADMIN_PASSWORD` only applies when Grafana's database is first created; on an existing
install change it with `docker exec grafana grafana cli admin reset-admin-password <pw>`.

## 📦 Host job metrics (textfile collector) and the media-archive alerts

`node_exporter` also reads `*.prom` files from `/var/lib/node_exporter/textfile_collector` on
the host (`--collector.textfile.directory`; in Docker that folder is bind-mounted at
`/textfile_collector`, and Docker creates it if missing, so hosts without such jobs see no
errors). The native unit in `deploy/node-exporter-host/` creates it too.

On the Madaniyat theatre servers the nightly SSD -> HDD media move
(`madaniyat-media-archive.service`, madaniyat_backend `deploy/media-archive/README.md`) writes
`madaniyat_media_archive_*` metrics there. Group `media-archive` in `alert.rules.yml`:

| Alert | Fires when | Severity |
| :--- | :--- | :--- |
| `MediaArchiveFailed` | `madaniyat_media_archive_last_run_success == 0` for 1m | critical |
| `MediaArchiveStale` | no successful run for 2 days (`time() - madaniyat_media_archive_last_success_timestamp_seconds > 172800`) for 10m | warning |
| `MediaArchiveSsdFilling` | `/` under 15% free for 30m, only on hosts that have the archive metrics | warning |

Servers without the archive job have none of these series, so the alerts stay quiet there.
First step on any of them: `journalctl -u madaniyat-media-archive -n 50` on that server.

**Testing the alert rules** (needs Docker; run it on a server, not a low-memory laptop):

```sh
tests/run_rule_tests.sh
```

It renders `alert.rules.yml` the way the prometheus entrypoint does (dummy `${...}` values) into
the git-ignored `alert.rules.rendered.yml`, then runs `promtool check rules` and
`promtool test rules tests/*_test.yml`.

## 🧹 Maintenance

**Stop the services:**
```bash
docker compose stop
```

**Stop and remove containers (keeps data):**
```bash
docker compose down
```

**Stop and remove containers (wipes data volumes):**
```bash
docker compose down -v
```

## 🚨 Troubleshooting

### "Context Deadline Exceeded" / "No Data" for Node Exporter on Ubuntu
To accurately collect host network packets, `node_exporter` is configured with `network_mode: host`. Prometheus reaches it using the `host.docker.internal` gateway.

If your Ubuntu server uses a strict internal firewall like UFW, it will block traffic coming from the Docker bridge network to the host, resulting in a `context deadline exceeded` error in Prometheus and "No data" in Grafana.

**The Fix:** Tell UFW to trust all internal Docker bridge IP ranges (172.16.0.0 to 172.31.255.255) by running this single command on your host:
```bash
sudo ufw allow from 172.16.0.0/12
```

### Disk shows the wrong size / stuck at 100% on hosts with **snap** Docker
If a host runs Docker installed as a **snap** (`which docker` → `/snap/bin/docker`), the
containerized `node_exporter` reports a bogus root-disk size (`node_filesystem_size_bytes` for
`/` equals `avail`, ~8 GB) and Grafana's "Disk Space Used Basic" panel sticks near 100%.

**Why:** snap-confined `dockerd` runs in its own mount namespace and replaces the bind-mounted
host root (`- /:/rootfs:ro`) with an empty tmpfs, so `--path.rootfs=/rootfs` stats a fake
filesystem instead of the real disk. This does **not** affect hosts running Docker from apt.

**The Fix:** run `node_exporter` natively on that host instead of in a container.
```bash
sudo deploy/node-exporter-host/install.sh          # installs binary + systemd unit on :9107
```
Then stop the containerized exporter on this host only, by creating a (gitignored)
`docker-compose.override.yml` next to `docker-compose.yml`:
```yaml
services:
  node_exporter:
    profiles: ["disabled-on-this-host"]   # keeps `docker compose up -d` from recreating it
```
No change to `prometheus.yml` is needed — Prometheus keeps scraping `host.docker.internal:9107`,
which now reaches the host-native exporter. Other (apt-Docker) servers are unaffected and keep
using the containerized exporter.

### Small / slow hosts that should not run Docker at all (Raspberry Pi)

Some machines are only ever **monitored targets**, never monitoring servers — the Raspberry Pi 4
(`ssh pi`, 192.168.1.104) is the first of these. Installing Docker there just to run one exporter
costs hundreds of MB of RAM and disk and adds sustained writes to a microSD card, for no benefit.

Install the exporter natively instead — the same script, no Docker required:

```bash
scp -r deploy/node-exporter-host pi:/home/pi/node-exporter-host
ssh pi 'sudo /home/pi/node-exporter-host/install.sh'
ssh pi 'curl -s localhost:9107/metrics | head'
```

`install.sh` auto-detects the CPU architecture (`x86_64` → `linux-amd64`, `aarch64` → `linux-arm64`,
`armv7l`/`armv6l` → `linux-armv7`), so the same script works on the x86 servers and on ARM boards.
Nothing else from this repo is deployed to such a host — no compose file, no override, no `.env`.

**Scraping an agent-only host:** `prometheus.yml` currently templates a single node target
(`${PC1_TARGET}` / `${PC1_ALIAS}` / `${PC1_IP}`). To also scrape the Pi, add a second entry to the
`node` job on whichever server's Prometheus should own it (the Pi shares the 192.168.1.x subnet with
the School server):

```yaml
  - job_name: "node"
    static_configs:
      - targets: ["${PC1_TARGET}"]
        labels: { alias: "${PC1_ALIAS}", ip: "${PC1_IP}" }
      - targets: ["192.168.1.104:9107"]
        labels: { alias: "Raspberry-Pi", ip: "192.168.1.104" }
```

⚠️ The job's `relabel_configs` rewrites `instance` to the constant `node_exporter:9100`. With more
than one target that collapses every host onto the same `instance` label and `InstanceDown` /
CPU / RAM / disk alerts can no longer tell them apart — drop that block (or make it per-target)
before adding a second target.

## 📂 Project Structure

- `docker-compose.yml`: Defines the services, networks, and volumes.
- `prometheus.yml`: Configuration file for Prometheus scrape jobs.
- `deploy/node-exporter-host/`: arch-aware installer + systemd unit for running `node_exporter`
  natively (snap-Docker hosts, and Docker-less boxes like the Raspberry Pi).
- `tests/`: promtool unit tests for `alert.rules.yml` (`tests/run_rule_tests.sh`).
