#!/bin/bash

if [[ $EUID -ne 0 ]]; then
   echo "This script must be run as root" 
   exit 1
fi

# Check if there are all the dependencies installed

# Check if curl is installed
if command -v curl > /dev/null 2>&1; then
    echo "curl is installed"
else
   echo "curl is not installed. Installing curl..."
   sudo apt update && sudo apt install curl -y
fi

# Check if unzip is installed
if command -v unzip > /dev/null 2>&1; then
    echo "unzip is installed"
else
   echo "unzip is not installed. Installing unzip..."
   sudo apt update && sudo apt install -y unzip
fi

# Check if gh is installed
if command -v gh > /dev/null 2>&1; then
    echo "gh is installed"
else
    echo "gh is not installed. Installing gh and dependencies..."
    (type -p wget >/dev/null || (sudo apt update && sudo apt install wget -y)) \
      && sudo mkdir -p -m 755 /etc/apt/keyrings \
      && out=$(mktemp) && wget -nv -O$out https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      && cat $out | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null \
      && sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
      && sudo mkdir -p -m 755 /etc/apt/sources.list.d \
      && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null \
      && sudo apt update \
      && sudo apt install gh -y
fi

# Check if the user is logged into gh
if sudo -u $SUDO_USER gh auth status > /dev/null 2>&1; then
    echo "user is logged into GitHub CLI"
else
    echo "user is not logged into GitHub CLI"
    sudo -u $SUDO_USER gh auth login
fi

# Check if bun is installed
if runuser -l $SUDO_USER -c "bash -i -c 'command -v bun'" > /dev/null 2>&1; then
    echo "bun is installed"
else
    echo "bun is not installed. Installing bun..."
    curl -fsSL https://bun.sh/install | sudo -u $SUDO_USER bash
fi
