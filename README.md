# zwrt-f7000mv3

GitHub Actions build repo for **ZTE ZXHN F7000MV3** on [fxfall/ZWRT](https://github.com/fxfall/ZWRT) (`next`).

Upstream source is unmodified: this repo only injects two board files at build time:

- `board/zx279133-zte-f7000mv3.dts` → `target/linux/zte/files/arch/arm64/boot/dts/zte/`
- `board/zte_f7000mv3.mk` → `target/linux/zte/image/boards/community/`

## Device facts used by this port

| Item | Value |
| --- | --- |
| Model | ZTE ZXHN F7000MV3 (China Mobile, HW V3.0, `vid=11`) |
| SoC / RAM | ZX279133 (dual Cortex-A53) / 512 MiB |
| Flash | 256 MiB SPI-NAND; 14 stock partitions identical to F7005MV3 |
| Stock firmware | V2.3.0P1N3 (Linux 5.4.196, 2024-01-30), U-Boot V2.0.0P1N18 |
| Ethernet | 4× 1GbE **internal GE PHYs 0xa..0xd** → `lan1..lan4`; no 2.5G PHY; `&nppt` kept as carrier-down `eth0` (`managed = "in-band-status"`) following the verified 4×GE layout of Skyworth SK-D849L |
| Optical | GN28L97 XG-PON BOSA on `pon_i2c` (gpio0.9/gpio0.10), `txp-gpios = <&gpio2 2 GPIO_ACTIVE_LOW>` |
| USB | USB 3.0 + USB 2.0 (both xHCI enabled) |
| Wi-Fi | none |
| Pad cfg | OEM `S45BSP_power_and_driver_cap` `vid=11`: `0x58=0x228420a2`, `0x64=0x028a2862`, `0x68=0x228a20a2`, `0x6c=0x228a2890` |
| LEDs / reset key | Candidate values from F7005MV3/F7015MV3 (gpio2.6 power, gpio3.14 pon, gpio4.0 los, gpio4.2..5 lan1..4, gpio0.4 reset) — **not yet verified on hardware** |

## Outputs

- `*initramfs.itb` — RAM boot image for first migration / rescue
- `*squashfs-sysupgrade.bin` — flash image for `sysupgrade -n` (16 MiB kernel @ `0x700000` + 233 MiB UBI @ `0x1700000`)

## Files overlay

- `files/etc/uci-defaults/99-f7000mv3-drop-nppt-eth0` — first-boot fix: the NPPT XMAC0 `eth0` netdev is an unused carrier-down conduit on this 4×GE-only board; drop it from `/etc/board.json` (`network.lan.ports`) and `br-lan` so LuCI Port status does not show a phantom "2.5GbE" port.

## Package set

Upstream default ONU package set only (same base as F7005MV3 plain minus the plain-only audit/OC extras): no Prism / FlowProxy / Lumen / dae / mcfast / zmesh / IPTV / audit / OC packages. A F7005MV3 "full" build has 27 additional packages; this build does not.

## First flash outline (non-destructive to bootloader/calibration)

1. Keep a full stock backup (`dd if=/dev/mtd0 ...`) of the F7000MV3; never erase `u-boot`, `others`, `parameter tags`.
2. Boot the `initramfs.itb` from RAM (TTL + TFTP, or the OpenList kernel2 transition: write initramfs to `kernel2 @ 0x3f00000`, set 3-stage `bootcmd` ending with `zxboot`).
3. In initramfs verify `cat /proc/mtd` (5 partitions), LAN1..4, `zte-ponctl status`, `zwrt-ppu-selftest --all`.
4. `ubidetach -m 4; ubiformat /dev/mtd4 -y; sysupgrade -n /tmp/...squashfs-sysupgrade.bin`, then set final `bootcmd` to `mtd read kernel 0x88000000; bootm 0x88000000#config-1`.

## Credits / references

- Upstream firmware: [fxfall/ZWRT](https://github.com/fxfall/ZWRT) — `docs/development/new-device-and-pr-guide.md`
- Build workflow structure adapted from [NARIO520/zwrt-f7005mv3](https://github.com/NARIO520/zwrt-f7005mv3)
- 4×GE-only ZX279133 layout reference: `zx279133-skyworth-sk-d849l.dts` (upstream ZWRT)
- ZTE ONU family GPIO reference: `zx279133-zte-f7005mv3.dts`, `zx279133-zte-f7015mv3.dts`
