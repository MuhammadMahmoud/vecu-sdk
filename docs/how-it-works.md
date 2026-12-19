# How layer 0 works, piece by piece

This file explains **what every file in `vecu-sdk` does and why**. Read it next to the code.

---

## Why a "build-only" layer?

In a production QNX vECU, the bottom of the stack isn't something you run. It's what you build *with*:
- the QNX SDP: compiler, libraries, kernel binaries and image tools;
- the way the project uses it: compiler flags, folder layout and how images are packed.

Every team above relies on that being identical. If vos built with different flags from p1, or packed its partition differently, you would get bugs that appear only when the layers meet.

So layer 0 owns exactly two things:

1. **Getting the SDP onto the machine** (`scripts/01`, `02`).
2. **One shared build system** (`cmake/`) that every layer includes.

The BSP (startup, kernel, drivers) lives in vecu-bsp-ext, the first layer that produces a bootable image.

```
           ┌─────────────── build host (WSL Ubuntu, x86_64) ───────────────┐
 source ─▶ │ cmake + qnx-aarch64le.cmake ─▶ qcc (from QNX_HOST) ─▶ ELF for  │ ─▶ stage (out/)
           │ VecuLayer.cmake helpers         headers/libs (QNX_TARGET)  aarch64 QNX │
           └───────────────────────────────────────────────────────────────┘
```

---

## Cross-compiling, in one paragraph

Your PC is x86_64 Linux, and the target is aarch64 QNX. A **cross-compiler** runs on the first and produces programs for the second.

The SDP has two halves:
- **`QNX_HOST`** holds the tools that run on your PC, such as `qcc`, `mkifs` and `mkqnx6fsimg`.
- **`QNX_TARGET`** holds the headers, and the ARM64 libraries and binaries the program will use on the target. It's called the **sysroot**.

`source ~/qnx800/qnxsdp-env.sh` sets both variables and puts the tools on your `PATH`.

---

## `cmake/qnx-aarch64le.cmake`: the toolchain file

A toolchain file tells CMake: "don't build for this PC, build for that system, with these compilers". Each step in the file:

| Step | Line(s) | Why |
|---|---|---|
| 0 | find `QNX_HOST`/`QNX_TARGET`, or derive them from `QNX_SDP_DIR` | Works both after `source qnxsdp-env.sh` (your shell) and in a container where only `QNX_SDP_DIR=/opt/qnx800` is set. In the second case, every compile and link is wrapped in `cmake -E env` so `qcc` still sees the variables. |
| 1 | `CMAKE_SYSTEM_NAME QNX`, `CMAKE_SYSTEM_PROCESSOR aarch64` | CMake knows QNX as a platform: library naming, and how to talk to `qcc`. |
| 2 | `CMAKE_C_COMPILER .../qcc`, `CMAKE_C_COMPILER_TARGET gcc_ntoaarch64le` | `qcc` is QNX's compiler *driver*, a wrapper around GCC. `-Vgcc_ntoaarch64le` picks GCC for **N**eu**t**rin**o** (QNX's kernel) on aarch64 little-endian, and CMake adds it for us. |
| 3 | `CMAKE_SYSROOT $QNX_TARGET` | Headers and libraries come from the QNX target tree, not from Ubuntu. |
| 4 | `CMAKE_FIND_ROOT_PATH_MODE_*` | `find_library`/`find_path` search only the target (and lower layers). Programs are still found on the host. This prevents linking an x86 Linux library into a QNX binary. |
| 5 | `-D_QNX_SOURCE` | Exposes QNX-specific APIs in the headers, such as message passing and resource managers. |
| 6 | `VECU_MKIFS`, `VECU_MKQNX6FSIMG` | The image tools that `VecuLayer.cmake` calls. |
| 7 | add own folder to `CMAKE_MODULE_PATH` | So any layer can just write `include(VecuLayer)`. |

## `cmake/VecuLayer.cmake`: the shared helpers

Every layer calls these functions instead of raw CMake, so all layers behave alike.

| Helper | What it does | Why |
|---|---|---|
| `vecu_layer(name)` | Names the layer and sets the default install folder to `<repo>/out`. | The name is used for the package and fragment folders. |
| `vecu_add_executable(n SOURCES … [LIBS …] [DEST bin\|sbin])` | Builds a target program with warnings on and installs it to `aarch64le/<DEST>`. | QNX convention: drivers and daemons go in `sbin`, user tools in `bin`. |
| `vecu_add_library(n [SHARED\|STATIC] SOURCES … [HEADERS dir])` | Builds a library, installs it and its headers, and exports it as `vecu::n`. | Upper layers link `vecu::n` without knowing where it lives. |
| `vecu_stage_target_files(FILES …)` | Copies chosen prebuilt SDP files into the stage. It fails at configure time if one is missing. | bsp-ext uses it to "package" the startup, kernel and drivers it picks. |
| `vecu_install_fragment(file)` | Installs a buildfile fragment into `share/vecu/<layer>/`. | Lower layers describe their part of the image, and the image layer assembles it. |
| `vecu_add_ifs(name FRAGMENTS … OUTPUT f)` | Fills `@VAR@` placeholders in each fragment, joins them into one buildfile and runs `mkifs`. | One way to build boot images for every layer. `MKIFS_PATH` is set so files are found in this layer first, then lower layers, then QNX. |
| `vecu_add_partition(name BUILDFILE b OUTPUT img)` | Runs `mkqnx6fsimg` to make a QNX6 filesystem image (a partition). | "Flashing" = writing these partitions onto the virtual disk(s). |
| `vecu_export_layer()` | Writes `lib/cmake/vecu-<layer>/vecu-<layer>Config.cmake` plus the exported targets. | Makes `find_package(vecu-<layer>)` work in the layer above. |

**The stage.** This is what a layer installs (`--prefix out`). It is laid out like a QNX target tree (`aarch64le/bin`, `usr/include`, …), so stacking layers is like overlaying folders.

**`VECU_STAGE`.** This is a folder with one sub-folder per lower layer: `<VECU_STAGE>/<layer>/artifacts/`. The orchestrator fills it. VecuLayer adds each one to `CMAKE_PREFIX_PATH` (for `find_package`) and to `MKIFS_PATH` (for images).

That is the "each layer builds on the one below" chain from a production stack, made explicit.

## `CMakeLists.txt` (top level)

- `project(vecu-sdk LANGUAGES NONE)` means this layer needs no compiler. It only installs the three `cmake/` files into `out/sdk/cmake`.
- `-DVECU_SDK_SELFTEST=ON` adds a CTest test. The test builds `tests/consumer` with the toolchain, exactly like a real layer, and checks the staged result.

## `tests/consumer/`: a tiny pretend layer

- A shared library `libvecu-greet.so`, with a public header `vecu/greet.h`.
- A program, `vecu-hello`, that links that library.
- `vecu_export_layer()`, so another layer could `find_package(vecu-consumer)`.

It's the smallest thing that exercises every part a real layer needs: compiling, linking a shared library, installing headers and exporting a package. Copy it as a template when we start vos or p1.

---

## The scripts

### `scripts/lib.sh`
Shared shell helpers. Every script sources it.
- It finds the repo root.
- It loads `config/vecu.conf`.
- It defines coloured `info`, `ok`, `warn` and `die`.
- It defines `load_qnx_env`, which sources `qnxsdp-env.sh` and checks that `qcc` is on the `PATH`.

### `scripts/00-check-host.sh`
A read-only checklist:
- WSL;
- Ubuntu 22.04/24.04 (QNX's supported Linux hosts);
- an x86_64 CPU (QNX host tools are x86_64 only);
- disk space;
- cmake 3.22+, ninja and java;
- that the SDP exists and `qcc -V` runs. That last one also proves your licence is active.

### `scripts/01-install-host-deps.sh`
| Package | Why |
|---|---|
| `cmake`, `ninja-build` | The build system and the fast build runner it drives. |
| `default-jre`, `libswt-gtk-4-java` | QNX Software Center is a Java application. |
| `file` | Shows what a binary is ("ARM aarch64"), handy to check a cross-build. |
| `git`, `make`, `python3` | Basics. Python runs the orchestrator later. |

### `scripts/02-install-qnx-sdp.sh`
1. **Installs QNX Software Center (QSC)**, QNX's package manager. It copies the `.run` installer from your Windows Downloads folder (`/mnt/c/Users/<you>/Downloads`) and runs it.
2. **Asks for your myQNX login and licence key.** `read -s` hides the password while you type, and nothing is saved.
3. **`qnxsoftwarecenter_clt -addLicenseKey`** registers the key. `_clt` is the command-line version of QSC.
4. **`-installBaseline com.qnx.qnx800 -destination ~/qnx800`** installs SDP 8.0 as a *baseline*: a fixed, tested set of package versions, like pinning versions in a package manager.
5. **Checks the install** with `qcc -V`.

### `scripts/build.sh [--clean] [--selftest]`
The same two commands the orchestrator runs:
```bash
cmake -S . -B out/build
cmake --install out/build --prefix out/sdk
```
With `--selftest` it loads the SDP environment, runs `ctest` to build the consumer layer for QNX, and prints `file` for the result.

---

## Things to try (to build intuition)

```bash
./scripts/build.sh --selftest
file out/build/selftest/stage/aarch64le/bin/vecu-hello      # ARM aarch64, interpreter ldqnx...
ls -R out/build/selftest/stage                                # the stage layout
less out/build/selftest/build/build.ninja                     # the real qcc command lines CMake made
```

In `build.ninja`, look for `-Vgcc_ntoaarch64le` and `--sysroot`. Those two flags are what make it a cross-build.
