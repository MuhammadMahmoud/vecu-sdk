#!/usr/bin/env bash
# Step 1: install host packages (QEMU, networking, Java for QNX Software Center).
# Also enables systemd in WSL, which libvirt needs for the guest network bridge.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

info "Installing host packages (sudo)"
sudo apt-get update
sudo apt-get install -y \
    qemu-system-arm qemu-system-x86 qemu-utils qemu-efi-aarch64 \
    libvirt-daemon-system libvirt-clients bridge-utils net-tools iproute2 \
    openssh-client sshpass avahi-utils \
    default-jre libswt-gtk-4-java \
    git make python3 python3-venv

# kvm/libvirt groups let QEMU and virsh run without sudo
for g in kvm libvirt; do
    if getent group "$g" >/dev/null && ! grep -qw "$g" <<<"$(id -nG "$USER")"; then
        sudo usermod -aG "$g" "$USER"
        warn "added $USER to group '$g': log out of WSL and back in for it to apply"
    fi
done

if is_wsl && [[ "$(cat /proc/1/comm)" != systemd ]]; then
    info "Enabling systemd in /etc/wsl.conf"
    if grep -qs '^\[boot\]' /etc/wsl.conf; then
        grep -qs '^systemd=true' /etc/wsl.conf || sudo sed -i '/^\[boot\]/a systemd=true' /etc/wsl.conf
    else
        printf '\n[boot]\nsystemd=true\n' | sudo tee -a /etc/wsl.conf >/dev/null
    fi
    warn "systemd enabled. Now run 'wsl --shutdown' in PowerShell, reopen Ubuntu, and continue."
fi

ok "host dependencies installed"
