# AIC8800 Wireless Driver Debug Logging

All AIC8800 Wi-Fi/BT kernel modules across SDIO (`bananapi-m8`, `orangepi-4-pro`) and USB (`radxa-a7a`, `radxa-a7s`) mute debug output by default (`aicwf_dbg_level=0`, `aicwf_dbg_level_bsp=0`).

## Quick Usage

### 1. Manual Bring-Up (Temporary)
Run the bring-up script with `AIC8800_DEBUG=true` (or `1`):

```bash
sudo rmmod aic8800_btlpm aic8800_fdrv aic8800_bsp 2>/dev/null || true   # SDIO boards
# or for USB boards:
# sudo rmmod aic_btusb aic8800_fdrv aic_load_fw 2>/dev/null || true

sudo AIC8800_DEBUG=true /usr/local/bin/aic8800-start.sh
```

### 2. Persistent Across Reboots
Create `/etc/default/aic8800`:

```bash
echo "AIC8800_DEBUG=true" | sudo tee /etc/default/aic8800
sudo systemctl restart aic8800
```

To mute logs again, remove `/etc/default/aic8800` (or set `AIC8800_DEBUG=false`) and restart `aic8800.service`.

### 3. Direct `modprobe` / Runtime Toggle
- **SDIO (`bananapi-m8`, `orangepi-4-pro`)**:
  ```bash
  sudo modprobe aic8800_bsp aic_fw_path=/lib/firmware/aic8800D80 aicwf_dbg_level_bsp=15
  sudo modprobe aic8800_fdrv aicwf_dbg_level=31
  ```
- **USB (`radxa-a7a`, `radxa-a7s`)**:
  ```bash
  sudo modprobe aic_load_fw aicwf_dbg_level=31
  sudo modprobe aic8800_fdrv aicwf_dbg_level=31
  ```
- **Toggle on an already-loaded module** (via `/sys/module/`):
  ```bash
  echo 31 | sudo tee /sys/module/aic8800_fdrv/parameters/aicwf_dbg_level
  echo 15 | sudo tee /sys/module/aic8800_bsp/parameters/aicwf_dbg_level_bsp   # SDIO only
  ```

## Module Parameters Reference

| Stack | Module | Parameter | Default | Enabled (`AIC8800_DEBUG=true`) |
|---|---|---|---|---|
| SDIO | `aic8800_bsp` | `aicwf_dbg_level_bsp` | `0` | `15` (`LOGERROR \| LOGINFO \| LOGDEBUG \| LOGTRACE`) |
| SDIO | `aic8800_fdrv` | `aicwf_dbg_level` | `0` | `31` (`LOGERROR \| LOGINFO \| LOGDEBUG \| LOGTRACE \| LOGFW`) |
| USB | `aic_load_fw` | `aicwf_dbg_level` | `0` | `31` (`LOGERROR \| LOGINFO \| LOGDEBUG \| LOGTRACE \| LOGFW`) |
| USB | `aic8800_fdrv` | `aicwf_dbg_level` | `0` | `31` (`LOGERROR \| LOGINFO \| LOGDEBUG \| LOGTRACE \| LOGFW`) |

## Viewing Logs

```bash
dmesg -w | grep -iE "aic|rwnx|tx msg|cmd timed"
```
