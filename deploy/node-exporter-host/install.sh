#!/usr/bin/env bash
#
# Install node_exporter as a native systemd service on :9107.
#
# Two cases call for this instead of the containerized exporter:
#
#   1. Hosts where Docker is installed as a *snap*. Snap-confined dockerd runs in its own
#      mount namespace and shadows the bind-mounted host root (/:/rootfs) with an empty
#      tmpfs, so the containerized node_exporter reports a bogus root-disk size
#      (size == avail, ~8 GB) instead of the real disk. Running node_exporter directly on
#      the host avoids the bind mount entirely and reports correct filesystem metrics.
#   2. Small, slow boxes that should not run Docker at all (e.g. the Raspberry Pi) — the
#      exporter is a single ~20 MB static binary and needs no runtime.
#
# On a host that also runs the stack, disable the containerized exporter afterwards by
# placing a docker-compose.override.yml next to docker-compose.yml (see repo README).
# On an agent-only host (Pi) there is nothing else to disable.
#
# Usage:  sudo ./install.sh [VERSION]   (VERSION defaults to the latest GitHub release)

set -euo pipefail

case "$(uname -m)" in
  x86_64)          ARCH=linux-amd64 ;;
  aarch64|arm64)   ARCH=linux-arm64 ;;
  armv7l|armv6l)   ARCH=linux-armv7 ;;
  *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac
VER="${1:-$(curl -sL -o /dev/null -w '%{url_effective}' \
  https://github.com/prometheus/node_exporter/releases/latest | sed 's#.*/tag/v##')}"

echo ">> Installing node_exporter v${VER} (${ARCH})"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -sSL -o "$tmp/ne.tgz" \
  "https://github.com/prometheus/node_exporter/releases/download/v${VER}/node_exporter-${VER}.${ARCH}.tar.gz"
tar xzf "$tmp/ne.tgz" -C "$tmp"

install -m 0755 "$tmp/node_exporter-${VER}.${ARCH}/node_exporter" /usr/local/bin/node_exporter

id node_exporter >/dev/null 2>&1 || \
  useradd --system --no-create-home --shell /usr/sbin/nologin node_exporter
chown node_exporter:node_exporter /usr/local/bin/node_exporter

install -m 0644 "$(dirname "$0")/node_exporter.service" /etc/systemd/system/node_exporter.service

# Free :9107 if the containerized exporter is still holding it, then start the service.
docker rm -f node_exporter >/dev/null 2>&1 || true

systemctl daemon-reload
systemctl enable --now node_exporter

echo ">> Done. Verifying:"
sleep 2
systemctl is-active node_exporter
curl -s localhost:9107/metrics | grep 'node_filesystem_size_bytes.*mountpoint="/"'
