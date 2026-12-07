# Appended to target/linux/ramips/image/mt7621.mk by the workflow
# when upstream does not already define tplink_wtc181.
#
# Plain uImage (not FIT) is used because the stock U-Boot/Breed on
# WTC181 boots a uImage from firmware partition at 0x6c0000.

define Device/tplink_wtc181
  $(Device/nand)
  DEVICE_VENDOR := TP-Link
  DEVICE_MODEL := WTC181
  DEVICE_DTS := mt7621_tplink_wtc181
  DEVICE_PACKAGES := kmod-mt7915e kmod-mt76-connac-lib wpad-basic-mbedtls -uboot-envtools
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  KERNEL_LOADADDR := 0x80001000
  KERNEL := kernel-bin | append-dtb | lzma | uImage lzma
  KERNEL_INITRAMFS := kernel-bin | append-dtb | lzma | uImage lzma
  IMAGE_SIZE := 32768k
endef
TARGET_DEVICES += tplink_wtc181
