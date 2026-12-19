#!/usr/bin/env bash
# Step 3: give the QEMU guest a network.
#
# mkqnximage starts QEMU with a tap device attached to the libvirt bridge
# 'virbr0' (192.168.122.0/24, with DHCP from libvirt's dnsmasq). QEMU creates
# that tap through 'qemu-bridge-helper', which only attaches to bridges
# listed in bridge.conf. This is the QEMU equivalent of the virtio_net
# device the QVP simulator gave the Qualcomm target.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[[ "$(cat /proc/1/comm)" == systemd ]] || die "systemd is not running. Run scripts/01-install-host-deps.sh, then 'wsl --shutdown'."

info "Starting libvirtd and its 'default' NAT network (virbr0)"
sudo systemctl enable --now libvirtd
if ! sudo virsh net-info default >/dev/null 2>&1; then
    die "libvirt has no 'default' network. Recreate it: sudo virsh net-define /usr/share/libvirt/networks/default.xml"
fi
sudo virsh net-autostart default >/dev/null
sudo virsh net-start default 2>/dev/null || true
ip link show virbr0 >/dev/null || die "virbr0 did not come up"
ok "virbr0: $(ip -4 -br addr show virbr0 | awk '{print $3}')"

info "Allowing qemu-bridge-helper to use virbr0"
# Distro QEMU reads /etc/qemu; a QEMU built from source reads /usr/local/etc/qemu.
for d in /etc/qemu /usr/local/etc/qemu; do
    [[ $d == /usr/local/etc/qemu && ! -x /usr/local/bin/qemu-system-aarch64 ]] && continue
    sudo mkdir -p "$d"
    grep -qs '^allow virbr0' "$d/bridge.conf" || echo 'allow virbr0' | sudo tee -a "$d/bridge.conf" >/dev/null
    sudo chmod 644 "$d/bridge.conf"
done

helper=$(ls /usr/lib/qemu/qemu-bridge-helper /usr/libexec/qemu-bridge-helper /usr/local/libexec/qemu-bridge-helper 2>/dev/null | head -n1) || true
if [[ -n "$helper" ]]; then
    [[ -u "$helper" ]] || { sudo chmod u+s "$helper"; info "set setuid on $helper (it needs root to create tap devices)"; }
    ok "bridge helper: $helper"
else
    warn "qemu-bridge-helper not found; guest networking may fail"
fi

ok "network ready"
