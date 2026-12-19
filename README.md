# vecu-sdk: layer 0 of an open vECU, the build framework

This repo is the bottom layer of a learning vECU (virtual ECU) built on QNX SDP 8.0 and QEMU. It follows the layering of a typical production QNX vECU:

| Layer | Repo | Holds | Boots? |
|---|---|---|---|
| 3 | [vecu-p1](https://github.com/MuhammadMahmoud/vecu-p1) | applications and the test tool | yes |
| 2 | [vecu-vos](https://github.com/MuhammadMahmoud/vecu-vos) | platform middleware daemons | yes |
| 1 | [vecu-bsp-ext](https://github.com/MuhammadMahmoud/vecu-bsp-ext) | BSP and chip support: startup, kernel, drivers, board services, boot image, flashing, running in QEMU/Docker | **first layer that boots** |
| 0 | **vecu-sdk** | QNX SDP install + **the CMake build system every layer uses** | no, build only |

**Nothing in this repo runs on the target.** Layer 0 gives every other layer the same:
- compiler setup (the QNX toolchain file);
- build helpers (`VecuLayer.cmake`);
- install layout ("stage").

That way a library built in vos links the same way as one in p1, and every layer's boot image is packed the same way.

QNX is **not open source**. SDP 8.0 is free for non-commercial use, which covers learning. This repo only holds our own scripts and CMake files (MIT).

**New here? Read [docs/how-it-works.md](docs/how-it-works.md).** It explains what every file does and why.

---

## What the layer delivers

`scripts/build.sh` writes the package to `out/sdk/`:

```
out/sdk/cmake/
├── qnx-aarch64le.cmake    toolchain file: "compile for QNX on aarch64 with qcc, using the SDP as sysroot"
├── VecuLayer.cmake        helpers: vecu_layer, vecu_add_executable, vecu_add_library,
│                          vecu_stage_target_files, vecu_add_ifs, vecu_add_partition, vecu_export_layer
└── vecu-sdkConfig.cmake   lets a tool do find_package(vecu-sdk)
```

Every upper layer is built with the same three commands:

```bash
cmake -S . -B out/build -DCMAKE_TOOLCHAIN_FILE=<sdk>/cmake/qnx-aarch64le.cmake -DVECU_STAGE=<lower layers>
cmake --build out/build
cmake --install out/build --prefix out
```

Each layer's `CMakeLists.txt` starts like this:

```cmake
cmake_minimum_required(VERSION 3.22)
project(vecu-vos C)
include(VecuLayer)                     # comes with the toolchain file
vecu_layer(vos)
find_package(vecu-bsp-ext REQUIRED)    # the layer below, found through VECU_STAGE
vecu_add_executable(brokerd SOURCES brokerd.c LIBS vecu::vecu-hwctrl DEST sbin)
vecu_export_layer()                    # so the layer above can find_package(vecu-vos)
```

[tests/consumer](tests/consumer) is a complete, tiny example layer. The self-test builds it.

---

## Licence steps (by hand, once)

1. Create a **myQNX account** at qnx.com.
2. While signed in, open <https://qnx.com/getqnx>, accept the **non-commercial licence terms** and request the free **SDP 8.0 licence**.
3. Find your **licence key** in the myQNX License Manager at <https://www.qnx.com/account/dashboard/> (also reachable from your profile via *Manage Registered Products*).
4. In Windows, download **"QNX Software Center for Linux Hosts"** (`qnx-setup-<version>-linux.run`) to your Downloads folder.

`scripts/02-install-qnx-sdp.sh` asks for the myQNX user, password and key when it runs. Nothing is saved.

---

## Quick start (Windows + WSL2)

### A. Windows side (PowerShell)

```powershell
wsl --install -d Ubuntu-24.04        # skip if you already have Ubuntu 22.04/24.04 in WSL2
wsl --update
```

### B. Inside Ubuntu (WSL)

Keep the repo in the Linux filesystem (`~/...`), not under `/mnt/c`, which is slow.

```bash
git clone https://github.com/MuhammadMahmoud/vecu-sdk.git ~/vecu-sdk && cd ~/vecu-sdk

./scripts/01-install-host-deps.sh      # cmake, ninja, Java for QNX Software Center
./scripts/02-install-qnx-sdp.sh        # QNX Software Center + SDP 8.0 into ~/qnx800 (several GB)
./scripts/00-check-host.sh             # everything should be "ok"

./scripts/build.sh --selftest          # package the sdk, then cross-build the test layer
```

The self-test is layer 0's checkpoint. It ends with something like:

```
out/build/selftest/stage/aarch64le/bin/vecu-hello: ELF 64-bit LSB executable, ARM aarch64, ...
```

That line shows you compiled a QNX program for ARM64 on an x86 PC. You run it for real once vecu-bsp-ext boots.

---

## What is (and isn't) in this repo

This repo holds **only our own scripts, CMake files and docs**, under the MIT licence (see `LICENSE`). It never contains anything QNX-owned:
- no SDP files or binaries;
- no generated output (`out/` is git-ignored);
- no installer;
- no licence key;
- no myQNX login.

The install script asks for your credentials at run time and doesn't save them.

## Layout

```
CMakeLists.txt               installs cmake/* into out/sdk/cmake; optional self-test
cmake/qnx-aarch64le.cmake    QNX toolchain file
cmake/VecuLayer.cmake        shared helpers for every layer
cmake/vecu-sdkConfig.cmake   find_package(vecu-sdk) support
tests/consumer/              a tiny pretend layer (library + program) used by the self-test
tests/run-consumer.cmake     builds tests/consumer like a real layer
scripts/00-check-host.sh     read-only host readiness report
scripts/01-install-host-deps.sh
scripts/02-install-qnx-sdp.sh
scripts/build.sh             package the sdk (+ --selftest)
scripts/lib.sh               shared shell helpers (loads qnxsdp-env.sh)
config/vecu.conf             paths (env-overridable)
docs/how-it-works.md         what every piece does and why
```
