#!/usr/bin/env bash
# One-time setup: let zerotier-cli run as your user (no sudo afterwards) by copying
# the ZeroTier auth token to ~/.zeroTierOneAuthToken, which zerotier-cli reads.
#
# What it does, and only this:
#   sudo install -m 600 -o $USER /var/lib/zerotier-one/authtoken.secret ~/.zeroTierOneAuthToken
# Any process running as your user can then control the local ZeroTier node.
#
# Usage: ./install-token.sh            install (asks before doing anything)
#        ./install-token.sh --remove   delete the copied token
set -euo pipefail

src=/var/lib/zerotier-one/authtoken.secret
dst="$HOME/.zeroTierOneAuthToken"

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user, not as root." >&2
  exit 1
fi

if [[ ${1:-} == --remove ]]; then
  rm -f -- "$dst"
  echo "Removed $dst"
  exit 0
fi

command -v zerotier-cli >/dev/null || { echo "zerotier-cli not found: install ZeroTier (package zerotier-one) first." >&2; exit 1; }

echo "This will copy the ZeroTier auth token (root-owned) to:"
echo "  $dst"
[[ -e $dst ]] && echo "That file already exists and will be replaced."
read -rp "Continue? [y/N] " answer
[[ $answer == [yY] ]] || { echo "Cancelled."; exit 1; }

sudo install -m 600 -o "$USER" -g "$(id -gn)" "$src" "$dst"
echo "Token installed at $dst"
zerotier-cli info
