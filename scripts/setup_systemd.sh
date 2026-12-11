#!/bin/bash
# Installs (or updates) the systemd service + daily timer of the updater, then restarts the timer.
# Run as root on the Proxmox host, after scripts/check_dependencies_root.sh and with .env filled in:
#   bash scripts/setup_systemd.sh
# Safe to run again after every update of the repo.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root"; exit 1; }

# Updater folder = parent of the folder of this script, wherever the repo was cloned
UPDATER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNITS_DIR=/etc/systemd/system

BUN="$(command -v bun || true)"
[[ -n "$BUN" ]] || { echo "bun not found: run scripts/check_dependencies_root.sh first"; exit 1; }
[[ -f "$UPDATER_DIR/.env" ]] || { echo "Missing $UPDATER_DIR/.env: copy .env.example and fill it in"; exit 1; }

echo "Installing dependencies in $UPDATER_DIR"
(cd "$UPDATER_DIR" && "$BUN" install --frozen-lockfile)

# The service in the repo assumes /root/Updater and /usr/local/bin/bun: write the real paths of this host
echo "Writing $UNITS_DIR/updater.service and updater.timer"
sed -e "s#^WorkingDirectory=.*#WorkingDirectory=$UPDATER_DIR#" \
    -e "s#^ExecStart=.*#ExecStart=$BUN run index.ts#" \
    "$UPDATER_DIR/systemd/updater.service" > "$UNITS_DIR/updater.service"
cp "$UPDATER_DIR/systemd/updater.timer" "$UNITS_DIR/updater.timer"
chmod 644 "$UNITS_DIR/updater.service" "$UNITS_DIR/updater.timer"

# Reload systemd, check the units, enable the timer at boot and restart it with the new files
systemctl daemon-reload
systemd-analyze verify "$UNITS_DIR/updater.service" "$UNITS_DIR/updater.timer"
systemctl enable updater.timer
systemctl restart updater.timer

echo
systemctl --no-pager list-timers updater.timer
echo
echo "Run now:  systemctl start updater.service"
echo "Logs:     journalctl -u updater.service -n 100"
