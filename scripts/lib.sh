#!/usr/bin/env bash
# Shared helpers for vecu-sdk scripts. Source it, don't run it.

VECU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export VECU_ROOT
# shellcheck source=../config/vecu.conf
source "$VECU_ROOT/config/vecu.conf"

c_info=$'\e[1;34m'; c_ok=$'\e[1;32m'; c_warn=$'\e[1;33m'; c_err=$'\e[1;31m'; c_off=$'\e[0m'
info() { printf '%s==>%s %s\n' "$c_info" "$c_off" "$*"; }
ok()   { printf '%s ok%s %s\n'  "$c_ok"   "$c_off" "$*"; }
warn() { printf '%s !!%s %s\n'  "$c_warn" "$c_off" "$*" >&2; }
die()  { printf '%sERR%s %s\n'  "$c_err"  "$c_off" "$*" >&2; exit 1; }

is_wsl() { grep -qiE 'microsoft|wsl' /proc/sys/kernel/osrelease 2>/dev/null; }

# Load the QNX SDP environment (QNX_HOST, QNX_TARGET, PATH to qcc/mkifs/...).
load_qnx_env() {
    local env="$QNX_SDP_DIR/qnxsdp-env.sh"
    [[ -f "$env" ]] || die "QNX SDP not found at $QNX_SDP_DIR (run scripts/02-install-qnx-sdp.sh first)"
    # qnxsdp-env.sh is not written for 'set -u'
    set +u
    # shellcheck disable=SC1090
    source "$env" >/dev/null
    set -u
    command -v mkqnximage >/dev/null || die "mkqnximage not on PATH after sourcing $env"
}
