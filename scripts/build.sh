#!/usr/bin/env bash
# Build (package) layer 0.
#
# The sdk compiles nothing; "building" it means installing the build system
# into its package folder, out/sdk/cmake/. These are the same two commands the
# orchestrator runs:
#   cmake -S . -B out/build
#   cmake --install out/build --prefix out/sdk
#
# --selftest also builds tests/consumer (a pretend layer) with the real QNX
# toolchain, proving that qcc, the sysroot and the helpers all work.
#
# Usage: scripts/build.sh [--clean] [--selftest]
set -euo pipefail
source "$(dirname "$0")/lib.sh"
cd "$VECU_ROOT"

selftest=OFF
for a in "$@"; do
    case "$a" in
        --clean)    info "removing out/"; rm -rf out ;;
        --selftest) selftest=ON ;;
        *) die "unknown option $a" ;;
    esac
done

info "configure"
cmake -S . -B out/build -DVECU_SDK_SELFTEST=$selftest
info "install into out/sdk"
cmake --install out/build --prefix out/sdk
ok "sdk package:"; find out/sdk -type f | sort | sed 's/^/  /'

if [[ $selftest == ON ]]; then
    load_qnx_env
    info "self-test: building tests/consumer for QNX aarch64le"
    ctest --test-dir out/build --output-on-failure
    ok "self-test passed. The test layer's staged files:"
    find out/build/selftest/stage -type f | sort | sed 's/^/  /'
    command -v file >/dev/null && file out/build/selftest/stage/aarch64le/bin/vecu-hello
fi
