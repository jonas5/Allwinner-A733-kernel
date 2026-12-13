#!/usr/bin/env bash
set -euo pipefail

# Copy an EDK2 Allwinner A733 SD card installation to NVMe (/dev/nvme0n1)
# and flash EDK2 + boot0_spinor to SPI-NOR (/dev/mtd0) for standalone NVMe boot.
#
# Usage:
#   sudo bash scripts/a733-sd-to-nvme.sh [--device /dev/nvme0n1] [--boot0 <path>] [--package <path>] [--yes]

NVME_DEV="/dev/nvme0n1"
BOOT0_PATH=""
PKG_PATH=""
ASSUME_YES=0

while [ $# -gt 0 ]; do
  case "$1" in
    --device)  NVME_DEV="${2:?}"; shift 2 ;;
    --boot0)   BOOT0_PATH="${2:?}"; shift 2 ;;
    --package) PKG_PATH="${2:?}"; shift 2 ;;
    --yes|-y)  ASSUME_YES=1; shift ;;
    -h|--help)
      sed -n 2,10p "$0" | sed s/^# {0,1}//
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Run as root (sudo)."
[ -b "$NVME_DEV" ] || die "NVMe device not found: $NVME_DEV"

ROOT_SRC=$(findmnt -n -o SOURCE / || true)
case "$ROOT_SRC" in
  /dev/nvme*) die "Already booted from NVMe ($ROOT_SRC). Refusing to overwrite live root." ;;
esac

if [ "$ASSUME_YES" -ne 1 ]; then
  echo "WARNING: This will ERASE all data on ${NVME_DEV} and update SPI-NOR (/dev/mtd0)."
  read -r -p "Type ERASE to continue: " confirm
  [ "$confirm" = "ERASE" ] || { echo "Aborted."; exit 1; }
fi

# Ensure required tools exist
NEED_PKGS=()
command -v rsync >/dev/null 2>&1 || NEED_PKGS+=(rsync)
command -v mkfs.vfat >/dev/null 2>&1 || NEED_PKGS+=(dosfstools)
command -v flash_erase >/dev/null 2>&1 && command -v mtd_debug >/dev/null 2>&1 || NEED_PKGS+=(mtd-utils)
if [ "${#NEED_PKGS[@]}" -gt 0 ]; then
  echo "[*] Installing missing tools: ${NEED_PKGS[*]}"
  DEBIAN_FRONTEND=noninteractive apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${NEED_PKGS[@]}"
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "${SCRIPT_DIR}/.." && pwd)

if [ -z "$BOOT0_PATH" ]; then
  for cand in \
    "${REPO_ROOT}/boards/orangepi-4-pro/bootloader/boot0_spinor.fex" \
    "/usr/share/a733/boot0_spinor.fex"; do
    if [ -f "$cand" ]; then
      BOOT0_PATH="$cand"
      break
    fi
  done
fi

# ── 1. Partition & format NVMe ────────────────────────────────────────────────
echo "=== 1. Partitioning ${NVME_DEV} (128 MiB FAT32 ESP + ext4 rootfs) ==="
umount "${NVME_DEV}"p* 2>/dev/null || true
wipefs -af "$NVME_DEV" >/dev/null 2>&1 || true

sfdisk "$NVME_DEV" << SFEOF
label: dos
unit: sectors

1 : start=2048, size=262144, type=ef, bootable
2 : start=264192, type=83
SFEOF
partprobe "$NVME_DEV" || true
sleep 2

NVME_P1="${NVME_DEV}p1"
NVME_P2="${NVME_DEV}p2"
[ -b "$NVME_P1" ] && [ -b "$NVME_P2" ] || die "NVMe partitions did not appear (${NVME_P1}, ${NVME_P2})"

mkfs.vfat -F 32 -n EFI "$NVME_P1"
mkfs.ext4 -F -L opi_root "$NVME_P2"

# ── 2. Copy rootfs and ESP to NVMe ────────────────────────────────────────────
echo "=== 2. Copying OS from SD card to ${NVME_DEV} ==="
W=$(mktemp -d /tmp/a733-nvme.XXXXXX)
MNT_ROOT="${W}/root"
MNT_ESP="${W}/esp"
MNT_SD_ESP="${W}/sd_esp"
mkdir -p "$MNT_ROOT" "$MNT_ESP" "$MNT_SD_ESP"
cleanup() {
  umount "$MNT_ESP" 2>/dev/null || true
  umount "$MNT_ROOT" 2>/dev/null || true
  umount "$MNT_SD_ESP" 2>/dev/null || true
  rm -rf "$W"
}
trap cleanup EXIT

mount "$NVME_P2" "$MNT_ROOT"
mount "$NVME_P1" "$MNT_ESP"

rsync -aHAX --numeric-ids --info=progress2 \
  --exclude="/dev/*" \
  --exclude="/proc/*" \
  --exclude="/sys/*" \
  --exclude="/tmp/*" \
  --exclude="/run/*" \
  --exclude="/mnt/*" \
  --exclude="/media/*" \
  --exclude="/lost+found" \
  / "${MNT_ROOT}/"
mkdir -p "${MNT_ROOT}"/{dev,proc,sys,tmp,run,mnt,media,boot/efi}

# Copy ESP contents from /boot/efi or SD card p1
if [ -f /boot/efi/EFI/BOOT/grub.cfg ]; then
  cp -a /boot/efi/. "${MNT_ESP}/"
elif [ -b /dev/mmcblk0p1 ] && mount -o ro /dev/mmcblk0p1 "$MNT_SD_ESP" 2>/dev/null; then
  cp -a "${MNT_SD_ESP}/." "${MNT_ESP}/"
  umount "$MNT_SD_ESP"
else
  die "Could not find EFI System Partition (/boot/efi or /dev/mmcblk0p1)"
fi

NVME_P1_UUID=$(blkid -s UUID -o value "$NVME_P1")
NVME_P2_UUID=$(blkid -s UUID -o value "$NVME_P2")
[ -n "$NVME_P2_UUID" ] || die "Failed to read UUID of ${NVME_P2}"

# Update grub.cfg root=UUID=...
GRUB_CFG="${MNT_ESP}/EFI/BOOT/grub.cfg"
[ -f "$GRUB_CFG" ] || die "Missing ${GRUB_CFG} on ESP"
sed -i -E "s/root=UUID=[^[:space:]]+/root=UUID=${NVME_P2_UUID}/g" "$GRUB_CFG"

# Update /etc/fstab for NVMe root + ESP
if [ -f "${MNT_ROOT}/etc/fstab" ]; then
  sed -i -E "s|^UUID=[^[:space:]]+([[:space:]]+/[[:space:]])|UUID=${NVME_P2_UUID}\1|" "${MNT_ROOT}/etc/fstab"
  if ! grep -q "/boot/efi" "${MNT_ROOT}/etc/fstab"; then
    echo "UUID=${NVME_P1_UUID}  /boot/efi  vfat  defaults,noatime,nofail  0  2" >> "${MNT_ROOT}/etc/fstab"
  else
    sed -i -E "s|^UUID=[^[:space:]]+([[:space:]]+/boot/efi[[:space:]])|UUID=${NVME_P1_UUID}\1|" "${MNT_ROOT}/etc/fstab"
  fi
fi

sync
umount "$MNT_ESP"
umount "$MNT_ROOT"
echo "   NVMe root UUID: ${NVME_P2_UUID}"
echo "   NVMe ESP  UUID: ${NVME_P1_UUID}"

# ── 3. Flash SPI-NOR (/dev/mtd0) for EDK2 + NVMe boot ─────────────────────────
echo "=== 3. Updating SPI-NOR (/dev/mtd0) ==="
MTD="/dev/mtd0"
BLK=$((0x10000))
PKG_OFF=$((0x40000))
VARS_OFF=$((0xF00000))

read -r _ MTDSIZE ES _ < <(grep "^mtd0:" /proc/mtd) || true
[ "${MTDSIZE:-}" = "01000000" ] || die "Expected 16 MB mtd0 in /proc/mtd"
ES=$((0x${ES}))

# Extract edk2-boot_package.fex from SD card (sector 32800) if --package not given
if [ -z "$PKG_PATH" ]; then
  PKG_PATH="${W}/edk2-boot_package.fex"
  [ -b /dev/mmcblk0 ] || die "Pass --package <edk2-boot_package.fex> when /dev/mmcblk0 is absent"
  python3 - /dev/mmcblk0 "$PKG_PATH" << "PYEOF"
import struct, sys
src, out = sys.argv[1:3]
with open(src, "rb") as f:
    f.seek(32800 * 512)
    hdr = f.read(64)
    if hdr[:13] != b"sunxi-package":
        sys.exit("ERROR: No sunxi-package at sector 32800 on SD card")
    valid_len = struct.unpack_from("<I", hdr, 0x24)[0]
    assert 0 < valid_len <= 0xE00000, f"Invalid package length: {valid_len:#x}"
    f.seek(32800 * 512)
    data = f.read(valid_len)
open(out, "wb").write(data)
print(f"   Extracted {valid_len:#x} byte sunxi-package from SD sector 32800")
PYEOF
fi
head -c 13 "$PKG_PATH" | grep -q "sunxi-package" || die "Not a sunxi-package: $PKG_PATH"

# Backup current SPI-NOR twice and compare
dd if="${MTD}ro" of="${W}/before1.bin" bs=64k status=none
dd if="${MTD}ro" of="${W}/before2.bin" bs=64k status=none
cmp -s "${W}/before1.bin" "${W}/before2.bin" || die "Two reads of /dev/mtd0ro differ"
BACKUP="/root/spi-backup-$(date +%Y%m%d-%H%M%S).bin"
cp "${W}/before1.bin" "$BACKUP"
sha256sum "$BACKUP" > "${BACKUP}.sha256"
echo "   Saved SPI backup: ${BACKUP}"

# Check boot0 at 0x0; flash boot0_spinor.fex only if flash is blank
if head -c 12 "${W}/before1.bin" | tail -c 8 | grep -q "eGON.BT0"; then
  echo "   boot0 already present at 0x0 — leaving 0x0-0x3FFFF untouched."
else
  [ -n "$BOOT0_PATH" ] && [ -f "$BOOT0_PATH" ] || die "SPI flash has no boot0 and no boot0_spinor.fex found (pass --boot0)"
  head -c 12 "$BOOT0_PATH" | tail -c 8 | grep -q "eGON.BT0" || die "Invalid boot0 file: $BOOT0_PATH"
  B0_LEN=$(stat -c %s "$BOOT0_PATH")
  [ "$B0_LEN" -le "$PKG_OFF" ] || die "boot0 too large ($B0_LEN bytes)"
  B0_NE=$((PKG_OFF / ES))
  echo "   SPI flash is blank at 0x0; flashing ${BOOT0_PATH} (${B0_LEN} bytes)..."
  flash_erase "$MTD" 0 "$B0_NE"
  mtd_debug write "$MTD" 0 "$B0_LEN" "$BOOT0_PATH"
  mtd_debug read "$MTD" 0 "$B0_LEN" "${W}/b0_read.bin" >/dev/null
  cmp -s "$BOOT0_PATH" "${W}/b0_read.bin" || die "boot0 readback mismatch"
  echo "   boot0 readback: IDENTICAL"
fi

# Flash edk2-boot_package.fex at 0x40000
LEN=$(stat -c %s "$PKG_PATH")
NB=$(( (LEN + BLK - 1) / BLK ))
[ $((PKG_OFF + NB * BLK)) -le "$VARS_OFF" ] || die "Package would overlap UEFI variable store"
NE=$(( NB * BLK / ES ))

echo "   Flashing package (${LEN} bytes) at 0x40000 (${NE} x $((ES / 1024)) KB blocks)..."
flash_erase "$MTD" "$PKG_OFF" "$NE"
mtd_debug write "$MTD" "$PKG_OFF" "$LEN" "$PKG_PATH"
mtd_debug read "$MTD" "$PKG_OFF" "$LEN" "${W}/pkg_read.bin" >/dev/null
cmp -s "$PKG_PATH" "${W}/pkg_read.bin" || die "Package readback mismatch"
echo "   package readback: IDENTICAL"

sync
echo "=== DONE! Power off, remove the SD card, and power on to boot from NVMe. ==="
