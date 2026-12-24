#!/usr/bin/env bash
set -euo pipefail

ZFS_VER="2.4.5"
DEB_VER="${ZFS_VER}-1+linux7.4"
ZFS_URL="https://github.com/openzfs/zfs/releases/download/zfs-${ZFS_VER}/zfs-${ZFS_VER}.tar.gz"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_FILE="${SCRIPT_DIR}/zfs-${ZFS_VER}-linux-7.4.patch"
OUT_DIR="${1:-.}"
mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"

if [[ ! -f "${PATCH_FILE}" ]]; then
    echo "Error: patch not found at ${PATCH_FILE}" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d /tmp/zfs-dkms-deb.XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT

TARBALL="${ZFS_TARBALL:-/tmp/zfs-${ZFS_VER}.tar.gz}"
if [[ ! -f "${TARBALL}" ]]; then
    echo "[*] Downloading OpenZFS ${ZFS_VER}..."
    curl -fsSL --retry 3 -o "${WORK_DIR}/zfs-${ZFS_VER}.tar.gz" "${ZFS_URL}"
    TARBALL="${WORK_DIR}/zfs-${ZFS_VER}.tar.gz"
fi

PKG_ROOT="${WORK_DIR}/pkg"
SRC_DIR="${PKG_ROOT}/usr/src/zfs-${ZFS_VER}"
mkdir -p "${SRC_DIR}" "${PKG_ROOT}/DEBIAN"

echo "[*] Extracting and patching OpenZFS ${ZFS_VER} for Linux 7.4..."
tar -xzf "${TARBALL}" -C "${SRC_DIR}" --strip-components=1
patch -d "${SRC_DIR}" -p1 -s < "${PATCH_FILE}"

echo "[*] Generating dkms.conf..."
(cd "${SRC_DIR}" && ./scripts/dkms.mkconf -n zfs -v "${ZFS_VER}" -c /etc/sysconfig/zfs -f dkms.conf)

cat << CONTROL_EOF > "${PKG_ROOT}/DEBIAN/control"
Package: zfs-dkms
Version: ${DEB_VER}
Architecture: all
Maintainer: Allwinner-A733-kernel <noreply@github.com>
Section: kernel
Priority: optional
Depends: dkms, build-essential, gawk, bc, bison, flex, libelf-dev, libssl-dev, zlib1g-dev, uuid-dev, libblkid-dev, libudev-dev, libattr1-dev, file
Provides: zfs-modules
Conflicts: zfs-dkms
Replaces: zfs-dkms
Description: OpenZFS ${ZFS_VER} kernel modules (DKMS) patched for Linux 7.4
 Ready-to-install OpenZFS ${ZFS_VER} DKMS source package with Linux 7.4
 VFS/MM/modpost compatibility patches for Allwinner A733 (sun60iw2).
CONTROL_EOF

cat << 'POSTINST_EOF' > "${PKG_ROOT}/DEBIAN/postinst"
#!/bin/sh
set -e

NAME=zfs
VERSION=2.4.5

# Ensure cross-compiled linux-headers host scripts match native aarch64
for kdir in /lib/modules/*/build; do
    [ -d "$kdir" ] || continue
    if [ -f "$kdir/scripts/mod/modpost" ]; then
        if ! file "$kdir/scripts/mod/modpost" | grep -qi "ARM aarch64"; then
            echo "Rebuilding kernel header host scripts in $kdir for aarch64..."
            make -C "$kdir" -j"$(nproc)" scripts_basic scripts/mod >/dev/null 2>&1 || true
        fi
    fi
done

case "$1" in
    configure)
        if [ -x /usr/lib/dkms/common.postinst ]; then
            /usr/lib/dkms/common.postinst "$NAME" "$VERSION" "" "" "$@"
        else
            dkms add -m "$NAME" -v "$VERSION" || true
            dkms build -m "$NAME" -v "$VERSION" || true
            dkms install -m "$NAME" -v "$VERSION" || true
        fi
        ;;
esac

exit 0
POSTINST_EOF
chmod 0755 "${PKG_ROOT}/DEBIAN/postinst"

cat << 'PRERM_EOF' > "${PKG_ROOT}/DEBIAN/prerm"
#!/bin/sh
set -e

NAME=zfs
VERSION=2.4.5

case "$1" in
    remove|upgrade|deconfigure)
        if command -v dkms >/dev/null 2>&1; then
            dkms remove -m "$NAME" -v "$VERSION" --all || true
        fi
        ;;
esac

exit 0
PRERM_EOF
chmod 0755 "${PKG_ROOT}/DEBIAN/prerm"

DEB_PATH="${OUT_DIR}/zfs-dkms_${DEB_VER}_all.deb"
dpkg-deb --build --root-owner-group "${PKG_ROOT}" "${DEB_PATH}"
echo "[✓] Built ${DEB_PATH}"
