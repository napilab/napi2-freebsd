# FreeBSD for NAPI2 (Rockchip RK3568)

FreeBSD 15.1-RELEASE (arm64) on the [NAPI2](https://github.com/napilab/build) board:
kernel patches, device tree, scripts to build the kernel and a bootable image,
and a ready image in [Releases](../../releases).

Русская версия: [README.ru.md](README.ru.md).

## Status

| Part | State |
|---|---|
| Boot via U-Boot 2026.04 (EFI) from SD and eMMC | works |
| eMMC (HS200, 200 MHz, 8-bit) | works with patches 0001–0003 and 0007. Tested: full read, write/verify of 4 GB, 40+ GB of sustained writes on UFS without errors, system installed and booting from it |
| SD card | works (50 MHz) |
| end0 / `eqos1` Gigabit Ethernet | works, 0 % loss; PHY loopback test passes. MAC from the SoC OTP via U-Boot (patch 0004) |
| end1 / `eqos0` | works with a cable at 1 Gb/s (DHCP, 0 % loss); PHY loopback test passes |
| Port LEDs (link, activity) | work with patch 0008 |
| USB | all three connectors work: both USB-A (patch 0009) and Type-C (patches 0009, 0010; USB 2.0 only, as the DT says `maximum-speed = "high-speed"`). Tested with flash drives and an RTL8153 Ethernet adapter. USB 3.0 speed on the USB3 port not tested yet. With nothing in the second USB-A port, OHCI logs a device that fails `set address` at boot (harmless, cause unknown) |
| RTC | DS1338 on I2C1 is used for the system time (patch 0011, `ds13rtc_load="YES"` in loader.conf). It keeps time across reboots, but the test board has no battery fitted, so the time is lost with power off; time comes from NTP |
| RS485 (UART7, `/dev/cuau1`) | works both ways (patches 0012, 0013), tested against a USB FT232 RS485 adapter at 1200–115200 and 1500000 baud, 8 KB of random data without errors. The driver enable pin is switched by the kernel. 460800 and 921600 do not work: the UART clock is a fixed 24 MHz and FreeBSD does not retune it (8.5% error at 460800) |
| Status LED (`led-work`) | blinks a heartbeat as in Linux (patch 0014), `/dev/led/led-work` |
| other UARTs, I2C, GPIO, watchdog, thermal/cpufreq | not tested |

Stock FreeBSD 15.1 does not see the eMMC at all. In `main` (the future 16.0) the
clock part is fixed, but the DLL setup is still broken. See [Patches](#patches).

## Quick start (SD card)

```sh
xz -dc napi2-freebsd-15.1.img.xz | sudo dd of=/dev/sdX bs=1M conv=fsync status=progress
```

Put the card in the board and power it on. U-Boot scans the SD card first and
starts FreeBSD from its EFI partition. On the first boot the root file system is
grown to fill the card.

- Console: serial2, 1500000 8N1.
- Network: DHCP on all interfaces; `sshd` is on.
- Accounts (same as the official FreeBSD arm images): `root` / `root`, `freebsd` / `freebsd`.
  **Change both passwords.** `root` cannot log in over ssh.

The image also contains U-Boot in its first 16 MB, so an SD card on its own should
boot a board with an empty eMMC. This has not been tested: the test board had U-Boot on the eMMC.

## Install to eMMC

Boot from the SD card, then:

```sh
napi2-install-emmc        # asks for confirmation; -y to skip
```

The script finds the eMMC (the disk behind `sdhci_rockchip`). It keeps U-Boot in
the first 16 MB and checks that area before and after. Then it creates a GPT with
`emmcefi` (FAT32) and `emmcroot` (UFS) and copies the running system with
`dump | restore`. **Everything else on the eMMC is erased** (for example Armbian).

After that, remove the SD card, or rename `EFI/BOOT/BOOTAA64.EFI` on it, and
reboot. U-Boot then falls through to the eMMC.

## Build the kernel

```sh
scripts/build-kernel.sh [workdir]
```

The script downloads `src.txz` for 15.1-RELEASE and checks its sha256 against the
official MANIFEST. It applies `patches/*.patch` and builds `GENERIC` for arm64.

- On FreeBSD it uses the normal `make`.
- On Linux it uses `tools/build/make.py`; set `CROSS_BINDIR` to an LLVM install
  (tested with LLVM 21 on Ubuntu, aarch64 host).

The build is reproducible: the same patches give the same kernel, byte for byte.

| Release | Patches | Kernel sha256 |
|---|---|---|
| `v15.1-napi2-5` | 0001–0014 | `56161e9d478f3d28175014f89854cd6f08251543353da00f16a97236fd1d9440` |
| `v15.1-napi2-4` | 0001–0013 | `ac6b7c691f4aa23e8c3adb3b8e4d7e865b4880b250402dbe098b148ac7927102` |
| `v15.1-napi2-3` | 0001–0011 | `2908ad7d23d2c784e4a17bd12766a9dfa46fc07cb813fca78462892f90fa2553` |
| `v15.1-napi2-2` | 0001–0007 | `929470ef2bc2154bbc04f29f64377272d019ae916208c6a743e975c51a2c7fa3` |
| `v15.1-napi2-1` | 0001–0004 (commit `8a0d636`) | `0f8591dbb04be8a93a56a646e1da5008b6de2b7444eaeb21493c78f290dea491` |

`v15.1-napi2-1` lacks patch 0007: under sustained writes the eMMC can hit a data
timeout and the system panics. Use `v15.1-napi2-5` (or at least `-2`).

Modules are not rebuilt: the image takes them from the official `kernel.txz`.
They come from the same source, so they match the patched kernel.

## Build the image

On FreeBSD (any architecture), as root:

```sh
scripts/make-image.sh -k work/kernel -d dtb/rk3568-napi2.dtb \
    [-u u-boot-napi2-rk3568.bin] -o napi2-freebsd-15.1.img
```

The script downloads the official `base.txz` and `kernel.txz` and checks them
against MANIFEST. It puts in the patched kernel (the stock one goes to
`/boot/kernel.old`), the config, the default accounts and `napi2-install-emmc`.
Then it builds the image with `makefs` and `mkimg`:

```
0 – 16 MB    GPT + U-Boot (optional, -u)
16 MB        ESP, FAT32, 128 MB: EFI/BOOT/BOOTAA64.EFI, dtb/rockchip/rk3568-napi2.dtb
then         UFS "rootfs" (grown on first boot)
```

## Patches

Against the 15.1-RELEASE sources, applied in order:

| Patch | What | Upstream |
|---|---|---|
| `0001-upstream-9c85482ca5-rk_clk_mux-round-parent` | `RK_CLK_MUX_ROUND_PARENT` mux flag | FreeBSD main 9c85482ca5 (Emmanuel Vadot) |
| `0002-rk3568-cru-cclk_emmc-round-parent` | use it for `cclk_emmc_sel`, so 375 kHz can be set | same as main 6925f2caed |
| `0003-sdhci-rk3568-emmc-dll-and-hs200` | eMMC clock (as main 40363144e8). DLL setup as Linux `dwcmshc_rk3568_set_clock()`: bypass below 52 MHz; above it, a correct start/reset sequence (the old code had the bits swapped). UHS timing, tuning and VCCQ methods, so HS200 is used | DLL and timing parts: not upstream |
| `0004-eqos-mac-address-from-dt` | `eqos` takes `mac-address` / `local-mac-address` from the DT before the registers or a random address | not upstream |
| `0005-eqos-attach-dt-phy-only` | attach only the PHY from `phy-handle`. The RTL8211F also answers on the broadcast address 0, so before this one chip was attached twice | not upstream |
| `0006-eqos-phy-loopback-sysctl` | `dev.eqos.N.phy_loopback` test mode, see below | not upstream |
| `0007-sdhci-rk3568-max-data-timeout` | the data timeout counter runs at 24 MHz (`timer` clock), but the capabilities register says 1 MHz, so the generic "1 s" timeout was really 44 ms. The eMMC is sometimes busy for 60–350 ms under sustained writes, which caused write errors and a UFS panic. Use the maximum timeout | not upstream |
| `0008-eqos-phy-leds-from-dt` | write the RTL8211x LED register (page 0xd04, reg 0x10) from the DT property `realtek,led-data`, as the Armbian Linux driver does. Without it the port LEDs stay off | not upstream |
| `0009-rk_usb2phy-otg-port-host` | `rk_usb2phy` supported only the PHY `host-port`. The second USB-A port (EHCI/OHCI) is on the `otg-port` of the second PHY, so it saw no devices. Register `otg-port` too and take it out of suspend (host use only) | not upstream |
| `0010-dwc3-xhci-honor-maximum-speed-high-speed` | honor `maximum-speed = "high-speed"` on dwc3: leave the USB 3 root port unpowered. Before, a USB 3 device in the Type-C port kept trying SuperSpeed and never fell back to USB 2.0 | not upstream |
| `0011-rk8xx-respect-rtc0-alias` | do not use the RK809 PMIC RTC as the system clock when the DT alias `rtc0` points at another RTC (NAPI2: the DS1338), as Linux does. Needs `ds13rtc_load="YES"` in `/boot/loader.conf` (the image has it) | not upstream |
| `0012-rk_pinctrl-rk3568-iomux-routes` | apply the RK3568 iomux routes (input group select in `GRF_IOFUNC_SELx`), table from Linux. Without it a function on a non-M0 pin group only has outputs: NAPI2 RS485 (UART7 M1) never received | not upstream |
| `0013-uart_snps-rs485-driver-enable-gpio` | RS485: with `linux,rs485-enabled-at-boot-time` in the DT, the UART driver asserts the `rts-gpios` pin (transceiver driver enable) while sending and releases it once the last stop bit is out, as Linux does | not upstream |
| `0014-gpioled-linux-default-trigger-heartbeat` | gpioled honours `linux,default-trigger`: `heartbeat` becomes a led(4) heartbeat pattern, `default-on` turns the LED on. NAPI2's status LED now blinks as in Linux | not upstream |

## Testing Ethernet without a cable

Patch 0006 adds a PHY loopback mode. Frames go MAC → RGMII → PHY and back without
leaving the board. This checks the MAC, the RGMII lines and delays, and the PHY.
It does not check the connector or the magnetics.

```sh
I=eqos0; M=$(ifconfig $I ether | awk '/ether/{print $2}')
ifconfig $I inet 10.99.0.1/24 alias
sysctl dev.eqos.0.phy_loopback=1          # media shows "hw-loopback"
arp -s 10.99.0.2 $M                       # send to our own MAC, so looped frames are accepted
netstat -I $I -n -b                       # note Ipkts/Opkts
ping -q -c 5000 -i 0.002 -s 1472 10.99.0.2
netstat -I $I -n -b                       # Ipkts and Opkts grow by the same amount, Ierrs 0
sysctl dev.eqos.0.phy_loopback=0; arp -d 10.99.0.2; ifconfig $I inet 10.99.0.1 -alias
```

Do not run it on the interface you are logged in through: it is cut off from the
network while the test runs.

## Device tree

`dtb/rk3568-napi2.dtb` (decompiled: `dtb/rk3568-napi2.dts`) is built from:
1. The Armbian NAPI2 device tree, `patch/kernel/archive/rockchip64-6.18/dt/rk3568-napi2.dts` in [napilab/build](https://github.com/napilab/build).
2. The board overlays `otg-vbus`, `phy-leds`, `rgmii-delays` and `rs485-de`, merged with `fdtoverlay`.
3. `disable-wp` added on the eMMC node (`mmc@fe310000`). Without it FreeBSD sees the eMMC as write-protected.

U-Boot (EFI boot method) loads it from `dtb/rockchip/rk3568-napi2.dtb` on the EFI
partition and passes it to the FreeBSD loader. On the way it adds the MAC
addresses (`local-mac-address`) derived from the SoC serial number.

## U-Boot

`u-boot-napi2-rk3568.bin.xz` in the release holds sectors 64–32767 of the eMMC of
a NAPI2 board. It is Armbian U-Boot `2026.04_armbian-2026.04-S88dc-P5c43-H2165-V096d-Bd800-R448a`
(SPL + TF-A + U-Boot proper) built by [napilab/build](https://github.com/napilab/build).
It contains only the built-in default environment. License GPL-2.0+; source:
U-Boot v2026.04 with the patches in `patch/u-boot/v2026.04` of napilab/build.

Boot order: `boot_targets=mmc1 mmc0 ...` (SD first, then eMMC), `bootcmd=bootflow scan -lb`.

## License

The scripts and patches are under the BSD 2-Clause license (see `LICENSE`).
Patch 0001 is an upstream FreeBSD commit. FreeBSD itself is under its own licenses.
U-Boot is GPL-2.0+.
