# TP-Link WTC181 ImmortalWrt 定制固件（正式版）

目标：可持久化配置的正式固件 —— squashfs 根 + jffs2 overlay，带 LuCI Web 管理界面，**改配置重启不丢**。可由 Breed 直接刷入 `firmware` 分区。

## 1. 仓库内容

```
.github/workflows/build.yml          构建工作流（产出 sysupgrade 正式固件）
patches/mt7621_tplink_wtc181.dts     WTC181 DTS（重构后的单 firmware 分区 + 内联 eeprom）
patches/wtc181-device.mk             设备定义（经典 uImage+squashfs 镜像，工作流按需追加）
config/diffconfig.sysupgrade         正式固件编译配置（LuCI + 驱动）
config/diffconfig.initramfs          旧的最小 initramfs 配置（仅作救砖备选，勿用于本次）
files/etc/config/*                   网络/WiFi/LuCI 中文与 Argon 默认配置
files/lib/firmware/mediatek/mt7915_eeprom_dbdc.bin   正确 eeprom（MD5 c7b8a6c4…）
files/etc/hotplug.d/firmware/11-mt76-caldata         no-op，禁止覆盖 eeprom
scripts/build_local.sh               本地一键编译（可选）
scripts/verify.sh                    镜像校验
```

## 2. 上传并编译

1. 新建**私有仓库**（eeprom 内含他人 MAC，不建议公开）。
2. 把本目录**全部内容**（含隐藏的 `.github/`）上传到仓库根目录。
3. Actions → `Build WTC181 ImmortalWrt (sysupgrade + LuCI)` → `Run workflow`。
4. 参数：`source_branch` 默认 `master`；`wifi_mac_2g` / `wifi_mac_5g` 改成你自己机器的 MAC（默认值是 eeprom 提供者那台，直接用会冲突）。
5. 完成后在 Artifacts 下载 `wtc181-sysupgrade-luci`，得到 `*tplink_wtc181*squashfs-sysupgrade.bin`。

## 3. 为什么要改分区表和镜像格式（本次核心）

旧 initramfs 根在 tmpfs，**重启必丢配置，也没有 Web**。要做持久化正式固件，必须满足两点：

1. **firmware 分区对齐 Breed 的实际地址 `0x200000`**：`breed-mt7621-r3g` 固件更新固定把镜像写到 `0x200000`，并从这里 bootm（实机 dump 证实 uImage 在 `0x200000`，`0x6c0000` 是垃圾）。旧版第一次刷正式固件时，DTS 把 firmware 写在 `0x6c0000`，导致 `mtdsplit_uimage: no uImage found in "firmware"` + 内核缺 `root=` → `VFS: Cannot open root device` → 反复重启。现把 firmware 分区改到 `0x200000`（标 `denx,uimage`），删掉与它重叠的原厂 art/config/normal_boot 等分区；内核 mtdsplit 保留 `firmware`(mtd1) 作为父分区，并在 RAM 中追加 `kernel`(mtd2)、`rootfs`(mtd3)、`rootfs_data`(mtd4)，不额外占用 flash，`root=/dev/mtdblock3`，rootfs 内的 jffs2 overlay 承载 `/etc/config`。因 art 被固件覆盖，MAC 已内联到 gmac0，eeprom 内联到 wifi 节点。
2. **经典镜像格式**：ImmortalWrt `Device/nand` 默认产出 FIT+UBI 的 `sysupgrade-tar`，Breed 无法 bootm。现改为 `append-kernel | append-rootfs | pad-rootfs`，产出裸的 uImage+squashfs，Breed 从 `0x200000` bootm。

## 4. 关键实现

- **串口**：`console=ttyS0,115200`（Breed 与内核已统一）。
- **按键**：reset=GPIO8、WPS=GPIO6（低有效）。Breed 环境变量 `gpio.customized.reset=8L`。
- **LED**：power=GPIO4 常亮；wan-orange=GPIO14 与 wan-green=GPIO45 跟随 WAN 口 link；lan=GPIO15 跟随 LAN1 link；wifi5g=GPIO16(phy1tpt)、wifi2g=GPIO18(phy0tpt)。USB LED 已删除。
- **LAN/WAN**：按原厂 DTB 修正端口映射：`switch0` port0 = WAN，port1/2/3 = LAN1/LAN2/LAN3，port4 未引出并禁用；br-lan 只桥接 lan1-lan3，WAN 使用 `wan` 接口 DHCP；LAN IP `192.168.10.1`。
- **中文/主题**：用官方总开关 `CONFIG_LUCI_LANG_zh_Hans=y`（新版 po 目录为 `zh_Hans`）一次性拉入全部简体中文翻译包；`luci-theme-argon` 为主题，默认语言 `zh_cn`，默认主题 `/luci-static/argon`，bootstrap 主题保留作回退。
  - 注意：ImmortalWrt master 上 `luci-i18n-*-zh-cn` 是 HIDDEN 包，直接在 `.config` 写 `CONFIG_PACKAGE_luci-i18n-base-zh-cn=y` 会被 `make defconfig` 丢弃，导致 `missing ... after make defconfig` 构建失败。必须改用 `CONFIG_LUCI_LANG_zh_Hans`。
- **USB**：已删除全部 USB 内核模块和 USB LED，这台机器没有 USB 口。
- **eeprom**：这台机器 `art` 分区开头是随机数据，不能用 nvmem 指向。已把 3584 字节正确 eeprom 通过 `mediatek,eeprom-data` 内联进 DTS wifi 节点，驱动第一步即成功、不打印 `eeprom load fail`；同文件也打包到 `/lib/firmware/mediatek/` 作备份；hotplug 脚本已改成 no-op。
- **WiFi DBDC**：第二个 PHY 路径是 `0000:02:00.0+1`，用完整 PCIe 路径避免 netifd 生成重复的 radio2/radio3。

## 5. 刷机（Breed）

1. 进 Breed，确认 `gpio.customized.reset=8L`。
2. 保留一份上次能用的 initramfs `.bin` 作救砖镜像。
3. **在 Breed Web 界面用默认的"固件更新"直接刷**（它固定写到 `0x200000` 并从那里启动，与本次 DTS 一致）；不要用编程器方式指定 `0x6c0000`。
   - **绝对不要**写 `factory_boot`（`0x0-0x40000`）或执行"恢复出厂/清空 NAND"，否则 Breed 会被擦掉。
4. 刷完重启，串口观察（115200）。若看到 `mtdsplit` 成功且不再有 `VFS: Cannot open root device`，即成功。

> 救砖：若新固件无法启动，reboot 进 Breed，用同样的"固件更新"把保留的 initramfs `.bin` 刷回即可恢复。Breed 在 `factory_boot`，只要不写它，机器永远不会真砖。

## 6. 启动后验证

```
cat /proc/mtd                                  # 静态表只有 factory_boot + firmware；动态项 firmware/kernel/rootfs/rootfs_data 属正常
dmesg | grep -i eeprom                         # 应无输出
iw dev                                         # phy0 2.4G ch1 / phy1 5G ch36
ip -br link show type vlan                    # 应看到 wan 与 lan1-lan3，无 lan4
ip addr show br-lan                            # 192.168.10.1
cat /sys/class/leds/green:power/brightness     # 应为 1
```

Web：浏览器打开 `http://192.168.10.1`，默认无密码，登录后先设 root 密码。

**持久化验证（关键）**：在 Web 里改一项配置（如 WiFi 名称）→ 保存 → `reboot` → 重连后确认配置仍在。若在，则 overlay 落盘成功，配置不再丢失。
