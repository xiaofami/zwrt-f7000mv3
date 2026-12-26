# SPDX-License-Identifier: GPL-2.0-only
# ZTE ZXHN F7000MV3 (China Mobile, HW V3.0, vid=11):
# ZX279133 (dual Cortex-A53), 512 MiB DDR, 256 MiB SPI-NAND, 4x 1GbE internal
# GE PHYs, GN28L97 XG-PON BOSA, dual USB (USB 3.0 + USB 2.0), no Wi-Fi.
# First flash must use initramfs.itb (kernel2 transition or TTL+TFTP); after
# validation the same board profile also emits squashfs-sysupgrade.bin.

define Device/zte_f7000mv3
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := ZTE
  DEVICE_MODEL := ZXHN F7000MV3
  DEVICE_DTS := zx279133-zte-f7000mv3
  KERNEL_SIZE := 16384k
  SUPPORTED_DEVICES += zte,f7000mv3 zte,zxhn-f7000mv3
endef
TARGET_DEVICES += zte_f7000mv3
