#!/bin/bash
set -euo pipefail

# Required environment variables from GitHub Actions workflow:
#   BOARD_DIR, BOARD_NAME, BOARD_HOST, BOARD_USER, DTB_NAME, IMG_PREFIX,
#   ENV_FILE, RELEASE_FILE, MOTD_FILE, RELEASE, FLAVOUR
: "${BOARD_DIR:?}" "${BOARD_NAME:?}" "${BOARD_HOST:?}" "${BOARD_USER:?}"
: "${DTB_NAME:?}" "${IMG_PREFIX:?}" "${ENV_FILE:?}" "${RELEASE_FILE:?}" "${MOTD_FILE:?}"
: "${RELEASE:?}" "${FLAVOUR:?}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/ci-common.sh"

RAW_IMG=$(find orangepi-build/output/ -type f -name "*.img" | head -n 1)
test -n "$RAW_IMG"
KVER_RAW=$(basename "$RAW_IMG" | grep -oP "linux\K[67]\.[0-9]+(\.[0-9]+)?" || echo "7.4")
OUT_IMG="${IMG_PREFIX}_${RELEASE}_${FLAVOUR}_linux${KVER_RAW}.img"
sudo mv "$RAW_IMG" "$OUT_IMG"

UBOOT_BIN="u-boot-mainline-framebuffer/u-boot.bin"
test -f "$UBOOT_BIN"

# Flash board-specific boot0 + TOC1 (if provided in boards/<board>/bootloader/) and inject
# our freshly compiled mainline framebuffer u-boot.bin into all sunxi-package TOC1 slots.
ci_flash_board_bootloader "$OUT_IMG" "$BOARD_DIR" "$UBOOT_BIN"

LOOP=""
MNT="/mnt/ci_${BOARD_DIR}"
QEMU_TMP=""
cleanup() {
  set +e
  for sub in dev sys proc; do
    if [ -n "$MNT" ] && mountpoint -q "$MNT/$sub" 2>/dev/null; then
      sudo umount -lf "$MNT/$sub" 2>/dev/null || true
    fi
  done
  if [ -n "$QEMU_TMP" ] && [ -e "$QEMU_TMP" ]; then
    sudo rm -f "$QEMU_TMP" 2>/dev/null || true
  fi
  if [ -n "$MNT" ] && mountpoint -q "$MNT" 2>/dev/null; then
    sudo umount "$MNT"
  fi
  if [ -n "$LOOP" ]; then
    sudo losetup -d "$LOOP" 2>/dev/null || true
  fi
}
trap cleanup EXIT

LOOP=$(sudo losetup -fP --show "$OUT_IMG")
sudo partprobe "$LOOP" 2>/dev/null || true
sleep 1

sudo mkdir -p "$MNT"
sudo mount "${LOOP}p1" "$MNT"

# 1. Install board DTB
ci_install_board_dtb "$MNT" "$BOARD_DIR" "$DTB_NAME"

# 2. Boot bitmaps & board-specific boot environment / boot.scr
[ -f "boards/${BOARD_DIR}/boot.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/boot.bmp" "$MNT/boot/boot.bmp"
[ -f "boards/${BOARD_DIR}/logo.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/logo.bmp" "$MNT/boot/logo.bmp"

if [ -f "$MNT/boot/orangepiEnv.txt" ] && [ "${ENV_FILE}" != "orangepiEnv.txt" ]; then
  sudo cp -f "$MNT/boot/orangepiEnv.txt" "$MNT/boot/${ENV_FILE}"
  sudo rm -f "$MNT/boot/orangepiEnv.txt"
fi

if [ "${BOARD_DIR}" = "radxa-a7s" ]; then
  # Match working local Radxa Cubie A7S release (full UART logging + tty1 + masked plymouth)
  EXTRA_KERNEL_ARGS="loglevel=4 log_buf_len=4M cma=256M swiotlb=65536 cpuidle.off=1 nohz=off net.ifnames=0 regulator_ignore_unused clk_ignore_unused systemd.journald.forward_to_console=1 systemd.show_status=1 deferred_probe_timeout=5"
  CONSOLE_CMDLINE="earlycon=uart8250,mmio32,0x02500000 console=tty1 console=ttyS0,115200"
  ENV_VERBOSITY="4"
  ENV_BOOTLOGO="false"
elif [ "${BOARD_DIR}" = "radxa-a7a" ]; then
  EXTRA_KERNEL_ARGS="loglevel=7 cma=256M net.ifnames=0 regulator_ignore_unused clk_ignore_unused cpuidle.off=1 nohz=off"
  CONSOLE_CMDLINE="earlycon=uart8250,mmio32,0x02500000 console=ttyS0,115200 console=tty2"
  ENV_VERBOSITY="0"
  ENV_BOOTLOGO="true"
elif [ "${BOARD_DIR}" = "bananapi-m8" ]; then
  EXTRA_KERNEL_ARGS="video=HDMI-A-1:1920x1080@60 loglevel=3 cma=768M net.ifnames=0 regulator_ignore_unused clk_ignore_unused cpuidle.off=1 nohz=off"
  CONSOLE_CMDLINE="earlycon=uart8250,mmio32,0x02500000 console=ttyS0,115200 console=tty2"
  ENV_VERBOSITY="0"
  ENV_BOOTLOGO="true"
else
  EXTRA_KERNEL_ARGS="loglevel=7 cma=256M net.ifnames=0 regulator_ignore_unused clk_ignore_unused cpuidle.off=1 nohz=off"
  CONSOLE_CMDLINE="earlycon=uart8250,mmio32,0x02500000 console=ttyS0,115200 console=tty2"
  ENV_VERBOSITY="0"
  ENV_BOOTLOGO="true"
fi

if [ -f "$MNT/boot/${ENV_FILE}" ]; then
  sudo sed -i \
    -e "s/^verbosity=.*/verbosity=${ENV_VERBOSITY}/" \
    -e "s/^bootlogo=.*/bootlogo=${ENV_BOOTLOGO}/" \
    -e "s/^console=.*/console=both/" \
    -e "s|^fdtfile=.*|fdtfile=allwinner/${DTB_NAME}|" \
    "$MNT/boot/${ENV_FILE}"
  grep -q "^fdtfile=" "$MNT/boot/${ENV_FILE}" || echo "fdtfile=allwinner/${DTB_NAME}" | sudo tee -a "$MNT/boot/${ENV_FILE}" >/dev/null
  sudo sed -i "s/^extraargs=.*/extraargs=${EXTRA_KERNEL_ARGS}/" "$MNT/boot/${ENV_FILE}"
  grep -q "^extraargs=" "$MNT/boot/${ENV_FILE}" || echo "extraargs=${EXTRA_KERNEL_ARGS}" | sudo tee -a "$MNT/boot/${ENV_FILE}" >/dev/null
fi

VMLINUX_PATH=$(find "$MNT/boot" -maxdepth 1 -type f \( -name "vmlinux-*" -o -name "Image" \) | head -n 1)
INITRD_PATH=$(find "$MNT/boot" -maxdepth 1 -type f -name "initrd.img-*" | head -n 1 || true)
ROOT_UUID=$(sudo blkid -s UUID -o value "${LOOP}p1" 2>/dev/null || true)
ROOT_DEV="/dev/mmcblk0p1"
[ -n "$ROOT_UUID" ] && ROOT_DEV="UUID=${ROOT_UUID}"

if [ -n "$VMLINUX_PATH" ]; then
  VMLINUX_BASE=$(basename "$VMLINUX_PATH")
  INITRD_LINE=""
  [ -n "$INITRD_PATH" ] && INITRD_LINE="      initrd /boot/$(basename "$INITRD_PATH")"
  sudo mkdir -p "$MNT/boot/extlinux"
  sudo rm -rf "$MNT/extlinux"
  sudo tee "$MNT/boot/extlinux/extlinux.conf" >/dev/null << EXT_EOF
menu title ${BOARD_NAME} Boot Options
timeout 3
default ${BOARD_HOST}-default

label ${BOARD_HOST}-default
      menu label Linux ${KVER_RAW} (${BOARD_NAME} - board.dtb)
      linux /boot/${VMLINUX_BASE}
${INITRD_LINE}
      fdt /boot/board.dtb
      append root=${ROOT_DEV} rootwait rootdelay=1 ${CONSOLE_CMDLINE} ${EXTRA_KERNEL_ARGS}
EXT_EOF
  sudo mkimage -A arm64 -O linux -T kernel -C none -a 0x41000000 -e 0x41000000 -n "Linux-${KVER_RAW}" -d "$VMLINUX_PATH" "$MNT/boot/uImage" >/dev/null
fi

if [ -f "$MNT/boot/boot.cmd" ]; then
  sudo sed -i \
    -e "s/orangepiEnv\.txt/${ENV_FILE}/g" \
    -e "s/sun60i-a733-orangepi-4-pro\.dtb/${DTB_NAME}/g" \
    "$MNT/boot/boot.cmd"
  if [ "${BOARD_DIR}" = "radxa-a7s" ]; then
    sudo sed -i \
      -e 's/console=tty2/console=tty1/g' \
      -e 's/setenv verbosity "0"/setenv verbosity "4"/g' \
      -e 's/setenv verbosity "7"/setenv verbosity "4"/g' \
      -e 's/setenv bootlogo "true"/setenv bootlogo "false"/g' \
      -e 's/splash plymouth\.ignore-serial-consoles //g' \
      "$MNT/boot/boot.cmd"
  else
    sudo sed -i \
      -e 's/console=tty1/console=tty2/g' \
      -e 's/setenv verbosity "7"/setenv verbosity "0"/g' \
      -e 's/setenv bootlogo "false"/setenv bootlogo "true"/g' \
      -e 's/splash=verbose/quiet vt.global_cursor_default=0/g' \
      "$MNT/boot/boot.cmd"
  fi
  sudo mkimage -C none -A arm64 -T script -d "$MNT/boot/boot.cmd" "$MNT/boot/boot.scr"
fi

# 3. Full branding cleanup, A733-AllWinner rebranding & board identity
sudo rm -f "$MNT/etc/orangepi"* "$MNT/etc/motd" "$MNT/etc/legal" \
  "$MNT/etc/profile.d/"*orangepi* \
  "$MNT/etc/update-motd.d/"*orangepi* "$MNT/etc/update-motd.d/"*radxa* "$MNT/etc/update-motd.d/"*bananapi* 2>/dev/null || true

for f in "$MNT/etc/cron.d/"*orangepi* "$MNT/etc/cron.daily/"*orangepi* "$MNT/etc/apt/apt.conf.d/"*orangepi*; do
  [ -e "$f" ] || continue
  new_f="$(dirname "$f")/$(basename "$f" | sed 's/orangepi/a733-allwinner/g')"
  sudo mv -f "$f" "$new_f"
  sudo sed -i 's/Orange Pi/A733-AllWinner/gi' "$new_f" 2>/dev/null || true
done

for legacy_svc in orangepi-resize-filesystem.service orangepi-firstrun.service orangepi-firstrun-config.service; do
  sudo rm -f "$MNT/etc/systemd/system/"*".wants/$legacy_svc" "$MNT/etc/systemd/system/$legacy_svc" "$MNT/lib/systemd/system/$legacy_svc" "$MNT/usr/lib/systemd/system/$legacy_svc" 2>/dev/null || true
done

for svc_base in hardware-optimize hardware-monitor zram-config ramlog; do
  old_svc="orangepi-${svc_base}.service"
  new_svc="a733-allwinner-${svc_base}.service"
  for sdir in "$MNT/etc/systemd/system" "$MNT/lib/systemd/system" "$MNT/usr/lib/systemd/system"; do
    if [ -f "$sdir/$old_svc" ] && [ ! -L "$sdir/$old_svc" ]; then
      sudo mv -f "$sdir/$old_svc" "$sdir/$new_svc"
      sudo sed -i -E 's/^Description=.*/Description=A733-AllWinner '"${svc_base}"'/' "$sdir/$new_svc" 2>/dev/null || true
    fi
  done
  for wants_link in "$MNT/etc/systemd/system/"*".wants/$old_svc"; do
    [ -L "$wants_link" ] || [ -e "$wants_link" ] || continue
    wants_dir="$(dirname "$wants_link")"
    target="$(readlink "$wants_link" 2>/dev/null || true)"
    sudo rm -f "$wants_link"
    if [ -n "$target" ]; then
      new_target="$(echo "$target" | sed "s/$old_svc/$new_svc/g")"
      sudo ln -sf "$new_target" "$wants_dir/$new_svc"
    fi
  done
done
if [ -f "$MNT/lib/systemd/system/a733-allwinner-ramlog.service" ] || [ -f "$MNT/etc/systemd/system/a733-allwinner-ramlog.service" ]; then
  sudo mkdir -p "$MNT/etc/systemd/system/a733-allwinner-ramlog.service.d"
  sudo tee "$MNT/etc/systemd/system/a733-allwinner-ramlog.service.d/override.conf" >/dev/null << RAMLOG_EOF
[Unit]
After=systemd-remount-fs.service local-fs.target
RAMLOG_EOF
fi
if [ -f "$MNT/usr/lib/orangepi/orangepi-ramlog" ]; then
  sudo sed -i "s/mount -t tmpfs -o \(.*\) orangepi-ramlog /mount -t tmpfs -o \1 a733-ramlog /g" "$MNT/usr/lib/orangepi/orangepi-ramlog"
fi
if [ -f "$MNT/usr/lib/orangepi/orangepi-hardware-optimization" ]; then
  sudo sed -i "s/orangepi-ramlog/a733-ramlog/g" "$MNT/usr/lib/orangepi/orangepi-hardware-optimization"
fi
if [ -f "$MNT/etc/default/orangepi-ramlog" ]; then
  sudo sed -i "s/^SIZE=.*/SIZE=128M/" "$MNT/etc/default/orangepi-ramlog"
  sudo ln -sf /etc/default/orangepi-ramlog "$MNT/etc/default/a733-ramlog"
fi
sudo rm -f "$MNT/etc/systemd/system/multi-user.target.wants/dnsmasq.service" 2>/dev/null || true
sudo touch "$MNT/etc/motd"

echo "$BOARD_HOST" | sudo tee "$MNT/etc/hostname" >/dev/null
if [ -f "$MNT/etc/hosts" ]; then
  sudo sed -i "s/orangepi4pro/${BOARD_HOST}/g" "$MNT/etc/hosts"
  if ! grep -q "$BOARD_HOST" "$MNT/etc/hosts"; then
    printf "127.0.1.1\t%s\n" "$BOARD_HOST" | sudo tee -a "$MNT/etc/hosts" >/dev/null
  fi
fi

sudo tee "$MNT/etc/${RELEASE_FILE}" >/dev/null << REL_EOF
BOARD=${BOARD_DIR}
BOARD_NAME="${BOARD_NAME}"
BOARDFAMILY=sun60iw2
LINUXFAMILY=sun60iw2
DISTRIBUTION_CODENAME=${RELEASE}
IMAGE_TYPE=${FLAVOUR}
ARCH=arm64
INITRD_ARCH=arm64
REL_EOF
sudo ln -sf "${RELEASE_FILE}" "$MNT/etc/orangepi-release"

sudo rm -rf "$MNT/etc/issue.d/"* "$MNT/usr/lib/issue.d/"* "$MNT/etc/init.d/"*orangepi* 2>/dev/null || true
for osrel in "$MNT/etc/os-release" "$MNT/usr/lib/os-release"; do
  if [ -f "$osrel" ]; then
    sudo sed -i -E "s/^PRETTY_NAME=.*/PRETTY_NAME=\"A733-AllWinner (${BOARD_NAME} - ${RELEASE} ${FLAVOUR})\"/" "$osrel"
  fi
done

printf "A733-AllWinner - %s (%s %s) \\n \\l\n\n" "$BOARD_NAME" "$RELEASE" "$FLAVOUR" | sudo tee "$MNT/etc/issue" >/dev/null
printf "A733-AllWinner - %s (%s %s)\n" "$BOARD_NAME" "$RELEASE" "$FLAVOUR" | sudo tee "$MNT/etc/issue.net" >/dev/null

if [ -f "boards/${BOARD_DIR}/${MOTD_FILE}" ]; then
  sudo cp -f "boards/${BOARD_DIR}/${MOTD_FILE}" "$MNT/etc/update-motd.d/${MOTD_FILE}"
  sudo chmod 0755 "$MNT/etc/update-motd.d/${MOTD_FILE}"
fi
if [ -f "boards/${BOARD_DIR}/scripts/30-radxa-sysinfo" ]; then
  sudo cp -f "boards/${BOARD_DIR}/scripts/30-radxa-sysinfo" "$MNT/etc/update-motd.d/30-radxa-sysinfo"
  sudo chmod 0755 "$MNT/etc/update-motd.d/30-radxa-sysinfo"
fi

# 4. Ensure board user exists
if ! grep -q "^${BOARD_USER}:" "$MNT/etc/passwd"; then
  PASS_HASH=$(openssl passwd -6 -salt "a733${BOARD_USER}" "${BOARD_USER}")
  NEXT_UID=1000
  while grep -q ":${NEXT_UID}:" "$MNT/etc/passwd"; do
    NEXT_UID=$((NEXT_UID + 1))
  done
  echo "${BOARD_USER}:x:${NEXT_UID}:${NEXT_UID}:${BOARD_NAME},,,:/home/${BOARD_USER}:/bin/bash" | sudo tee -a "$MNT/etc/passwd" >/dev/null
  echo "${BOARD_USER}:${PASS_HASH}:19700:0:99999:7:::" | sudo tee -a "$MNT/etc/shadow" >/dev/null
  echo "${BOARD_USER}:x:${NEXT_UID}:" | sudo tee -a "$MNT/etc/group" >/dev/null
  for grp in sudo adm dialout audio video plugdev users netdev tty disk; do
    if grep -q "^${grp}:" "$MNT/etc/group"; then
      sudo sed -i "/^${grp}:/s/$/,${BOARD_USER}/; /^${grp}:/s/:,/:/; /^${grp}:/s/,,/,/g" "$MNT/etc/group"
    fi
  done
  sudo mkdir -p "$MNT/home/${BOARD_USER}"
  [ -d "$MNT/etc/skel" ] && sudo cp -rT "$MNT/etc/skel" "$MNT/home/${BOARD_USER}" 2>/dev/null || true
  sudo chown -R "${NEXT_UID}:${NEXT_UID}" "$MNT/home/${BOARD_USER}"
  sudo chmod 0750 "$MNT/home/${BOARD_USER}"
  echo "${BOARD_USER} ALL=(ALL:ALL) NOPASSWD:ALL" | sudo tee "$MNT/etc/sudoers.d/010_${BOARD_USER}-nopasswd" >/dev/null
  sudo chmod 0440 "$MNT/etc/sudoers.d/010_${BOARD_USER}-nopasswd"
fi

# 4b. Remove leftover base harness 'orangepi' user on non-Orange Pi boards
if [ "${BOARD_USER}" != "orangepi" ] && grep -q "^orangepi:" "$MNT/etc/passwd"; then
  sudo chroot "$MNT" userdel -r orangepi 2>/dev/null || {
    sudo sed -i '/^orangepi:/d' "$MNT/etc/passwd" "$MNT/etc/shadow" "$MNT/etc/group"
    sudo rm -rf "$MNT/home/orangepi" "$MNT/etc/sudoers.d/"*orangepi*
  }
  sudo sed -i -E 's/\borangepi\b,?//g; s/,,+/,/g; s/:,/:/g; s/,$//' "$MNT/etc/group"
fi

# 5. Systemd hardening, UART console, and per-board bootsplash
ci_install_common_hardening "$MNT"
ci_configure_uart_and_splash "$MNT" "$BOARD_DIR" "$BOARD_NAME" "$BOARD_USER"

if [ -f "boards/${BOARD_DIR}/scripts/aic8800-start.sh" ]; then
  sudo cp -f "boards/${BOARD_DIR}/scripts/aic8800-start.sh" "$MNT/usr/local/bin/aic8800-start.sh"
  sudo chmod 0755 "$MNT/usr/local/bin/aic8800-start.sh"
fi
if [ -f "boards/${BOARD_DIR}/scripts/aic8800.service" ]; then
  sudo cp -f "boards/${BOARD_DIR}/scripts/aic8800.service" "$MNT/etc/systemd/system/aic8800.service"
  sudo mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants"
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

# 5b. PowerVR GPU firmware (BXM-4-64)
if [ -d "firmware/powervr" ]; then
  sudo mkdir -p "$MNT/lib/firmware/powervr"
  sudo cp -rf firmware/powervr/* "$MNT/lib/firmware/powervr/"
fi

# 5c. First-boot onboarding wizard & filesystem auto-resize
ONBOARD_SRC="boards/${BOARD_DIR}/scripts/sbc-onboarding"
[ -f "$ONBOARD_SRC" ] || ONBOARD_SRC="boards/radxa-a7a/scripts/sbc-onboarding"
if [ -f "$ONBOARD_SRC" ]; then
  sudo cp -f "$ONBOARD_SRC" "$MNT/usr/local/bin/sbc-onboarding"
  sudo chmod 0755 "$MNT/usr/local/bin/sbc-onboarding"
  sudo ln -sf sbc-onboarding "$MNT/usr/local/bin/radxa-onboarding"
fi
ONBOARD_PROF="boards/${BOARD_DIR}/scripts/99-sbc-onboarding.sh"
[ -f "$ONBOARD_PROF" ] || ONBOARD_PROF="boards/radxa-a7a/scripts/99-sbc-onboarding.sh"
if [ -f "$ONBOARD_PROF" ]; then
  sudo rm -f "$MNT/etc/profile.d/"*onboarding*.sh 2>/dev/null || true
  sudo cp -f "$ONBOARD_PROF" "$MNT/etc/profile.d/99-sbc-onboarding.sh"
  sudo chmod 0644 "$MNT/etc/profile.d/99-sbc-onboarding.sh"
fi
sudo rm -f "$MNT/var/lib/misc/.sbc_onboarding_done" "$MNT/var/lib/radxa/.onboarding_done" "$MNT/var/lib/orangepi/.onboarding_done" "$MNT/var/lib/bananapi/.onboarding_done" 2>/dev/null || true

RESIZE_SRC="boards/${BOARD_DIR}/scripts/sbc-resize-filesystem"
[ -f "$RESIZE_SRC" ] || RESIZE_SRC="boards/radxa-a7a/scripts/sbc-resize-filesystem"
if [ -f "$RESIZE_SRC" ]; then
  sudo cp -f "$RESIZE_SRC" "$MNT/usr/local/bin/sbc-resize-filesystem"
  sudo chmod 0755 "$MNT/usr/local/bin/sbc-resize-filesystem"
  sudo tee "$MNT/etc/systemd/system/sbc-resize-filesystem.service" >/dev/null << RESIZE_EOF
[Unit]
Description=Auto-resize root filesystem on first boot
DefaultDependencies=no
After=local-fs.target
Before=basic.target systemd-journald.service
ConditionPathExists=!/var/lib/misc/.filesystem_resized

[Service]
Type=oneshot
ExecStart=/usr/local/bin/sbc-resize-filesystem
StandardOutput=journal+console
StandardError=journal+console
RemainAfterExit=yes

[Install]
WantedBy=basic.target
RESIZE_EOF
  sudo mkdir -p "$MNT/etc/systemd/system/basic.target.wants"
  sudo ln -sf /etc/systemd/system/sbc-resize-filesystem.service "$MNT/etc/systemd/system/basic.target.wants/sbc-resize-filesystem.service"
  sudo rm -f "$MNT/var/lib/misc/.filesystem_resized" 2>/dev/null || true
fi

# 5d. Build & install out-of-tree kernel modules (aic8800, dwmac-sun60iw2, maxio, sunxi_reboot_fix, axp8191_shutdown_fix)
ci_build_and_install_modules "$MNT" "$BOARD_DIR"

# 5d-bis. Ensure PowerVR rogue_36.56.104.183_v1.fw is packed into initramfs alongside powervr.ko
if [ -f "$MNT/lib/firmware/powervr/rogue_36.56.104.183_v1.fw" ] && [ -d "$MNT/etc/initramfs-tools" ]; then
  sudo mkdir -p "$MNT/etc/initramfs-tools/hooks"
  sudo tee "$MNT/etc/initramfs-tools/hooks/powervr-fw" >/dev/null << 'PVRHOOK_EOF'
#!/bin/sh
PREREQ=""
prereqs() { echo "$PREREQ"; }
case "$1" in prereqs) prereqs; exit 0;; esac
. /usr/share/initramfs-tools/hook-functions
[ -f /lib/firmware/powervr/rogue_36.56.104.183_v1.fw ] && copy_file firmware /lib/firmware/powervr/rogue_36.56.104.183_v1.fw
PVRHOOK_EOF
  sudo chmod 0755 "$MNT/etc/initramfs-tools/hooks/powervr-fw"
fi

# 5e. Rebuild initramfs so initrd includes hardened out-of-tree modules & clean plymouth state
KMOD_DIR=$(find "$MNT/lib/modules" -maxdepth 1 -mindepth 1 -type d | head -n 1 || true)
KVER_DIR=$(basename "${KMOD_DIR:-}")
if [ -n "$KVER_DIR" ] && [ -x "$MNT/usr/sbin/update-initramfs" ]; then
  if [ ! -e "$MNT/usr/bin/qemu-aarch64-static" ] && [ -x /usr/bin/qemu-aarch64-static ]; then
    sudo cp -fL /usr/bin/qemu-aarch64-static "$MNT/usr/bin/qemu-aarch64-static"
    QEMU_TMP="$MNT/usr/bin/qemu-aarch64-static"
  fi
  for sub in proc sys dev; do
    mountpoint -q "$MNT/$sub" || sudo mount --bind "/$sub" "$MNT/$sub"
  done
  sudo chroot "$MNT" update-initramfs -u -k "$KVER_DIR"
  for sub in dev sys proc; do
    mountpoint -q "$MNT/$sub" && sudo umount -lf "$MNT/$sub" || true
  done
  if [ -n "$QEMU_TMP" ]; then
    sudo rm -f "$QEMU_TMP"
    QEMU_TMP=""
  fi
  if [ -f "$MNT/boot/initrd.img-${KVER_DIR}" ]; then
    sudo mkimage -A arm64 -O linux -T ramdisk -C gzip -n uInitrd \
      -d "$MNT/boot/initrd.img-${KVER_DIR}" "$MNT/boot/uInitrd-${KVER_DIR}" >/dev/null
    sudo ln -sf "uInitrd-${KVER_DIR}" "$MNT/boot/uInitrd"
  fi
fi

# 5f-bis. Install a733-config
if [ -f "overlay/usr/local/bin/a733-config" ]; then
  sudo mkdir -p "$MNT/usr/local/bin"
  sudo cp -f "overlay/usr/local/bin/a733-config" "$MNT/usr/local/bin/a733-config"
  sudo chmod 0755 "$MNT/usr/local/bin/a733-config"
fi

# 5g. Xorg sunxi-drm modesetting & LightDM board-user branding
if [ -f "overlay/etc/X11/xorg.conf.d/20-modesetting.conf" ]; then
  sudo mkdir -p "$MNT/etc/X11/xorg.conf.d"
  sudo rm -f "$MNT/etc/X11/xorg.conf.d/"*orangepi* "$MNT/etc/X11/xorg.conf.d/"*fbturbo* "$MNT/etc/X11/xorg.conf.d/"*armsoc* 2>/dev/null || true
  sudo cp -f "overlay/etc/X11/xorg.conf.d/20-modesetting.conf" "$MNT/etc/X11/xorg.conf.d/20-modesetting.conf"
fi
if [ -d "$MNT/etc/lightdm/lightdm.conf.d" ]; then
  for lcf in "$MNT/etc/lightdm/lightdm.conf.d/"*orangepi*; do
    [ -e "$lcf" ] || continue
    new_lcf="$(dirname "$lcf")/$(basename "$lcf" | sed 's/orangepi/a733-allwinner/g')"
    sudo mv -f "$lcf" "$new_lcf"
    sudo sed -i "s/orangepi/${BOARD_USER}/g" "$new_lcf" 2>/dev/null || true
  done
fi

# 5h. Replace Orange Pi XFCE/LightDM wallpapers & panel icon with generic XFCE defaults
if [ "${FLAVOUR:-}" = "desktop-xfce" ]; then
  ci_install_plymouth_xfce_wallpaper "$MNT" "$BOARD_DIR" "$BOARD_USER"
fi
DEFAULT_BG="/usr/share/backgrounds/a733/plymouth-splash.png"
[ -f "$MNT$DEFAULT_BG" ] || DEFAULT_BG="/usr/share/backgrounds/xfce/xfce-blue.jpg"
if [ -f "$MNT$DEFAULT_BG" ]; then
  for cfg_root in "$MNT/etc/skel/.config/xfce4" "$MNT/home/${BOARD_USER}/.config/xfce4" "$MNT/etc/xdg/xfce4" "$MNT/etc/lightdm"; do
    [ -d "$cfg_root" ] || continue
    sudo find "$cfg_root" -type f \( -name '*.xml' -o -name '*.conf' \) -exec sed -i \
      -e "s|/usr/share/backgrounds/orangepi-lightdm/[^\"'<]*|${DEFAULT_BG}|g" \
      -e "s|/usr/share/backgrounds/orangepi/[^\"'<]*|${DEFAULT_BG}|g" \
      -e "s|/usr/share/pixmaps/orangepi/orangepi\.png|xfce4-panel-menu|g" {} +
  done
  sudo rm -rf "$MNT/usr/share/backgrounds/orangepi" "$MNT/usr/share/backgrounds/orangepi-lightdm" 2>/dev/null || true
fi

# 5i. Clean up non-fatal rootfs boot warnings
if [ -f "$MNT/etc/modules" ]; then
  sudo sed -i -E "/^(aic8800_bsp|aic8800_fdrv|aic8800_btlpm|pvrsrvkm)$/d" "$MNT/etc/modules"
fi
for mlf in "$MNT/etc/modules-load.d/"*.conf; do
  [ -f "$mlf" ] || continue
  sudo sed -i -E "/^(aic8800_bsp|aic8800_fdrv|aic8800_btlpm|pvrsrvkm)$/d" "$mlf"
done
if [ -f "$MNT/etc/udev/rules.d/50-usb-realtek-net.rules" ]; then
  sudo chmod 0644 "$MNT/etc/udev/rules.d/50-usb-realtek-net.rules"
fi
for npf in "$MNT/etc/netplan/"*.yaml; do
  [ -f "$npf" ] || continue
  sudo chmod 0600 "$npf"
done
for scf in "$MNT/etc/sysctl.d/"*.conf; do
  [ -f "$scf" ] || continue
  sudo sed -i -E "s|^([[:space:]]*kernel\.yama\.ptrace_scope[[:space:]]*=)|# &|" "$scf"
done

# 5d. Ensure wpasupplicant & iw are installed on all Ubuntu/Debian images (e.g. minimal rootfs)
if { [ ! -x "$MNT/sbin/wpa_supplicant" ] && [ ! -x "$MNT/usr/sbin/wpa_supplicant" ]; } ||    { [ ! -x "$MNT/sbin/iw" ] && [ ! -x "$MNT/usr/sbin/iw" ]; }; then
  echo "[*] Installing missing wpasupplicant/iw into ${RELEASE} ${FLAVOUR} rootfs..."
  sudo cp -f /usr/bin/qemu-aarch64-static "$MNT/usr/bin/" 2>/dev/null || true
  sudo mount --bind /dev "$MNT/dev"
  sudo mount -t proc proc "$MNT/proc"
  sudo mount -t sysfs sys "$MNT/sys"
  had_resolv_symlink=0
  if [ -L "$MNT/etc/resolv.conf" ]; then
    had_resolv_symlink=1
    resolv_target=$(readlink "$MNT/etc/resolv.conf")
    sudo rm -f "$MNT/etc/resolv.conf"
  elif [ -f "$MNT/etc/resolv.conf" ]; then
    sudo cp -a "$MNT/etc/resolv.conf" "$MNT/etc/resolv.conf.ci_bak"
  fi
  echo "nameserver 1.1.1.1" | sudo tee "$MNT/etc/resolv.conf" >/dev/null
  sudo chroot "$MNT" env DEBIAN_FRONTEND=noninteractive bash -c     "rm -rf /var/lib/apt/lists/* && apt-get update -qq -o Acquire::Languages=none -o Acquire::GzipIndexes=false -o APT::Cache-Limit=100000000 && apt-get install -y -qq --no-install-recommends -o APT::Cache-Limit=100000000 wpasupplicant iw && apt-get clean && rm -rf /var/lib/apt/lists/*"
  sudo rm -f "$MNT/etc/resolv.conf"
  if [ "$had_resolv_symlink" -eq 1 ]; then
    sudo ln -sf "$resolv_target" "$MNT/etc/resolv.conf"
  elif [ -f "$MNT/etc/resolv.conf.ci_bak" ]; then
    sudo mv -f "$MNT/etc/resolv.conf.ci_bak" "$MNT/etc/resolv.conf"
  fi
  sudo umount "$MNT/sys" "$MNT/proc" "$MNT/dev"
fi

# 5b. Pre-install linux-headers deb inside the image if present and space allows
KHDR_DEB=$(find orangepi-build/output/debs -maxdepth 1 -name "linux-headers-next-*.deb" | head -n 1 || true)
if [ -n "$KHDR_DEB" ] && [ -f "$KHDR_DEB" ]; then
  AVAIL_MB=$(df -Pm "$MNT" | awk 'NR==2 {print $4}')
  if [ "${AVAIL_MB:-0}" -ge 150 ]; then
    echo "[*] Installing $(basename "$KHDR_DEB") into image (${AVAIL_MB}MB free)..."
    sudo cp -f "$KHDR_DEB" "$MNT/tmp/linux-headers.deb"
    sudo chroot "$MNT" dpkg -i /tmp/linux-headers.deb || true
    sudo rm -f "$MNT/tmp/linux-headers.deb"
  else
    echo "[!] Skipping linux-headers install (only ${AVAIL_MB:-0}MB free)"
  fi
fi

# 5b. GleamOS Glass UI + Wayland desktop install (when FLAVOUR=desktop-gleam/desktop-wayland or INSTALL_GLEAM=yes)
if { [ "${FLAVOUR:-}" = "desktop-gleam" ] || [ "${FLAVOUR:-}" = "desktop-wayland" ] || [ "${INSTALL_GLEAM:-no}" = "yes" ]; } && [ -x "scripts/ci-install-gleam-ui.sh" ]; then
  bash ./scripts/ci-install-gleam-ui.sh "$MNT" "${BOARD_USER}" "${BOARD_DIR}"
fi

# 5b2. Install prebuilt VLC Cedar zero-copy POC binaries (2K/4K Red-only + centered watermark)
if { [ "${FLAVOUR:-}" = "desktop-gleam" ] || [ "${FLAVOUR:-}" = "desktop-wayland" ] || [ "${INSTALL_GLEAM:-no}" = "yes" ]; } && [ -x "scripts/ci-install-cedar-poc.sh" ]; then
  bash ./scripts/ci-install-cedar-poc.sh "$MNT" "${BOARD_USER}"
fi

# 5c. Prevent Debian upstream kernels from overwriting /boot/uInitrd (e.g., via wireguard metapackage)
if [ -d "$MNT/etc/apt" ]; then
  sudo mkdir -p "$MNT/etc/apt/preferences.d"
  sudo tee "$MNT/etc/apt/preferences.d/99-no-debian-kernel.pref" >/dev/null << 'PIN_EOF'
Package: linux-image-arm64 linux-image-rt-arm64 linux-image-cloud-arm64 linux-headers-arm64 linux-headers-rt-arm64 linux-headers-cloud-arm64 linux-image-6.* linux-headers-6.* linux-image-7.* linux-headers-7.*
Pin: release *
Pin-Priority: -1

Package: linux-image-next-sun60iw2 linux-headers-next-sun60iw2 linux-dtb-next-sun60iw2 linux-u-boot-next-*
Pin: release *
Pin-Priority: 1001
PIN_EOF
fi

# 5d. Default Banana Pi BPI-M8 Xorg HDMI output to 1080p@60
if [ "${BOARD_DIR}" = "bananapi-m8" ]; then
  sudo mkdir -p "$MNT/etc/X11/xorg.conf.d"
  sudo tee "$MNT/etc/X11/xorg.conf.d/10-hdmi-1080p.conf" >/dev/null << 'X1080_EOF'
Section "Monitor"
    Identifier  "HDMI-1"
    Option      "PreferredMode" "1920x1080"
EndSection
X1080_EOF
fi

# 5e. Add default GPU-accelerated Chrome launcher & desktop shortcut on all images
sudo tee "$MNT/usr/local/bin/google-chrome-hw" >/dev/null << 'CHROME_EOF'
#!/usr/bin/env bash
export PVR_I_WANT_A_BROKEN_VULKAN_DRIVER=1
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/powervr_mesa_icd.json
export MESA_LOADER_DRIVER_OVERRIDE=zink
export MESA_GLES_VERSION_OVERRIDE=3.0
BROWSER="$(command -v google-chrome || command -v chromium || command -v chromium-browser || true)"
if [ -z "$BROWSER" ]; then
  echo "Neither google-chrome nor chromium is installed." >&2
  exit 1
fi
OZONE_FLAG="--ozone-platform=x11"
[ -n "${WAYLAND_DISPLAY:-}" ] && OZONE_FLAG="--ozone-platform=wayland"
exec "$BROWSER"   "$OZONE_FLAG"   --ignore-gpu-blocklist   --enable-gpu-rasterization   --enable-zero-copy   --use-gl=angle   --use-angle=gles-egl   --disable-gpu-sandbox   "$@"
CHROME_EOF
sudo chmod 0755 "$MNT/usr/local/bin/google-chrome-hw"
sudo mkdir -p "$MNT/usr/share/applications" "$MNT/etc/skel/Desktop" "$MNT/home/${BOARD_USER}/Desktop"
sudo tee "$MNT/usr/share/applications/google-chrome-hw.desktop" >/dev/null << 'CDESK_EOF'
[Desktop Entry]
Type=Application
Name=Chrome (GPU Accelerated)
Comment=Launch Chrome/Chromium with PowerVR BXM-4-64 + Mesa Zink GPU acceleration
Exec=/usr/local/bin/google-chrome-hw %U
Icon=google-chrome
Terminal=false
Categories=Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml_xml;
CDESK_EOF
sudo cp -f "$MNT/usr/share/applications/google-chrome-hw.desktop" "$MNT/etc/skel/Desktop/"
sudo cp -f "$MNT/usr/share/applications/google-chrome-hw.desktop" "$MNT/home/${BOARD_USER}/Desktop/"
sudo chmod 0755 "$MNT/etc/skel/Desktop/google-chrome-hw.desktop" "$MNT/home/${BOARD_USER}/Desktop/google-chrome-hw.desktop"
sudo chroot "$MNT" chown -R "${BOARD_USER}:${BOARD_USER}" "/home/${BOARD_USER}/Desktop" 2>/dev/null || true

# 6. Strip private WireGuard config
sudo rm -f "$MNT/etc/wireguard/wg0.conf" "$MNT/etc/systemd/system/multi-user.target.wants/wg-quick@wg0.service"

# 6b. Export compiled kernel modules tarball & kernel image/headers debs
MOD_TAR="${IMG_PREFIX}_${RELEASE}_${FLAVOUR}_linux${KVER_RAW}-modules.tar.xz"
if [ -d "$MNT/lib/modules" ]; then
  sudo tar -C "$MNT/lib/modules" -cJf "$MOD_TAR" .
  sudo chown "$(id -u):$(id -g)" "$MOD_TAR"
  sha256sum "$MOD_TAR" > "${MOD_TAR}.sha256"
  ls -lh "$MOD_TAR" "${MOD_TAR}.sha256"
fi
ci_copy_versioned_kernel_debs "${KVER_RAW}"
if [ -x "drivers/extra/zfs-dkms/build-zfs-dkms-deb.sh" ]; then
  ZFS_KDIR=""
  ZFS_SYM=$(find orangepi-build/kernel -maxdepth 2 -name Module.symvers 2>/dev/null | head -n 1 || true)
  [ -n "$ZFS_SYM" ] && ZFS_KDIR="$(cd "$(dirname "$ZFS_SYM")" && pwd)"
  ZFS_CROSS="aarch64-linux-gnu-"
  ZFS_GCC=$(find "$(pwd)/orangepi-build/toolchains" -path "*gcc-arm-9.2*" -type f -name "aarch64-none-linux-gnu-gcc" 2>/dev/null | head -n 1 || true)
  [ -z "$ZFS_GCC" ] && ZFS_GCC=$(find "$(pwd)/orangepi-build/toolchains" -type f -name "aarch64-none-linux-gnu-gcc" 2>/dev/null | head -n 1 || true)
  [ -n "$ZFS_GCC" ] && ZFS_CROSS="$(dirname "$ZFS_GCC")/aarch64-none-linux-gnu-"
  KDIR="$ZFS_KDIR" KVER="${KVER_DIR:-}" CROSS_COMPILE="$ZFS_CROSS" \
    BOARD_DIR="${BOARD_DIR}" RELEASE="${RELEASE}" FLAVOUR="${FLAVOUR}" \
    bash ./drivers/extra/zfs-dkms/build-zfs-dkms-deb.sh . || echo "[!] Warning: zfs .deb build failed, skipping"
fi

# 7. Unmount cleanly & compress with sudo xz
sync
sudo umount "$MNT"
sudo losetup -d "$LOOP"
LOOP=""

sudo xz -T0 -6 "$OUT_IMG"
sudo chown "$(id -u):$(id -g)" "${OUT_IMG}.xz"
sha256sum "${OUT_IMG}.xz" > "${OUT_IMG}.xz.sha256"
ls -lh "${OUT_IMG}.xz" "${OUT_IMG}.xz.sha256"
