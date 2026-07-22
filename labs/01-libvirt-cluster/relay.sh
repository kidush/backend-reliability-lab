#!/usr/bin/env bash
# Local libvirt socket relayed to the homelab over SSH via virt-ssh-helper.
#
# Why this exists:
#   The dmacvicar libvirt provider uses a pure-Go libvirt client (digitalocean/go-libvirt).
#   It cannot use virt-ssh-helper, and every raw remote transport (qemu+ssh, forwarded
#   socket) trips this homelab's libvirtd peer-pid bug on connect:
#       "internal error: Cannot find start time for pid <N>"
#   Only the virt-ssh-helper path works (it's what system `virsh` uses). This relay runs
#   virt-ssh-helper on the homelab and exposes it as a LOCAL unix socket, which the
#   provider connects to with:  uri = "qemu+unix:///system?socket=$SOCK"
#
# Usage:
#   ./relay.sh          # start the relay in the background, then `terraform apply`
#   ./relay.sh stop     # tear it down
set -euo pipefail

SOCK="${LIBVIRT_RELAY_SOCK:-/tmp/lv-homelab.sock}"
SSH_KEY="${LIBVIRT_SSH_KEY:-$HOME/.ssh/id_rsa}"
REMOTE="${LIBVIRT_REMOTE:-tlins@homelab}"

stop() {
  pkill -f "UNIX-LISTEN:$SOCK" 2>/dev/null || true
  rm -f "$SOCK"
  echo "relay stopped ($SOCK)"
}

case "${1:-start}" in
  stop) stop; exit 0 ;;
  start) ;;
  *) echo "usage: $0 [start|stop]" >&2; exit 2 ;;
esac

command -v socat >/dev/null || { echo "socat not installed (sudo dnf install -y socat)" >&2; exit 1; }

# socat EXEC/SYSTEM mis-parse an inline command that contains spaces on this version,
# so hand it a single-token wrapper script instead. `exec` gives ssh stdio directly,
# keeping the binary libvirt RPC stream intact.
HELPER="${TMPDIR:-/tmp}/lv-relay-helper.sh"
cat > "$HELPER" <<EOF
#!/bin/sh
exec ssh -i "$SSH_KEY" -o BatchMode=yes "$REMOTE" virt-ssh-helper qemu:///system
EOF
chmod +x "$HELPER"

stop
setsid socat "UNIX-LISTEN:$SOCK,fork,mode=0600" "EXEC:$HELPER" >/tmp/socat-lv.log 2>&1 &

# wait for the socket to appear
for _ in $(seq 1 20); do [ -S "$SOCK" ] && break; sleep 0.2; done
[ -S "$SOCK" ] || { echo "relay failed to start; see /tmp/socat-lv.log" >&2; exit 1; }
echo "relay up: $SOCK  ->  $REMOTE virt-ssh-helper qemu:///system"
