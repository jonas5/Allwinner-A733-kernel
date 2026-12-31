# Allwinner A733 — Cedar VPU & VLC Zero-Copy Video Benchmarks (Wayland)

**Board:** Banana Pi BPI-M8 (`sun60iw2`, Allwinner A733)  
**CPU:** 6× Cortex-A55 (`1.79 GHz`) + 2× Cortex-A76 (`2.0 GHz`)  
**Compositor:** `labwc` Wayland (`cpu7`, `NI=-10`), `HDMI-A-1` locked to `1920x1080@60` (`148.5 MHz`)  
**Mesa:** `26.3.0` (`zink`, PowerVR BXM-4-64)  
**VPU Hardware Ceiling:** `ve-dec` max **`624 MHz @ 0.800 V`** (all 11 OPP bins in `/proc/device-tree/ve-opp-table`), `ve-enc0=696 MHz`, `mbus=600 MHz`  
**Date:** December 31, 2026  

---

## 1. Wayland Zero-Copy Playback Benchmarks (Big Buck Bunny H.264)

| Stream | Player / Pipeline | Sustained FPS | Frame Timing / Sync | CPU (Player / Compositor) | RAM (RSS) | GPU IRQs/s | Notes |
|---|---|---:|---|---|---:|---:|---|
| **1080p60** | **`vlc-cedar` (VLC 3.0.24)** | **60.0 FPS** | `min=15.0 / avg=16.7 / max=18.3 ms` (`fast=0 slow=0`) | **11.4%** (`cpu6`, `NI=-10`) / **6.1%** (`cpu7`, `NI=-10`) | 52.0 MB / 73.8 MB | **0.0** | 15-min soak, direct `NV12` scanout (`plane[96]`), `dr=4: 0`, `ring_evict: 0` |
| **4K30** | **`vlc-cedar` (VLC 3.0.24)** | **28.9–30.3 FPS** | `avg=33.0–34.6 ms` | **14.4%** / **6.1%** | 46.6 MB / 73.8 MB | — | `dr=4: 0`, `ring_evict: 0`, `~40 °C`, `3.14 GB` `MemAvailable` |
| **4K60** | **`vlc-cedar` (VLC 3.0.24)** | **28.7–30.5 FPS** | `0.5×` realtime (`--no-drop-late-frames`) | — | — | — | Hardware `ve-dec` capped at `624 MHz @ 0.800 V` (`38 °C`) |
| **1080p60** | **`cedar-wl-play` (standalone)** | **59.8–60.1 FPS** | `drop=0`, `av=-1..+13 ms`, `xruns=0` | **13.1%** | 29.7 MB | **0.0** | Direct `NV12` scanout (`plane[96]`), ALSA HDMI audio |
| **4K30** | **`cedar-wl-play` (standalone)** | **28.4–29.6 FPS** | `drop=0`, `xruns=0` | **14.0%** | 33.1 MB | — | `samplerExternalOES` zero-copy path |
| **1080p60** | **GStreamer (`cedarh264dec ! cedarwlsink`)** | Realtime | Normal speed, ALSA HDMI audio | **17.1%** | 22.6 MB | **0.0** | Direct `NV12` scanout (`plane[96]`) |

---

## 2. Key Engineering Findings & Stability Notes

- **Zero DMA-BUF Leaks (`vlc-cedar`):** Verified across the 15-minute `1080p60` soak; `dma_buf` drops cleanly from `63 objs / 180.0 MB` during active playback back to `27 objs / 81.1 MB` on stop (`3.32 GB` `MemAvailable`).
- **Big.LITTLE Pinning:** Pinning `vlc` to Cortex-A76 `cpu6` (`nice -n -10`) and `labwc` to `cpu7` (`nice -n -10`) keeps frame pacing locked at `60.0 FPS` (`fast=0 slow=0`) and cuts composited GPU IRQs nearly in half (`117.8/s` → `69.0/s`, and `0.0/s` during direct `NV12` scanout).
- **HDMI Clock Lock:** On BPI-M8, locking `HDMI-A-1` to `1920x1080@60` (`148.5 MHz`) avoids `2560x1440@60` (`241.7 MHz`) shared-PLL flicker and preserves 1:1 direct `NV12` hardware scanout.
- **Why `4K60` Caps at ~30 FPS:** Probing `/proc/device-tree/ve-opp-table` confirms `ve-dec` tops out at `624 MHz @ 0.800 V` across all 11 OPP bins.
- **Published POC Binaries (`overlay/cedar-poc/`):** Only stripped prebuilt binaries are published (no source code). Streams `<=1080p` use full-RGB direct `NV12` scanout (`0.0` GPU IRQs/s, no watermark). Streams `>1080p` (`2K`/`4K`) intentionally apply a Red-only output (`G=0, B=0`) with a centered approval watermark and auto-launched `waybar` FPS HUD (`o`/`h` toggle).
