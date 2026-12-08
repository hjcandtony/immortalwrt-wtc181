# TP-Link WTC181 ImmortalWrt 定制编译仓库

目标：先编译一个**可由 Breed 直接刷入 `firmware` 分区**的最小 initramfs 固件，验证 NAND/分区/按键/eeprom 加载；通过后再做可 sysupgrade 的完整固件。

## 1. 这个仓库里有什么

```
.github/workflows/build.yml          GitHub Actions 工作流
patches/mt7621_tplink_wtc181.dts     WTC181 自定义 DTS（原厂 15 分区表）
patches/wtc181-device.mk             设备定义，工作流按需追加到 mt7621.mk
config/diffconfig.initramfs          最小 initramfs 配置
files/etc/config/*                   网络/WiFi/系统配置
files/etc/hotplug.d/firmware/11-mt76-caldata   从 art 分区加载 eeprom 的兜底脚本
scripts/build_local.sh               本地一键编译（可选）
scripts/verify.sh                    镜像校验
```

## 2. 上传到 GitHub

1. 新建一个 **私有仓库**（eeprom 里有别人的 MAC，不建议公开）。
2. 把本目录**全部内容**（包括隐藏的 `.github/`）上传到仓库根目录。
3. 进入 Actions → `Build WTC181 ImmortalWrt (Breed initramfs)` → `Run workflow`。
4. 输入参数：
   - `source_branch`：默认 `master`（当前 ImmortalWrt 主线为 6.18 内核）。如要稳定分支可填 `openwrt-24.10`。
   - `wifi_mac_2g` / `wifi_mac_5g`：**强烈建议改成你自己机器的 MAC**。默认值是 eeprom 提供者那台机器的 MAC，直接用会冲突。
5. 编译完成后在 Artifacts 下载 `wtc181-initramfs`。

> 第一版最小镜像说明：LAN IP 是 `192.168.10.1`（不是 Breed 的 `192.168.1.1`），网线接 LAN1-LAN4；这一版**故意不含 LuCI**，所以没有 Web 管理页面。SSH 使用 dropbear，端口 22，用户 root。

> 故障修复记录：首轮编译时 `Verify artifact` 报 `initramfs image not found`，根因是 `config/diffconfig.initramfs` 里的设备选择符号曾误写为 `CONFIG_TARGET_DEVICE_ramips_mt7621_DEVICE_tplink_wtc181=y`，正确的符号是 `CONFIG_TARGET_ramips_mt7621_DEVICE_tplink_wtc181=y`。错误符号会被 `make defconfig` 静默忽略，导致没有选中 WTC181，也就不会生成镜像。现已修正，并在配置阶段提前检查，避免再次白编译。

> 编译加速：之前 `.ccache` 缓存虽然存在，但配置里没有启用 `CONFIG_CCACHE=y`，所以 ccache 实际没工作。现已加入 `CONFIG_DEVEL=y` + `CONFIG_CCACHE=y` + `CONFIG_CCACHE_DIR=".ccache"`，并把 ccache 上限设为 5G；同时新增缓存 `openwrt/staging_dir` 和 `openwrt/build_dir/toolchain-*`，避免每次重新编译交叉工具链。首次缓存填充后，后续同分支同配置编译时间应显著缩短。工作流会在日志里打印 `ccache -s`，可确认命中率。

> 故障修复记录（克隆失败）：第一次加入 toolchain 缓存后，`Clone ImmortalWrt` 报 `fatal: destination path 'openwrt' already exists and is not an empty directory`。根因是 `actions/cache` 在 clone 之前恢复 `openwrt/staging_dir` 时提前创建了 `openwrt/` 目录。现已把 `Clone ImmortalWrt` 移到所有缓存步骤之前，并在 clone 前加 `rm -rf openwrt` 兜底。

> 分阶段编译（当前工作流）：为定位 `target/linux install` 失败，构建拆成 5 个独立阶段（toolchain → kernel+DTB → packages → kernel image/initramfs → 最终整合）。每阶段单独日志，失败立即用 `V=s` 详细重试并把真实错误打出来，不用再等两小时才看到 `ERROR: target/linux failed to build` 这种无信息量的总结行。注意：拆分**不减少总编译时间**，只加快定位；加速靠 `dl` + `ccache` 缓存。**已移除 `staging_dir` 缓存**——恢复半个构建树会造成时间戳错乱，第二次构建反而从 1h39m 变成 2h9m，且可能是 install 阶段失败的元凶。

## 3. 关键实现说明

- **DTS 分区**：完全照抄你原厂 `/proc/mtd` 的 15 个分区，`firmware` 在 `0x6c0000`，`rootfs_data` 大小 `0x1580000`。没有启用 EX220 的 `mediatek,nmbm`，因为原厂日志是 RedBoot 分区表 + factory BBT，不是 NMBM。
- **按键**：reset=GPIO8、WPS=GPIO6（低有效）。
- **LED**：power=4、usb=13、wan-orange=14、lan=15、wifi5g=16、wifi2g=18、wan-green=45。若某个灯不亮或对应错误，需真机逐灯实测后改 DTS。
- **LAN/WAN**：`switch0` port0-3 = lan1-4，port4 = wan；如果实际 WAN 口不对，交换 `port@4` 标签即可。
- **eeprom**：实机验证这台机器的 `art` 分区开头是随机数据，不是有效 eeprom，所以**不要**用 nvmem 指向它。正确做法有双保险：
  1. DTS 里通过 `mediatek,eeprom-data` 把 3584 字节 eeprom **直接内联**到 wifi 节点，驱动第一步就能读到，不打印 `eeprom load fail` warning。数据是 `files/lib/firmware/mediatek/mt7915_eeprom_dbdc.bin` 的逐字节拷贝（MD5 `c7b8a6c4c3b8276562394be5b5619b70`）。
  2. 同一份文件也打包进 `/lib/firmware/mediatek/`，作为驱动 fallback 路径的备份。
  3. `hotplug.d/firmware/11-mt76-caldata` 已改成 no-op，禁止再从 `/dev/mtd2` 复制垃圾数据覆盖正确文件。
- **串口**：`console=ttyS0,115200`（Breed 也是 115200，已统一）。

## 4. 刷机（Breed）

1. 进 Breed，环境变量确认 `gpio.customized.reset=8L`，否则按 reset 进不去 Breed。
2. 备份当前 `firmware` 分区和 `art` 分区。
3. 在 Breed 里写 `firmware` 分区，起始 `0x006c0000`。
   - **绝对不要**写 `factory_boot`（`0x0-0x40000`）；
   - 不要写 `kernel` 分区，它只有 4MB。
4. 刷完重启，串口观察启动日志。

## 5. 启动后必须检查

```
cat /proc/mtd          # 15 个分区，和原厂表一致
dmesg | grep -i nand   # 不应再出现 "Failed to initialize nand chip"
ls /dev/mtd*           # 应存在
iw dev                 # wlan0/wlan1 或双频 PHY 出现
cat /proc/mtd | grep art
```

再验证：改一个配置 → `reboot` → 配置仍在（overlay 落盘成功）。

## 6. 已知限制 / 下一步

- 这是**最小验证固件**，不带 LuCI，目的是先解决 NAND。
- 如果启动日志仍报 NAND 初始化失败，把完整串口日志发我，我按日志补 DTS/ECC 或驱动补丁。
- 最小系统通过后，再做第二阶段：加入 LuCI、完整软件包、正确的 sysupgrade 布局。
- 别人提供的 eeprom 校准值不一定贴合你这台机器；如果有机会 dump 出你自己的 `art`，替换后重新编译即可。
- 首轮实机验证发现：只选 `kmod-mt7915e` 不够，它还不会自动拉入固件文件，必须同时选 `kmod-mt7915-firmware`，否则报 `Direct firmware load for mediatek/mt7915_rom_patch.bin failed with error -2`，驱动 probe 失败（`error -12`）。已在最小配置里补上。
- MT7915 DBDC 单卡双频：第二个 PHY 的路径是 `0000:02:00.0+1`，不是 `0000:02:01.0`；`files/etc/config/wireless` 已修正。
