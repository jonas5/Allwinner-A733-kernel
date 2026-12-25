#!/usr/bin/env bash
set -euo pipefail

ZFS_VER="2.4.5"
ZFS_URL="https://github.com/openzfs/zfs/releases/download/zfs-${ZFS_VER}/zfs-${ZFS_VER}.tar.gz"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_FILE="${SCRIPT_DIR}/zfs-${ZFS_VER}-linux-7.4.patch"
KVER="${1:-$(uname -r)}"
SRC_DIR="/usr/src/zfs-${ZFS_VER}"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Error: run as root" >&2
    exit 1
fi

if [[ ! -f "${PATCH_FILE}" ]]; then
    echo "Error: patch not found at ${PATCH_FILE}" >&2
    exit 1
fi

KBUILD="/lib/modules/${KVER}/build"
if [[ ! -d "${KBUILD}" ]]; then
    echo "Error: kernel headers not found at ${KBUILD}" >&2
    exit 1
fi

echo "==> Installing build dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends \
    dkms build-essential gawk curl ca-certificates patch file \
    bc bison flex libelf-dev libssl-dev zlib1g-dev uuid-dev \
    libblkid-dev libudev-dev libattr1-dev

# Ensure kernel header host tools (fixdep/modpost) match the running arch
if [[ -f "${KBUILD}/scripts/mod/modpost" ]]; then
    if ! file "${KBUILD}/scripts/mod/modpost" | grep -qi "ARM aarch64"; then
        echo "==> Rebuilding kernel header host scripts for aarch64..."
        make -C "${KBUILD}" -j"$(nproc)" scripts_basic scripts/mod
    fi
fi

# Clean up any previous zfs-2.4.5 DKMS entry
if dkms status -m zfs -v "${ZFS_VER}" | grep -q "zfs"; then
    echo "==> Removing existing zfs/${ZFS_VER} DKMS entry..."
    dkms remove -m zfs -v "${ZFS_VER}" --all || true
fi
rm -rf "${SRC_DIR}"
mkdir -p "${SRC_DIR}"

TARBALL="${ZFS_TARBALL:-/tmp/zfs-${ZFS_VER}.tar.gz}"
if [[ ! -f "${TARBALL}" ]]; then
    echo "==> Downloading OpenZFS ${ZFS_VER}..."
    curl -fsSL -o "${TARBALL}" "${ZFS_URL}"
fi

echo "==> Extracting and patching OpenZFS ${ZFS_VER} for Linux 7.4..."
tar -xzf "${TARBALL}" -C "${SRC_DIR}" --strip-components=1
patch -d "${SRC_DIR}" -p1 < "${PATCH_FILE}"

echo "==> Generating dkms.conf..."
(cd "${SRC_DIR}" && ./scripts/dkms.mkconf -n zfs -v "${ZFS_VER}" -c /etc/sysconfig/zfs -f dkms.conf)

echo "==> Building and installing zfs/${ZFS_VER} via DKMS for ${KVER}..."
dkms add -m zfs -v "${ZFS_VER}"
dkms build -m zfs -v "${ZFS_VER}" -k "${KVER}"
dkms install -m zfs -v "${ZFS_VER}" -k "${KVER}"
depmod -a "${KVER}"

if [[ "${KVER}" == "$(uname -r)" ]]; then
    modprobe zfs
    echo "==> ZFS loaded successfully:"
    cat /sys/module/zfs/version
fi

echo "==> Done. Install userspace tools if needed: apt-get install -y zfsutils-linux"
