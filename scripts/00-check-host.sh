#!/usr/bin/env bash
# Step 0: check that this WSL2/Ubuntu host can build the vECU layers.
# Read-only: it changes nothing, it only reports.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

fail=0
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else warn "$1 -- $3"; fail=1; fi; }

info "Host checks"
if is_wsl; then
    ok "running inside WSL ($(uname -r))"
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

info "Tools"
for t in cmake ninja java; do
    check "$t installed" "command -v $t" "run scripts/01-install-host-deps.sh"
done
check "cmake 3.22 or newer" \
      "printf '3.22\n%s\n' \$(cmake --version | awk 'NR==1{print \$3}') | sort -V -C" "upgrade cmake"
check "QNX SDP at $QNX_SDP_DIR" "[[ -f $QNX_SDP_DIR/qnxsdp-env.sh ]]" "run scripts/02-install-qnx-sdp.sh"
if [[ -f $QNX_SDP_DIR/qnxsdp-env.sh ]]; then
    check "QNX compiler qcc works" "( load_qnx_env && qcc -V )" "SDP install incomplete or licence not active"
fi

echo
if (( fail )); then warn "some checks failed (see above)"; exit 1; fi
ok "host is ready"
