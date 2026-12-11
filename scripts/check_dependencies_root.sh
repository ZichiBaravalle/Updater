#!/bin/bash
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root"; exit 1; }

# 1. pacchetti apt mancanti → un solo update + install
missing=()
for cmd in curl unzip; do
  command -v "$cmd" >/dev/null || missing+=("$cmd")
done
if (( ${#missing[@]} )); then
  apt-get install -y "${missing[@]}"
fi

# 2. gh dal repo ufficiale (stessi passi di prima, senza sudo e con curl)
if ! command -v gh >/dev/null; then
  mkdir -p -m 755 /etc/apt/keyrings
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    -o /etc/apt/keyrings/githubcli-archive-keyring.gpg
  chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list
  apt-get install -y gh
fi

# 3. gh autenticato (GH_TOKEN oppure login di root)
gh auth status >/dev/null 2>&1 || gh auth login

# 4. bun in /usr/local/bin, visibile anche a systemd
command -v bun >/dev/null || curl -fsSL https://bun.sh/install | BUN_INSTALL=/usr/local bash
