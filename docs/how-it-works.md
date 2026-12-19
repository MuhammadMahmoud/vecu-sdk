# How layer 0 works, piece by piece

This file explains **what every file in `vecu-sdk` does and why it exists**. Read it alongside the code. Each section follows the order you run things.

---

## The big picture: what happens when you type `./vecu run`

```
 Windows
 └─ WSL2 (a real Linux kernel in a lightweight Hyper-V VM)
    └─ Ubuntu  ← your "host": runs QNX's x86_64 tools and QEMU
       └─ qemu-system-aarch64 -M virt   ← a pretend ARM64 board (like a vendor simulator pretends to be a real SoC)
          └─ boot image (IFS)
             ├─ startup-*      : sets up the CPU, interrupt controller and memory, then writes the "syspage"
             ├─ procnto-smp    : QNX microkernel + process manager, reads the syspage
             └─ boot script    : starts the drivers (serial, disk, network), mounts the disk, starts sshd, login
```

In a production stack, the same chain is: Linux build host → vendor SoC simulator → vendor startup → procnto → launcher.

Only the names differ. The *roles* are identical, and that's the point of this project.

---

## `config/vecu.conf`: one place for every setting

**What:** a list of variables such as `QNX_SDP_DIR`, `VECU_ARCH`, `VECU_OUT` and `VECU_SSH_USER`.

**Why:** scripts never hard-code paths. You change a setting once, or override it for one command, like `VECU_ARCH=x86_64 ./vecu build`.

**How:** the `: "${VAR:=default}"` form means "use the value already in the environment if there is one, otherwise use the default". The `:` is a no-op command, so the line only does the assignment.

## `scripts/lib.sh`: shared helpers

**What:**
- finds the repo root;
- loads `vecu.conf`;
- defines `info`, `ok`, `warn` and `die` for coloured messages;
- defines `is_wsl`;
- defines `load_qnx_env`.

**Why:** every script needs the same setup. Writing it once means a fix lands everywhere.

**`load_qnx_env`** sources `~/qnx800/qnxsdp-env.sh`, which sets:
- `QNX_HOST`: where the **host** tools live (x86_64 Linux programs: `qcc`, `mkifs`, `dumpifs`, `mkqnximage`).
- `QNX_TARGET`: where the **target** files live (ARM64 QNX binaries, libraries and headers under `aarch64le/`).
- `PATH`: so the shell finds those tools.

This split between host and target is the heart of **cross-development**. You build on x86_64 and run on aarch64.

In production stacks this is the "source `qnxsdp-env.sh` before building" step, often with the SDP coming from Conan.

---

## `scripts/00-check-host.sh`: "is my machine ready?"

**What:** a read-only checklist. It never changes anything.

| Check | Why it matters |
|---|---|
| WSL **2** | WSL1 has no real Linux kernel, so there are no tap devices or bridges and QEMU networking can't work. |
| systemd is PID 1 | `libvirtd`, which provides the network bridge, is a systemd service. WSL starts without systemd unless you enable it. |
| Ubuntu 22.04/24.04 | The versions QNX tests its Linux host tools on. |
| x86_64 CPU | QNX host tools are x86_64 binaries only. |
| 15 GB disk / 4 GB RAM | The SDP is several GB, and the guest needs RAM on top of WSL's own. |
| `/dev/kvm` | Hardware acceleration. It only helps when the guest CPU type matches the host (x86_64). An ARM guest on an Intel/AMD CPU is always emulated instruction by instruction (QEMU "TCG"). That is why it's slower, and it's fine. |
| tools, SDP, virbr0, bridge.conf | Confirms that steps 01–03 worked. |

Run it any time something feels off.

## `scripts/01-install-host-deps.sh`: host packages

| Package | What it's for |
|---|---|
| `qemu-system-arm` | Provides `qemu-system-aarch64`, the emulator for our ARM64 board. |
| `qemu-system-x86` | The x86_64 emulator, for the optional fast x86 guest. |
| `qemu-utils` | `qemu-img`, for inspecting and converting disk images. |
| `qemu-efi-aarch64` | UEFI firmware for ARM VMs. It's a safety net in case the image boots through firmware. |
| `libvirt-daemon-system`, `libvirt-clients` | libvirt creates the **virbr0** virtual network: a bridge, a DHCP server and NAT to the internet. |
| `bridge-utils`, `net-tools`, `iproute2` | Commands to look at bridges and interfaces (`brctl`, `ifconfig`, `ip`). |
| `openssh-client`, `sshpass` | Log in to the guest. `sshpass` feeds the stock password non-interactively, so scripts like `smoke` can run unattended. |
| `avahi-utils` | mDNS tools. `mkqnximage --getip` can use multicast DNS to find the guest. |
| `default-jre`, `libswt-gtk-4-java` | The QNX Software Center is a Java application. |

It also:
- **Adds you to the `kvm` and `libvirt` groups**, so QEMU and `virsh` work without `sudo`. Group changes apply at your next login.
- **Enables systemd in WSL** by writing `[boot] systemd=true` to `/etc/wsl.conf`. WSL reads that file only when it starts, so you must run `wsl --shutdown` once.

## `scripts/02-install-qnx-sdp.sh`: the QNX SDP (bottom of the stack)

1. **Installs the QNX Software Center (QSC)** from the `.run` file you downloaded on Windows.
   - It copies the file from `/mnt/c/Users/<you>/Downloads`, which is how WSL sees your C: drive, into your Linux home, then runs it.
   - QSC is QNX's package manager, the role a package manager like Conan plays in many production setups.
2. **Asks for your myQNX login and licence key.** `read -s` hides the password while you type, and nothing is saved.
   - The key can be left empty if your licence is already linked to your myQNX account.
3. **`qnxsoftwarecenter_clt -addLicenseKey`** registers the key with QSC. `_clt` is the command-line version of QSC.
4. **`-cleanInstall -mirrorBaseline qnx800 -installBaseline com.qnx.qnx800 -destination ~/qnx800`** downloads and installs the SDP 8.0 *baseline*. A baseline is a fixed, tested set of package versions, the same idea as pinning a package version in Conan.
5. **Checks the install** by loading the environment and running `qcc -V` (the QNX compiler driver, a wrapper around GCC).

## `scripts/03-setup-qemu-network.sh`: give the guest a network

```
 guest QNX (vtnet0, virtio-net)  ⇄  tapN  ⇄  virbr0 bridge (192.168.122.1)  ⇄  NAT  ⇄  WSL eth0  ⇄  internet
```

- **virtio-net** is a *paravirtual* network card: the guest driver talks to QEMU through shared-memory queues instead of emulating real hardware. It's fast and simple. Vendor simulators often expose the same virtio-net device to their targets.
- **tap device**: a virtual cable end on the host. QEMU writes the guest's Ethernet frames into it.
- **virbr0**: a software switch from libvirt's `default` network. libvirt's `dnsmasq` hands the guest an IP address by DHCP (192.168.122.x).
- **qemu-bridge-helper**: creating a tap and plugging it into a bridge needs root. The helper is a small *setuid* program that does just that, and only for bridges listed in `/etc/qemu/bridge.conf` (`allow virbr0`). This lets QEMU itself run as your normal user.

The script:
1. starts `libvirtd`;
2. starts and autostarts the `default` network;
3. writes `bridge.conf`;
4. makes sure the helper is setuid.

---

## `vecu`: the command you use every day

`vecu` is a thin wrapper around `mkqnximage`. Each subcommand loads the QNX environment, `cd`s into `out/qemu-aarch64le/` and runs one action.

| Command | What runs | What you learn from it |
|---|---|---|
| `build` | `mkqnximage --type=qemu --arch=aarch64le --hostname=vecu-sdk --build` | mkqnximage writes **buildfiles** into `output/build/` and calls `mkifs` to pack the boot IFS. It also calls `mkqnx6fsimg` to make the disk partitions (QNX6 filesystem), and saves your options in `local/options`. |
| `run` | `mkqnximage --run` | Starts QEMU with the serial console in your terminal. You see startup, kernel and boot-script messages live, like a vendor simulator's console. |
| `start` | `mkqnximage --run=-h` | The same, but headless in the background. The console goes to `output/qemu.out`. |
| `ip` | `mkqnximage --getip` | Waits for the guest to boot and prints its DHCP address. |
| `ssh` | `sshpass … ssh qnxuser@<ip>` | Runs commands in the guest over the network. |
| `smoke` | `start` + `ip` + ssh `uname`/`pidin` + `stop` | An automated checkpoint: did the OS boot, get a network and run its processes? Step 4's test harness grows from this. |
| `inspect` | lists `output/build/*`, runs `dumpifs` on the IFS | **Homework for step 2.** It shows what was packed into the boot image and the boot script that starts everything. |
| `stop` / `wipe` | `mkqnximage --stop` / `--wipe` | Stop QEMU, or stop it and delete the generated image. |

**Why ssh as `qnxuser` and not root?** mkqnximage images have test users whose password equals their name. QNX's `sshd`, like most, refuses *password* logins for root. For root, use the serial console (`./vecu run`, log in `root`/`root`).

In step 2 we'll put our own root SSH key in the image. Production chip-support layers do the same.

**Why mkqnximage in layer 0 instead of our own buildfile?** Layer 0's job is to prove the toolchain and simulator work. mkqnximage is QNX's reference for "a bootable image for this virtual board".

In step 2 we take its generated buildfile as a reference and write **our own** (`vecu-bsp-ext`):
- our own launcher;
- only the binaries we choose;
- a security policy;
- the SSH key.

That's exactly the relationship between the vendor BSP and a chip-support layer in a production stack.

---

## Things to try after your first boot (to build intuition)

In the guest console:

```sh
pidin -f an          # list processes: note that drivers like devc-* and devb-* are ordinary processes
pidin syspage=cpu    # what startup told the kernel about the CPUs
pidin syspage=asinfo # the memory map startup discovered
ls /proc/boot        # the files inside the IFS (read-only, in RAM)
mount                # filesystems: /proc/boot (IFS) plus the QNX6 partitions from the virtio disk
ifconfig             # vtnet0 = the virtio-net card, with its DHCP address
slay -h              # 'slay' kills processes by name, a common tool to pack into boot images
```

On the host, after `./vecu build`:

```bash
./vecu inspect                         # buildfiles + IFS listing
less out/qemu-aarch64le/output/build/*.build   # read the boot script section
```

Look for these in the buildfile:
1. the `[virtual=aarch64le,...]` line, which names the startup program and the kernel;
2. the `[+script]` section, which is the boot script;
3. the list of files to pack.

Those three parts are what we'll write ourselves next.
