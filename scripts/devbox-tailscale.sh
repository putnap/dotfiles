#!/bin/bash
# Puts the dev box on my tailnet as `devbox`, without root: Tailscale in userspace in my home, as a systemd user
# service (linger keeps it up). Tailnet connections reach the box's own localhost ports: ssh, CLIProxyAPI, Ovis.
# Run from the Mac; safe to run again:
#   ssh devbox bash -s < ~/dotfiles/scripts/devbox-tailscale.sh
set -euo pipefail

VERSION=1.104.7
SHA256=e56693ff74a64f2591b7e819c280635a100aae1ddfb0ef058fcd052b7cd8d16c
# Tailscale's default; a fixed port so direct connections don't depend on a random pick.
PORT=41641
HOSTNAME_ON_TAILNET=devbox
BIN=$HOME/.local/bin
STATE=$HOME/.local/state/tailscale
UNIT=$HOME/.config/systemd/user/tailscaled.service

main() {
  chmod 700 "$HOME"
  local changed=no
  install_tailscale && changed=yes
  write_service && changed=yes
  start_service "$changed"
  join_tailnet
  print_status
}

# Succeeds when it installed something, fails when the pinned version is already there.
install_tailscale() {
  if [ "$("$BIN/tailscale" version 2>/dev/null | head -1)" = "$VERSION" ]; then
    return 1
  fi
  local tmp
  tmp=$(mktemp -d)
  curl -fsSL "https://pkgs.tailscale.com/stable/tailscale_${VERSION}_amd64.tgz" -o "$tmp/tailscale.tgz"
  echo "$SHA256  $tmp/tailscale.tgz" | sha256sum --check --quiet
  tar -xzf "$tmp/tailscale.tgz" -C "$tmp"
  mkdir -p "$BIN"
  install -m 755 "$tmp/tailscale_${VERSION}_amd64/tailscale" "$tmp/tailscale_${VERSION}_amd64/tailscaled" "$BIN/"
  rm -rf "$tmp"
}

# Succeeds when the unit file changed.
write_service() {
  mkdir -p "$STATE" "$(dirname "$UNIT")"
  local wanted
  wanted=$(cat <<EOF
[Unit]
Description=Tailscale in userspace, as $(id -un)
[Service]
ExecStart=$BIN/tailscaled --tun=userspace-networking --statedir=$STATE --socket=$STATE/tailscaled.sock --port=$PORT
Restart=always
[Install]
WantedBy=default.target
EOF
)
  [ "$(cat "$UNIT" 2>/dev/null)" != "$wanted" ] || return 1
  printf '%s\n' "$wanted" >"$UNIT"
}

# Restarts only for a new binary or unit: a restart drops ssh sessions that run over the tailnet.
start_service() {
  systemctl --user daemon-reload
  systemctl --user enable --now tailscaled
  if [ "$1" = yes ]; then
    systemctl --user restart tailscaled
  fi
  wait_for_socket
}

wait_for_socket() {
  for _ in $(seq 20); do
    [ -S "$STATE/tailscaled.sock" ] && return
    sleep 0.5
  done
  echo "devbox-tailscale: tailscaled did not start; see: journalctl --user -u tailscaled" >&2
  exit 1
}

# The first run prints a sign-in link to open on the Mac; later runs are already signed in.
join_tailnet() {
  tailscale up --hostname "$HOSTNAME_ON_TAILNET"
}

print_status() {
  tailscale status --self --peers=false
}

tailscale() {
  "$BIN/tailscale" --socket "$STATE/tailscaled.sock" "$@"
}

main
