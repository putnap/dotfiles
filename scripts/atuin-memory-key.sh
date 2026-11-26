#!/bin/bash
# Logs a shared Linux box's atuin into my account with its key kept in memory, never on the box's disk:
# the key file becomes a symlink into /run/user/<uid>, which a reboot empties. herdr-app's tree
# (mods/tree/atuin-sync.js) puts the key back from this Mac after a reboot and says loudly when the
# box's threads stop reaching this Mac. Root on the box can still read memory; this keeps the key off
# disks, snapshots and backups. Run from this Mac, once per box (safe to run again):
#   ~/dotfiles/scripts/atuin-memory-key.sh devbox
set -euo pipefail

host=${1:?usage: atuin-memory-key.sh <ssh host>}

main() {
  local mac_key box_key
  mac_key=$(atuin info | key_path)
  box_key=$(ssh "$host" "bash -lc 'atuin info'" | key_path)
  put_key_in_memory "$mac_key" "$box_key"
  log_in
  resync
  echo "atuin on $host: logged in, its key in memory. herdr-app's tree watches its sync from now on."
}

key_path() {
  sed -n 's/^key path: //p'
}

# A key the box made itself is kept beside it as .before-memory: the records it encrypted are dropped later.
# The daemon restarts, as it holds the key it started with.
put_key_in_memory() {
  local mac_key=$1 box_key=$2
  ssh "$host" "set -e
    memory=/run/user/\$(id -u)/atuin/key
    umask 077
    mkdir -p \"\$(dirname \"\$memory\")\"
    cat > \"\$memory\"
    if [ -f '$box_key' ] && [ ! -L '$box_key' ]; then mv '$box_key' '$box_key.before-memory'; fi
    mkdir -p \"\$(dirname '$box_key')\"
    ln -sfn \"\$memory\" '$box_key'
    bash -lc 'atuin daemon restart >/dev/null'" <"$mac_key"
}

log_in() {
  local username
  username=$(atuin status | sed -n 's/^Username: //p')
  echo "atuin asks for $username's password on $host. At the key prompt press Enter: the right key is already there."
  ssh -t "$host" "bash -lc 'atuin login -u $username'"
}

# Records the box encrypted with its own key go; its shell history is put back from its local db and its threads
# from the agents' transcripts.
resync() {
  ssh "$host" "bash -lc 'atuin store purge && atuin history init-store && atuin threads import && atuin sync'"
}

main
