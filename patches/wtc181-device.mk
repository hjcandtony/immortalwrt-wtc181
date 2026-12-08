# Appended to target/linux/ramips/image/mt7621.mk by the workflow
# when upstream does not already define tplink_wtc181.
#
# breed-mt7621-r3g writes and boots the firmware at 0x200000 (NOT the
# vendor WTC181 0x6c0000). We build a classic uImage(kernel) + squashfs
# (rootfs) raw firmware (NOT the FIT+UBI sysupgrade-tar that Device/nand
# uses by default): Breed flashes this raw binary at 0x200000, and the
# kernel's mtdsplit keeps the single "firmware" partition (marked
# denx,uimage in the DTS, starting at 0x200000) as the parent and adds
# kernel(mtd2), rootfs(mtd3) and rootfs_data(mtd4) in RAM only.
# bootargs uses root=/dev/mtdblock3; the jffs2 overlay inside rootfs
# keeps LuCI/WiFi config across reboots.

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
