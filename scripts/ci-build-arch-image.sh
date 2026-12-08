#!/bin/bash
set -eux

: "${BOARD_DIR:?}" "${BOARD_NAME:?}" "${BOARD_HOST:?}" "${DTB_NAME:?}" "${IMG_PREFIX:?}"

UBOOT_DEB=$(find orangepi-build/output/debs -name "linux-u-boot-next-*.deb" | head -n 1)
KIMG_DEB=$(find orangepi-build/output/debs -name "linux-image-next-*.deb" ! -name "*-dbg_*" | head -n 1)
KHDR_DEB=$(find orangepi-build/output/debs -name "linux-headers-next-*.deb" | head -n 1)
UBOOT_BIN="u-boot-mainline-framebuffer/u-boot.bin"

test -f "$UBOOT_DEB"
test -f "$KIMG_DEB"
test -f "$UBOOT_BIN"

TMP_DEBS="/tmp/arch_debs_${BOARD_DIR}"
rm -rf "$TMP_DEBS"
mkdir -p "$TMP_DEBS/uboot" "$TMP_DEBS/kimg"
dpkg-deb -x "$UBOOT_DEB" "$TMP_DEBS/uboot"
dpkg-deb -x "$KIMG_DEB" "$TMP_DEBS/kimg"

BOOT0_FEX=$(find "$TMP_DEBS/uboot" -name "boot0_sdcard.fex" | head -n 1)
TOC1_FEX=$(find "$TMP_DEBS/uboot" -name "boot_package.fex" | head -n 1)
test -f "$BOOT0_FEX"
test -f "$TOC1_FEX"

VMLINUX_SRC=$(find "$TMP_DEBS/kimg/boot" -maxdepth 1 -type f -name "vmlinux-*" | head -n 1)
test -f "$VMLINUX_SRC"
KVER_FULL=$(basename "$VMLINUX_SRC" | sed "s/^vmlinux-//")
KVER_RAW=$(echo "$KVER_FULL" | grep -oP "^6\.[0-9]+(\.[0-9]+)?" || echo "6.18")

ARCH_TAR="/tmp/ArchLinuxARM-aarch64-latest.tar.gz"
if [ ! -f "$ARCH_TAR" ]; then
  echo "[*] Downloading ArchLinuxARM-aarch64-latest.tar.gz..."
  curl -fL --retry 3 -o "$ARCH_TAR" "http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz"
fi

OUT_IMG="${IMG_PREFIX}_archlinux_latest_linux${KVER_RAW}.img"
rm -f "$OUT_IMG"
truncate -s 4800M "$OUT_IMG"
parted -s "$OUT_IMG" mklabel msdos
parted -s "$OUT_IMG" mkpart primary ext4 65536s 100%
parted -s "$OUT_IMG" set 1 boot on

# Flash Allwinner boot0 (LPDDR5 init) + TOC1, then inject mainline framebuffer u-boot.bin
dd if="$BOOT0_FEX" of="$OUT_IMG" bs=512 seek=16 conv=notrunc status=none
dd if="$BOOT0_FEX" of="$OUT_IMG" bs=512 seek=256 conv=notrunc status=none
dd if="$TOC1_FEX" of="$OUT_IMG" bs=512 seek=24576 conv=notrunc status=none
dd if="$TOC1_FEX" of="$OUT_IMG" bs=512 seek=32800 conv=notrunc status=none

python3 - "$OUT_IMG" "$UBOOT_BIN" << TOC1_PY
import sys, struct

img_path, uboot_path = sys.argv[1], sys.argv[2]
uboot_bin = open(uboot_path, "rb").read()
assert uboot_bin[4:9] == b"uboot", f"Unexpected u-boot.bin header: {uboot_bin[:16]!r}"

with open(img_path, "r+b") as f:
    head = f.read(32 * 1024 * 1024)
    assert head[0x2004:0x200c] == b"eGON.BT0"
    injected = 0
    for off in (0xc00000, 0x1004000):
        if head[off:off+16] != b"sunxi-package\x00\x00\x00":
            continue
        valid_len = struct.unpack_from("<I", head, off + 0x24)[0]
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
        print(f"[*] Injected {uboot_path} into TOC1 @ 0x{off:x}, csum=0x{csum:08x}")
    assert injected > 0
TOC1_PY

LOOP=""
MNT="/mnt/ci_arch_${BOARD_DIR}"
cleanup() {
  set +e
  if [ -n "$MNT" ] && mountpoint -q "$MNT"; then
    sudo umount "$MNT"
  fi
  if [ -n "$LOOP" ]; then
    sudo losetup -d "$LOOP" 2>/dev/null || true
  fi
  rm -rf "$TMP_DEBS"
}
trap cleanup EXIT

LOOP=$(sudo losetup -fP --show "$OUT_IMG")
sudo partprobe "$LOOP" 2>/dev/null || true
sleep 1
sudo mkfs.ext4 -F -L "ALARM_ROOT" -b 4096 -O ^metadata_csum_seed "${LOOP}p1"

sudo mkdir -p "$MNT"
sudo mount "${LOOP}p1" "$MNT"

echo "[*] Extracting Arch Linux ARM rootfs..."
sudo bsdtar -xpf "$ARCH_TAR" -C "$MNT"

# Replace generic Arch kernel/boot files with A733 Linux 6.18 kernel + modules
sudo rm -rf "$MNT/boot/"*
sudo cp -a "$TMP_DEBS/kimg/boot/"* "$MNT/boot/"
sudo mkdir -p "$MNT/lib/modules"
sudo cp -a "$TMP_DEBS/kimg/lib/modules/"* "$MNT/lib/modules/"
sudo depmod -b "$MNT" "$KVER_FULL"

# Install board DTB with 25 MHz MMC clamp
DTB=$(find "boards/${BOARD_DIR}" -name "${DTB_NAME}" | head -n 1)
[ -n "$DTB" ] || DTB=$(find "boards/${BOARD_DIR}" -name "*.dtb" | head -n 1)
test -n "$DTB"
TMP_DTB="/tmp/clamped_arch_${BOARD_DIR}.dtb"
cp -f "$DTB" "$TMP_DTB"
fdtput -t u "$TMP_DTB" /soc@3000000/mmc@4020000 max-frequency 25000000 || true
for prop in sd-uhs-sdr50 sd-uhs-ddr50 sd-uhs-sdr104 vqmmc-supply; do
  fdtput -d "$TMP_DTB" /soc@3000000/mmc@4020000 "$prop" 2>/dev/null || true
done
sudo cp -f "$TMP_DTB" "$MNT/boot/board.dtb"
sudo mkdir -p "$MNT/boot/dtb/allwinner"
sudo cp -f "$TMP_DTB" "$MNT/boot/dtb/allwinner/${DTB_NAME}"
rm -f "$TMP_DTB"

[ -f "boards/${BOARD_DIR}/boot.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/boot.bmp" "$MNT/boot/boot.bmp"
[ -f "boards/${BOARD_DIR}/logo.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/logo.bmp" "$MNT/boot/logo.bmp"

ROOT_UUID=$(sudo blkid -s UUID -o value "${LOOP}p1" 2>/dev/null || true)
ROOT_DEV="/dev/mmcblk0p1"
[ -n "$ROOT_UUID" ] && ROOT_DEV="UUID=${ROOT_UUID}"
VMLINUX_BASE=$(basename "$VMLINUX_SRC")

sudo mkdir -p "$MNT/boot/extlinux"
sudo tee "$MNT/boot/extlinux/extlinux.conf" >/dev/null << EXT_EOF
menu title ${BOARD_NAME} (Arch Linux ARM)
timeout 3
default ${BOARD_HOST}-arch

label ${BOARD_HOST}-arch
      menu label Arch Linux ARM - Linux ${KVER_FULL} (${BOARD_NAME})
      linux /boot/${VMLINUX_BASE}
      fdt /boot/board.dtb
      append root=${ROOT_DEV} rootwait earlycon=uart8250,mmio32,0x02500000 console=ttyS0,115200 console=tty2 loglevel=0 quiet vt.global_cursor_default=0 cma=256M cpuidle.off=1 nohz=off regulator_ignore_unused clk_ignore_unused
EXT_EOF

# System identity, networking, fstab & firstboot
echo "$BOARD_HOST" | sudo tee "$MNT/etc/hostname" >/dev/null
sudo tee "$MNT/etc/hosts" >/dev/null << HOSTS_EOF
127.0.0.1   localhost
127.0.1.1   ${BOARD_HOST}
::1         localhost ip6-localhost ip6-loopback
HOSTS_EOF

sudo tee "$MNT/etc/fstab" >/dev/null << FSTAB_EOF
${ROOT_DEV} / ext4 defaults,noatime,nodiscard 0 1
FSTAB_EOF

sudo tee "$MNT/etc/motd" >/dev/null << MOTD_EOF

     /\         Arch Linux ARM — ${BOARD_NAME} (Allwinner A733)
    /  \        Kernel: Linux ${KVER_FULL} (ARM64)
   /\   \       Default user: alarm / alarm | root / root
  /      \      Package Manager: pacman -Syu
 /   ,,   \     Hardware drivers: https://drivers.raccoon.ing
/   |  |  -\
/_-    -_\

MOTD_EOF

printf "A733-AllWinner - %s (Arch Linux ARM / Linux %s) \\n \\l\n\n" "$BOARD_NAME" "$KVER_FULL" | sudo tee "$MNT/etc/issue" >/dev/null

sudo tee "$MNT/usr/local/bin/arch-firstboot.sh" >/dev/null << FB_EOF
#!/bin/bash
set -u
if [ ! -f /var/lib/.arch_firstboot_done ]; then
  if command -v growpart >/dev/null 2>&1; then
    growpart /dev/mmcblk0 1 2>/dev/null || true
    resize2fs /dev/mmcblk0p1 2>/dev/null || true
  fi
  pacman-key --init 2>/dev/null || true
  pacman-key --populate archlinuxarm 2>/dev/null || true
  ssh-keygen -A 2>/dev/null || true
  touch /var/lib/.arch_firstboot_done
fi
FB_EOF
sudo chmod 0755 "$MNT/usr/local/bin/arch-firstboot.sh"

sudo tee "$MNT/etc/systemd/system/arch-firstboot.service" >/dev/null << FBSVC_EOF
[Unit]
Description=Arch Linux ARM First-Boot Initialization
After=local-fs.target
Before=network.target sshd.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/arch-firstboot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
FBSVC_EOF

sudo mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants" "$MNT/etc/systemd/network"
sudo ln -sf /etc/systemd/system/arch-firstboot.service "$MNT/etc/systemd/system/multi-user.target.wants/arch-firstboot.service"
sudo ln -sf /usr/lib/systemd/system/systemd-networkd.service "$MNT/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
sudo ln -sf /usr/lib/systemd/system/systemd-resolved.service "$MNT/etc/systemd/system/multi-user.target.wants/systemd-resolved.service"
sudo ln -sf /usr/lib/systemd/system/sshd.service "$MNT/etc/systemd/system/multi-user.target.wants/sshd.service"
sudo tee "$MNT/etc/systemd/network/20-wired.network" >/dev/null << NET_EOF
[Match]
Name=eth0 end0 en*

[Network]
DHCP=yes
NET_EOF

# Framebuffer bootsplash spinner & tty1 autologin (alarm)
sudo cp -f scripts/plymouth-bootsplash-spinner "$MNT/usr/local/bin/plymouth-bootsplash-spinner"
sudo chmod 0755 "$MNT/usr/local/bin/plymouth-bootsplash-spinner"
sudo tee "$MNT/etc/systemd/system/plymouth-bootsplash.service" >/dev/null << SVC_EOF
[Unit]
Description=${BOARD_NAME} Framebuffer Boot Splash Spinner
DefaultDependencies=no
After=systemd-udevd.service
Before=getty.target systemd-user-sessions.service getty@tty1.service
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
sudo mkdir -p "$MNT/etc/systemd/system/sysinit.target.wants" "$MNT/etc/systemd/system/getty@tty1.service.d"
sudo ln -sf /etc/systemd/system/plymouth-bootsplash.service "$MNT/etc/systemd/system/sysinit.target.wants/plymouth-bootsplash.service"
sudo tee "$MNT/etc/systemd/system/plymouth-quit.service" >/dev/null << PQ_EOF
[Unit]
Description=Terminate Framebuffer Boot Splash
After=rc-local.service systemd-user-sessions.service

[Service]
Type=oneshot
ExecStart=-/bin/touch /run/bootsplash-stop
ExecStart=-/bin/systemctl --no-block stop plymouth-bootsplash.service
RemainAfterExit=yes
PQ_EOF
sudo tee "$MNT/etc/systemd/system/getty@tty1.service.d/override.conf" >/dev/null << TTY_EOF
[Unit]
Description=${BOARD_NAME} Interactive Console
After=systemd-user-sessions.service plymouth-bootsplash.service

[Service]
ExecStart=
ExecStartPre=-/bin/touch /run/bootsplash-stop
ExecStartPre=-/bin/systemctl --no-block stop plymouth-bootsplash.service
ExecStart=-/sbin/agetty --noclear --autologin alarm %I \$TERM
Type=idle
Restart=always
RestartSec=1
TTY_EOF

# PowerVR GPU firmware (BXM-4-64)
if [ -d "firmware/powervr" ]; then
  sudo mkdir -p "$MNT/lib/firmware/powervr"
  sudo cp -rf firmware/powervr/* "$MNT/lib/firmware/powervr/"
fi

# Full journal + systemd output on UART (ttyS0)
sudo rm -rf "$MNT/etc/systemd/system/serial-getty@ttyS0.service.d" "$MNT/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service" 2>/dev/null || true
sudo ln -sf /dev/null "$MNT/etc/systemd/system/serial-getty@ttyS0.service"
sudo mkdir -p "$MNT/etc/systemd/journald.conf.d"
sudo tee "$MNT/etc/systemd/journald.conf.d/uart.conf" >/dev/null << JOURNAL_EOF
[Journal]
ForwardToConsole=yes
TTYPath=/dev/ttyS0
MaxLevelConsole=info
JOURNAL_EOF
sudo tee "$MNT/etc/systemd/system/journal-to-uart.service" >/dev/null << JUART_EOF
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
sudo mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants"
sudo ln -sf /etc/systemd/system/journal-to-uart.service "$MNT/etc/systemd/system/multi-user.target.wants/journal-to-uart.service"

# 5e. Build & install AIC8800D80 (SDIO for orangepi-4-pro/bananapi-m8, USB for others)
KMOD_DIR=$(find "$MNT/lib/modules" -maxdepth 1 -mindepth 1 -type d | head -n 1)
KVER_DIR=$(basename "${KMOD_DIR:-}")
KDIR_SYM=$(find orangepi-build/kernel -maxdepth 2 -name Module.symvers 2>/dev/null | head -n 1 || true)
if [ -n "$KVER_DIR" ] && [ -n "$KDIR_SYM" ] && { [ "${BOARD_DIR}" = "orangepi-4-pro" ] || [ "${BOARD_DIR}" = "bananapi-m8" ]; } && [ -d "drivers/extra/aic8800/driver/sdio" ]; then
  KDIR_SRC=$(dirname "$KDIR_SYM")
  AIC_TMP="/tmp/aic8800_sdio_build_${BOARD_DIR}"
  rm -rf "$AIC_TMP"
  cp -rf drivers/extra/aic8800/driver/sdio "$AIC_TMP"
  make -C "$KDIR_SRC" M="$AIC_TMP" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- BSP_TOP=bsp/ \
    CONFIG_AIC_WLAN_SUPPORT=m CONFIG_AIC8800_BTLPM_SUPPORT=m \
    CONFIG_AIC8800_WLAN_SUPPORT=m CONFIG_PLATFORM_UBUNTU=y \
    modules -j"$(nproc)"
  sudo mkdir -p "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800"
  sudo install -p -m 644 "$AIC_TMP/aic8800_bsp/aic8800_bsp.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800/"
  sudo install -p -m 644 "$AIC_TMP/aic8800_fdrv/aic8800_fdrv.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800/"
  sudo install -p -m 644 "$AIC_TMP/aic8800_btlpm/aic8800_btlpm.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800/"
  sudo depmod -b "$MNT" "$KVER_DIR"
  rm -rf "$AIC_TMP"
elif [ -n "$KVER_DIR" ] && [ -n "$KDIR_SYM" ] && [ -d "drivers/extra/aic8800/driver/usb" ]; then
  KDIR_SRC=$(dirname "$KDIR_SYM")
  AIC_TMP="/tmp/aic8800_usb_build_${BOARD_DIR}"
  rm -rf "$AIC_TMP"
  cp -rf drivers/extra/aic8800/driver/usb "$AIC_TMP"
  if [ -f "drivers/extra/aic8800/patches/0001-aic_btusb-free-dropped-skbs-and-stop-the-reader-spinning.patch" ]; then
    PATCH_ABS="$(pwd)/drivers/extra/aic8800/patches/0001-aic_btusb-free-dropped-skbs-and-stop-the-reader-spinning.patch"
    (cd "$AIC_TMP" && patch --batch -p5 < "$PATCH_ABS" 2>/dev/null || true)
  fi
  make -C "$KDIR_SRC" M="$AIC_TMP" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    CONFIG_AIC_LOADFW_SUPPORT=m CONFIG_AIC8800_WLAN_SUPPORT=m \
    CONFIG_AIC_BTUSB_SUPPORT=m CONFIG_PLATFORM_UBUNTU=y \
    modules -j"$(nproc)"
  sudo mkdir -p "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800"
  sudo install -p -m 644 "$AIC_TMP/aic_load_fw/aic_load_fw.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800/"
  sudo install -p -m 644 "$AIC_TMP/aic8800_fdrv/aic8800_fdrv.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800/"
  sudo install -p -m 644 "$AIC_TMP/aic_btusb/aic_btusb.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/net/wireless/aic8800/"
  sudo depmod -b "$MNT" "$KVER_DIR"
  rm -rf "$AIC_TMP"
fi

# 5f. Build & install sunxi_reboot_fix.ko (A733 hardware watchdog restart handler)
if [ -n "${KVER_DIR:-}" ] && [ -n "${KDIR_SYM:-}" ] && [ -d "drivers/extra/reboot-fix" ]; then
  KDIR_SRC=$(dirname "$KDIR_SYM")
  RF_TMP="/tmp/sunxi_reboot_fix_build_${BOARD_DIR}"
  rm -rf "$RF_TMP"
  cp -rf drivers/extra/reboot-fix "$RF_TMP"
  make -C "$KDIR_SRC" M="$RF_TMP" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- modules -j"$(nproc)"
  sudo mkdir -p "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/watchdog"
  sudo install -p -m 644 "$RF_TMP/sunxi_reboot_fix.ko" "$MNT/lib/modules/${KVER_DIR}/kernel/drivers/watchdog/sunxi_reboot_fix.ko"
  sudo depmod -b "$MNT" "$KVER_DIR"
  sudo mkdir -p "$MNT/etc/modules-load.d"
  echo "sunxi_reboot_fix" | sudo tee "$MNT/etc/modules-load.d/sunxi_reboot_fix.conf" >/dev/null
  if [ -f "$MNT/etc/modules" ] && ! grep -qx "sunxi_reboot_fix" "$MNT/etc/modules"; then
    echo "sunxi_reboot_fix" | sudo tee -a "$MNT/etc/modules" >/dev/null
  fi
  rm -rf "$RF_TMP"
fi

# Install a733-config (GPU driver switcher & extlinux.conf loglevel tool)
if [ -f "overlay/usr/local/bin/a733-config" ]; then
  sudo mkdir -p "$MNT/usr/local/bin"
  sudo cp -f "overlay/usr/local/bin/a733-config" "$MNT/usr/local/bin/a733-config"
  sudo chmod 0755 "$MNT/usr/local/bin/a733-config"
fi

# Xorg sunxi-drm modesetting config
if [ -f "overlay/etc/X11/xorg.conf.d/20-modesetting.conf" ]; then
  sudo mkdir -p "$MNT/etc/X11/xorg.conf.d"
  sudo cp -f "overlay/etc/X11/xorg.conf.d/20-modesetting.conf" "$MNT/etc/X11/xorg.conf.d/20-modesetting.conf"
fi

# AIC8800 Wi-Fi 6 + MMC discard protection
if [ -f "boards/${BOARD_DIR}/scripts/aic8800-start.sh" ]; then
  sudo cp -f "boards/${BOARD_DIR}/scripts/aic8800-start.sh" "$MNT/usr/local/bin/aic8800-start.sh"
  sudo chmod 0755 "$MNT/usr/local/bin/aic8800-start.sh"
fi
if [ -f "boards/${BOARD_DIR}/scripts/aic8800.service" ]; then
  sudo cp -f "boards/${BOARD_DIR}/scripts/aic8800.service" "$MNT/etc/systemd/system/aic8800.service"
  sudo ln -sf /etc/systemd/system/aic8800.service "$MNT/etc/systemd/system/multi-user.target.wants/aic8800.service"
fi
FW_SRC="boards/${BOARD_DIR}/firmware/aic8800D80"
[ -d "$FW_SRC" ] || FW_SRC="boards/radxa-a7a/firmware/aic8800D80"
if [ -d "$FW_SRC" ]; then
  sudo mkdir -p "$MNT/lib/firmware/aic8800D80"
  sudo cp -rf "$FW_SRC/"* "$MNT/lib/firmware/aic8800D80/"
  sudo ln -sf aic8800D80 "$MNT/lib/firmware/aic8800d80" 2>/dev/null || true
fi
sudo mkdir -p "$MNT/etc/udev/rules.d"
sudo tee "$MNT/etc/udev/rules.d/60-mmc-disable-discard.rules" >/dev/null << UDEV_EOF
ACTION=="add|change", KERNEL=="mmcblk[0-9]", SUBSYSTEM=="block", ATTR{queue/discard_max_bytes}="0"
UDEV_EOF

# Export kernel modules tarball & debs
MOD_TAR="${IMG_PREFIX}_archlinux_latest_linux${KVER_RAW}-modules.tar.xz"
sudo tar -C "$MNT/lib/modules" -cJf "$MOD_TAR" .
sudo chown "$(id -u):$(id -g)" "$MOD_TAR"
sha256sum "$MOD_TAR" > "${MOD_TAR}.sha256"
cp -f "$KIMG_DEB" .
[ -f "$KHDR_DEB" ] && cp -f "$KHDR_DEB" .

sync
sudo umount "$MNT"
sudo losetup -d "$LOOP"
LOOP=""

sudo xz -T0 -6 "$OUT_IMG"
sudo chown "$(id -u):$(id -g)" "${OUT_IMG}.xz"
sha256sum "${OUT_IMG}.xz" > "${OUT_IMG}.xz.sha256"
ls -lh "${OUT_IMG}.xz" "$MOD_TAR"
