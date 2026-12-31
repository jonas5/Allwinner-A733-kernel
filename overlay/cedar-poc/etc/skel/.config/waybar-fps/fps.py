#!/usr/bin/env python3
import time, json

def read_irqs():
    out = {}
    with open("/proc/interrupts") as f:
        for line in f:
            parts = line.split()
            if not parts: continue
            name = parts[-1]
            if name in ("cedar_dev", "5730000.tcon3", "gpu"):
                out[name] = sum(int(x) for x in parts[1:] if x.isdigit())
    return out

def read_temp():
    try:
        with open("/sys/class/thermal/thermal_zone4/temp") as f:
            return int(f.read().strip()) // 1000
    except Exception:
        return 0

def read_res():
    try:
        with open("/tmp/vlc-res.txt") as f:
            r = f.read().strip()
        parts = r.split()
        if parts and "x" in parts[0]:
            w, h = map(int, parts[0].split("x", 1))
            if w >= 3840 or h >= 2160: label = "4K"
            elif w >= 2560 or h >= 1440: label = "2K"
            elif w >= 1920 or h >= 1080: label = "1080p"
            elif w >= 1280 or h >= 720: label = "720p"
            else: label = f"{h}p"
            fps_part = f" {parts[1]}" if len(parts) > 1 else ""
            return f"{label} {w}x{h}{fps_part}"
    except Exception:
        pass
    return "VIDEO"

prev_t = time.monotonic()
prev = read_irqs()
while True:
    time.sleep(1.0)
    cur_t = time.monotonic()
    cur = read_irqs()
    dt = cur_t - prev_t
    vpu = (cur.get("cedar_dev", 0) - prev.get("cedar_dev", 0)) / dt
    disp = (cur.get("5730000.tcon3", 0) - prev.get("5730000.tcon3", 0)) / dt
    gpu = (cur.get("gpu", 0) - prev.get("gpu", 0)) / dt
    temp = read_temp()
    res = read_res()
    text = f"{res} | VPU {vpu:4.1f} FPS | HDMI {disp:4.1f} Hz | GPU {gpu:4.0f} irq/s | {temp}C"
    print(json.dumps({"text": text}), flush=True)
    prev_t, prev = cur_t, cur
