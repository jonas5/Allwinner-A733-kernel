# Allwinner A733 (`sun60iw2`) Linux 7.4.0 Kernel, Mainline U-Boot & Image Builder (Testing Only)

> [!WARNING]
> **EXPERIMENTAL BRANCH — UNDER TESTING ONLY (`Linux 7.4.0`)**  
> This `linux-7.4-wip` branch is an **active experimental port** targeting mainline `v7.4.0` and is **for testing only — not for production use**.  
> - **Compiles on `v7.4.0`:** Kernel `Image`, `dtbs`, Allwinner BSP drivers (`sunxi-drm`, `clk`, `pinctrl`, `sound`, `usb`, `stmmac`), `dwmac-sun60iw2.ko`, `maxio.ko`, `sunxi_reboot_fix.ko`, `aic8800_btlpm`.  
> - **Work in progress:** `aic8800_fdrv` (`cfg80211_ops` 7.4 port), kernel patch rebases (`cedrus`, `mmc`, `tcpci`), and physical board boot validation.  
> - For stable, validated images and **Linux `6.18.67` LTS**, switch back to the **`main`** branch.


[![Radxa Cubie A7A](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/radxa-a7a.yml/badge.svg)](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/radxa-a7a.yml)
[![Radxa Cubie A7S](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/radxa-a7s.yml/badge.svg)](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/radxa-a7s.yml)
[![Banana Pi BPI-M8](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/bananapi-m8.yml/badge.svg)](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/bananapi-m8.yml)
[![Orange Pi 4 Pro](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/orangepi-4-pro.yml/badge.svg)](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/orangepi-4-pro.yml)
[![Arch Linux ARM](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/archlinux.yml/badge.svg)](https://github.com/jonas5/Allwinner-A733-kernel/actions/workflows/archlinux.yml)

Unified source tree and GitHub Actions CI builder for Allwinner A733 boards running **Linux 7.4.0 (`sun60iw2`)** with our custom **mainline U-Boot 2026.01-rc1 HDMI/eDP framebuffer bootloader** (`u-boot-mainline-framebuffer/`).

## 🦝 Allwinner A733 AI Assistant ([raccoon.ing/assistant](https://raccoon.ing/assistant))

> **New — Members-Only Engineering Assistant:**  
> Query **2,177+ verified Allwinner A733 (`sun60iw2`) bring-up logs**, Linux `7.4.0` kernel patches, U-Boot device trees, USB-C DisplayPort fixes, and board troubleshooting across **Radxa Cubie A7S**, **Radxa Cubie A7A**, **Banana Pi BPI-M8**, and **Orange Pi 4 Pro**.  
> Paid membership directly funds ongoing Allwinner A733 open-source Linux & driver engineering.
>
> - 🚀 **[Launch A733 AI Assistant](https://raccoon.ing/assistant)**
> - ☕ **[Join Membership on Buy Me a Coffee](https://buymeacoffee.com/jonas5/membership)**
> - 📦 **[Driver Repository](https://drivers.raccoon.ing)**

---

## Support & Acknowledgements

Countless hours of reverse engineering, kernel debugging, mainline U-Boot bring-up, USB-C DisplayPort Alt Mode work, memory/DVFS tuning, and hardware testing have gone into making Allwinner A733 (`sun60iw2`) support genuinely usable and open source for the community.

Special thanks to **Banana Pi** and **Radxa** for generously providing hardware boards that made this open-source development and validation possible.

If this project saves you time or helps your A733 board run better, consider supporting continued development:

> **Independent Project Notice:** `raccoon.ing` and the **Allwinner-A733-kernel** project are maintained by an independent individual developer and are **not affiliated with, endorsed by, or sponsored by Allwinner Technology Co., Ltd.** or any listed SBC manufacturer (Radxa, Orange Pi/Xunlong, Banana Pi, ArmSoM). All product names, logos, and trademarks are the property of their respective owners.

<a href="https://buymeacoffee.com/jonas5" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="46" style="height: 46px !important;"></a>

## Supported Boards

| Board | Status | Bootloader | Display Status | Wi-Fi / Storage / Memory | Releases |
|---|---|---|---|---|---|
| **[Radxa Cubie A7A](https://radxa.com/products/cubie/a7a/)** | **Verified** *(7.4.0, `trixie minimal` + `Arch Linux ARM` + EDK2)* | Mainline U-Boot (`radxa-cubie-a7a_defconfig`) + EDK2 UEFI | Native HDMI (`boot.bmp` splash, `/dev/fb0`, Plymouth spinner, `tty1` autologin, quiet `tty2` console) | `AIC8800D80` USB Wi-Fi 6/BT, GbE, USB 3.0 port (`24a9:205a` 480M), clean `poweroff` (LEDs off), `25 MHz` MMC, 8 GiB LPDDR5 | [GitHub Releases](https://github.com/jonas5/Allwinner-A733-kernel/releases) |
| **[Radxa Cubie A7S](https://radxa.com/products/cubie/a7s/)** | **Verified** *(7.4.0, `trixie minimal`)* | Mainline U-Boot (`radxa-cubie-a7s_defconfig`) | **USB-C DisplayPort Alt Mode / HDMI confirmed working** (`lane_invert = <0 0 0 0>`, `combo0_get_phys_lane()` reverse fix, `TCON4` scanout) | `AIC8800D80` USB Wi-Fi 6/BT, Maxio GbE, PowerVR GPU, clean `poweroff` (LEDs off), `50 MHz` MMC, 4 GiB LPDDR5 | [GitHub Releases](https://github.com/jonas5/Allwinner-A733-kernel/releases) |
| **[Banana Pi BPI-M8](https://docs.banana-pi.org/en/BPI-M8/BananaPi_BPI-M8)** | **Verified** *(7.4.0)* | Mainline U-Boot (`bananapi-m8_defconfig`) | Native HDMI (`boot.bmp` splash, Plymouth framebuffer spinner, `tty2`/`tty1` split) | `AIC8800D80` SDIO (`4021000.mmc`, `aldo5`/`dldo4` rails, SDIO firmware), RTL8211F GbE, PowerVR GPU, `reboot` OK | [GitHub Releases](https://github.com/jonas5/Allwinner-A733-kernel/releases) |
| **[Orange Pi 4 Pro](http://www.orangepi.org/html/hardWare/computerAndMicrocontrollers/details/Orange-Pi-4-Pro.html)** | **Verified** *(7.4.0, `Arch Linux ARM` + EDK2)* | Mainline U-Boot (`orangepi-4-pro_defconfig`) + EDK2 UEFI | Native HDMI (`boot.bmp` splash, `/dev/fb0`, Plymouth spinner, XFCE desktop) | `AIC8800D80` SDIO Wi-Fi 6, USB 3.0 SuperSpeed (`5000M`), NVMe, YT8531 GbE, 12 GiB LPDDR5 | [GitHub Releases](https://github.com/jonas5/Allwinner-A733-kernel/releases) |
| **[Orange Pi Zero 4](http://www.orangepi.org/html/hardWare/computerAndMicrocontrollers/details/Orange-Pi-Zero-4.html)** | **Incoming** *(Hardware provided by Orange Pi; pending bring-up)* | Planned (`sun60iw2` U-Boot) | Mini HDMI + USB-C DP *(pending bring-up)* | Wi-Fi 6 / BT 5.4, GbE, PCIe 3.0 FPC, eMMC/UFS/microSD *(pending bring-up)* | *Planned* |
| **[Orange Pi Zero 3W](http://www.orangepi.org/html/hardWare/computerAndMicrocontrollers/details/Orange-Pi-Zero-3W.html)** | **Incoming** *(Hardware provided by Orange Pi; pending bring-up)* | Planned (`sun60iw2` U-Boot) | Pending hardware bring-up | Ultra-compact Zero A733 *(pending bring-up)* | *Planned* |
| **[ArmSoM Sige6](https://www.armsom.org/product-page/sige6)** | **Incoming / Planned** *(Pending vendor confirmation)* | Planned (`sun60iw2` U-Boot) | HDMI 2.0b *(pending bring-up)* | Wi-Fi 6 / BT 5.4, GbE, M.2 NVMe, eMMC/SPI, 2–16 GiB LPDDR5 *(pending bring-up)* | *Planned* |

---

## Board Comparison & Choosing the Right A733 SBC

Since all four boards run the same **Allwinner A733 (`sun60iw2`)** SoC (6× Cortex-A55 + 2× Cortex-A76, PowerVR BXM-4-64 GPU, VPU, NPU) on the same Linux kernel and U-Boot base, **raw compute performance is virtually identical across all of them**. Each board is also sold in different **LPDDR5 memory configurations** depending on SKU and retail availability, so choosing the right board mostly comes down to **board layout, available RAM tier, and the I/O peripherals** your project needs (see also [sbc.compare/allwinner-a733](https://sbc.compare/allwinner-a733) for independent benchmarks and side-by-side hardware specs):

- **Orange Pi 4 Pro** *(Best for onboard NVMe storage & heavy workloads)*
  - **Standout feature:** Onboard **M.2 PCIe NVMe slot underneath** the board (and available in higher-RAM LPDDR5 SKUs such as 12 GiB+) — ideal if you want fast local storage and headroom for compiling, containers, or desktop use.
  - **I/O:** Native HDMI, **USB 3.0 SuperSpeed (`5000M`)**, SDIO `AIC8800D80` Wi-Fi 6, `YT8531` Gigabit Ethernet.
- **Banana Pi BPI-M8** *(Best for multi-USB-A peripheral setups)*
  - **Standout feature:** **4× USB Type-A ports** onboard (3× via `xhci` `1a86:8091` hub + 1× via `ehci1`) so you can plug in storage, keyboards, dongles, and adapters without carrying an external hub.
  - **I/O:** Native HDMI, `RTL8211F` Gigabit Ethernet, SDIO `AIC8800D80` Wi-Fi 6 (tested on 4 GiB LPDDR5 SKU; other RAM SKUs vary by availability).
- **Radxa Cubie A7A** *(Balanced HDMI / server SBC)*
  - **Standout feature:** Clean `poweroff` sequence (LEDs off), straightforward native HDMI, and multiple LPDDR5 RAM tiers depending on SKU (tested on 8 GiB).
  - **I/O:** USB 3.0 Type-A + USB 2.0 Type-A, Gigabit Ethernet, onboard USB `AIC8800D80` Wi-Fi 6/BT.
- **Radxa Cubie A7S** *(Best for compact / USB-C DisplayPort Alt Mode setups)*
  - **Standout feature:** Compact layout with working **USB-C DisplayPort Alt Mode** (video + data over Type-C) and clean `poweroff` (tested on 4 GiB LPDDR5 SKU; other RAM SKUs vary by availability).
  - **I/O:** Maxio Gigabit Ethernet, onboard USB `AIC8800D80` Wi-Fi 6/BT.

---

## Repository Layout

- **`a733-allwinner-kernel/`** — Custom Linux `7.4.0-sun60iw2` BSP driver overrides (`bsp/drivers/drm/`, `bsp/drivers/phy/`) and kernel defconfig (`config/a733_linux7.4_defconfig`).
- **`u-boot-mainline-framebuffer/`** — Custom U-Boot `2026.01-rc1` source tree with `sunxi-drm` HDMI/eDP splash & framebuffer support and per-board defconfigs (`radxa-cubie-a7a_defconfig`, `radxa-cubie-a7s_defconfig`, `bananapi-m8_defconfig`, `orangepi-4-pro_defconfig`).
- **`boards/`** — Per-board DTBs, isolated `patches/{kernel,bsp}/`, `boot0_sdcard.fex`, `boot_package.fex`, TF-A `bl31.bin`, logos, Plymouth themes, firmware, and scripts (`aic8800-start.sh`, `sbc-onboarding`).
- **`drivers/extra/`** — Out-of-tree kernel modules (`aic8800` SDIO & USB, hardened `dwmac-sun60iw2`, `maxio` PHY, `sunxi_reboot_fix`, `axp8191_shutdown_fix`).
- **`scripts/`** — Shared CI build & rootfs customization helpers (`ci-common.sh`, `ci-customize-image.sh`, `ci-build-arch.sh`).
- **`.github/workflows/`** — Per-board Ubuntu/Debian workflows (`radxa-a7a.yml`, `radxa-a7s.yml`, `bananapi-m8.yml`, `orangepi-4-pro.yml`) and Arch Linux ARM (`archlinux.yml`).
- **`docs/`** — Hardware references, handover notes, and [AIC8800 Wireless Driver Debug Logging](docs/AIC8800-DEBUG-LOGGING.md).

---

## Key Fixes Included

- **Confirmed USB-C DP Alt Mode (`radxa-cubie-a7s`)**: Sets `lane_invert = <0 0 0 0>`, enables all 4 ComboPHY lanes, fixes `combo0_get_phys_lane()` for `TYPEC_ORIENTATION_REVERSE`, and includes TCPCI/HUSB311/ET7304 support for live USB-C DisplayPort video output.
- **CPU DVFS & Memory Stability**: Stepped AXP8191 CPU-rail voltage transitions (`0013-axp8191-step-cpu-rail-voltage-transitions.patch` including `DCDC5` + `DCDC3`) and `V0.6034` 4 GiB LPDDR5 `boot0_sdcard.fex` for `radxa-a7s`, eliminating `stressapptest` / `apt` freezes and undefined-instruction panics.
- **Banana Pi BPI-M8 SDIO `AIC8800D80` Wi-Fi**: Enabled 3.3 V `axp8191-aldo5` / `axp8191-dldo4` regulators, switched to the SDIO `aic8800D80` firmware pack, removed `non-removable` / UHS conflicts on `mmc@4021000`, and prevented early `/etc/modules` autoload races.
- **Quiet Wireless Driver Logging**: `aic8800` SDIO and USB kernel modules mute debug logs by default (`aicwf_dbg_level=0`, `aicwf_dbg_level_bsp=0`) and can be enabled on demand with `AIC8800_DEBUG=true` (see [docs/AIC8800-DEBUG-LOGGING.md](docs/AIC8800-DEBUG-LOGGING.md)).
- **DRM `/dev/fb0` & Plymouth Boot Splash**: `DRM_FBDEV_DMA_DRIVER_OPS` + `drm_client_setup()`, `KD_GRAPHICS` handoff, and `console=ttyS0,115200 console=tty2 loglevel=0 quiet systemd.show_status=false` for clean Plymouth spinner rendering.
- **USB 2.0 `sunxi-ehci` Enumeration (`radxa-a7a`, `radxa-a7s`)**: Rebinds `4101000.ehci0-controller` and `4200000.ehci1-controller` on boot (`aic8800-start.sh`) to recover from early `-110` probe races.

---

## Building from Source / GitHub CI

### Option 1: GitHub Actions CI
Run any per-board workflow under **Actions** (`workflow_dispatch`):
- **Ubuntu / Debian**: `radxa-a7a.yml`, `radxa-a7s.yml`, `bananapi-m8.yml`, `orangepi-4-pro.yml` (`noble`, `trixie`, `bookworm`; `minimal`, `server`, `desktop-xfce`)
- **Arch Linux ARM**: `archlinux.yml` (`radxa-a7a`, `radxa-a7s`, `bananapi-m8`, `orangepi-4-pro`; `minimal`, `server`, `desktop-xfce`)

### Option 2: Compile U-Boot Mainline Framebuffer Locally
```bash
cd u-boot-mainline-framebuffer
make ARCH=arm CROSS_COMPILE=aarch64-linux-gnu- radxa-cubie-a7a_defconfig
make ARCH=arm CROSS_COMPILE=aarch64-linux-gnu- BL31=../boards/radxa-a7a/bootloader/mainline-uboot/bl31.bin -j$(nproc)
```

### Option 3: Compile Linux 7.4 Kernel Locally
```bash
# Copy a733-allwinner-kernel/bsp/drivers/*, boards/<board>/patches/{kernel,bsp}/*.patch,
# and config/a733_linux7.4_defconfig into your linux-7.4.y tree
export BSP_TOP="$(pwd)/bsp/"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LOCALVERSION=""
make -j$(nproc) Image
```

---

## Credits & Third-Party Software

- **Build Harness**: [orangepi-xunlong/orangepi-build](https://github.com/orangepi-xunlong/orangepi-build) (`GPL-2.0`), derived from Armbian.
- **AIC8800D80 Driver**: [shenmintao/aic8800d80](https://github.com/shenmintao/aic8800d80) (`GPL-2.0`).
- **EDK2 / UEFI Bootloader**: [by-ai-for-ai/edk2-a733](https://github.com/by-ai-for-ai/edk2-a733) (based on [TianoCore EDK2](https://github.com/tianocore/edk2)), licensed under **`BSD-2-Clause-Patent`**.

See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full copyright notices and license details.

---

## Where to Buy Allwinner A733 Hardware

*As an Amazon Associate and AliExpress affiliate, I earn from qualifying purchases. Links below help support continued open-source Allwinner A733 Linux development at no extra cost to you.*

| Board / Variant | Amazon UK | AliExpress |
|---|---|---|
| **Radxa Cubie A7S** (4GB / 6GB / 8GB) | — | [View on AliExpress](https://s.click.aliexpress.com/e/_c3uP6BX7) |
| **Radxa Cubie A7A** 4GB LPDDR5 (Edge AI Platform) | [View on Amazon UK](https://link.amazon/B0i32QyPh) | [Option 1](https://s.click.aliexpress.com/e/_c4p8ZPoV) / [Option 2](https://s.click.aliexpress.com/e/_c4dHlGBn) |
| **Radxa Cubie A7A** 6GB LPDDR5 (Edge AI Platform) | [View on Amazon UK](https://link.amazon/B0hZhjNyc) | [Option 1](https://s.click.aliexpress.com/e/_c4p8ZPoV) / [Option 2](https://s.click.aliexpress.com/e/_c4dHlGBn) |
| **Orange Pi 4 Pro** A733 4GB LPDDR5 | [View on Amazon UK](https://link.amazon/B06UU20Qb) | [View on AliExpress](https://s.click.aliexpress.com/e/_c4U0EGFn) |
| **Orange Pi 4 Pro** A733 6GB LPDDR5 | [View on Amazon UK](https://link.amazon/B0bECXiAs) | [View on AliExpress](https://www.aliexpress.com/item/1005010641470922.html) |
| **Orange Pi 4 Pro** A733 12GB LPDDR5 | [View on Amazon UK](https://link.amazon/B0bywWlQg) | [View on AliExpress](https://www.aliexpress.com/item/1005010627145643.html) |
| **Banana Pi BPI-M8A** Allwinner A733 (64GB eMMC / 4GB) | [View on Amazon UK](https://link.amazon/B03AXIbgG) | [View on AliExpress](https://s.click.aliexpress.com/e/_c4SgEV6Z) |
| **Banana Pi BPI-M8B** Allwinner A733 (16MB SPI NOR Flash) | [View on Amazon UK](https://link.amazon/B0favOOJ0) | [View on AliExpress](https://s.click.aliexpress.com/e/_c4SgEV6Z) |

---

## Intended Use, Safety-Critical Applications & Commercial Engineering

### Community Development & Feasibility Scope

This project provides experimental Linux kernel configurations, bootloader integrations, and operating-system images primarily intended for personal use, education, research, community development, and initial hardware feasibility evaluation.

The publicly maintained configurations focus on general-purpose single-board computers. Safety-critical CAN-based control, GNSS/IMU navigation integration, and `PREEMPT_RT` flight-control functionality are outside the project's supported and validated scope. General-purpose upstream kernel drivers may be included for community and development purposes.

### Commercial & Industrial Engineering

The project's publicly available source code remains governed by its respective open-source licenses, including all applicable rights concerning commercial use, modification, and redistribution.

However, commercial deployment does **not** constitute an entitlement to engineering assistance, dedicated development, production validation, or ongoing maintenance from the project maintainer. The following services are available only through separately negotiated commercial engineering arrangements:

- Customer-specific SoM and carrier-board enablement
- OEM/ODM hardware integration and BSP customization
- Dedicated kernel and firmware development
- Industrial graphics and multimedia integration
- Production qualification and regression testing
- Security maintenance and long-term software support
- Contractual support commitments and service-level agreements

Hardware manufacturers and commercial integrators interested in technical evaluation or engineering collaboration are welcome to contact the maintainer via **[commercial.raccoon.ing](https://commercial.raccoon.ing/#contact)** (or `support@raccoon.ing`).

### Safety-Critical and High-Reliability Applications

> [!CAUTION]
> These experimental builds have **not** been developed, validated, or certified for safety-critical or high-reliability operation.

The maintainer does **not** certify customer products, issue regulatory or safety approvals, or provide formal compliance sign-off (e.g., safety, medical, rail, or aviation certification). Engineering and BSP support can be provided to help prepare a product for commercial support, but **certification, testing, and regulatory compliance remain the sole responsibility of the manufacturer/integrator**. The project does not provide safety assurance, certification, or engineering support for applications involving:

- Medical or life-support equipment
- Railway control and signaling
- Aviation and aerospace systems
- Nuclear facilities or critical infrastructure
- Military or defense systems
- Weapons systems
- UAVs, drones, or autonomous flight-control systems

These configurations must not be represented as certified, fault-tolerant, or suitable for safety-critical deployment. Any organization independently adapting the software for regulated applications is responsible for its own engineering validation, regulatory compliance, risk assessment, and applicable licensing obligations.

### Upstream Open-Source Licensing

Linux kernel components, U-Boot, and third-party GPL, MIT, BSD, and other licensed software retain their respective upstream licensing terms. Nothing in this policy modifies, supersedes, or restricts rights granted under those licenses. See [LICENSE](LICENSE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for further information.

> [!WARNING]
> ## Warranty & Liability Disclaimer
>
> **THE SOFTWARE, BOOTLOADERS, KERNEL BUILDS, DEVICE TREES, AND DISK IMAGES IN THIS REPOSITORY ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED**, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, AND NON-INFRINGEMENT.
>
> These builds are experimental and actively developed for Allwinner A733 hardware. **Flashing bootloaders, kernels, or images carries inherent risk** (including boot failure, hardware damage, or data loss). **Use entirely at your own risk** — always back up your data before flashing. In no event shall the authors or contributors be liable for any claim, damages, or other liability arising from the use of these files.

## Documentation

- [Cedar VPU & VLC Zero-Copy Video Benchmarks (Wayland)](docs/VIDEO-BENCHMARK-CEDAR-VLC.md) — Verified `1080p60` (`60.0 FPS`, `0.0` GPU IRQs/s, `11.4%` CPU), `4K30` (`28.9–30.3 FPS`), and `ve-dec` `624 MHz` ceiling notes.
- [Chrome, YouTube 2K & PowerVR GPU Acceleration on Wayland](docs/CHROME-WAYLAND-POWERVR.md) — Verified `labwc` Wayland + Mesa Zink setup, `cma=512M`, and **active cooling (heatsink + fan)** requirement.
