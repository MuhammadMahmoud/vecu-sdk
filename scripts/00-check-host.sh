#!/usr/bin/env bash
# Step 0: check that this WSL2/Ubuntu host can build and run the vECU.
# Read-only: it changes nothing, it only reports.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

fail=0
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else warn "$1 -- $3"; fail=1; fi; }

info "Host checks"
if is_wsl; then
    ok "running inside WSL ($(uname -r))"
    check "WSL version 2 (not WSL1)" "[[ -d /run/WSL || \$(uname -r) == *WSL2* || -e /dev/vsock ]]" \
          "in PowerShell run: wsl --set-version <distro> 2"
    check "systemd is PID 1 (needed by libvirt for the QEMU network bridge)" \
          "[[ \$(cat /proc/1/comm) == systemd ]]" \
          "scripts/01-install-host-deps.sh enables it; then run 'wsl --shutdown' in PowerShell"
else
    warn "not WSL: fine on a native Ubuntu host, the guide just assumes WSL2"
fi

# shellcheck disable=SC1091
. /etc/os-release
check "Ubuntu 22.04 or 24.04 (QNX supports these as Linux hosts)" \
      "[[ \$ID == ubuntu && ( \$VERSION_ID == 22.04 || \$VERSION_ID == 24.04 ) ]]" \
      "found $PRETTY_NAME"
check "x86_64 host CPU (QNX SDP host tools are x86_64 only)" "[[ \$(uname -m) == x86_64 ]]" "found $(uname -m)"

free_gb=$(df -Pk "$HOME" | awk 'NR==2 {print int($4/1024/1024)}')
check "at least 15 GB free in \$HOME (SDP is ~5-8 GB)" "(( free_gb >= 15 ))" "only ${free_gb} GB free"
mem_gb=$(awk '/MemTotal/ {print int($2/1024/1024)}' /proc/meminfo)
check "at least 4 GB RAM visible to WSL" "(( mem_gb >= 4 ))" "only ${mem_gb} GB; raise 'memory=' in %UserProfile%\\.wslconfig"

if [[ -e /dev/kvm ]]; then ok "/dev/kvm present"; else
    warn "/dev/kvm missing: only matters for x86_64 guests (aarch64 is always emulated)"; fi

info "Tools"
for t in qemu-system-aarch64 ssh sshpass; do
    check "$t installed" "command -v $t" "run scripts/01-install-host-deps.sh"
done
check "QNX SDP at $QNX_SDP_DIR" "[[ -f $QNX_SDP_DIR/qnxsdp-env.sh ]]" "run scripts/02-install-qnx-sdp.sh"
check "libvirt bridge virbr0 up" "ip link show virbr0" "run scripts/03-setup-qemu-network.sh"
check "qemu-bridge-helper allows virbr0" "grep -qs '^allow virbr0' /etc/qemu/bridge.conf" \
      "run scripts/03-setup-qemu-network.sh"

echo
if (( fail )); then warn "some checks failed (see above)"; exit 1; fi
ok "host is ready"
