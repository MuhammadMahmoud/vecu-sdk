# vecu-sdk: layer 0 of an open vECU (QNX SDP 8.0 on QEMU)

This repo is the bottom layer of a learning vECU that copies the layering of a
typical production QNX vECU running on an SoC vendor's virtual platform, using free tools instead:

| Typical production stack                  | This project (QEMU)                         | Repo            |
|-------------------------------------------|---------------------------------------------|-----------------|
| P1 / SIP application layer                | demo apps + test harness                    | `vecu-p1`       |
| vOS middleware (brokerd, sysmond, ...)    | small platform daemons, own `/ifs` partition | `vecu-vos`      |
| Chip support / BSP extension (`init.ifs`) | our own mkifs buildfile, launcher, policy    | `vecu-bsp-ext`  |
| SoC vendor BSP package (drivers)          | QNX's generic QEMU `virt` support (virtio)  | **`vecu-sdk`**  |
| QNX SDP 8.0 (from a package manager)      | QNX SDP 8.0, free non-commercial licence    | **`vecu-sdk`**  |
| Vendor SoC simulator                      | QEMU `qemu-system-aarch64 -M virt`          | **`vecu-sdk`**  |

Layer 0 delivers three things:

1. **A pinned QNX SDP 8.0 install**: compiler `qcc`, `mkifs`, kernel `procnto-smp-instr`, libc, utilities.
2. **A virtual board**: QEMU's `virt` machine with Cortex-A cores, a GICv3 interrupt controller, a PL011 UART and virtio devices.
3. **A stock bootable image** built by the SDP's own `mkqnximage`, plus `./vecu` to build, boot, ssh into and inspect it.

The next layer (`vecu-bsp-ext`) takes over the image build. It will write its own buildfile, as a chip-support layer does in production stacks.

QNX is **not open source**. SDP 8.0 is free for non-commercial use, which covers learning. Everything else here (QEMU, libvirt, scripts) is open source.

**New here? Read [docs/how-it-works.md](docs/how-it-works.md).** It explains what every script and command does and why.

---

## Concepts you'll meet in this layer

**SDP (Software Development Platform).** It is the OS plus host tools.
- `qnxsdp-env.sh` sets `QNX_HOST`, the x86_64 Linux tools such as `qcc`, `mkifs` and `dumpifs`.
- It also sets `QNX_TARGET`, the target binaries under `aarch64le/` and the headers.
- In production stacks it often comes from a package manager such as Conan. Here it comes from the QNX Software Center (QSC).

**BSP (Board Support Package).** These are the board-specific pieces:
- a **startup program**, which initialises the CPU and the interrupt controller, discovers RAM and builds the *syspage* the kernel reads;
- the **drivers**, such as serial, block and network.

For a real automotive SoC that is the chip vendor's package, often with special builds for its simulator. For QEMU `virt` the "hardware" is generic: a PL011 UART, virtio-blk and virtio-net. QNX's QEMU support already includes those drivers, so we don't need a separate vendor package.

**IFS (Image FileSystem).** This is the boot image.
- `mkifs` reads a **buildfile** and packs the startup program, `procnto` and a list of binaries and scripts into one file.
- The `[virtual=aarch64le,...]` line in the buildfile says which startup to boot and how.
- The *script* section is the first thing run after the kernel starts. It is the ancestor of the launcher configs that production systems use.

**procnto.** This is the QNX microkernel and process manager. Everything else, including drivers, filesystems and the network stack `io-sock`, is a normal user process. That's why a production launcher has to start so many of them.

**QEMU `virt` vs a vendor simulator.** Both are virtual platforms. A vendor simulator models a real SoC. `virt` is an imaginary, minimal ARM board designed for virtualisation. Under WSL, an aarch64 guest is *emulated* by QEMU (TCG), not run with KVM, so boot takes a minute or two. That's normal.

**mkqnximage.** It is a convenience wrapper in the SDP that:
- generates buildfiles;
- runs `mkifs` and `mkqnx6fsimg`, which builds the disk with the system and data partitions;
- starts QEMU for you.

We use it only for layer 0. Run `./vecu inspect` after building to read the buildfiles it generated: that's your starting point for step 2.

---

## Licence steps (by hand, once)

1. Create a **myQNX account** at qnx.com.
2. While signed in, open <https://qnx.com/getqnx>, accept the **non-commercial licence terms** and request the free **SDP 8.0 licence**.
3. Find your **licence key**: sign in to <https://www.qnx.com/account/dashboard/> (the myQNX License Manager, also reachable from your profile via *Manage Registered Products*). Your SDP 8.0 non-commercial licence is listed there with its key.
4. In Windows, download **"QNX Software Center for Linux Hosts"**. The file is named `qnx-setup-<version>-linux.run`, and it lands in your Downloads folder.

`scripts/02-install-qnx-sdp.sh` asks for the myQNX user, password and key when it runs. Nothing is saved to disk.

---

## Quick start (Windows + WSL2)

### A. Windows side (PowerShell as Administrator)

```powershell
wsl --install -d Ubuntu-24.04        # skip if you already have Ubuntu 22.04/24.04 in WSL2
wsl --update
```

Optional: give WSL more memory. Create `%UserProfile%\.wslconfig` with:

```ini
[wsl2]
memory=8GB
processors=4
```

### B. Inside Ubuntu (WSL)

Keep the repo in the Linux filesystem (`~/...`), **not** under `/mnt/c`. That avoids slow I/O and permission problems.

```bash
cd ~ && git clone https://github.com/<you>/vecu-sdk.git && cd vecu-sdk

./scripts/01-install-host-deps.sh      # QEMU, libvirt, Java for QSC; enables systemd in WSL
#   -> if it says so: run `wsl --shutdown` in PowerShell, reopen Ubuntu, cd back here

./scripts/02-install-qnx-sdp.sh        # installs QSC + SDP 8.0 into ~/qnx800 (several GB)
./scripts/03-setup-qemu-network.sh     # libvirt bridge virbr0 + qemu-bridge-helper
./scripts/00-check-host.sh             # everything should be "ok" now

./vecu build                           # generate the QNX aarch64 image
./vecu run                             # boot; serial console in this terminal
```

At the console, log in as `root` with password `root`, then try:

```sh
uname -a          # should name QNX, the hostname vecu-sdk and aarch64le
pidin -f an       # every running process: procnto, the serial, disk and network drivers, io-sock, ...
pidin syspage=cpu # what the startup program told the kernel about the CPUs
ls /proc/boot     # files packed into the IFS
```

Quit QEMU with **Ctrl-A, then x**.

### C. Headless and automated

```bash
./vecu smoke      # boots headless, ssh's in, checks `uname` says QNX, stops the guest
./vecu start      # boot in background
./vecu ip         # guest IP on virbr0 (192.168.122.x)
./vecu ssh pidin  # run a command over ssh (as qnxuser)
./vecu stop
./vecu inspect    # buildfiles + IFS contents: homework for step 2
```

`./vecu smoke` is layer 0's "checkpoint". In step 4 the test harness will run checks like this per layer (`--layer sdk|bsp|vos|p1`).

---

## What is (and isn't) in this repo

This repo holds **only our own scripts and docs**, under the MIT licence (see `LICENSE`).

It never contains anything QNX-owned:
- no SDP files, binaries or generated images (`out/` holds QNX binaries and is git-ignored);
- no QSC installer;
- no licence key or serial number;
- no myQNX login.

The install script asks for your credentials at run time and doesn't save them. Each user gets QNX themselves from qnx.com under their own licence.

Before you commit, run `git status` and check that nothing from `~/qnx800` or `out/` shows up.

## Configuration

`config/vecu.conf` holds the paths, architecture, hostname and output directory. Override any value with an environment variable:

```bash
VECU_ARCH=x86_64 ./vecu build   # x86_64 guest instead; much faster if /dev/kvm exists
```

## Troubleshooting

- **`systemd is not running`**
  - Run `01-install-host-deps.sh` first.
  - Then run `wsl --shutdown` from PowerShell and reopen Ubuntu.
- **`failed to create tun device` / `bridge helper failed`**
  - Re-run `03-setup-qemu-network.sh`.
  - Check that `ip link show virbr0` works.
  - Check that `/etc/qemu/bridge.conf` contains `allow virbr0`.
- **`./vecu ip` never returns**
  - Look at `out/qemu-aarch64le/output/qemu.out`. It's the serial log of a headless boot.
- **QSC GUI won't start**
  - The CLI install doesn't need it.
  - If you want the GUI anyway, it needs WSLg (Windows 11) and `default-jre`.
- **Build errors after changing options**
  - Run `./vecu build --clean`, or `./vecu wipe && ./vecu build`.

## Layout

```
vecu                         CLI: build | run | start | ip | ssh | smoke | inspect | stop | wipe
config/vecu.conf             paths and options (env-overridable)
scripts/00-check-host.sh     read-only host readiness report
scripts/01-install-host-deps.sh
scripts/02-install-qnx-sdp.sh
scripts/03-setup-qemu-network.sh
scripts/lib.sh               shared helpers (loads qnxsdp-env.sh)
docs/how-it-works.md         what every piece does and why
out/                         generated image, ignored by git
```
