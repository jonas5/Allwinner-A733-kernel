# AXP8191 shutdown fix

Out-of-tree module that fixes power-off for boards using the X-Powers
AXP8191/AXP318W PMIC with the BSP `axp2101` driver.

## Problem

The BSP `axp2101` driver registers a legacy `pm_power_off` callback that
writes `0x80` to register `0x32`. On the AXP8191/AXP318W, register `0x32`
controls CLDO4 voltage rather than power-down. The actual power-down control
is bit 7 of register `0x55`.

The module registers a high-priority `sys_off_handler` at
`SYS_OFF_PRIO_FIRMWARE + 3` (above EFI's `+1` and PSCI hibernate's `+2`),
sets bit 7 of register `0x55` on I2C bus 1 at address `0x36`, and returns
`NOTIFY_STOP` so the incorrect legacy callback does not run. The `+3`
priority prevents an `-EBUSY` registration failure on EDK2/UEFI boots.

## Hardware reference

- Orange Pi 4 Pro schematic package published by Orange Pi on 2025-10-08:
  <https://drive.google.com/drive/folders/1eb7S3xMriPHYjE6dfLSS5q-cSjVXvbQw>
- Hardware-verified on: Orange Pi 4 Pro, `6.18.70-sun60iw2` (microSD/U-Boot
  power-off; EDK2/UEFI priority registration). The upstream CI image kernel
  `6.18.67-sun60iw2` has not yet been hardware-verified with this module.
- The module defaults to I2C bus 1 address `0x36`; override `i2c_bus_number`
  if a kernel/DT change shifts the dynamic adapter number.
- The same AXP8191 register definition may apply to other A733 boards, but
  power-off has only been hardware-verified on the Orange Pi 4 Pro.

## Standalone repository

The module also lives at
<https://github.com/archerallstars/axp8191-shutdown-fix> with full build,
install, and verification notes.
