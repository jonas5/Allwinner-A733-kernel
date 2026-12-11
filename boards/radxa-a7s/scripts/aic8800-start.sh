#!/bin/bash
# ==============================================================================
# AIC8800 Wi-Fi 6 & Bluetooth Hardware Bring-Up Script
# Supports: Radxa Cubie A7A, A7S, Orange Pi 4 Pro, Banana Pi BPI-M8
# Handles USB (a69c:8d80 -> a69c:8d81) & SDIO AIC8800 initialization
# ==============================================================================
set -e

echo "[*] Initializing AIC8800 Wi-Fi 6 & Bluetooth hardware..."

# 1. Ensure systemd service is enabled to start on every boot
if [ -f /lib/systemd/system/aic8800.service ] && [ ! -L /etc/systemd/system/multi-user.target.wants/aic8800.service ]; then
    mkdir -p /etc/systemd/system/multi-user.target.wants
    ln -sf /lib/systemd/system/aic8800.service /etc/systemd/system/multi-user.target.wants/aic8800.service 2>/dev/null || true
fi

# 2. Ensure firmware directories and config symlinks exist
mkdir -p /lib/firmware/aic8800 /lib/firmware/aic8800D80 /lib/firmware/aic8800d80
if [ -f /lib/firmware/aic8800D80/aic_userconfig_8800d80.txt ]; then
    ln -sf aic8800D80/aic_userconfig_8800d80.txt /lib/firmware/aic_userconfig_8800d80.txt 2>/dev/null || true
fi
if [ -f /lib/firmware/aic8800D80/aic_powerlimit_8800d80.txt ]; then
    ln -sf aic8800D80/aic_powerlimit_8800d80.txt /lib/firmware/aic_powerlimit_8800d80.txt 2>/dev/null || true
fi

# 3. Unblock RF kill switches and power up WLAN rails
rfkill unblock all 2>/dev/null || true
if [ -e /sys/devices/virtual/misc/sunxi-rfkill/wlan/state ]; then
    echo 1 > /sys/devices/virtual/misc/sunxi-rfkill/wlan/state 2>/dev/null || true
fi

# 3b. Rebind sunxi-ehci controllers if AIC8800 USB dongle failed early probe (-110)
if ! lsusb 2>/dev/null | grep -qiE "a69c:|1111:1111"; then
    EHCI_DRV="/sys/bus/platform/drivers/sunxi-ehci"
    if [ -d "$EHCI_DRV" ]; then
        echo "[*] Rebinding sunxi-ehci controllers to enumerate USB AIC8800..."
        for dev in 4101000.ehci0-controller 4200000.ehci1-controller; do
            if [ -e "$EHCI_DRV/$dev" ]; then
                echo "$dev" > "$EHCI_DRV/unbind" 2>/dev/null || true
                sleep 0.5
                echo "$dev" > "$EHCI_DRV/bind" 2>/dev/null || true
            fi
        done
        sleep 2
    fi
fi

# 4. Check ZeroCD / mass-storage mode (1111:1111 or a69c:572x)
if [ -x /usr/sbin/usb_modeswitch ] && lsusb 2>/dev/null | grep -qiE "1111:1111|a69c:572"; then
    echo "[*] Switching AIC adapter out of ZeroCD storage mode..."
    if [ -f /etc/usb_modeswitch.d/1111:1111 ]; then
        usb_modeswitch -c /etc/usb_modeswitch.d/1111:1111 >/dev/null 2>&1 || true
    fi
    sleep 1
fi

# 5. Clean up conflicting SDIO modules if USB device is detected
if lsusb 2>/dev/null | grep -qi "a69c:"; then
    rmmod aic8800_bsp aic8800_btlpm 2>/dev/null || true
fi

# 6. Load wireless subsystem and firmware loader module
echo "[*] Loading cfg80211 and aic_load_fw..."
# Enable driver debug logs only when AIC8800_DEBUG=true (or 1)
[ -f /etc/default/aic8800 ] && . /etc/default/aic8800
AIC_DBG_FDRV=""
AIC_DBG_BSP=""
if [ "${AIC8800_DEBUG:-false}" = "true" ] || [ "${AIC8800_DEBUG:-0}" = "1" ]; then
    AIC_DBG_FDRV="aicwf_dbg_level=31"
    AIC_DBG_BSP="aicwf_dbg_level_bsp=15"
fi
modprobe cfg80211 2>/dev/null || true
modprobe aic_zlp_quirk 2>/dev/null || true
modprobe aic_load_fw $AIC_DBG_FDRV 2>/dev/null || true

# 7. Wait for AIC8800 USB device to renumerate as 8d81 (normal operational mode)
if lsusb 2>/dev/null | grep -qi "a69c:8d80"; then
    echo "[*] Waiting for AIC8800 USB device to renumerate as 8d81..."
    for i in {1..15}; do
        if lsusb 2>/dev/null | grep -qi "a69c:8d81"; then
            echo "[✓] Found AIC8800 operational mode a69c:8d81 after ${i}s."
            break
        fi
        sleep 1
    done
fi

# 8. Load Wi-Fi driver and Bluetooth driver
echo "[*] Loading aic8800_fdrv and aic_btusb..."
modprobe aic8800_fdrv $AIC_DBG_FDRV 2>/dev/null || true
modprobe aic_btusb 2>/dev/null || true
sleep 1

# 9. Bring up wireless network interface
WLAN_IF=$(ip link show | grep -oE "wlan[0-9]|wlp[0-9]s[0-9]" | head -n 1 || true)
if [ -n "$WLAN_IF" ]; then
    ip link set "$WLAN_IF" up 2>/dev/null || true
    echo "[✓] Wi-Fi interface $WLAN_IF is UP."
else
    echo "[!] Waiting for wireless interface to appear..."
fi

# 10. Bring up Bluetooth interface if present
if command -v hciconfig >/dev/null 2>&1 && hciconfig hci0 >/dev/null 2>&1; then
    hciconfig hci0 up 2>/dev/null || true
    echo "[✓] Bluetooth interface hci0 is UP."
fi

echo "[✓] AIC8800 Wi-Fi 6 bringup complete."
