#!/usr/bin/env bash
# ==============================================================================
# Install GleamOS Liquid Glass UI + labwc Wayland Desktop (Waybar, Wofi start
# menu, Foot terminal, XWayland, rounded GleamGlass theme, boot.bmp background)
# into a Debian (trixie/bookworm) arm64 rootfs.
# ==============================================================================
set -euo pipefail

MNT="${1:-}"
BOARD_USER="${2:-bananapi}"
BOARD_DIR="${3:-}"
GLEAM_REPO="${GLEAM_REPO:-https://github.com/Spidermonkey1234/gleam-os.git}"
GLEAM_REF="${GLEAM_REF:-main}"

if [[ -z "${MNT}" || ! -d "${MNT}" ]]; then
    echo "Usage: $0 <mounted-rootfs-dir> [board-user]" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d /tmp/gleam-os-src.XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT

echo "[*] Cloning GleamOS (${GLEAM_REF}) from ${GLEAM_REPO}..."
git clone --depth 1 --branch "${GLEAM_REF}" "${GLEAM_REPO}" "${WORK_DIR}/gleam-os"

sudo rm -rf "${MNT}/tmp/gleam-build"
sudo mkdir -p "${MNT}/tmp/gleam-build"
sudo cp -a "${WORK_DIR}/gleam-os/src/." "${MNT}/tmp/gleam-build/"
sudo sed -i "s/\r$//" "${MNT}/tmp/gleam-build/"*.c "${MNT}/tmp/gleam-build/Makefile"

echo "[*] Installing Wayland desktop & GTK3 build deps..."
MOUNTED_DEV=0
if ! mountpoint -q "${MNT}/dev"; then
    sudo mount --bind /dev "${MNT}/dev"
    MOUNTED_DEV=1
fi
sudo chroot "${MNT}" /bin/bash -euo pipefail -c '
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -o Acquire::Retries=3
    COMPOSITOR=labwc
    if ! apt-cache show labwc >/dev/null 2>&1; then
        echo "[!] labwc not available in this suite (e.g. Debian bookworm); falling back to sway"
        COMPOSITOR=sway
    fi
    apt-get install -y --no-install-recommends \
        "${COMPOSITOR}" xwayland waybar wofi foot wlr-randr swaybg pavucontrol python3-pil chromium \
        build-essential pkg-config libgtk-3-0 libglib2.0-0 libgtk-3-dev libglib2.0-dev
'
if [[ "${MOUNTED_DEV}" -eq 1 ]]; then
    sudo umount "${MNT}/dev" || true
fi

echo "[*] Compiling GleamOS native C binaries for arm64..."
sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
    cd /tmp/gleam-build
    make -j\"\$(nproc)\"
    mkdir -p /usr/libexec/cutefish-compat /usr/local/bin
    for bin in gleamd gleam-glass-ui gleam-store-ui gleam-update-ui gleam-webapps-ui \
               gleam-boot-ui gleam-bench-ui gleam-welcome-ui; do
        if [[ -f \"\${bin}\" ]]; then
            strip \"\${bin}\" || true
            install -m 0755 \"\${bin}\" \"/usr/libexec/cutefish-compat/\${bin}\"
            ln -sf \"/usr/libexec/cutefish-compat/\${bin}\" \"/usr/local/bin/\${bin}\"
        fi
    done
"

echo "[*] Applying GleamOS theme, boot.bmp background/login, and sysctl overlays..."
if [[ -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" ]]; then
    sudo mkdir -p "${MNT}/etc/skel/.config/gtk-3.0" "${MNT}/home/${BOARD_USER}/.config/gtk-3.0"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" "${MNT}/etc/skel/.config/gtk-3.0/settings.ini"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" "${MNT}/home/${BOARD_USER}/.config/gtk-3.0/settings.ini"
fi

if [[ -f "${WORK_DIR}/gleam-os/system/etc/sysctl.d/99-cutefish-flow-lightweight.conf" ]]; then
    sudo mkdir -p "${MNT}/etc/sysctl.d"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/sysctl.d/99-cutefish-flow-lightweight.conf" "${MNT}/etc/sysctl.d/99-gleam-lightweight.conf"
fi

if [[ -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" ]]; then
    sudo mkdir -p "${MNT}/usr/share/pixmaps"
    sudo cp -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" "${MNT}/usr/share/pixmaps/gleam-os.png"
fi

# Convert board boot.bmp -> /usr/share/backgrounds/gleam-boot.png for desktop & login screen
BG_PATH="/usr/share/backgrounds/gleam-boot.png"
sudo mkdir -p "${MNT}/usr/share/backgrounds"
BMP_IN_ROOTFS=""
if [[ -f "${MNT}/boot/boot.bmp" ]]; then
    BMP_IN_ROOTFS="/boot/boot.bmp"
elif [[ -n "${BOARD_DIR}" && -f "boards/${BOARD_DIR}/boot.bmp" ]]; then
    sudo cp -f "boards/${BOARD_DIR}/boot.bmp" "${MNT}/tmp/gleam-boot-src.bmp"
    BMP_IN_ROOTFS="/tmp/gleam-boot-src.bmp"
fi
if [[ -n "${BMP_IN_ROOTFS}" ]]; then
    sudo chroot "${MNT}" python3 -c "from PIL import Image; Image.open(\"${BMP_IN_ROOTFS}\").convert(\"RGB\").save(\"${BG_PATH}\", \"PNG\")"
    sudo rm -f "${MNT}/tmp/gleam-boot-src.bmp"
elif [[ -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" ]]; then
    sudo cp -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" "${MNT}${BG_PATH}"
fi
if [[ -f "${MNT}${BG_PATH}" ]]; then
    sudo chmod 0644 "${MNT}${BG_PATH}"
    echo "[✓] Installed Wayland/LightDM background: ${BG_PATH} ($(sudo ls -lh "${MNT}${BG_PATH}" | awk "{print \$5}"))"
else
    echo "[!] Warning: ${BG_PATH} was not created" >&2
fi

# Apply boot.bmp background to LightDM login screen (slick-greeter & gtk-greeter)
if [[ -d "${MNT}/etc/lightdm" ]]; then
    sudo tee "${MNT}/etc/lightdm/slick-greeter.conf" >/dev/null << LDM_BG_EOF
[Greeter]
background=${BG_PATH}
draw-user-backgrounds=false
draw-grid=false
LDM_BG_EOF
    if [[ -f "${MNT}/etc/lightdm/lightdm-gtk-greeter.conf" ]]; then
        sudo sed -i "s|^#*background=.*|background=${BG_PATH}|" "${MNT}/etc/lightdm/lightdm-gtk-greeter.conf"
        grep -q "^background=" "${MNT}/etc/lightdm/lightdm-gtk-greeter.conf" || \
            echo "background=${BG_PATH}" | sudo tee -a "${MNT}/etc/lightdm/lightdm-gtk-greeter.conf" >/dev/null
    fi
fi

# Build GleamGlass labwc theme with rounded corners & colored window buttons (min/max/close)
THEME_DIR="${MNT}/usr/share/themes/GleamGlass/openbox-3"
sudo mkdir -p "${THEME_DIR}"
sudo tee "${THEME_DIR}/themerc" >/dev/null << 'TH_EOF'
window.active.title.bg.color: #162032
window.inactive.title.bg.color: #0f172a
window.active.label.text.color: #f8fafc
window.inactive.label.text.color: #94a3b8
window.active.border.color: #334155
window.inactive.border.color: #1e293b
border.width: 1
padding.width: 10
padding.height: 6
window.label.text.justify: center
window.button.width: 24
window.button.height: 24
window.active.button.unpressed.image.color: #f8fafc
window.inactive.button.unpressed.image.color: #64748b
TH_EOF

# Colored SVG buttons: Close (coral red), Maximize (green), Minimize (amber)
sudo tee "${THEME_DIR}/close-active.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#ff5f57" stroke="#e0443e" stroke-width="0.6"/>
</svg>
SVG_EOF
sudo tee "${THEME_DIR}/close_hover-active.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#ff5f57" stroke="#e0443e" stroke-width="0.6"/>
  <path d="M5.5 5.5l5 5M10.5 5.5l-5 5" stroke="#4c0002" stroke-width="1.4" stroke-linecap="round"/>
</svg>
SVG_EOF
sudo tee "${THEME_DIR}/max-active.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#28c840" stroke="#1aab29" stroke-width="0.6"/>
</svg>
SVG_EOF
sudo tee "${THEME_DIR}/max_hover-active.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#28c840" stroke="#1aab29" stroke-width="0.6"/>
  <path d="M5 8h6M8 5v6" stroke="#006500" stroke-width="1.4" stroke-linecap="round"/>
</svg>
SVG_EOF
sudo tee "${THEME_DIR}/iconify-active.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#febc2e" stroke="#dea123" stroke-width="0.6"/>
</svg>
SVG_EOF
sudo tee "${THEME_DIR}/iconify_hover-active.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#febc2e" stroke="#dea123" stroke-width="0.6"/>
  <path d="M5 8h6" stroke="#995700" stroke-width="1.4" stroke-linecap="round"/>
</svg>
SVG_EOF
for btn in close max iconify; do
  sudo tee "${THEME_DIR}/${btn}-inactive.svg" >/dev/null << 'SVG_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
  <circle cx="8" cy="8" r="6.5" fill="#475569" stroke="#334155" stroke-width="0.6"/>
</svg>
SVG_EOF
done

# Desktop entry for GleamOS Glass UI (launched from Wofi start menu)
sudo mkdir -p "${MNT}/usr/share/applications"
sudo rm -f "${MNT}/etc/xdg/autostart/gleam-glass-ui.desktop"
sudo tee "${MNT}/usr/share/applications/gleam-glass-ui.desktop" >/dev/null << DESK_EOF
[Desktop Entry]
Type=Application
Name=GleamOS Glass UI
Comment=Lightweight liquid-glass desktop control panel
Exec=/usr/local/bin/gleam-glass-ui
Icon=gleam-os
Terminal=false
Categories=Settings;System;
DESK_EOF

# Configure labwc Wayland desktop (rounded windows, colored buttons, boot.bmp wallpaper, Waybar, Wofi)
echo "[*] Configuring labwc Wayland desktop, Waybar glass bar, and Wofi start menu..."
for TARGET_CFG in "${MNT}/etc/skel/.config" "${MNT}/home/${BOARD_USER}/.config"; do
    sudo mkdir -p "${TARGET_CFG}/labwc" "${TARGET_CFG}/waybar" "${TARGET_CFG}/wofi"

    sudo tee "${TARGET_CFG}/labwc/environment" >/dev/null << 'ENV_EOF'
PVR_I_WANT_A_BROKEN_VULKAN_DRIVER=1
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/powervr_mesa_icd.json
MESA_LOADER_DRIVER_OVERRIDE=zink
MESA_GLES_VERSION_OVERRIDE=3.0
WLR_DRM_DEVICES=/dev/dri/card0
WLR_RENDERER=pixman
XDG_CURRENT_DESKTOP=labwc
ENV_EOF

    sudo tee "${TARGET_CFG}/labwc/rc.xml" >/dev/null << 'RC_EOF'
<?xml version="1.0"?>
<labwc_config>
  <theme>
    <name>GleamGlass</name>
    <cornerRadius>12</cornerRadius>
    <dropShadows>yes</dropShadows>
    <titlebar>
      <layout>icon:iconify,max,close</layout>
      <showTitle>yes</showTitle>
    </titlebar>
  </theme>
  <core>
    <gap>4</gap>
  </core>
</labwc_config>
RC_EOF

    sudo tee "${TARGET_CFG}/labwc/autostart" >/dev/null << AUTO_EOF
wlr-randr --output HDMI-A-1 --mode 1920x1080@60 2>/dev/null || true
if [ -f "${BG_PATH}" ]; then swaybg -i "${BG_PATH}" -m fill >/dev/null 2>&1 & fi
waybar >/dev/null 2>&1 &
waybar -c ~/.config/waybar/dock.jsonc -s ~/.config/waybar/dock.css >/dev/null 2>&1 &
AUTO_EOF

    sudo tee "${TARGET_CFG}/labwc/menu.xml" >/dev/null << 'MENU_EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_menu>
  <menu id="root-menu" label="GleamOS">
    <item label="Applications (Start Menu)">
      <action name="Execute" command="wofi --show drun" />
    </item>
    <item label="Chrome (GPU Accelerated)">
      <action name="Execute" command="/usr/local/bin/google-chrome-hw" />
    </item>
    <item label="Terminal">
      <action name="Execute" command="foot" />
    </item>
    <item label="GleamOS Glass UI">
      <action name="Execute" command="/usr/local/bin/gleam-glass-ui" />
    </item>
    <item label="File Manager">
      <action name="Execute" command="thunar" />
    </item>
    <separator />
    <item label="Reconfigure">
      <action name="Reconfigure" />
    </item>
    <item label="Log Out">
      <action name="Exit" />
    </item>
  </menu>
</openbox_menu>
MENU_EOF

    sudo tee "${TARGET_CFG}/waybar/config.jsonc" >/dev/null << 'WB_EOF'
{
  "layer": "top",
  "position": "top",
  "height": 34,
  "margin-top": 6,
  "margin-left": 10,
  "margin-right": 10,
  "modules-left": ["custom/launcher", "wlr/workspaces"],
  "modules-center": ["clock"],
  "modules-right": ["network", "pulseaudio", "cpu", "memory", "tray", "custom/power"],
  "custom/launcher": {
    "format": "Apps",
    "tooltip": false,
    "on-click": "wofi --show drun"
  },
  "wlr/workspaces": {
    "format": "{name}"
  },
  "clock": {
    "format": "{:%a %b %d  %H:%M}"
  },
  "network": {
    "format-wifi": "WiFi {signalStrength}%",
    "format-ethernet": "LAN",
    "format-disconnected": "Offline"
  },
  "pulseaudio": {
    "format": "Vol {volume}%",
    "on-click": "pavucontrol"
  },
  "cpu": {
    "format": "CPU {usage}%"
  },
  "memory": {
    "format": "RAM {percentage}%"
  },
  "tray": {
    "spacing": 8
  },
  "custom/power": {
    "format": "Power",
    "tooltip": false,
    "on-click": "wofi --show dmenu -p Power <<< $'Reboot\nPower Off\nLog Out' | { read -r c; case \"$c\" in Reboot) systemctl reboot;; \"Power Off\") systemctl poweroff;; \"Log Out\") labwc --exit;; esac; }"
  }
}
WB_EOF

    sudo tee "${TARGET_CFG}/waybar/style.css" >/dev/null << 'CSS_EOF'
* {
  font-family: "Inter", "DejaVu Sans", sans-serif;
  font-size: 13px;
  border: none;
  border-radius: 0;
}
window#waybar {
  background: rgba(15, 23, 42, 0.62);
  color: #f8fafc;
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 14px;
}
#custom-launcher {
  background: rgba(56, 189, 248, 0.24);
  color: #e0f2fe;
  font-weight: 700;
  padding: 0 14px;
  margin: 4px 6px;
  border-radius: 10px;
}
#custom-launcher:hover {
  background: rgba(56, 189, 248, 0.42);
}
#workspaces button {
  padding: 0 10px;
  color: #cbd5e1;
  border-radius: 10px;
  margin: 4px 2px;
}
#workspaces button.active {
  background: rgba(255, 255, 255, 0.18);
  color: #ffffff;
}
#clock, #network, #pulseaudio, #cpu, #memory, #tray, #custom-power {
  padding: 0 10px;
  margin: 4px 2px;
  color: #f1f5f9;
}
#custom-power {
  color: #fca5a5;
  font-weight: 600;
  padding-right: 12px;
}
CSS_EOF

    sudo tee "${TARGET_CFG}/waybar/dock.jsonc" >/dev/null << 'DOCK_EOF'
{
  "layer": "top",
  "position": "bottom",
  "height": 48,
  "margin-bottom": 8,
  "exclusive": false,
  "modules-center": ["custom/dock-apps", "custom/dock-browser", "custom/dock-files", "custom/dock-term", "custom/dock-gleam"],
  "custom/dock-apps": {
    "format": "Apps",
    "tooltip": "Start Menu",
    "on-click": "wofi --show drun"
  },
  "custom/dock-browser": {
    "format": "Browser",
    "tooltip": "Chromium (GPU Accelerated)",
    "on-click": "/usr/local/bin/google-chrome-hw"
  },
  "custom/dock-files": {
    "format": "Files",
    "tooltip": "File Manager",
    "on-click": "thunar"
  },
  "custom/dock-term": {
    "format": "Terminal",
    "tooltip": "Terminal",
    "on-click": "foot"
  },
  "custom/dock-gleam": {
    "format": "Gleam",
    "tooltip": "GleamOS Glass UI Settings",
    "on-click": "/usr/local/bin/gleam-glass-ui"
  }
}
DOCK_EOF

    sudo tee "${TARGET_CFG}/waybar/dock.css" >/dev/null << 'DCSS_EOF'
* {
  font-family: "Inter", "DejaVu Sans", sans-serif;
  font-size: 13px;
  font-weight: 600;
  border: none;
}
window#waybar {
  background: rgba(15, 23, 42, 0.66);
  border: 1px solid rgba(255, 255, 255, 0.18);
  border-radius: 18px;
  padding: 2px 8px;
}
#custom-dock-apps, #custom-dock-browser, #custom-dock-files, #custom-dock-term, #custom-dock-gleam {
  color: #f8fafc;
  background: rgba(255, 255, 255, 0.08);
  border-radius: 12px;
  padding: 6px 14px;
  margin: 5px 4px;
}
#custom-dock-apps:hover, #custom-dock-browser:hover, #custom-dock-files:hover, #custom-dock-term:hover, #custom-dock-gleam:hover {
  background: rgba(56, 189, 248, 0.34);
  color: #ffffff;
}
DCSS_EOF

    sudo tee "${TARGET_CFG}/wofi/style.css" >/dev/null << 'WOFI_EOF'
window {
  background-color: rgba(15, 23, 42, 0.88);
  border: 1px solid rgba(255, 255, 255, 0.18);
  border-radius: 16px;
  padding: 6px;
  font-family: "Inter", "DejaVu Sans", sans-serif;
  color: #f8fafc;
}
#input {
  margin: 10px;
  padding: 9px 14px;
  border-radius: 12px;
  background-color: rgba(30, 41, 59, 0.9);
  color: #ffffff;
  border: 1px solid rgba(56, 189, 248, 0.35);
}
#entry {
  border-radius: 10px;
  padding: 6px 10px;
  margin: 2px 6px;
}
#entry:selected {
  background-color: rgba(56, 189, 248, 0.28);
  border-radius: 10px;
}
WOFI_EOF
done

# Default LightDM autologin to labwc Wayland
if [[ -d "${MNT}/etc/lightdm" ]]; then
    sudo mkdir -p "${MNT}/etc/lightdm/lightdm.conf.d"
    sudo tee "${MNT}/etc/lightdm/lightdm.conf.d/99-wayland-default.conf" >/dev/null << 'LDM_EOF'
[Seat:*]
user-session=labwc
autologin-session=labwc
LDM_EOF
fi

sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
    chown -R ${BOARD_USER}:${BOARD_USER} /home/${BOARD_USER}/.config 2>/dev/null || true
    rm -rf /tmp/gleam-build
    apt-get purge -y libgtk-3-dev libglib2.0-dev pkg-config || true
    apt-get autoremove -y || true
    apt-get clean
"

echo "[✓] GleamOS Glass UI + labwc Wayland desktop (rounded theme + boot.bmp) installed into ${MNT}"
