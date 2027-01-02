#!/bin/bash
# Shared CI helpers for A733 board images (Debian/Ubuntu and Arch Linux ARM).

ci_work_tmp_dir() {
  echo "${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
}

# Flash per-board boot0_sdcard.fex (0x2000 & 0x20000) and boot_package.fex (0xc00000 & 0x1004000),
# then inject freshly compiled mainline framebuffer u-boot.bin into all sunxi-package TOC1 slots.
ci_flash_board_bootloader() {
  local img_path="$1"
  local board_dir="$2"
  local uboot_bin="$3"
  local fallback_boot0="${4:-}"
  local fallback_toc1="${5:-}"

  local boot0_fex="boards/${board_dir}/bootloader/boot0_sdcard.fex"
  local toc1_fex="boards/${board_dir}/bootloader/boot_package.fex"
  [ -f "$boot0_fex" ] || boot0_fex="$fallback_boot0"
  [ -f "$toc1_fex" ] || toc1_fex="$fallback_toc1"

  if [ -n "$boot0_fex" ] && [ -f "$boot0_fex" ]; then
    local boot0_size
    boot0_size=$(stat -c %s "$boot0_fex")
    if [ "$boot0_size" -le 122880 ]; then
      echo "[*] Flashing board boot0 (${boot0_fex}, ${boot0_size}B) to sectors 16 and 256..."
      sudo dd if="$boot0_fex" of="$img_path" bs=512 seek=16 conv=notrunc status=none
      sudo dd if="$boot0_fex" of="$img_path" bs=512 seek=256 conv=notrunc status=none
    else
      # 240 KiB boot0 overlaps 0x20000 if written to both 16 and 256; use non-overlapping 16 (0x2000) and 2064 (0x102000)
      echo "[*] Flashing board boot0 (${boot0_fex}, ${boot0_size}B) to sectors 16 (0x2000) and 2064 (0x102000)..."
      sudo dd if="$boot0_fex" of="$img_path" bs=512 seek=16 conv=notrunc status=none
      sudo dd if="$boot0_fex" of="$img_path" bs=512 seek=2064 conv=notrunc status=none
    fi
  fi

  if [ -n "$toc1_fex" ] && [ -f "$toc1_fex" ]; then
    echo "[*] Flashing board TOC1 (${toc1_fex}) to sectors 24576 (0xc00000) and 32800 (0x1004000)..."
    sudo dd if="$toc1_fex" of="$img_path" bs=512 seek=24576 conv=notrunc status=none
    sudo dd if="$toc1_fex" of="$img_path" bs=512 seek=32800 conv=notrunc status=none
  fi

  sudo python3 - "$img_path" "$uboot_bin" << 'TOC1_PY'
import sys, struct

img_path, uboot_path = sys.argv[1], sys.argv[2]
uboot_bin = open(uboot_path, "rb").read()
assert uboot_bin[4:9] == b"uboot", f"Unexpected u-boot.bin header: {uboot_bin[:16]!r}"

with open(img_path, "r+b") as f:
    head = f.read(32 * 1024 * 1024)
    assert head[0x2004:0x200c] == b"eGON.BT0", f"Missing boot0 eGON.BT0 at 0x2004: {head[0x2000:0x2010]!r}"
    bt0_csum, bt0_len = struct.unpack_from("<II", head, 0x200c)
    calc = sum((0x5f0a6c39 if i == 12 else struct.unpack_from("<I", head, 0x2000 + i)[0]) for i in range(0, bt0_len, 4)) & 0xffffffff
    assert bt0_csum == calc, f"Corrupt boot0@0x2000 checksum: hdr=0x{bt0_csum:08x} calc=0x{calc:08x}"

    injected = 0
    for off in range(0x800000, len(head) - 0x1000, 512):
        if head[off:off+16] != b"sunxi-package\x00\x00\x00":
            continue
        valid_len = struct.unpack_from("<I", head, off + 0x24)[0]
        if valid_len < 0x1000 or off + valid_len > len(head):
            continue
        item_name = head[off + 0x40 : off + 0x80].split(b"\x00", 1)[0]
        item_off, item_len = struct.unpack_from("<II", head, off + 0x80)
        if item_name != b"u-boot":
            continue
        items_nr = struct.unpack_from("<I", head, off + 0x20)[0]
        next_off = struct.unpack_from("<I", head, off + 0x40 + 368 + 0x40)[0] if items_nr > 1 else valid_len
        shift = 0
        if len(uboot_bin) > next_off - item_off:
            new_end = (item_off + len(uboot_bin) + 511) & ~511
            shift = new_end - next_off
        new_valid_len = (valid_len + shift + 511) & ~511
        limit = 0x1004000 if off == 0xc00000 else 0x2000000
        assert off + new_valid_len <= limit, f"TOC1 ({new_valid_len}) overflows slot at 0x{off:x}"

        toc1 = bytearray(new_valid_len)
        toc1[:next_off] = head[off : off + next_off]
        if valid_len > next_off:
            toc1[next_off + shift : valid_len + shift] = head[off + next_off : off + valid_len]
        struct.pack_into("<I", toc1, 0x24, new_valid_len)
        if shift:
            for k in range(1, items_nr):
                k_off = 0x40 + k * 368 + 0x40
                old_k_off = struct.unpack_from("<I", toc1, k_off)[0]
                struct.pack_into("<I", toc1, k_off, old_k_off + shift)

        toc1[item_off : item_off + len(uboot_bin)] = uboot_bin
        slot_end = next_off + shift
        if item_off + len(uboot_bin) < slot_end:
            toc1[item_off + len(uboot_bin) : slot_end] = b"\x00" * (slot_end - (item_off + len(uboot_bin)))
        struct.pack_into("<I", toc1, 0x40 + 0x44, len(uboot_bin))

        STAMP = 0x5f0a6c39
        csum = 0
        for i in range(0, new_valid_len, 4):
            val = STAMP if i == 0x14 else struct.unpack_from("<I", toc1, i)[0]
            csum = (csum + val) & 0xffffffff
        struct.pack_into("<I", toc1, 0x14, csum)

        f.seek(off)
        f.write(toc1)
        injected += 1
        print(f"[*] Injected {uboot_path} ({len(uboot_bin)} bytes) into TOC1 @ 0x{off:x}, csum=0x{csum:08x}")

    assert injected > 0, "No sunxi-package TOC1 u-boot slot found in image!"
TOC1_PY
}

# Install verified board DTB. Preserve 50 MHz on radxa-a7s; clamp other boards to 25 MHz without UHS.
ci_install_board_dtb() {
  local mnt="$1"
  local board_dir="$2"
  local dtb_name="$3"
  local work_tmp
  work_tmp=$(ci_work_tmp_dir)

  local dtb
  dtb=$(find "boards/${board_dir}/dtb" -name "${dtb_name}" 2>/dev/null | head -n 1 || true)
  [ -n "$dtb" ] || dtb=$(find "boards/${board_dir}" -name "${dtb_name}" | head -n 1 || true)
  [ -n "$dtb" ] || dtb=$(find "boards/${board_dir}" -name "*.dtb" | head -n 1 || true)
  test -n "$dtb"

  local tmp_dtb="${work_tmp}/staged_${board_dir}.dtb"
  cp -f "$dtb" "$tmp_dtb"
  if [ "$board_dir" != "radxa-a7s" ]; then
    fdtput -t u "$tmp_dtb" /soc@3000000/mmc@4020000 max-frequency 25000000 || true
    for prop in sd-uhs-sdr50 sd-uhs-ddr50 sd-uhs-sdr104 vqmmc-supply; do
      fdtput -d "$tmp_dtb" /soc@3000000/mmc@4020000 "$prop" 2>/dev/null || true
    done
  fi

  sudo cp -f "$tmp_dtb" "$mnt/boot/board.dtb"
  sudo mkdir -p "$mnt/boot/dtb/allwinner"
  sudo cp -f "$tmp_dtb" "$mnt/boot/dtb/allwinner/${dtb_name}"
  for dtb_dir in "$mnt"/boot/dtb-*/allwinner; do
    [ -d "$dtb_dir" ] && sudo cp -f "$tmp_dtb" "${dtb_dir}/${dtb_name}"
  done
  rm -f "$tmp_dtb"
}

ci_add_module_autoload() {
  local mnt="$1"
  local mod="$2"
  sudo mkdir -p "$mnt/etc/modules-load.d"
  echo "$mod" | sudo tee "$mnt/etc/modules-load.d/${mod}.conf" >/dev/null
  if [ -f "$mnt/etc/modules" ] && ! grep -qx "$mod" "$mnt/etc/modules"; then
    echo "$mod" | sudo tee -a "$mnt/etc/modules" >/dev/null
  fi
}

# Build & install out-of-tree modules: aic8800 (SDIO or USB), hardened dwmac-sun60iw2, maxio, sunxi_reboot_fix, axp8191_shutdown_fix.
ci_build_and_install_modules() {
  local mnt="$1"
  local board_dir="$2"
  local work_tmp
  work_tmp=$(ci_work_tmp_dir)

  local kmod_dir kver_dir kdir_sym kdir_src strip_bin
  kmod_dir=$(find "$mnt/lib/modules" -maxdepth 1 -mindepth 1 -type d | head -n 1 || true)
  kver_dir=$(basename "${kmod_dir:-}")
  kdir_sym=$(find orangepi-build/kernel -maxdepth 2 -name Module.symvers 2>/dev/null | head -n 1 || true)
  local cross_prefix="aarch64-linux-gnu-"
  local opb_gcc
  opb_gcc=$(find "$(pwd)/orangepi-build/toolchains" -path '*gcc-arm-9.2*' -type f -name 'aarch64-none-linux-gnu-gcc' 2>/dev/null | head -n 1 || true)
  [ -z "$opb_gcc" ] && opb_gcc=$(find "$(pwd)/orangepi-build/toolchains" -type f -name 'aarch64-none-linux-gnu-gcc' 2>/dev/null | head -n 1 || true)
  if [ -n "$opb_gcc" ]; then
    cross_prefix="$(dirname "$opb_gcc")/aarch64-none-linux-gnu-"
  fi
  strip_bin=$(command -v "${cross_prefix}strip" || command -v aarch64-linux-gnu-strip || true)

  if [ -z "$kver_dir" ] || [ -z "$kdir_sym" ]; then
    echo "[!] Skipping out-of-tree modules (kver='${kver_dir}', kdir_sym='${kdir_sym}')"
    return 0
  fi
  kdir_src=$(dirname "$kdir_sym")

  # 1. AIC8800D80 Wi-Fi 6 + Bluetooth
  if { [ "$board_dir" = "orangepi-4-pro" ] || [ "$board_dir" = "bananapi-m8" ]; } && [ -d "drivers/extra/aic8800/driver/sdio" ]; then
    local aic_tmp="${work_tmp}/aic8800_sdio_build_${board_dir}"
    rm -rf "$aic_tmp"
    cp -rf drivers/extra/aic8800/driver/sdio "$aic_tmp"
    make -C "$kdir_src" M="$aic_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" BSP_TOP=bsp/ \
      CONFIG_AIC_WLAN_SUPPORT=m CONFIG_AIC8800_BTLPM_SUPPORT=m \
      CONFIG_AIC8800_WLAN_SUPPORT=m CONFIG_PLATFORM_UBUNTU=y \
      modules -j"$(nproc)" || echo "[!] Warning: aic8800 SDIO build failed on 7.4, skipping"
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/wireless/aic8800"
    for ko in "$aic_tmp/aic8800_bsp/aic8800_bsp.ko" "$aic_tmp/aic8800_fdrv/aic8800_fdrv.ko" "$aic_tmp/aic8800_btlpm/aic8800_btlpm.ko"; do
      [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$ko" || true
      [ -f "$ko" ] && sudo install -p -m 644 "$ko" "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/wireless/aic8800/"
    done
    rm -rf "$aic_tmp"
  elif [ -d "drivers/extra/aic8800/driver/usb" ]; then
    local aic_tmp="${work_tmp}/aic8800_usb_build_${board_dir}"
    rm -rf "$aic_tmp"
    cp -rf drivers/extra/aic8800/driver/usb "$aic_tmp"
    if [ -f "drivers/extra/aic8800/patches/0001-aic_btusb-free-dropped-skbs-and-stop-the-reader-spinning.patch" ]; then
      local patch_abs
      patch_abs="$(pwd)/drivers/extra/aic8800/patches/0001-aic_btusb-free-dropped-skbs-and-stop-the-reader-spinning.patch"
      (cd "$aic_tmp" && patch --batch -p6 < "$patch_abs" 2>/dev/null || true)
    fi
    make -C "$kdir_src" M="$aic_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" \
      CONFIG_AIC_LOADFW_SUPPORT=m CONFIG_AIC8800_WLAN_SUPPORT=m \
      CONFIG_AIC_BTUSB_SUPPORT=m CONFIG_PLATFORM_UBUNTU=y \
      modules -j"$(nproc)" || echo "[!] Warning: aic8800 USB build failed on 7.4, skipping"
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/wireless/aic8800"
    for ko in "$aic_tmp/aic_load_fw/aic_load_fw.ko" "$aic_tmp/aic8800_fdrv/aic8800_fdrv.ko" "$aic_tmp/aic_btusb/aic_btusb.ko"; do
      [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$ko" || true
      [ -f "$ko" ] && sudo install -p -m 644 "$ko" "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/wireless/aic8800/"
    done
    rm -rf "$aic_tmp"
  fi

  # 2. Hardened GMAC-210 dwmac-sun60iw2.ko (strips NETIF_F_HIGHDMA & disables PAUSE)
  if [ -d "drivers/extra/gmac" ] && [ -f "drivers/extra/gmac/dwmac-sun60iw2.c" ]; then
    local gmac_tmp="${work_tmp}/gmac_build_${board_dir}"
    rm -rf "$gmac_tmp"
    cp -rf drivers/extra/gmac "$gmac_tmp"
    if [ -d "$kdir_src/drivers/net/ethernet/stmicro/stmmac" ]; then
      mkdir -p "$gmac_tmp/stmmac-hdrs"
      cp -f "$kdir_src/drivers/net/ethernet/stmicro/stmmac/"*.h "$gmac_tmp/stmmac-hdrs/" 2>/dev/null || true
    fi
    make -C "$kdir_src" M="$gmac_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" modules -j"$(nproc)"
    [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$gmac_tmp/dwmac-sun60iw2.ko" || true
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/ethernet/stmicro/stmmac"
    sudo install -p -m 644 "$gmac_tmp/dwmac-sun60iw2.ko" \
      "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/ethernet/stmicro/stmmac/dwmac-sun60iw2.ko"
    ci_add_module_autoload "$mnt" "dwmac-sun60iw2"
    rm -rf "$gmac_tmp"
  fi

  # 3. Maxio MAE0621A PHY driver (needed on radxa-a7s, radxa-a7a, bananapi-m8)
  if [ "$board_dir" != "orangepi-4-pro" ] && [ -d "drivers/extra/maxio" ] && [ -f "drivers/extra/maxio/maxio.c" ]; then
    local maxio_tmp="${work_tmp}/maxio_build_${board_dir}"
    rm -rf "$maxio_tmp"
    cp -rf drivers/extra/maxio "$maxio_tmp"
    make -C "$kdir_src" M="$maxio_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" modules -j"$(nproc)"
    [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$maxio_tmp/maxio.ko" || true
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/phy"
    sudo install -p -m 644 "$maxio_tmp/maxio.ko" "$mnt/lib/modules/${kver_dir}/kernel/drivers/net/phy/maxio.ko"
    ci_add_module_autoload "$mnt" "maxio"
    rm -rf "$maxio_tmp"
  fi

  # 4. sunxi_reboot_fix.ko (A733 hardware watchdog restart handler)
  if [ -d "drivers/extra/reboot-fix" ]; then
    local rf_tmp="${work_tmp}/sunxi_reboot_fix_build_${board_dir}"
    rm -rf "$rf_tmp"
    cp -rf drivers/extra/reboot-fix "$rf_tmp"
    make -C "$kdir_src" M="$rf_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" modules -j"$(nproc)"
    [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$rf_tmp/sunxi_reboot_fix.ko" || true
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/watchdog"
    sudo install -p -m 644 "$rf_tmp/sunxi_reboot_fix.ko" "$mnt/lib/modules/${kver_dir}/kernel/drivers/watchdog/sunxi_reboot_fix.ko"
    ci_add_module_autoload "$mnt" "sunxi_reboot_fix"
    rm -rf "$rf_tmp"
  fi

  # 5. axp8191_shutdown_fix.ko (Orange Pi 4 Pro AXP8191 power-off fix)
  if [ "$board_dir" = "orangepi-4-pro" ] && [ -d "drivers/extra/axp8191-shutdown-fix" ]; then
    local shutdown_fix_tmp="${work_tmp}/axp8191_shutdown_fix_build_${board_dir}"
    rm -rf "$shutdown_fix_tmp"
    cp -rf drivers/extra/axp8191-shutdown-fix "$shutdown_fix_tmp"
    make -C "$kdir_src" M="$shutdown_fix_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" modules -j"$(nproc)"
    [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$shutdown_fix_tmp/axp8191_shutdown_fix.ko" || true
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/power/reset"
    sudo install -p -m 644 "$shutdown_fix_tmp/axp8191_shutdown_fix.ko" \
      "$mnt/lib/modules/${kver_dir}/kernel/drivers/power/reset/axp8191_shutdown_fix.ko"
    ci_add_module_autoload "$mnt" "axp8191_shutdown_fix"
    rm -rf "$shutdown_fix_tmp"
  fi

  # 6. vipcore.ko (Allwinner A733 / VIP9000 NPU) & block etnaviv from claiming 3600000.npu
  if [ -d "drivers/extra/npu-vipcore/vipcore" ] && [ -f "drivers/extra/npu-vipcore/vipcore/Kbuild" ]; then
    local npu_tmp="${work_tmp}/vipcore_build_${board_dir}"
    rm -rf "$npu_tmp"
    cp -rf drivers/extra/npu-vipcore/vipcore "$npu_tmp"
    make -C "$kdir_src" M="$npu_tmp" ARCH=arm64 CROSS_COMPILE="$cross_prefix" modules -j"$(nproc)"
    [ -n "$strip_bin" ] && "$strip_bin" --strip-debug "$npu_tmp/vipcore.ko" || true
    sudo mkdir -p "$mnt/lib/modules/${kver_dir}/kernel/drivers/npu" "$mnt/etc/modprobe.d"
    sudo install -p -m 644 "$npu_tmp/vipcore.ko" "$mnt/lib/modules/${kver_dir}/kernel/drivers/npu/vipcore.ko"
    sudo tee "$mnt/etc/modprobe.d/blacklist-etnaviv.conf" >/dev/null << 'ETNAVIV_EOF'
install etnaviv /bin/true
blacklist etnaviv
ETNAVIV_EOF
    ci_add_module_autoload "$mnt" "vipcore"
    rm -rf "$npu_tmp"
  fi

  sudo depmod -b "$mnt" "$kver_dir"
}

ci_install_common_hardening() {
  local mnt="$1"

  # 1. Disable EEE, flow control, and TSO/GSO/GRO/UFO on NIC bring-up
  sudo mkdir -p "$mnt/usr/local/bin" "$mnt/etc/systemd/system/multi-user.target.wants" \
    "$mnt/etc/systemd/system/basic.target.wants" "$mnt/etc/systemd/system/sysinit.target.wants" \
    "$mnt/etc/systemd/system/local-fs.target.wants"
  sudo tee "$mnt/usr/local/bin/disable-eee.sh" >/dev/null << 'EEE_SH'
#!/bin/sh
for iface in eth0 end0; do
  if [ -d "/sys/class/net/${iface}" ] && command -v ethtool >/dev/null 2>&1; then
    ethtool -A "$iface" autoneg off rx off tx off 2>/dev/null || true
    ethtool --set-eee "$iface" eee off 2>/dev/null || true
    ethtool -K "$iface" tso off gso off gro off ufo off 2>/dev/null || true
  fi
done
EEE_SH
  sudo chmod 0755 "$mnt/usr/local/bin/disable-eee.sh"

  sudo tee "$mnt/etc/systemd/system/disable-eee.service" >/dev/null << 'EEE_SVC'
[Unit]
Description=Disable Energy Efficient Ethernet (EEE) and Segment Offloads
After=network.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/disable-eee.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EEE_SVC
  sudo ln -sf /etc/systemd/system/disable-eee.service "$mnt/etc/systemd/system/multi-user.target.wants/disable-eee.service"

  # 2. CPUIdle C-state guard
  sudo tee "$mnt/etc/systemd/system/cpuidle-stabilize.service" >/dev/null << 'CPU_SVC'
[Unit]
Description=Disable deep CPUIdle C-states to prevent thermal throttling race
DefaultDependencies=no
After=sysinit.target
Before=basic.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for s in /sys/devices/system/cpu/cpu*/cpuidle/state[1-9]*; do [ -d "$$s" ] && echo 1 > "$$s/disable" 2>/dev/null || true; done'
RemainAfterExit=yes

[Install]
WantedBy=basic.target
CPU_SVC
  sudo ln -sf /etc/systemd/system/cpuidle-stabilize.service "$mnt/etc/systemd/system/basic.target.wants/cpuidle-stabilize.service"

  # 3. PowerVR module load & rootfs rw safety
  sudo mkdir -p "$mnt/etc/modprobe.d"
  echo "options powervr exp_hw_support=1" | sudo tee "$mnt/etc/modprobe.d/powervr.conf" >/dev/null
  if [ -f "overlay/etc/systemd/system/powervr-load.service" ]; then
    sudo cp -f "overlay/etc/systemd/system/powervr-load.service" "$mnt/etc/systemd/system/powervr-load.service"
    sudo ln -sf /etc/systemd/system/powervr-load.service "$mnt/etc/systemd/system/sysinit.target.wants/powervr-load.service"
  fi
  if [ -f "overlay/etc/systemd/system/remount-rw.service" ]; then
    sudo cp -f "overlay/etc/systemd/system/remount-rw.service" "$mnt/etc/systemd/system/remount-rw.service"
    sudo ln -sf /etc/systemd/system/remount-rw.service "$mnt/etc/systemd/system/local-fs.target.wants/remount-rw.service"
  fi

  # 4. Remove upstream orangepi-build bogus literal-quoted serial-getty@'ttyS0'.service
  sudo rm -f "$mnt/etc/systemd/system/serial-getty@"*"'"* 2>/dev/null || true

  # 4b. Install SD-to-NVMe helper and SPI-NOR boot0 (when available)
  if [ -f "scripts/a733-sd-to-nvme.sh" ]; then
    sudo mkdir -p "$mnt/usr/local/sbin"
    sudo cp -f "scripts/a733-sd-to-nvme.sh" "$mnt/usr/local/sbin/a733-sd-to-nvme"
    sudo chmod 0755 "$mnt/usr/local/sbin/a733-sd-to-nvme"
  fi
  if [ -f "boards/orangepi-4-pro/bootloader/boot0_spinor.fex" ] && grep -qi "Orange Pi 4 Pro" "$mnt/etc/armbian-release" "$mnt/etc/a733-release" 2>/dev/null; then
    sudo mkdir -p "$mnt/usr/share/a733"
    sudo cp -f "boards/orangepi-4-pro/bootloader/boot0_spinor.fex" "$mnt/usr/share/a733/boot0_spinor.fex"
  fi

  # 5. Bound shutdown/reboot service stop timeout to 10s so clean unmount avoids dirty-journal fsck
  sudo mkdir -p "$mnt/etc/systemd/system.conf.d"
  printf "[Manager]\nDefaultTimeoutStopSec=10s\n" | sudo tee "$mnt/etc/systemd/system.conf.d/10-fast-shutdown.conf" >/dev/null
}

# Configure tty1 + ttyS0 UART console and bootsplash per board.
ci_configure_uart_and_splash() {
  local mnt="$1"
  local board_dir="$2"
  local board_name="$3"
  local login_user="$4"

  sudo mkdir -p "$mnt/etc/systemd/system/getty@tty1.service.d" "$mnt/etc/systemd/system/getty.target.wants"
  local getty_unit="/lib/systemd/system/getty@.service"
  local sgetty_unit="/lib/systemd/system/serial-getty@.service"
  [ -f "${mnt}/usr/lib/systemd/system/getty@.service" ] && [ ! -e "${mnt}${getty_unit}" ] && getty_unit="/usr/lib/systemd/system/getty@.service"
  [ -f "${mnt}/usr/lib/systemd/system/serial-getty@.service" ] && [ ! -e "${mnt}${sgetty_unit}" ] && sgetty_unit="/usr/lib/systemd/system/serial-getty@.service"
  if [ "${FLAVOUR:-}" = "kodi-appliance" ] || [ -f "$mnt/etc/systemd/system/kodi.service" ]; then
    sudo rm -f "$mnt/etc/systemd/system/getty.target.wants/getty@tty1.service" 2>/dev/null || true
    sudo rm -rf "$mnt/etc/systemd/system/getty@tty1.service.d" 2>/dev/null || true
    sudo ln -sf /dev/null "$mnt/etc/systemd/system/getty@tty1.service"
    sudo ln -sf /etc/systemd/system/kodi.service "$mnt/etc/systemd/system/multi-user.target.wants/kodi.service"
  else
    sudo ln -sf "$getty_unit" "$mnt/etc/systemd/system/getty.target.wants/getty@tty1.service"
  fi

  # Framebuffer Radxa/board bootsplash spinner on all boards (draws /dev/fb0 cleanly without blocking UART)
  sudo cp -f scripts/plymouth-bootsplash-spinner "$mnt/usr/local/bin/plymouth-bootsplash-spinner"
  sudo chmod 0755 "$mnt/usr/local/bin/plymouth-bootsplash-spinner"
  sudo tee "$mnt/etc/systemd/system/plymouth-bootsplash.service" >/dev/null << SVC_EOF
[Unit]
Description=${board_name} Framebuffer Boot Splash Spinner
DefaultDependencies=no
After=systemd-udevd.service
Before=getty.target systemd-user-sessions.service plymouth-quit.service getty@tty1.service lightdm.service
Conflicts=shutdown.target reboot.target

[Service]
Type=simple
ExecStart=/usr/local/bin/plymouth-bootsplash-spinner
StandardOutput=null
StandardError=null
Restart=no

[Install]
WantedBy=sysinit.target
SVC_EOF
  sudo mkdir -p "$mnt/etc/systemd/system/sysinit.target.wants" "$mnt/etc/systemd/system/multi-user.target.wants"
  sudo ln -sf /etc/systemd/system/plymouth-bootsplash.service "$mnt/etc/systemd/system/sysinit.target.wants/plymouth-bootsplash.service"
  sudo ln -sf /dev/null "$mnt/etc/systemd/system/plymouth-quit-wait.service"
  sudo ln -sf /dev/null "$mnt/etc/systemd/system/plymouth-start.service"
  sudo tee "$mnt/etc/systemd/system/plymouth-quit.service" >/dev/null << PQ_EOF
[Unit]
Description=Terminate Framebuffer Boot Splash
After=rc-local.service systemd-user-sessions.service
Before=getty@tty1.service lightdm.service

[Service]
Type=oneshot
ExecStartPre=-/bin/chvt 1
ExecStart=-/bin/touch /run/bootsplash-stop
ExecStart=-/bin/systemctl --no-block stop plymouth-bootsplash.service
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
PQ_EOF
  sudo ln -sf /etc/systemd/system/plymouth-quit.service "$mnt/etc/systemd/system/multi-user.target.wants/plymouth-quit.service"

  if [ "${FLAVOUR:-}" != "kodi-appliance" ] && [ ! -f "$mnt/etc/systemd/system/kodi.service" ]; then
  sudo tee "$mnt/etc/systemd/system/getty@tty1.service.d/override.conf" >/dev/null << TTY_EOF
[Unit]
Description=${board_name} Interactive Console
After=systemd-user-sessions.service rc-local.service plymouth-bootsplash.service

[Service]
ExecStart=
ExecStartPre=-/bin/touch /run/bootsplash-stop
ExecStartPre=-/bin/systemctl --no-block stop plymouth-bootsplash.service
ExecStartPre=-/usr/bin/plymouth quit
ExecStart=-/sbin/agetty --noclear --autologin ${login_user} %I \$TERM
Type=idle
Restart=always
RestartSec=1
TTY_EOF
  fi

  if [ "$board_dir" = "radxa-a7s" ]; then
    # Radxa A7S: keep full interactive UART serial console alongside framebuffer bootsplash
    sudo rm -f "$mnt/etc/systemd/system/multi-user.target.wants/journal-to-uart.service" "$mnt/etc/systemd/system/journal-to-uart.service" "$mnt/etc/systemd/journald.conf.d/uart.conf" 2>/dev/null || true
    sudo rm -f "$mnt/etc/systemd/system/serial-getty@ttyS0.service" 2>/dev/null || true
    sudo ln -sf "$sgetty_unit" "$mnt/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"
    sudo mkdir -p "$mnt/etc/systemd/system/serial-getty@ttyS0.service.d"
    sudo tee "$mnt/etc/systemd/system/serial-getty@ttyS0.service.d/override.conf" >/dev/null << SGETTY_EOF
[Unit]
Description=${board_name} Interactive Serial Console

[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${login_user} --noclear -s %I 115200 vt220
Type=idle
Restart=always
RestartSec=1
SGETTY_EOF
  else
    # HDMI boards (A7A, Banana Pi M8, Orange Pi 4 Pro): stream journal to UART.

    sudo rm -rf "$mnt/etc/systemd/system/serial-getty@ttyS0.service.d" "$mnt/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service" 2>/dev/null || true
    sudo ln -sf /dev/null "$mnt/etc/systemd/system/serial-getty@ttyS0.service"
    sudo mkdir -p "$mnt/etc/systemd/journald.conf.d"
    sudo tee "$mnt/etc/systemd/journald.conf.d/uart.conf" >/dev/null << JOURNAL_EOF
[Journal]
ForwardToConsole=yes
TTYPath=/dev/ttyS0
MaxLevelConsole=info
JOURNAL_EOF
    sudo tee "$mnt/etc/systemd/system/journal-to-uart.service" >/dev/null << JUART_EOF
[Unit]
Description=Stream Systemd Journal to UART (ttyS0)
After=systemd-journald.service
Wants=systemd-journald.service
Conflicts=serial-getty@ttyS0.service

[Service]
Type=simple
ExecStart=/bin/sh -c 'exec journalctl -af -n 50 --no-tail > /dev/ttyS0 2>&1'
Restart=always
RestartSec=1
StandardInput=null
StandardOutput=null
StandardError=null

[Install]
WantedBy=multi-user.target
JUART_EOF
    sudo mkdir -p "$mnt/etc/systemd/system/multi-user.target.wants"
    sudo ln -sf /etc/systemd/system/journal-to-uart.service "$mnt/etc/systemd/system/multi-user.target.wants/journal-to-uart.service"
  fi
}


ci_install_plymouth_xfce_wallpaper() {
  local mnt="$1"
  local board="$2"
  local board_user="$3"
  local src_wm=""
  local wm=""

  for wm in "boards/${board}/themes/"*/watermark.png "$mnt/usr/share/plymouth/themes/"*/watermark.png; do
    if [ -f "$wm" ]; then
      src_wm="$wm"
      break
    fi
  done
  [ -n "$src_wm" ] || return 0

  local bg_dir="$mnt/usr/share/backgrounds/a733"
  local bg_rel="/usr/share/backgrounds/a733/plymouth-splash.png"
  sudo mkdir -p "$bg_dir"
  sudo cp -f "$src_wm" "$bg_dir/plymouth-splash.png"
  sudo chmod 0644 "$bg_dir/plymouth-splash.png"

  # Write XFCE desktop XML for common monitor names (Centered on solid black)
  local xml_content
  xml_content='<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="backdrop" type="empty">
    <property name="screen0" type="empty">
      <property name="monitor0" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="1"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/a733/plymouth-splash.png"/>
          <property name="rgba1" type="array">
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="1.0"/>
          </property>
        </property>
      </property>
      <property name="monitordefault" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="1"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/a733/plymouth-splash.png"/>
          <property name="rgba1" type="array">
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="1.0"/>
          </property>
        </property>
      </property>
      <property name="monitorHDMI-1" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="1"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/a733/plymouth-splash.png"/>
          <property name="rgba1" type="array">
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="1.0"/>
          </property>
        </property>
      </property>
      <property name="monitorDP-1" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="1"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/a733/plymouth-splash.png"/>
          <property name="rgba1" type="array">
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="0.0"/>
            <value type="double" value="1.0"/>
          </property>
        </property>
      </property>
    </property>
  </property>
</channel>'

  local cfg_dir
  for cfg_dir in "$mnt/etc/xdg/xfce4/xfconf/xfce-perchannel-xml" "$mnt/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml" "$mnt/home/${board_user}/.config/xfce4/xfconf/xfce-perchannel-xml"; do
    sudo mkdir -p "$cfg_dir"
    printf '%s
' "$xml_content" | sudo tee "$cfg_dir/xfce4-desktop.xml" >/dev/null
  done
  if [ -d "$mnt/home/${board_user}/.config" ]; then
    sudo chroot "$mnt" chown -R "${board_user}:${board_user}" "/home/${board_user}/.config" 2>/dev/null || true
  fi

  # Autostart helper to bind any XRandR output name (HDMI-1, DP-1, DP-2, eDP-1, etc.) on first login
  sudo mkdir -p "$mnt/usr/local/bin" "$mnt/etc/xdg/autostart"
  sudo tee "$mnt/usr/local/bin/a733-set-xfce-wallpaper.sh" >/dev/null << 'WALL_EOF'
#!/bin/sh
STAMP="$HOME/.config/.a733_wallpaper_done"
[ -f "$STAMP" ] && exit 0
IMG="/usr/share/backgrounds/a733/plymouth-splash.png"
[ -f "$IMG" ] || exit 0
for prop in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep '/last-image$'); do
  base="${prop%/last-image}"
  xfconf-query -c xfce4-desktop -p "$prop" -n -t string -s "$IMG" 2>/dev/null || true
  xfconf-query -c xfce4-desktop -p "${base}/image-style" -n -t int -s 1 2>/dev/null || true
  xfconf-query -c xfce4-desktop -p "${base}/color-style" -n -t int -s 0 2>/dev/null || true
  xfconf-query -c xfce4-desktop -p "${base}/rgba1" -n -t double -s 0.0 -t double -s 0.0 -t double -s 0.0 -t double -s 1.0 2>/dev/null || true
done
mkdir -p "$(dirname "$STAMP")"
touch "$STAMP"
WALL_EOF
  sudo chmod 0755 "$mnt/usr/local/bin/a733-set-xfce-wallpaper.sh"

  sudo tee "$mnt/etc/xdg/autostart/a733-set-xfce-wallpaper.desktop" >/dev/null << 'DESK_EOF'
[Desktop Entry]
Type=Application
Name=A733 Plymouth Wallpaper Setup
Exec=/usr/local/bin/a733-set-xfce-wallpaper.sh
OnlyShowIn=XFCE;
X-GNOME-Autostart-enabled=true
DESK_EOF
}


ci_copy_versioned_kernel_debs() {
  local kver="$1"
  local deb base out
  for deb in orangepi-build/output/debs/linux-image-next-*.deb orangepi-build/output/debs/linux-headers-next-*.deb; do
    [ -f "$deb" ] || continue
    case "$deb" in
      *-dbg_*) continue ;;
    esac
    base=$(basename "$deb")
    out="${base/_/_linux${kver}_}"
    cp -f "$deb" "./${out}"
  done
}
