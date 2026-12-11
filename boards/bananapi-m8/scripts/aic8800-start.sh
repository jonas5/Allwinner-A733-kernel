#!/bin/bash
# ==============================================================================
# AIC8800 Wi-Fi 6 & Bluetooth Hardware Bring-Up Script (Banana Pi BPI-M8 SDIO)
# ==============================================================================
set -e

echo "[*] Initializing AIC8800 Wi-Fi 6 & Bluetooth hardware..."

if [ -f /lib/systemd/system/aic8800.service ] && [ ! -L /etc/systemd/system/multi-user.target.wants/aic8800.service ]; then
    mkdir -p /etc/systemd/system/multi-user.target.wants
    ln -sf /lib/systemd/system/aic8800.service /etc/systemd/system/multi-user.target.wants/aic8800.service 2>/dev/null || true
fi

mkdir -p /lib/firmware/aic8800 /lib/firmware/aic8800D80 /lib/firmware/aic8800d80
if [ -f /lib/firmware/aic8800D80/aic_userconfig_8800d80.txt ]; then
    ln -sf aic8800D80/aic_userconfig_8800d80.txt /lib/firmware/aic_userconfig_8800d80.txt 2>/dev/null || true
fi
if [ -f /lib/firmware/aic8800D80/aic_powerlimit_8800d80.txt ]; then
    ln -sf aic8800D80/aic_powerlimit_8800d80.txt /lib/firmware/aic_powerlimit_8800d80.txt 2>/dev/null || true
fi

# Power up WLAN/BT rails via sunxi-rfkill
rfkill unblock all 2>/dev/null || true
if [ -e /sys/devices/virtual/misc/sunxi-rfkill/wlan/state ]; then
    echo 1 > /sys/devices/virtual/misc/sunxi-rfkill/wlan/state 2>/dev/null || true
fi
if [ -e /sys/devices/virtual/misc/sunxi-rfkill/bt/state ]; then
    echo 1 > /sys/devices/virtual/misc/sunxi-rfkill/bt/state 2>/dev/null || true
fi

# Rebind mmc1 (4021000.mmc) after rfkill power-on if SDIO card not yet enumerated
if [ -z "$(ls -A /sys/bus/sdio/devices 2>/dev/null)" ]; then
    MMC_DRV="/sys/bus/platform/drivers/sunxi-mmc"
    if [ -e "$MMC_DRV/4021000.mmc" ]; then
        echo "[*] Rebinding 4021000.mmc to enumerate SDIO AIC8800..."
        echo 4021000.mmc > "$MMC_DRV/unbind" 2>/dev/null || true
        sleep 0.5
        echo 4021000.mmc > "$MMC_DRV/bind" 2>/dev/null || true
        sleep 2
    fi
fi

# Load SDIO AIC8800 stack
echo "[*] Loading cfg80211, aic8800_bsp, aic8800_fdrv, and aic8800_btlpm..."
# Enable driver debug logs only when AIC8800_DEBUG=true (or 1)
[ -f /etc/default/aic8800 ] && . /etc/default/aic8800
AIC_DBG_FDRV=""
AIC_DBG_BSP=""
if [ "${AIC8800_DEBUG:-false}" = "true" ] || [ "${AIC8800_DEBUG:-0}" = "1" ]; then
    AIC_DBG_FDRV="aicwf_dbg_level=31"
    AIC_DBG_BSP="aicwf_dbg_level_bsp=15"
fi
modprobe cfg80211 2>/dev/null || true
modprobe aic8800_bsp aic_fw_path=/lib/firmware/aic8800D80 $AIC_DBG_BSP 2>/dev/null || true
modprobe aic8800_fdrv $AIC_DBG_FDRV 2>/dev/null || true
modprobe aic8800_btlpm 2>/dev/null || true
sleep 2

WLAN_IF=$(ip link show | grep -oE "wlan[0-9]|wlp[0-9]s[0-9]" | head -n 1 || true)
if [ -n "$WLAN_IF" ]; then
    ip link set "$WLAN_IF" up 2>/dev/null || true
    echo "[✓] Wi-Fi interface $WLAN_IF is UP."
else
    echo "[!] Waiting for wireless interface to appear..."
fi

if command -v hciconfig >/dev/null 2>&1 && hciconfig hci0 >/dev/null 2>&1; then
    hciconfig hci0 up 2>/dev/null || true
    echo "[✓] Bluetooth interface hci0 is UP."
fi

echo "[✓] AIC8800 Wi-Fi 6 bringup complete."
