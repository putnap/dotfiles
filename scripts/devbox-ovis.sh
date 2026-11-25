#!/bin/bash
# Ovis on the dev box, showing its herdr-core terminals on my phone: Ovis's own installer (in my home, no sudo,
# a systemd user service on herdr-core), on a fixed port that Tailscale serves over HTTPS to my tailnet.
# Run from the Mac after scripts/devbox-tailscale.sh and `hc machine add devbox`; safe to run again:
#   ssh devbox bash -s < ~/dotfiles/scripts/devbox-ovis.sh
set -euo pipefail

# Only the first install; Ovis then updates itself (OVIS_AUTO_UPDATE), so a rerun never downgrades it.
FIRST_VERSION=v0.5.9
# Not Ovis's default 7317, which another user's Ovis on this shared box would take.
PORT=7318
CONFIG=$HOME/.config/ovis
TAILSCALE_SOCKET=$HOME/.local/state/tailscale/tailscaled.sock

main() {
  write_config
  install_ovis
  serve_on_tailnet
  print_pairing
}

# Ovis reads KEY=value lines from env in its config folder at each start.
write_config() {
  mkdir -p "$CONFIG"
  cat >"$CONFIG/env" <<EOF
OVIS_RUNTIME=herdr-core
OVIS_HC_BIN=$HOME/.local/bin/herdr-core
PORT=$PORT
OVIS_APP_NAME=devbox
OVIS_AUTO_UPDATE=1
EOF
}

install_ovis() {
  if [ -x "$HOME/.local/bin/ovis" ]; then
    return
  fi
  curl -fsSL https://ovis.sh/install.sh | OVIS_REF=$FIRST_VERSION OVIS_RUNTIME=herdr-core OVIS_NO_OPEN=1 sh
}

# HTTPS on the tailnet name (https://devbox.<tailnet>.ts.net): the phone installs the app only from a secure address.
serve_on_tailnet() {
  "$HOME/.local/bin/tailscale" --socket "$TAILSCALE_SOCKET" serve --bg --https=443 "http://127.0.0.1:$PORT"
}

print_pairing() {
  "$HOME/.local/bin/ovis" pair
}

main
