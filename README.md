# TP-Link WTC181 ImmortalWrt 定制固件（正式版）

目标：可持久化配置的正式固件 —— squashfs 根 + jffs2 overlay，带 LuCI Web 管理界面，**改配置重启不丢**。可由 Breed 直接刷入 `firmware` 分区。

## 1. 仓库内容

```
.github/workflows/build.yml          构建工作流（产出 sysupgrade 正式固件）
patches/mt7621_tplink_wtc181.dts     WTC181 DTS（重构后的单 firmware 分区 + 内联 eeprom）
patches/wtc181-device.mk             设备定义（经典 uImage+squashfs 镜像，工作流按需追加）
config/diffconfig.sysupgrade         正式固件编译配置（LuCI + 驱动）
config/diffconfig.initramfs          旧的最小 initramfs 配置（仅作救砖备选，勿用于本次）
files/etc/config/*                   网络/WiFi 配置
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

旧 initramfs 能从 `0x6c0000` 启动，但根在 tmpfs，**重启必丢配置，也没有 Web**。要做持久化正式固件，必须满足两点：

1. **单一 firmware 分区**：旧 DTS 把原厂双系统的 `kernel`/`rootfs`/`rootfs_data` 和 `firmware` 重叠定义，内核 mtdsplit 无法可靠拆出 overlay。现改为在 `0x6c0000` 只留一个 `firmware` 分区并标 `denx,uimage`，内核启动时用 uImage 头 + squashfs magic 自动拆成 `kernel`/`rootfs`/`rootfs_data`，最后一个作为 jffs2 overlay 承载 `/etc/config`。
2. **经典镜像格式**：ImmortalWrt `Device/nand` 默认产出 FIT+UBI 的 `sysupgrade-tar`，Breed 无法 bootm。现改为 `append-kernel | append-rootfs | pad-rootfs`，产出裸的 uImage+squashfs，Breed 照旧从 `0x6c0000` bootm。

## 4. 关键实现

- **串口**：`console=ttyS0,115200`（Breed 与内核已统一）。
- **按键**：reset=GPIO8、WPS=GPIO6（低有效）。Breed 环境变量 `gpio.customized.reset=8L`。
- **LED**：power=4、usb=13、wan-orange=14、lan=15、wifi5g=16(phy1tpt)、wifi2g=18(phy0tpt)、wan-green=45。
- **LAN/WAN**：`switch0` port0-3 = lan1-4，port4 = wan；LAN IP `192.168.10.1`。
- **eeprom**：这台机器 `art` 分区开头是随机数据，不能用 nvmem 指向。已把 3584 字节正确 eeprom 通过 `mediatek,eeprom-data` 内联进 DTS wifi 节点，驱动第一步即成功、不打印 `eeprom load fail`；同文件也打包到 `/lib/firmware/mediatek/` 作备份；hotplug 脚本已改成 no-op。
- **WiFi DBDC**：第二个 PHY 路径是 `0000:02:00.0+1`，用完整 PCIe 路径避免 netifd 生成重复的 radio2/radio3。

## 5. 刷机（Breed）

1. 进 Breed，确认 `gpio.customized.reset=8L`。
2. **备份当前 `firmware` 和 `art` 分区**；并保留一份上次能用的 initramfs `.bin` 作救砖镜像。
3. Breed 里刷 `firmware` 分区，起始 `0x006c0000`，写入本次的 sysupgrade.bin。
   - **绝对不要**写 `factory_boot`（`0x0-0x40000`）；
   - 不要写 `kernel` 分区（它是旧布局的子分区，本次已由 firmware 内的 mtdsplit 接管）。
4. 刷完重启，串口观察（115200）。

> 救砖：若新固件无法启动， reboot 进 Breed，把保留的 initramfs `.bin` 刷回 `firmware` 分区即可恢复（旧 initramfs 已知可用）。

## 6. 启动后验证

```
cat /proc/mtd                                  # 应只剩单一 firmware 分区（内核动态拆出 kernel/rootfs/rootfs_data）
dmesg | grep -i eeprom                         # 应无输出
iw dev                                         # phy0 2.4G ch1 / phy1 5G ch36
ip addr show br-lan                            # 192.168.10.1
```

Web：浏览器打开 `http://192.168.10.1`，默认无密码，登录后先设 root 密码。

**持久化验证（关键）**：在 Web 里改一项配置（如 WiFi 名称）→ 保存 → `reboot` → 重连后确认配置仍在。若在，则 overlay 落盘成功，配置不再丢失。
