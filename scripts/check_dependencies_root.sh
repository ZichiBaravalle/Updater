#!/bin/bash
# Installs the host dependencies of the updater. Run as root on the Proxmox host (it has no sudo):
#   bash scripts/check_dependencies_root.sh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root"; exit 1; }

# 1. missing apt packages: one update + one install
missing=()
for cmd in curl unzip; do
  command -v "$cmd" >/dev/null || missing+=("$cmd")
done
if (( ${#missing[@]} )); then
  apt-get update || echo "apt-get update had errors (e.g. Proxmox enterprise repo without subscription), continuing"
  apt-get install -y "${missing[@]}"
fi

# 2. gh from the official GitHub repository
if ! command -v gh >/dev/null; then
  mkdir -p -m 755 /etc/apt/keyrings
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    -o /etc/apt/keyrings/githubcli-archive-keyring.gpg
  chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list
  # needed: apt does not know the packages of the repository just added.
  # It fails on Proxmox without subscription (enterprise repo), but the other indexes are still downloaded.
  apt-get update || echo "apt-get update had errors (e.g. Proxmox enterprise repo without subscription), continuing"
  apt-get install -y gh
fi

# 3. gh authenticated for root (GH_TOKEN or interactive login)
gh auth status >/dev/null 2>&1 || gh auth login

# 4. bun in /usr/local/bin, so systemd finds it too
command -v bun >/dev/null || curl -fsSL https://bun.sh/install | BUN_INSTALL=/usr/local bash
