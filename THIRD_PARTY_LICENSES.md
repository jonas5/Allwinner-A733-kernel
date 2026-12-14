# Third-Party Licenses & Credits

## 1. Build Harness (`orangepi-build`)

- **Project**: [orangepi-xunlong/orangepi-build](https://github.com/orangepi-xunlong/orangepi-build) (derived from [Armbian Build](https://github.com/armbian/build))
- **License**: `GPL-2.0` (GNU General Public License v2.0)
- **Usage**: Kernel, U-Boot, and rootfs build harness used in CI workflows.

## 2. AIC8800D80 Wi-Fi 6 / Bluetooth Driver (`aic8800d80`)

- **Project**: [shenmintao/aic8800d80](https://github.com/shenmintao/aic8800d80)
- **License**: `GPL-2.0` (GNU General Public License v2.0)
- **Usage**: Out-of-tree AIC8800D80 SDIO/USB Wi-Fi 6 and Bluetooth driver & firmware.

## 3. EDK2 UEFI Firmware (`edk2-a733` & `tianocore/edk2`)

- **Project**: [by-ai-for-ai/edk2-a733](https://github.com/by-ai-for-ai/edk2-a733)
- **Upstream**: [TianoCore EDK2](https://github.com/tianocore/edk2)
- **License**: `BSD-2-Clause-Patent`
- **Usage**: Used to build and package the UEFI (`edk2-boot_package.fex` / `*_EFI.fd`) bootloader images for supported Allwinner A733 boards (Orange Pi 4 Pro, Radxa Cubie A7A).

```text
Copyright (c) 2026, by-ai-for-ai and contributors.  All rights reserved.

SPDX-License-Identifier: BSD-2-Clause-Patent

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice,
   this list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

Subject to the terms and conditions of this license, each copyright holder
and contributor hereby grants to those receiving rights under this license
a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable
(except for failure to satisfy the conditions of this license) patent
license to make, have made, use, offer to sell, sell, import, and otherwise
transfer this software, where such license applies only to those patent
claims, already acquired or hereafter acquired, licensable by such copyright
holder or contributor that are necessarily infringed by:

(a) their Contribution(s) (the licensed copyrights of copyright holders and
    non-copyrightable additions of contributors, in source or binary form)
    alone; or

(b) combination of their Contribution(s) with the work of authorship to
    which such Contribution(s) was added by such copyright holder or
    contributor, if, at the time the Contribution is added, such addition
    causes such combination to be necessarily infringed. The patent license
    shall not apply to any other combinations which include the
    Contribution.

Except as expressly stated above, no rights or licenses from any copyright
holder or contributor is granted under this license, whether expressly, by
implication, estoppel or otherwise.

DISCLAIMER

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDERS OR CONTRIBUTORS BE
LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```
