#!/usr/bin/env bash
# Step 2: install QNX Software Center (QSC) and QNX SDP 8.0 from the command line.
#
# Before running this you must, by hand (see README "Licence steps"):
#   1. create a myQNX account and accept the free non-commercial licence at https://qnx.com/getqnx
#   2. copy your licence key from the myQNX licence page
#   3. download "QNX Software Center for Linux Hosts" (qnx-setup-*-linux.run) in Windows
#
# Usage: scripts/02-install-qnx-sdp.sh [path/to/qnx-setup-<ver>-linux.run]
#        (default: looks in your Windows Downloads folder)
set -euo pipefail
source "$(dirname "$0")/lib.sh"

clt="$QNX_QSC_DIR/qnxsoftwarecenter_clt"

# --- 1. QNX Software Center ---------------------------------------------------
if [[ -x "$clt" ]]; then
    ok "QNX Software Center already installed at $QNX_QSC_DIR"
else
    installer="${1:-}"
    if [[ -z "$installer" ]] && is_wsl; then
        win_user=$(cmd.exe /c 'echo %USERNAME%' 2>/dev/null | tr -d '\r') || true
        installer=$(ls -t /mnt/c/Users/"$win_user"/Downloads/qnx-setup-*-linux.run 2>/dev/null | head -n1) || true
    fi
    [[ -n "$installer" && -f "$installer" ]] || die "QSC installer not found. Pass its path: $0 /path/to/qnx-setup-<ver>-linux.run"
    info "Installing QNX Software Center from $installer"
    cp "$installer" "$HOME/"
    local_inst="$HOME/$(basename "$installer")"
    chmod +x "$local_inst"
    "$local_inst"   # interactive: accept the licence, keep the default directory
    [[ -x "$clt" ]] || die "QSC not found at $QNX_QSC_DIR after install. Set QNX_QSC_DIR to where you installed it."
fi

# --- 2. Credentials (asked for, never stored) --------------------------------
if [[ -f "$QNX_SDP_DIR/qnxsdp-env.sh" ]]; then
    ok "QNX SDP already installed at $QNX_SDP_DIR"
    exit 0
fi

read -rp  "myQNX user (email): " QNX_USER
read -rsp "myQNX password: " QNX_PASS; echo
read -rp  "QNX licence key (leave empty if already added): " QNX_KEY

# Note: qnxsoftwarecenter_clt only takes credentials as arguments, so they are
# briefly visible to other processes of this machine (ps). Fine on a personal box.
qsc() { "$clt" -myqnx.user "$QNX_USER" -myqnx.password "$QNX_PASS" "$@"; }

if [[ -n "$QNX_KEY" ]]; then
    info "Adding licence key to QSC"
    qsc -addLicenseKey "$QNX_KEY"
fi

# --- 3. SDP 8.0 baseline -----------------------------------------------------
info "Installing QNX SDP 8.0 into $QNX_SDP_DIR (several GB, takes a while)"
qsc -cleanInstall -mirrorBaseline qnx800 -installBaseline com.qnx.qnx800 -destination "$QNX_SDP_DIR"

unset QNX_PASS
[[ -f "$QNX_SDP_DIR/qnxsdp-env.sh" ]] || die "install finished but $QNX_SDP_DIR/qnxsdp-env.sh is missing"

load_qnx_env
ok "QNX SDP installed: QNX_HOST=$QNX_HOST"
ok "                   QNX_TARGET=$QNX_TARGET"
qcc -V 2>&1 | head -n 5 || true
