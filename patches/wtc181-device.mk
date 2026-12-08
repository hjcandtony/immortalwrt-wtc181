# Appended to target/linux/ramips/image/mt7621.mk by the workflow
# when upstream does not already define tplink_wtc181.
#
# WTC181's vendor bootloader / Breed boots a plain uImage from the
# firmware partition at 0x6c0000. We therefore build a classic
# uImage(kernel) + squashfs(rootfs) raw firmware (NOT the FIT+UBI
# sysupgrade-tar that Device/nand uses by default): Breed can flash
# this raw binary, and the kernel's mtdsplit splits the single
# "firmware" partition (marked denx,uimage in the DTS) into
# kernel / rootfs / rootfs_data, the last becoming the persistent
# jffs2 overlay that keeps LuCI/WiFi config across reboots.

define Device/tplink_wtc181
  $(Device/nand)
  $(Device/dsa-migration)
  DEVICE_VENDOR := TP-Link
  DEVICE_MODEL := WTC181
  DEVICE_DTS := mt7621_tplink_wtc181
  DEVICE_PACKAGES := kmod-mt7915e kmod-mt76-connac-lib kmod-mt7915-firmware wpad-basic-mbedtls -uboot-envtools
  KERNEL_LOADADDR := 0x80001000
  KERNEL := kernel-bin | append-dtb | lzma | uImage lzma
  IMAGE_SIZE := 32768k
  IMAGE/sysupgrade.bin := append-kernel | append-rootfs | pad-rootfs | check-size
endef
TARGET_DEVICES += tplink_wtc181
