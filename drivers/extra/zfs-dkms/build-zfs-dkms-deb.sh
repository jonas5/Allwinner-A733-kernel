#!/usr/bin/env bash
set -euo pipefail

ZFS_VER="2.4.5"
ZFS_URL="https://github.com/openzfs/zfs/releases/download/zfs-${ZFS_VER}/zfs-${ZFS_VER}.tar.gz"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_FILE="${SCRIPT_DIR}/zfs-${ZFS_VER}-linux-7.4.patch"
OUT_DIR="${1:-.}"
mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"

BOARD_TAG="${BOARD_DIR:-sun60iw2}"
DISTRO_TAG="${RELEASE:-generic}"
FLAVOUR_TAG="${FLAVOUR:-default}"
KVER_TAG="${KVER:-$(uname -r)}"
KDIR="${KDIR:-}"
CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"

DEB_TAG="${BOARD_TAG}.${DISTRO_TAG}.${FLAVOUR_TAG}.${KVER_TAG}"
DEB_VER="${ZFS_VER}-1+${DEB_TAG}"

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

echo "[*] Extracting OpenZFS ${ZFS_VER}..."
tar -xzf "${TARBALL}" -C "${SRC_DIR}" --strip-components=1
if [[ -f "${PATCH_FILE}" ]]; then
    echo "[*] Applying Linux 7.4 compatibility patch..."
    patch -d "${SRC_DIR}" -p1 -s < "${PATCH_FILE}"
fi

# 1. Build pre-compiled binary zfs-modules .deb if KDIR is provided
if [[ -n "${KDIR}" && -d "${KDIR}" ]]; then
    echo "[*] Cross-compiling OpenZFS ${ZFS_VER} modules for ${BOARD_TAG} (${DISTRO_TAG}/${FLAVOUR_TAG}, kernel ${KVER_TAG})..."
    BUILD_SRC="${WORK_DIR}/kbuild"
    cp -a "${SRC_DIR}" "${BUILD_SRC}"
    (
        cd "${BUILD_SRC}"
        ./configure             --host=aarch64-linux-gnu             --with-config=kernel             --with-linux="${KDIR}"             --with-linux-obj="${KDIR}"             ARCH=arm64             CROSS_COMPILE="${CROSS_COMPILE}" >/dev/null
        make -C module -j"$(nproc)" ARCH=arm64 CROSS_COMPILE="${CROSS_COMPILE}"
    )

    MOD_ROOT="${WORK_DIR}/modpkg"
    MOD_DEST="${MOD_ROOT}/lib/modules/${KVER_TAG}/extra"
    mkdir -p "${MOD_DEST}" "${MOD_ROOT}/DEBIAN"
    STRIP_BIN="$(command -v "${CROSS_COMPILE}strip" || command -v aarch64-linux-gnu-strip || true)"
    while IFS= read -r -d "" ko; do
        [[ -n "${STRIP_BIN}" ]] && "${STRIP_BIN}" --strip-debug "${ko}" || true
        install -p -m 644 "${ko}" "${MOD_DEST}/"
    done < <(find "${BUILD_SRC}/module" -type f -name "*.ko" -print0)

    cat << MOD_CTRL > "${MOD_ROOT}/DEBIAN/control"
Package: zfs-modules-${BOARD_TAG}-${DISTRO_TAG}-${FLAVOUR_TAG}
Version: ${DEB_VER}
Architecture: arm64
Maintainer: Allwinner-A733-kernel <noreply@github.com>
Section: kernel
Priority: optional
Provides: zfs-modules
Description: Prebuilt OpenZFS ${ZFS_VER} kernel modules for ${BOARD_TAG} (${DISTRO_TAG} ${FLAVOUR_TAG}, ${KVER_TAG})
 Compiled directly against the exact ${KVER_TAG} kernel tree and Module.symvers.
MOD_CTRL

    cat << MOD_POSTINST > "${MOD_ROOT}/DEBIAN/postinst"
#!/bin/sh
set -e
depmod -a "${KVER_TAG}" || true
exit 0
MOD_POSTINST
    chmod 0755 "${MOD_ROOT}/DEBIAN/postinst"

    MOD_DEB="${OUT_DIR}/zfs-modules-${BOARD_TAG}-${DISTRO_TAG}-${FLAVOUR_TAG}_${ZFS_VER}-${KVER_TAG}_arm64.deb"
    dpkg-deb --build --root-owner-group "${MOD_ROOT}" "${MOD_DEB}"
    echo "[✓] Built ${MOD_DEB}"
fi

# 2. Also build the per-target tagged DKMS source .deb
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
Description: OpenZFS ${ZFS_VER} kernel modules (DKMS) for ${BOARD_TAG} (${DISTRO_TAG} ${FLAVOUR_TAG}, ${KVER_TAG})
 Ready-to-install OpenZFS ${ZFS_VER} DKMS source package for Allwinner A733 (sun60iw2).
CONTROL_EOF

cat << 'POSTINST_EOF' > "${PKG_ROOT}/DEBIAN/postinst"
#!/bin/sh
set -e

NAME=zfs
VERSION=2.4.5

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
