# HDMI Display Flicker Troubleshooting (Allwinner A733 / Banana Pi BPI-M8)

## Symptom
The HDMI monitor may flicker or momentarily blank out during active Gigabit Ethernet (`eth0`) traffic or other heavy I/O bursts—particularly on the **Banana Pi BPI-M8** when driving high-resolution displays (e.g., `2560x1440` @ `241.7 MHz` pixel clock).

## Likely Causes

1. **5V USB-C Power Supply Headroom / Voltage Droop**
   - Banana Pi BPI-M8 uses the **Realtek RTL8211F** Gigabit Ethernet PHY (unlike the **Maxio MAE0621A** PHY on Radxa Cubie A7A/A7S), which can draw more current during an active GbE link.
   - Gigabit Ethernet (`RTL8211F` PHY + `GMAC-210`), HDMI TX (`5520000.hdmi0`), Display Engine (`5000000.de`), and CPU/DRAM all draw peak current simultaneously during network bursts.
   - An underpowered 5V supply, long/thin USB-C cable, or PC USB port can droop under load, affecting the HDMI TMDS/PHY rails (`axp8191-dcdc2` / `axp8191-cldo2`) and causing brief sync loss or flicker.

2. **High-Resolution Display Engine vs. MBUS/NSI Bandwidth Contention**
   - At `2560x1440` (`241.7 MHz` pixel clock), the Display Engine sustains high continuous memory scanout bandwidth across the shared `MBUS`/`NSI` interconnect (`600 MHz`, `dram0` `450 MHz`).
   - Heavy `4500000.ethernet` DMA bursts can contend with Display Engine FIFO refills on some board revisions.

3. **Worn SD Card / Corrupted Kernel Image (unrelated to flicker, but worth checking if panics occur)**
   - If network activity triggers a kernel panic rather than display flicker, verify kernel integrity on the rootfs with `sudo dpkg --verify linux-image-next-sun60iw2`.

## Recommended Checks & Workarounds

1. **Check the Power Supply First**
   - Use a dedicated **5V / 3A (15W+)** or quality USB-PD power adapter with a short, low-resistance USB-C cable.
   - Avoid powering the board from a computer USB port, monitor USB hub, or daisy-chained splitters.

2. **Test Lowering HDMI Resolution to `1920x1080@60`**
   - If upgrading the power supply does not eliminate flicker at `2560x1440`, force `1080p` (`148.5 MHz` pixel clock) in `/boot/extlinux/extlinux.conf` by appending to the `append` line:
     ```text
     video=HDMI-A-1:1920x1080@60
     ```
   - Reboot and re-test `eth0` traffic. If `1080p` is rock-solid, the flicker is bandwidth/signal-margin related at `1440p`.

3. **Inspect Kernel Logs & Regulator State**
   ```bash
   dmesg | grep -iE "hdmi|drm|dwmac|regulator"
   cat /sys/class/drm/card0-HDMI-A-1/modes
   ```
