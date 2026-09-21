#!/usr/bin/env bash
# One-time setup: let zerotier-cli run as your user (no sudo) by copying the
# ZeroTier auth token to ~/.zeroTierOneAuthToken, which zerotier-cli reads.
set -euo pipefail

src=/var/lib/zerotier-one/authtoken.secret
dst="$HOME/.zeroTierOneAuthToken"

sudo install -m 600 -o "$USER" -g "$(id -gn)" "$src" "$dst"
echo "Token installed at $dst"
zerotier-cli info
