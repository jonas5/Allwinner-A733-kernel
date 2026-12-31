#!/usr/bin/env bash
# Install prebuilt Allwinner A733 Cedar zero-copy POC binaries (VLC + Mesa 26.3.0)
# POC behavior: <=1080p = full RGB direct NV12 scanout; >1080p (2K/4K) = Red-only + centered watermark + FPS HUD.
set -euo pipefail

MNT="${1:?Usage: ci-install-cedar-poc.sh <rootfs_mnt> <board_user>}"
BOARD_USER="${2:-orangepi}"
SRC="overlay/cedar-poc"

if [[ ! -d "${SRC}" ]]; then
  echo "[!] ${SRC} not found; skipping Cedar POC binary install"
  exit 0
fi

echo "[*] Installing VLC + Cedar zero-copy POC binaries (no source) into ${MNT}..."

sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq || true
  apt-get install -y --no-install-recommends \
    vlc vlc-plugin-base ffmpeg wlr-randr waybar dbus-x11 \
    || true
"

# Copy prebuilt stripped libraries & VLC plugins
sudo mkdir -p \
  "${MNT}/opt/ffmpeg-cedar/lib" \
  "${MNT}/opt/mesa-26.3.0/usr/lib/aarch64-linux-gnu" \
  "${MNT}/opt/mesa-26.3.0/usr/share/vulkan/icd.d" \
  "${MNT}/usr/lib/aarch64-linux-gnu/vlc/plugins/codec" \
  "${MNT}/usr/lib/aarch64-linux-gnu/vlc/plugins/video_output" \
  "${MNT}/usr/local/bin" \
  "${MNT}/usr/share/applications" \
  "${MNT}/etc/skel/Desktop" \
  "${MNT}/home/${BOARD_USER}/Desktop" \
  "${MNT}/etc/skel/.config/waybar-fps" \
  "${MNT}/home/${BOARD_USER}/.config/waybar-fps"

sudo cp -af "${SRC}/opt/ffmpeg-cedar/lib/." "${MNT}/opt/ffmpeg-cedar/lib/"
sudo cp -af "${SRC}/opt/mesa-26.3.0/usr/lib/aarch64-linux-gnu/." "${MNT}/opt/mesa-26.3.0/usr/lib/aarch64-linux-gnu/"
sudo cp -af "${SRC}/usr/lib/aarch64-linux-gnu/vlc/plugins/codec/." "${MNT}/usr/lib/aarch64-linux-gnu/vlc/plugins/codec/"
sudo cp -af "${SRC}/usr/lib/aarch64-linux-gnu/vlc/plugins/video_output/." "${MNT}/usr/lib/aarch64-linux-gnu/vlc/plugins/video_output/"
sudo install -m 0755 "${SRC}/usr/local/bin/vlc-cedar" "${MNT}/usr/local/bin/vlc-cedar"
sudo install -m 0755 "${SRC}/usr/share/applications/vlc-cedar.desktop" "${MNT}/usr/share/applications/vlc-cedar.desktop"
sudo install -m 0755 "${SRC}/usr/share/applications/vlc-cedar.desktop" "${MNT}/etc/skel/Desktop/vlc-cedar.desktop"
sudo install -m 0755 "${SRC}/usr/share/applications/vlc-cedar.desktop" "${MNT}/home/${BOARD_USER}/Desktop/vlc-cedar.desktop"

sudo cp -af "${SRC}/etc/skel/.config/waybar-fps/." "${MNT}/etc/skel/.config/waybar-fps/"
sudo cp -af "${SRC}/etc/skel/.config/waybar-fps/." "${MNT}/home/${BOARD_USER}/.config/waybar-fps/"
sudo chmod 0755 "${MNT}/etc/skel/.config/waybar-fps/fps.py" "${MNT}/home/${BOARD_USER}/.config/waybar-fps/fps.py"

# Adjust user paths in vlc-cedar launcher for target BOARD_USER
sudo sed -i "s|/home/bananapi|/home/${BOARD_USER}|g" "${MNT}/usr/local/bin/vlc-cedar"

# PowerVR Vulkan ICD pointing to local Mesa 26.3.0 path
sudo tee "${MNT}/opt/mesa-26.3.0/usr/share/vulkan/icd.d/powervr_mesa_icd.json" >/dev/null << "JSON"
{
    "ICD": {
        "api_version": "1.3.0",
        "library_path": "/opt/mesa-26.3.0/usr/lib/aarch64-linux-gnu/libvulkan_powervr_mesa.so"
    },
    "file_format_version": "1.0.0"
}
JSON

# Register dynamic libraries & VLC plugin cache
sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
  chown -R ${BOARD_USER}:${BOARD_USER} /home/${BOARD_USER}/Desktop /home/${BOARD_USER}/.config/waybar-fps 2>/dev/null || true
  ldconfig /opt/ffmpeg-cedar/lib 2>/dev/null || true
  if [ -x /usr/lib/aarch64-linux-gnu/vlc/vlc-cache-gen ]; then
    /usr/lib/aarch64-linux-gnu/vlc/vlc-cache-gen /usr/lib/aarch64-linux-gnu/vlc/plugins || true
  fi
  apt-get clean || true
"

echo "[✓] VLC Cedar zero-copy POC binaries & desktop icon installed into ${MNT}"
