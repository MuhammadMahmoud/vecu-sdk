#!/usr/bin/env bash
# Step 1: install the host packages layer 0 needs: the build tools and Java
# for QNX Software Center. (QEMU and networking come with vecu-bsp-ext, the
# first layer that boots.)
set -euo pipefail
source "$(dirname "$0")/lib.sh"

info "Installing host packages (sudo)"
# cmake + ninja: the build system every layer uses
# default-jre + libswt: QNX Software Center is a Java application
# file: lets you check that a binary is really an aarch64 QNX program
sudo apt-get update
sudo apt-get install -y cmake ninja-build make git file python3 default-jre libswt-gtk-4-java

ok "host dependencies installed"
