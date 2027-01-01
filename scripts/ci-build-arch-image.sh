#!/bin/bash
set -euo pipefail

: "${BOARD_DIR:?}" "${BOARD_NAME:?}" "${BOARD_HOST:?}" "${DTB_NAME:?}" "${IMG_PREFIX:?}"
FLAVOUR="${FLAVOUR:-minimal}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/ci-common.sh"
WORK_TMP=$(ci_work_tmp_dir)

UBOOT_DEB=$(find orangepi-build/output/debs -name "linux-u-boot-next-*.deb" | head -n 1 || true)
KIMG_DEB=$(find orangepi-build/output/debs -name "linux-image-next-*.deb" ! -name "*-dbg_*" | head -n 1)
KHDR_DEB=$(find orangepi-build/output/debs -name "linux-headers-next-*.deb" | head -n 1 || true)
UBOOT_BIN="u-boot-mainline-framebuffer/u-boot.bin"

test -f "$KIMG_DEB"
test -f "$UBOOT_BIN"

TMP_DEBS="${WORK_TMP}/arch_debs_${BOARD_DIR}"
rm -rf "$TMP_DEBS"
mkdir -p "$TMP_DEBS/uboot" "$TMP_DEBS/kimg"
[ -n "$UBOOT_DEB" ] && [ -f "$UBOOT_DEB" ] && dpkg-deb -x "$UBOOT_DEB" "$TMP_DEBS/uboot"
dpkg-deb -x "$KIMG_DEB" "$TMP_DEBS/kimg"

BOOT0_FEX=$(find "$TMP_DEBS/uboot" -name "boot0_sdcard.fex" 2>/dev/null | head -n 1 || true)
TOC1_FEX=$(find "$TMP_DEBS/uboot" -name "boot_package.fex" 2>/dev/null | head -n 1 || true)
if [ ! -f "boards/${BOARD_DIR}/bootloader/boot0_sdcard.fex" ] && [ ! -f "${BOOT0_FEX:-}" ]; then
  echo "ERROR: Missing boot0_sdcard.fex for ${BOARD_DIR}" >&2
  exit 1
fi
if [ ! -f "boards/${BOARD_DIR}/bootloader/boot_package.fex" ] && [ ! -f "${TOC1_FEX:-}" ]; then
  echo "ERROR: Missing boot_package.fex for ${BOARD_DIR}" >&2
  exit 1
fi

VMLINUX_SRC=$(find "$TMP_DEBS/kimg/boot" -maxdepth 1 -type f -name "vmlinux-*" | head -n 1)
test -f "$VMLINUX_SRC"
KVER_FULL=$(basename "$VMLINUX_SRC" | sed "s/^vmlinux-//")
KVER_RAW=$(echo "$KVER_FULL" | grep -oP "^6\.[0-9]+(\.[0-9]+)?" || echo "6.18")

ARCH_TAR="${WORK_TMP}/ArchLinuxARM-aarch64-latest.tar.gz"
if [ ! -f "$ARCH_TAR" ]; then
  echo "[*] Downloading ArchLinuxARM-aarch64-latest.tar.gz..."
  curl -fL --retry 3 -o "$ARCH_TAR" "http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz"
fi

if [ "$FLAVOUR" = "minimal" ]; then
  OUT_IMG="${IMG_PREFIX}_archlinux_latest_linux${KVER_RAW}.img"
else
  OUT_IMG="${IMG_PREFIX}_archlinux_${FLAVOUR}_linux${KVER_RAW}.img"
fi
IMG_SIZE_MB="4800M"
[ "$FLAVOUR" = "desktop-xfce" ] && IMG_SIZE_MB="7200M"
rm -f "$OUT_IMG"
truncate -s "$IMG_SIZE_MB" "$OUT_IMG"
parted -s "$OUT_IMG" mklabel msdos
parted -s "$OUT_IMG" mkpart primary ext4 65536s 100%
parted -s "$OUT_IMG" set 1 boot on

# Flash board-specific boot0 + TOC1 and inject mainline framebuffer u-boot.bin
ci_flash_board_bootloader "$OUT_IMG" "$BOARD_DIR" "$UBOOT_BIN" "${BOOT0_FEX:-}" "${TOC1_FEX:-}"

LOOP=""
MNT="/mnt/ci_arch_${BOARD_DIR}"
cleanup() {
  set +e
  for sub in sys proc dev; do
    if [ -n "$MNT" ] && mountpoint -q "$MNT/$sub" 2>/dev/null; then
      sudo umount -lf "$MNT/$sub" 2>/dev/null || true
    fi
  done
  if [ -n "$MNT" ] && mountpoint -q "$MNT" 2>/dev/null; then
    sudo umount -lf "$MNT" 2>/dev/null || true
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

# Install board DTB (preserves 50 MHz on radxa-a7s, clamps others to 25 MHz)
ci_install_board_dtb "$MNT" "$BOARD_DIR" "$DTB_NAME"

[ -f "boards/${BOARD_DIR}/boot.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/boot.bmp" "$MNT/boot/boot.bmp"
[ -f "boards/${BOARD_DIR}/logo.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/logo.bmp" "$MNT/boot/logo.bmp"

ROOT_UUID=$(sudo blkid -s UUID -o value "${LOOP}p1" 2>/dev/null || true)
ROOT_PARTUUID=$(sudo blkid -s PARTUUID -o value "${LOOP}p1" 2>/dev/null || true)
ROOT_DEV="/dev/mmcblk0p1"
[ -n "$ROOT_UUID" ] && ROOT_DEV="UUID=${ROOT_UUID}"
# Arch boots directly without an initrd; the kernel natively parses PARTUUID= or /dev/mmcblk0p1, NOT UUID=
KERNEL_ROOT="/dev/mmcblk0p1"
[ -n "$ROOT_PARTUUID" ] && KERNEL_ROOT="PARTUUID=${ROOT_PARTUUID}"
VMLINUX_BASE=$(basename "$VMLINUX_SRC")

if [ "${BOARD_DIR}" = "radxa-a7s" ]; then
  EXT_APPEND="root=${KERNEL_ROOT} rootwait earlycon=uart8250,mmio32,0x02500000 console=tty1 console=ttyS0,115200 loglevel=4 log_buf_len=4M cma=256M swiotlb=65536 cpuidle.off=1 nohz=off net.ifnames=0 regulator_ignore_unused clk_ignore_unused systemd.journald.forward_to_console=1 systemd.show_status=1 deferred_probe_timeout=5"
else
  EXT_APPEND="root=${KERNEL_ROOT} rootwait earlycon=uart8250,mmio32,0x02500000 console=ttyS0,115200 console=tty2 loglevel=0 quiet vt.global_cursor_default=0 cma=256M cpuidle.off=1 nohz=off net.ifnames=0 regulator_ignore_unused clk_ignore_unused"
fi

sudo mkdir -p "$MNT/boot/extlinux"
sudo tee "$MNT/boot/extlinux/extlinux.conf" >/dev/null << EXT_EOF
menu title ${BOARD_NAME} (Arch Linux ARM)
timeout 3
default ${BOARD_HOST}-arch

label ${BOARD_HOST}-arch
      menu label Arch Linux ARM - Linux ${KVER_FULL} (${BOARD_NAME})
      linux /boot/${VMLINUX_BASE}
      fdt /boot/board.dtb
      append ${EXT_APPEND}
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

# Comment out DownloadUser = alpm so pacman works without Landlock/alpm sandbox issues
[ -f "$MNT/etc/pacman.conf" ] && sudo sed -i 's/^DownloadUser.*/#DownloadUser = alpm/' "$MNT/etc/pacman.conf"

sudo tee "$MNT/etc/motd" >/dev/null << MOTD_EOF

     /\\         Arch Linux ARM — ${BOARD_NAME} (Allwinner A733)
    /  \\        Kernel: Linux ${KVER_FULL} (ARM64)
   /\\   \\       Default user: alarm / alarm | root / root
  /      \\      Package Manager: pacman -Syu
 /   ,,   \\     Hardware drivers: https://drivers.raccoon.ing
/   |  |  -\\
/_-    -_\\

MOTD_EOF

printf "A733-AllWinner - %s (Arch Linux ARM / Linux %s) \\n \\l\n\n" "$BOARD_NAME" "$KVER_FULL" | sudo tee "$MNT/etc/issue" >/dev/null

sudo mkdir -p "$MNT/usr/local/bin" "$MNT/etc/systemd/system/multi-user.target.wants" "$MNT/etc/systemd/network"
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

# Install flavour packages (minimal / server / desktop-xfce) via chroot
echo "[*] Provisioning Arch Linux ARM (${FLAVOUR}) packages..."
sudo cp -f /usr/bin/qemu-aarch64-static "$MNT/usr/bin/" 2>/dev/null || true
sudo mount --bind /dev "$MNT/dev"
sudo mount -t proc proc "$MNT/proc"
sudo mount -t sysfs sys "$MNT/sys"
had_resolv_symlink=0
resolv_target=""
if [ -L "$MNT/etc/resolv.conf" ]; then
  had_resolv_symlink=1
  resolv_target=$(readlink "$MNT/etc/resolv.conf")
  sudo rm -f "$MNT/etc/resolv.conf"
elif [ -f "$MNT/etc/resolv.conf" ]; then
  sudo cp -a "$MNT/etc/resolv.conf" "$MNT/etc/resolv.conf.ci_tmp"
fi
echo "nameserver 1.1.1.1" | sudo tee "$MNT/etc/resolv.conf" >/dev/null

ARCH_PKGS="wpa_supplicant iw sudo"
if [ "$FLAVOUR" = "server" ] || [ "$FLAVOUR" = "desktop-xfce" ]; then
  ARCH_PKGS="${ARCH_PKGS} networkmanager htop curl wget git tmux vim usbutils pciutils ethtool iperf3"
fi
if [ "$FLAVOUR" = "desktop-xfce" ]; then
  ARCH_PKGS="${ARCH_PKGS} xorg-server xorg-xinit xf86-video-fbdev xfce4 xfce4-goodies lightdm lightdm-gtk-greeter network-manager-applet gvfs pulseaudio pavucontrol mesa ttf-dejavu"
fi

sudo chroot "$MNT" /bin/bash -c "
  set -e
  pacman-key --init
  pacman-key --populate archlinuxarm
  pacman -Syu --noconfirm --needed ${ARCH_PKGS}
  if [ \"${FLAVOUR}\" = \"server\" ] || [ \"${FLAVOUR}\" = \"desktop-xfce\" ]; then
    systemctl enable NetworkManager.service || true
  fi
  if [ \"${FLAVOUR}\" = \"desktop-xfce\" ]; then
    systemctl enable lightdm.service || true
  fi
  pacman -Scc --noconfirm || true
"

sudo rm -f "$MNT/etc/resolv.conf"
if [ "$had_resolv_symlink" -eq 1 ] && [ -n "$resolv_target" ]; then
  sudo ln -sf "$resolv_target" "$MNT/etc/resolv.conf"
elif [ -f "$MNT/etc/resolv.conf.ci_tmp" ]; then
  sudo mv -f "$MNT/etc/resolv.conf.ci_tmp" "$MNT/etc/resolv.conf"
fi
# Terminate any lingering chroot processes (e.g. gpg-agent/dirmngr from pacman-key)
for pid_root in /proc/[0-9]*/root; do
  target=$(sudo readlink -f "$pid_root" 2>/dev/null || true)
  if [ "$target" = "$MNT" ]; then
    pid=${pid_root#/proc/}
    pid=${pid%/root}
    sudo kill -9 "$pid" 2>/dev/null || true
  fi
done
sleep 1
sudo umount -R "$MNT/sys" "$MNT/proc" "$MNT/dev" 2>/dev/null || sudo umount -lf "$MNT/sys" "$MNT/proc" "$MNT/dev" || true

# Hardening, UART console & per-board bootsplash
ci_install_common_hardening "$MNT"
if [ "$FLAVOUR" = "desktop-xfce" ]; then
  ci_install_plymouth_xfce_wallpaper "$MNT" "$BOARD_DIR" "alarm"
fi
ci_configure_uart_and_splash "$MNT" "$BOARD_DIR" "$BOARD_NAME" "alarm"

# PowerVR GPU firmware (BXM-4-64)
if [ -d "firmware/powervr" ]; then
  sudo mkdir -p "$MNT/lib/firmware/powervr"
  sudo cp -rf firmware/powervr/* "$MNT/lib/firmware/powervr/"
fi

# Out-of-tree kernel modules (aic8800, hardened dwmac-sun60iw2, maxio, sunxi_reboot_fix, axp8191_shutdown_fix)
ci_build_and_install_modules "$MNT" "$BOARD_DIR"

# Install a733-config & Xorg modesetting
if [ -f "overlay/usr/local/bin/a733-config" ]; then
  sudo mkdir -p "$MNT/usr/local/bin"
  sudo cp -f "overlay/usr/local/bin/a733-config" "$MNT/usr/local/bin/a733-config"
  sudo chmod 0755 "$MNT/usr/local/bin/a733-config"
fi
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
sudo ln -sf /dev/null "$MNT/etc/systemd/system/fstrim.timer" 2>/dev/null || true
sudo ln -sf /dev/null "$MNT/etc/systemd/system/fstrim.service" 2>/dev/null || true

# Export kernel modules tarball & debs
if [ "$FLAVOUR" = "minimal" ]; then
  MOD_TAR="${IMG_PREFIX}_archlinux_latest_linux${KVER_RAW}-modules.tar.xz"
else
  MOD_TAR="${IMG_PREFIX}_archlinux_${FLAVOUR}_linux${KVER_RAW}-modules.tar.xz"
fi
sudo tar -C "$MNT/lib/modules" -cJf "$MOD_TAR" .
sudo chown "$(id -u):$(id -g)" "$MOD_TAR"
sha256sum "$MOD_TAR" > "${MOD_TAR}.sha256"
ci_copy_versioned_kernel_debs "${KVER_RAW:-$KVER}"

sync
sudo umount "$MNT"
sudo losetup -d "$LOOP"
LOOP=""

sudo xz -T0 -6 "$OUT_IMG"
sudo chown "$(id -u):$(id -g)" "${OUT_IMG}.xz"
sha256sum "${OUT_IMG}.xz" > "${OUT_IMG}.xz.sha256"
ls -lh "${OUT_IMG}.xz" "$MOD_TAR"
