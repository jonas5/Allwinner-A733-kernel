#!/bin/bash
set -euo pipefail

# Required environment variables from GitHub Actions workflow:
#   BOARD_DIR, BOARD_NAME, BOARD_HOST, BOARD_USER, DTB_NAME, IMG_PREFIX,
#   ENV_FILE, RELEASE_FILE, MOTD_FILE, RELEASE, FLAVOUR
: "${BOARD_DIR:?}" "${BOARD_NAME:?}" "${BOARD_HOST:?}" "${BOARD_USER:?}"
: "${DTB_NAME:?}" "${IMG_PREFIX:?}" "${ENV_FILE:?}" "${RELEASE_FILE:?}" "${MOTD_FILE:?}"
: "${RELEASE:?}" "${FLAVOUR:?}"

RAW_IMG=$(find orangepi-build/output/ -type f -name "*.img" | head -n 1)
test -n "$RAW_IMG"
KVER_RAW=$(basename "$RAW_IMG" | grep -oP "linux\K6\.[0-9]+(\.[0-9]+)?" || echo "6.18")
OUT_IMG="${IMG_PREFIX}_${RELEASE}_${FLAVOUR}_linux${KVER_RAW}.img"
sudo mv "$RAW_IMG" "$OUT_IMG"

UBOOT_BIN="u-boot-mainline-framebuffer/u-boot.bin"
test -f "$UBOOT_BIN"

# Preserve Allwinner boot0 (eGON.BT0 at sector 16/256 for LPDDR5 DRAM init) and
# inject our mainline framebuffer u-boot.bin into TOC1 (sunxi-package) item[0].
sudo python3 - "$OUT_IMG" "$UBOOT_BIN" << 'TOC1_PY'
import sys, struct

img_path, uboot_path = sys.argv[1], sys.argv[2]
uboot_bin = open(uboot_path, "rb").read()
assert uboot_bin[4:9] == b"uboot", f"Unexpected u-boot.bin header: {uboot_bin[:16]!r}"

with open(img_path, "r+b") as f:
    head = f.read(32 * 1024 * 1024)
    assert head[0x2004:0x200c] == b"eGON.BT0", f"Missing boot0 eGON.BT0 at 0x2004: {head[0x2000:0x2010]!r}"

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

LOOP=""
MNT="/mnt/ci_${BOARD_DIR}"
cleanup() {
  set +e
  if [ -n "$MNT" ] && mountpoint -q "$MNT"; then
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

# 1. Install board DTB with 25 MHz MMC safety clamp
DTB=$(find "boards/${BOARD_DIR}" -name "${DTB_NAME}" | head -n 1)
[ -n "$DTB" ] || DTB=$(find "boards/${BOARD_DIR}" -name "*.dtb" | head -n 1)
test -n "$DTB"

TMP_DTB="/tmp/clamped_${BOARD_DIR}.dtb"
cp -f "$DTB" "$TMP_DTB"
fdtput -t u "$TMP_DTB" /soc@3000000/mmc@4020000 max-frequency 25000000 || true
for prop in sd-uhs-sdr50 sd-uhs-ddr50 sd-uhs-sdr104 vqmmc-supply; do
  fdtput -d "$TMP_DTB" /soc@3000000/mmc@4020000 "$prop" 2>/dev/null || true
done

sudo cp -f "$TMP_DTB" "$MNT/boot/board.dtb"
sudo mkdir -p "$MNT/boot/dtb/allwinner"
sudo cp -f "$TMP_DTB" "$MNT/boot/dtb/allwinner/${DTB_NAME}"
for dtb_dir in "$MNT"/boot/dtb-*/allwinner; do
  [ -d "$dtb_dir" ] && sudo cp -f "$TMP_DTB" "${dtb_dir}/${DTB_NAME}"
done
rm -f "$TMP_DTB"

# 2. Boot bitmaps & board-specific boot environment / boot.scr
[ -f "boards/${BOARD_DIR}/boot.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/boot.bmp" "$MNT/boot/boot.bmp"
[ -f "boards/${BOARD_DIR}/logo.bmp" ] && sudo cp -f "boards/${BOARD_DIR}/logo.bmp" "$MNT/boot/logo.bmp"

if [ -f "$MNT/boot/orangepiEnv.txt" ]; then
  sudo cp -f "$MNT/boot/orangepiEnv.txt" "$MNT/boot/${ENV_FILE}"
  sudo rm -f "$MNT/boot/orangepiEnv.txt"
fi
if [ -f "$MNT/boot/${ENV_FILE}" ]; then
  sudo sed -i \
    -e "s/^verbosity=.*/verbosity=0/" \
    -e "s/^bootlogo=.*/bootlogo=true/" \
    -e "s/^console=.*/console=both/" \
    -e "s|^fdtfile=.*|fdtfile=allwinner/${DTB_NAME}|" \
    "$MNT/boot/${ENV_FILE}"
  grep -q "^fdtfile=" "$MNT/boot/${ENV_FILE}" || echo "fdtfile=allwinner/${DTB_NAME}" | sudo tee -a "$MNT/boot/${ENV_FILE}" >/dev/null
  grep -q "^extraargs=" "$MNT/boot/${ENV_FILE}" || echo "extraargs=quiet vt.global_cursor_default=0" | sudo tee -a "$MNT/boot/${ENV_FILE}" >/dev/null
fi

EXTRA_KERNEL_ARGS="loglevel=7 cma=256M net.ifnames=0 regulator_ignore_unused clk_ignore_unused"
if [ "${BOARD_DIR}" = "radxa-a7s" ] || [ "${BOARD_DIR}" = "radxa-a7a" ]; then
  EXTRA_KERNEL_ARGS="loglevel=7 cma=256M net.ifnames=0 regulator_ignore_unused clk_ignore_unused cpuidle.off=1"
fi
if [ -f "$MNT/boot/${ENV_FILE}" ]; then
  sudo sed -i "s/^extraargs=.*/extraargs=${EXTRA_KERNEL_ARGS}/" "$MNT/boot/${ENV_FILE}"
  grep -q "^extraargs=" "$MNT/boot/${ENV_FILE}" || echo "extraargs=${EXTRA_KERNEL_ARGS}" | sudo tee -a "$MNT/boot/${ENV_FILE}" >/dev/null
fi

VMLINUX_PATH=$(find "$MNT/boot" -maxdepth 1 -type f \( -name "vmlinux-*" -o -name "Image" \) | head -n 1)
INITRD_PATH=$(find "$MNT/boot" -maxdepth 1 -type f -name "initrd.img-*" | head -n 1)
ROOT_UUID=$(sudo blkid -s UUID -o value "${LOOP}p1" 2>/dev/null || true)
ROOT_DEV="/dev/mmcblk0p1"
[ -n "$ROOT_UUID" ] && ROOT_DEV="UUID=${ROOT_UUID}"

if [ -n "$VMLINUX_PATH" ]; then
  VMLINUX_BASE=$(basename "$VMLINUX_PATH")
  INITRD_LINE=""
  [ -n "$INITRD_PATH" ] && INITRD_LINE="      initrd /boot/$(basename "$INITRD_PATH")"
  sudo mkdir -p "$MNT/boot/extlinux"
  sudo tee "$MNT/boot/extlinux/extlinux.conf" >/dev/null << EXT_EOF
menu title ${BOARD_NAME} Boot Options
timeout 3
default ${BOARD_HOST}-default

label ${BOARD_HOST}-default
      menu label Linux ${KVER_RAW} (${BOARD_NAME} - board.dtb)
      linux /boot/${VMLINUX_BASE}
${INITRD_LINE}
      fdt /boot/board.dtb
      append root=${ROOT_DEV} rootwait earlycon=uart8250,mmio32,0x02500000 console=ttyS0,115200 console=tty2 ${EXTRA_KERNEL_ARGS}
EXT_EOF
  # Also ensure uImage uses arm64 architecture header for boot.scr fallback
  sudo mkimage -A arm64 -O linux -T kernel -C none -a 0x41000000 -e 0x41000000 -n "Linux-${KVER_RAW}" -d "$VMLINUX_PATH" "$MNT/boot/uImage" >/dev/null
fi

if [ -f "$MNT/boot/boot.cmd" ]; then
  sudo sed -i \
    -e "s/orangepiEnv\.txt/${ENV_FILE}/g" \
    -e "s/console=tty1/console=tty2/g" \
    -e "s/setenv verbosity \"7\"/setenv verbosity \"0\"/g" \
    -e "s/setenv bootlogo \"false\"/setenv bootlogo \"true\"/g" \
    -e "s/splash=verbose/quiet vt.global_cursor_default=0/g" \
    -e "s/sun60i-a733-orangepi-4-pro\.dtb/${DTB_NAME}/g" \
    "$MNT/boot/boot.cmd"
  sudo mkimage -C none -A arm64 -T script -d "$MNT/boot/boot.cmd" "$MNT/boot/boot.scr"
fi

# 3. Full branding cleanup, A733-AllWinner rebranding & board identity
sudo rm -f "$MNT/etc/orangepi"* "$MNT/etc/motd" "$MNT/etc/legal" \
  "$MNT/etc/profile.d/"*orangepi* \
  "$MNT/etc/update-motd.d/"*orangepi* "$MNT/etc/update-motd.d/"*radxa* "$MNT/etc/update-motd.d/"*bananapi* 2>/dev/null || true

# Rename /etc/cron.d, /etc/cron.daily, and /etc/apt/apt.conf.d orangepi-* files to a733-allwinner-*
for f in "$MNT/etc/cron.d/"*orangepi* "$MNT/etc/cron.daily/"*orangepi* "$MNT/etc/apt/apt.conf.d/"*orangepi*; do
  [ -e "$f" ] || continue
  new_f="$(dirname "$f")/$(basename "$f" | sed 's/orangepi/a733-allwinner/g')"
  sudo mv -f "$f" "$new_f"
  sudo sed -i 's/Orange Pi/A733-AllWinner/gi' "$new_f" 2>/dev/null || true
done

# Remove legacy orangepi firstrun/resize services (replaced by sbc-onboarding & sbc-resize-filesystem)
for legacy_svc in orangepi-resize-filesystem.service orangepi-firstrun.service orangepi-firstrun-config.service; do
  sudo rm -f "$MNT/etc/systemd/system/"*".wants/$legacy_svc"     "$MNT/etc/systemd/system/$legacy_svc"     "$MNT/lib/systemd/system/$legacy_svc"     "$MNT/usr/lib/systemd/system/$legacy_svc" 2>/dev/null || true
done

# Rename remaining orangepi-* services to a733-allwinner-*.service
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
# Disable standalone dnsmasq.service (port 53 conflicts with systemd-resolved; NetworkManager manages its own dnsmasq)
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

# 4. Ensure board user exists and configure tty1 autologin + bootsplash spinner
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

sudo cp -f scripts/plymouth-bootsplash-spinner "$MNT/usr/local/bin/plymouth-bootsplash-spinner"
sudo chmod 0755 "$MNT/usr/local/bin/plymouth-bootsplash-spinner"

sudo tee "$MNT/etc/systemd/system/plymouth-bootsplash.service" >/dev/null << SVC_EOF
[Unit]
Description=${BOARD_NAME} Framebuffer Boot Splash Spinner
DefaultDependencies=no
After=systemd-udevd.service
Before=getty.target systemd-user-sessions.service plymouth-quit.service getty@tty1.service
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

sudo mkdir -p "$MNT/etc/systemd/system/sysinit.target.wants"
sudo ln -sf /etc/systemd/system/plymouth-bootsplash.service "$MNT/etc/systemd/system/sysinit.target.wants/plymouth-bootsplash.service"
sudo ln -sf /dev/null "$MNT/etc/systemd/system/plymouth-quit-wait.service"
sudo ln -sf /dev/null "$MNT/etc/systemd/system/plymouth-start.service"
sudo tee "$MNT/etc/systemd/system/plymouth-quit.service" >/dev/null << PQ_EOF
[Unit]
Description=Terminate Framebuffer Boot Splash
After=rc-local.service systemd-user-sessions.service

[Service]
Type=oneshot
ExecStartPre=-/bin/chvt 1
ExecStart=-/bin/touch /run/bootsplash-stop
ExecStart=-/bin/systemctl --no-block stop plymouth-bootsplash.service
RemainAfterExit=yes
PQ_EOF

sudo mkdir -p "$MNT/etc/systemd/system/getty@tty1.service.d" "$MNT/etc/systemd/system/getty.target.wants"
sudo ln -sf /lib/systemd/system/getty@.service "$MNT/etc/systemd/system/getty.target.wants/getty@tty1.service"
sudo tee "$MNT/etc/systemd/system/getty@tty1.service.d/override.conf" >/dev/null << TTY_EOF
[Unit]
Description=${BOARD_NAME} Interactive Console
After=systemd-user-sessions.service rc-local.service plymouth-bootsplash.service

[Service]
ExecStart=
ExecStartPre=-/bin/touch /run/bootsplash-stop
ExecStartPre=-/bin/systemctl --no-block stop plymouth-bootsplash.service
ExecStartPre=-/usr/bin/plymouth quit
ExecStart=-/sbin/agetty --noclear --autologin ${BOARD_USER} %I \$TERM
Type=idle
Restart=always
RestartSec=1
TTY_EOF

# 5. AIC8800 Wi-Fi 6 & MMC discard hardening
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

# 5d. Full journal + systemd output on UART (ttyS0)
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

# 5e. Build & install AIC8800D80 (SDIO for orangepi-4-pro, USB for others) Wi-Fi 6 + BT modules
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

# 5f-bis. Install a733-config (GPU driver switcher & extlinux.conf loglevel tool)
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
DEFAULT_BG="/usr/share/backgrounds/xfce/xfce-blue.jpg"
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
  sudo sed -i -E "/^(aic8800_btlpm|pvrsrvkm)$/d" "$MNT/etc/modules"
fi
for mlf in "$MNT/etc/modules-load.d/"*.conf; do
  [ -f "$mlf" ] || continue
  sudo sed -i -E "/^(aic8800_btlpm|pvrsrvkm)$/d" "$mlf"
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
for deb in orangepi-build/output/debs/linux-image-next-*.deb orangepi-build/output/debs/linux-headers-next-*.deb; do
  [ -f "$deb" ] || continue
  case "$deb" in
    *-dbg_*) continue ;;
  esac
  cp -f "$deb" .
done

# 7. Unmount cleanly & compress with sudo xz
sync
sudo umount "$MNT"
sudo losetup -d "$LOOP"
LOOP=""

sudo xz -T0 -6 "$OUT_IMG"
sudo chown "$(id -u):$(id -g)" "${OUT_IMG}.xz"
sha256sum "${OUT_IMG}.xz" > "${OUT_IMG}.xz.sha256"
ls -lh "${OUT_IMG}.xz" "${OUT_IMG}.xz.sha256"
