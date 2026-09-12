#!/bin/sh
# Dead man's switch for hosts WITHOUT the Docker stack (e.g. Raspberry Pi).
# Pings a healthchecks.io URL every minute from cron. If pings stop, healthchecks.io alerts Telegram.
#
# Usage: sudo ./install.sh https://hc-ping.com/<uuid>
set -eu
URL="${1:?usage: install.sh <healthchecks ping url>}"
cat > /etc/cron.d/heartbeat <<CRON
* * * * * root curl -fsS -m 10 --retry 3 -o /dev/null "$URL" >/dev/null 2>&1
CRON
chmod 644 /etc/cron.d/heartbeat
echo "installed /etc/cron.d/heartbeat -> $URL"
curl -fsS -m 10 -o /dev/null "$URL" && echo "first ping OK"
