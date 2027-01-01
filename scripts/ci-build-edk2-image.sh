#!/usr/bin/env bash
set -euo pipefail

# Build an EDK2 UEFI .img.xz alongside the U-Boot .img.xz produced by ci-customize-image.sh.
# Supported BOARD_DIR values: orangepi-4-pro, radxa-a7a

: "${BOARD_DIR:?BOARD_DIR is required}"
: "${BOARD_NAME:?BOARD_NAME is required}"
: "${IMG_PREFIX:?IMG_PREFIX is required}"
: "${RELEASE:?RELEASE is required}"
: "${FLAVOUR:?FLAVOUR is required}"

case "$BOARD_DIR" in
  orangepi-4-pro)
    EDK2_DSC="Platform/OrangePi/OrangePi4ProPkg/OrangePi4Pro.dsc"
    EDK2_FD="Build/OrangePi4Pro/DEBUG_GCC/FV/ORANGEPI4PRO_EFI.fd"
    ;;
  radxa-a7a)
    EDK2_DSC="Platform/Radxa/CubieA7APkg/CubieA7A.dsc"
    EDK2_FD="Build/CubieA7A/DEBUG_GCC/FV/CUBIEA7A_EFI.fd"
    ;;
  *)
    echo "[*] EDK2 not supported for ${BOARD_DIR}; skipping EDK2 image."
    exit 0
    ;;
esac

UBOOT_XZ=$(ls -1 "${IMG_PREFIX}_${RELEASE}_${FLAVOUR}_linux"*.img.xz 2>/dev/null | grep -v -- "-edk2\.img\.xz$" | head -n1 || true)
if [ -z "$UBOOT_XZ" ] && [ "$RELEASE" = "archlinux" ] && [ "$FLAVOUR" = "minimal" ]; then
  UBOOT_XZ=$(ls -1 "${IMG_PREFIX}_archlinux_latest_linux"*.img.xz 2>/dev/null | grep -v -- "-edk2\.img\.xz$" | head -n1 || true)
fi
if [ -z "$UBOOT_XZ" ] || [ ! -f "$UBOOT_XZ" ]; then
  echo "ERROR: Base U-Boot image ${IMG_PREFIX}_${RELEASE}_${FLAVOUR}_linux*.img.xz not found"
  exit 1
fi
EDK2_XZ="${UBOOT_XZ%.img.xz}-edk2.img.xz"
echo "=== Building EDK2 image: ${EDK2_XZ} from ${UBOOT_XZ} ==="

WORKDIR="$(pwd)/_edk2_work"
EDK2_DIR="${WORKDIR}/edk2"
OVERLAY_DIR="${WORKDIR}/edk2-a733"
mkdir -p "$WORKDIR"

# 1. Clone pinned EDK2 + BaseTools + edk2-a733 overlay
if [ ! -d "$EDK2_DIR/.git" ]; then
  git clone --filter=blob:none https://github.com/tianocore/edk2.git "$EDK2_DIR"
fi
git -C "$EDK2_DIR" checkout b03a21a63e
git -C "$EDK2_DIR" submodule update --init --recursive --depth 1
make -C "$EDK2_DIR/BaseTools" -j"$(nproc)"

if [ ! -d "$OVERLAY_DIR/.git" ]; then
  git clone --depth 1 https://github.com/by-ai-for-ai/edk2-a733.git "$OVERLAY_DIR"
fi

mkdir -p "$EDK2_DIR/Platform" "$EDK2_DIR/Silicon"
ln -sfn "$OVERLAY_DIR/Platform/OrangePi" "$EDK2_DIR/Platform/OrangePi"
ln -sfn "$OVERLAY_DIR/Platform/Radxa"    "$EDK2_DIR/Platform/Radxa"
ln -sfn "$OVERLAY_DIR/Silicon/Allwinner" "$EDK2_DIR/Silicon/Allwinner"
ln -sfn "$OVERLAY_DIR/Silicon/Synopsys"  "$EDK2_DIR/Silicon/Synopsys"

for p in "$OVERLAY_DIR"/patches/*.patch; do
  git -C "$EDK2_DIR" apply --check "$p" 2>/dev/null && git -C "$EDK2_DIR" apply "$p" || true
done

# 2. Convert board boot.bmp to 8-bit indexed BMP3 for OrangePiLogoDxe
if [ -f "boards/${BOARD_DIR}/boot.bmp" ]; then
  convert "boards/${BOARD_DIR}/boot.bmp" -colors 256 -type Palette -compress None \
    "BMP3:${OVERLAY_DIR}/Platform/OrangePi/OrangePi4ProPkg/Drivers/OrangePiLogoDxe/Logo.bmp"
fi

# 3. Compile EDK2 FD and patch _ModuleEntryPoint branch at FD offset 4
(
  set +u
  cd "$EDK2_DIR"
  export GCC_AARCH64_PREFIX=aarch64-linux-gnu-
  # shellcheck disable=SC1091
  source edksetup.sh BaseTools
  build -p "$EDK2_DSC" -a AARCH64 -t GCC -b DEBUG
)
test -f "${EDK2_DIR}/${EDK2_FD}"

python3 - "${EDK2_DIR}/${EDK2_FD}" << "PYEOF"
import struct, sys
fd_path = sys.argv[1]
FD_BASE = 0x41000000
BRANCH_PC = FD_BASE + 4
NEEDLE = struct.pack("<II", 0xd2804a0a, 0xd370bd4a)
with open(fd_path, "rb") as f:
    fd = bytearray(f.read())
idx = fd.find(NEEDLE, 0x40000)
if idx < 0:
    sys.exit("ERROR: _ModuleEntryPoint signature not found in FD")
branch_offset = (FD_BASE + idx) - BRANCH_PC
assert branch_offset % 4 == 0
imm26 = (branch_offset >> 2) & 0x3FFFFFF
fd[4:8] = struct.pack("<I", 0x14000000 | imm26)
with open(fd_path, "wb") as f:
    f.write(fd)
print(f"Patched FD entry branch -> offset {idx:#x}")
PYEOF

# 4. Pack TOC1 edk2-boot_package.fex using board boot_package.fex (ATF/SCP) + stub
python3 - "${OVERLAY_DIR}/tools/spi-release" "boards/${BOARD_DIR}/bootloader/boot_package.fex" "${EDK2_DIR}/${EDK2_FD}" "${WORKDIR}/edk2-boot_package.fex" << "PYEOF"
import hashlib, os, struct, sys
spi_dir, ref_pkg, fd_path, out_pkg = sys.argv[1:5]
sys.path.insert(0, spi_dir)
import mkpackage

ref = open(ref_pkg, "rb").read()
header, items, _, _ = mkpackage.parse_package(ref)
names = [n for n, _, _ in items]
assert names == ["u-boot", "monitor", "scp"], f"Unexpected TOC1 items: {names}"
fd = open(fd_path, "rb").read()
edk2_item = mkpackage.build_edk2_item(fd, items[0][2], None)
pkg = mkpackage.build_package(header, [(items[0][0], items[0][1], edk2_item), items[1], items[2]])

h2, it2, valid2, stored2 = mkpackage.parse_package(pkg)
assert mkpackage.add_sum(pkg, 0x14, valid2) == stored2
it = it2[0][2]
assert struct.unpack_from("<I", it, 0)[0] >> 24 == 0x14
assert mkpackage.add_sum(it, 0x0C, struct.unpack_from("<I", it, 0x14)[0]) == struct.unpack_from("<I", it, 0x0C)[0]
assert it[0x10000:0x10000 + len(fd)] == fd
open(out_pkg, "wb").write(pkg)
print(f"Gate B PASS: {out_pkg} ({len(pkg):#x} bytes, sha256={hashlib.sha256(pkg).hexdigest()})")
PYEOF

# 5. Build GRUB arm64-efi image
GRUB_MOD_DIR="/usr/lib/grub/arm64-efi"
if [ ! -d "$GRUB_MOD_DIR" ]; then
  curl -fsSL http://ports.ubuntu.com/ubuntu-ports/dists/noble-updates/main/binary-arm64/Packages.gz -o "${WORKDIR}/Packages-upd.gz"
  GRUB_DEB_PATH=$(zcat "${WORKDIR}/Packages-upd.gz" | awk '/^Package: grub-efi-arm64-bin$/{f=1} f && /^Filename:/{print $2; f=0}')
  if [ -z "$GRUB_DEB_PATH" ]; then
    curl -fsSL http://ports.ubuntu.com/ubuntu-ports/dists/noble/main/binary-arm64/Packages.gz -o "${WORKDIR}/Packages-rel.gz"
    GRUB_DEB_PATH=$(zcat "${WORKDIR}/Packages-rel.gz" | awk '/^Package: grub-efi-arm64-bin$/{f=1} f && /^Filename:/{print $2; f=0}')
  fi
  [ -n "$GRUB_DEB_PATH" ] || { echo "ERROR: Could not locate grub-efi-arm64-bin .deb"; exit 1; }
  curl -fsSL "http://ports.ubuntu.com/ubuntu-ports/${GRUB_DEB_PATH}" -o "${WORKDIR}/grub-efi-arm64-bin.deb"
  rm -rf "${WORKDIR}/grub_pkg"
  dpkg-deb -x "${WORKDIR}/grub-efi-arm64-bin.deb" "${WORKDIR}/grub_pkg"
  GRUB_MOD_DIR="${WORKDIR}/grub_pkg/usr/lib/grub/arm64-efi"
fi
grub-mkimage -d "$GRUB_MOD_DIR" -O arm64-efi -o "${WORKDIR}/BOOTAA64.EFI" -p /EFI/BOOT \
  part_gpt part_msdos fat ext2 normal linux boot configfile search search_fs_uuid echo test

# 6. Repack U-Boot image -> 2-partition EDK2 image (p1: 128M FAT32 ESP, p2: ext4 rootfs)
UBOOT_IMG="${WORKDIR}/uboot.img"
EDK2_IMG="${WORKDIR}/edk2.img"
xz -dc "$UBOOT_XZ" > "$UBOOT_IMG"

read -r P1_START P1_SIZE < <(sfdisk -J "$UBOOT_IMG" | python3 -c 'import json,sys; p=json.load(sys.stdin)["partitiontable"]["partitions"][0]; print(p["start"], p["size"])')
ESP_SECTORS=$((128 * 1024 * 2)) # 128 MiB = 262144 sectors
P2_START=$((P1_START + ESP_SECTORS))
TOTAL_BYTES=$(( (P2_START + P1_SIZE + 2048) * 512 ))

truncate -s "$TOTAL_BYTES" "$EDK2_IMG"
dd if="$UBOOT_IMG" of="$EDK2_IMG" bs=512 count="$P1_START" conv=notrunc status=none
dd if="${WORKDIR}/edk2-boot_package.fex" of="$EDK2_IMG" bs=512 seek=32800 conv=notrunc status=none
dd if="$UBOOT_IMG" of="$EDK2_IMG" bs=512 skip="$P1_START" seek="$P2_START" count="$P1_SIZE" conv=notrunc status=none

sfdisk "$EDK2_IMG" << SFEOF
label: dos
unit: sectors

1 : start=${P1_START}, size=${ESP_SECTORS}, type=ef, bootable
2 : start=${P2_START}, size=${P1_SIZE}, type=83
SFEOF

LOOP_DEV=$(sudo losetup -fP --show "$EDK2_IMG")
MNT_ESP="${WORKDIR}/mnt_esp"
MNT_ROOT="${WORKDIR}/mnt_root"
mkdir -p "$MNT_ESP" "$MNT_ROOT"
cleanup() {
  sudo umount "$MNT_ESP" 2>/dev/null || true
  sudo umount "$MNT_ROOT" 2>/dev/null || true
  sudo losetup -d "$LOOP_DEV" 2>/dev/null || true
  rm -rf "$UBOOT_IMG" "$EDK2_IMG"
}
trap cleanup EXIT

sudo mkfs.vfat -F 32 -n EFI "${LOOP_DEV}p1"
sudo mount "${LOOP_DEV}p1" "$MNT_ESP"
sudo mount "${LOOP_DEV}p2" "$MNT_ROOT"

ROOT_UUID=$(sudo blkid -s UUID -o value "${LOOP_DEV}p2")
ROOT_PARTUUID=$(sudo blkid -s PARTUUID -o value "${LOOP_DEV}p2")
VMLINUX_FILE=$(cd "${MNT_ROOT}/boot" && ls -1 vmlinux-* | head -n1)
INITRD_FILE=$(cd "${MNT_ROOT}/boot" && ls -1 initrd.img-* 2>/dev/null | head -n1 || true)
APPEND_LINE=$(grep -m1 "^[[:space:]]*append " "${MNT_ROOT}/boot/extlinux/extlinux.conf" | sed -E "s/^[[:space:]]*append //")
if [ -n "$ROOT_PARTUUID" ]; then
  APPEND_LINE=$(echo "$APPEND_LINE" | sed -E "s|root=PARTUUID=[^[:space:]]+|root=PARTUUID=${ROOT_PARTUUID}|g; s|root=/dev/mmcblk0p1|root=PARTUUID=${ROOT_PARTUUID}|g")
fi
KVER_TITLE=$(echo "$VMLINUX_FILE" | sed "s/^vmlinux-//")

# Ensure fstab points root to p2 when moving from 1-partition U-Boot to 2-partition EDK2
if [ -f "${MNT_ROOT}/etc/fstab" ]; then
  sudo sed -i -E "s|^/dev/mmcblk0p1([[:space:]]+/[[:space:]])|/dev/mmcblk0p2\1|" "${MNT_ROOT}/etc/fstab"
fi

sudo mkdir -p "${MNT_ESP}/EFI/BOOT"
sudo cp -f "${WORKDIR}/BOOTAA64.EFI" "${MNT_ESP}/EFI/BOOT/BOOTAA64.EFI"
sudo cp -f "${MNT_ROOT}/boot/${VMLINUX_FILE}" "${MNT_ESP}/${VMLINUX_FILE}"
if [ -n "$INITRD_FILE" ] && [ -f "${MNT_ROOT}/boot/${INITRD_FILE}" ]; then
  sudo cp -f "${MNT_ROOT}/boot/${INITRD_FILE}" "${MNT_ESP}/${INITRD_FILE}"
fi
sudo cp -f "${MNT_ROOT}/boot/board.dtb" "${MNT_ESP}/board.dtb"

{
  echo "set timeout=3"
  echo "set default=0"
  echo ""
  echo "menuentry \"${BOARD_NAME} - Linux ${KVER_TITLE} (EDK2 UEFI)\" {"
  # Keep arm64 machine_restart() from hanging in the EDK2 ResetSystem path so
  # the sunxi_reboot_fix watchdog restart handler can run instead.
  echo "    linux /${VMLINUX_FILE} ${APPEND_LINE} video=efifb:off deferred_probe_timeout=5 noresume efi=noruntime"
  if [ -n "$INITRD_FILE" ] && [ -f "${MNT_ROOT}/boot/${INITRD_FILE}" ]; then
    echo "    initrd /${INITRD_FILE}"
  fi
  echo "    devicetree /board.dtb"
  echo "}"
} | sudo tee "${MNT_ESP}/EFI/BOOT/grub.cfg" >/dev/null

sync
sudo umount "$MNT_ESP"
sudo umount "$MNT_ROOT"
sudo losetup -d "$LOOP_DEV"
LOOP_DEV=""

xz -T0 -c "$EDK2_IMG" > "$EDK2_XZ"
sha256sum "$EDK2_XZ" > "${EDK2_XZ}.sha256"
echo "=== EDK2 image ready: ${EDK2_XZ} ==="
ls -lh "$EDK2_XZ" "${EDK2_XZ}.sha256"
