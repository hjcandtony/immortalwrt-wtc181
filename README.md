# TP-Link WTC181 ImmortalWrt 定制固件（fix9 · UBI 自愈版）

目标：可持久化配置、且**坏块出现在任意位置都能自愈**的正式固件。
UBI/UBIFS 根（单一 autoresize `rootfs` volume），带 LuCI Web 管理界面，改配置重启不丢。可由 Breed 直接刷入。

fix9 相对 fix8 的核心变化：**放弃 squashfs+jffs2 overlay，改用 UBI/UBIFS**。
fix8 是按“这一台机器的坏块在 0x7dc0000”做的分区截断，属于定制解；同型号批量部署时坏块位置每台不同，截断救不了。
UBI 挂载时扫描全部 PEB、跳过坏块、用预留好块重映射（`-E 5`），坏块在任何位置都不影响系统 —— 这才是通用自愈解，也是原厂固件的做法。

## 1. 仓库内容

```
.github/workflows/build.yml          构建工作流（产出 sysupgrade 正式固件）
patches/mt7621_tplink_wtc181.dts     WTC181 DTS（kernel + ubi 双分区 + 内联 eeprom + 双色电源灯）
patches/wtc181-device.mk             设备定义（uImage(kernel)+UBI 裸镜像）
config/diffconfig.sysupgrade         正式固件编译配置（UBIFS + LuCI + PPPoE + VPN + 驱动）
config/diffconfig.initramfs          最小 initramfs 配置（仅作救砖备选）
files/etc/config/*                   网络/WiFi/LuCI 中文与 Argon 默认配置
files/usr/bin/wtc181-netled          双色电源灯 WAN 状态机脚本
files/etc/init.d/wtc181-netled       状态灯 procd 守护
files/etc/uci-defaults/98-wtc181-defaults  首启禁用 ubihealthd，自删（见 §4 说明）
files/etc/uci-defaults/99-vpn-default-off  首启禁用 strongSwan 服务，自删
files/etc/hotplug.d/firmware/11-mt76-caldata  no-op，禁止覆盖正确 eeprom
files/lib/firmware/mediatek/mt7915_eeprom_dbdc.bin  正确 eeprom（MD5 c7b8a6c4…）
scripts/build_local.sh               本地一键编译（默认 sysupgrade）
scripts/verify.sh                    镜像校验（默认校验 sysupgrade）
```

## 2. 上传并编译

1. 新建**私有仓库**（eeprom 内含他人 MAC，不建议公开）。
2. 把本目录**全部内容**（含隐藏的 `.github/`）上传到仓库根目录。
3. Actions → `Build WTC181 ImmortalWrt (sysupgrade + LuCI)` → `Run workflow`。
4. 参数：`source_branch` 默认 `master`；`wifi_mac_2g` / `wifi_mac_5g` 改成你自己机器的 MAC。
5. 完成后在 Artifacts 下载 `wtc181-sysupgrade-luci`，得到 `*tplink_wtc181*ubifs-sysupgrade.bin`。

> 关于 UBIFS 的隐藏开关：ImmortalWrt master 的 mt7621 子目标 FEATURES **不含 `ubifs`**，导致 `USES_UBIFS` 不被选中、`make defconfig` 丢弃 `CONFIG_TARGET_ROOTFS_UBIFS`，编译在 `Generate config` 阶段报 `UBIFS rootfs not selected`。工作流已在 `Apply WTC181 customisation` 步骤用 sed 给 `mt7621/target.mk` 的 FEATURES 补上 `ubifs`，无需手动改。本地编译脚本同理。

本地编译（可选）：

```sh
./scripts/build_local.sh master 00:0C:43:26:46:78 00:0C:43:26:59:97
MODE=rescue ./scripts/build_local.sh master   # 仅编译救砖 initramfs
```

## 3. 分区与镜像格式（核心，勿改）

1. **静态分区对齐 Breed 的 `0x200000`**：`breed-mt7621-r3g` 固件更新固定把镜像写到 `0x200000` 并从那里 bootm。DTS 静态表只有三块：
   - `factory_boot` `0x0-0x40000`（Breed，read-only，**绝对不动**）；
   - `kernel` `0x200000` 起 4 MiB（裸 uImage）；
   - `ubi` `0x600000` 到 flash 末尾 `0x8000000`（约 122 MiB）。
2. **UBI 自愈原理**：镜像为 `append-kernel | pad-to KERNEL_SIZE | append-ubi`。UBI 镜像内只有一个 autoresize 的 `rootfs` volume（UBIFS 可写，overlay 就在其中）。`UBINIZE_OPTS=-E 5` 预留 5 个 PEB 做坏块重映射：UBI 挂载时扫描所有块，坏块（无论物理位置）自动跳过并换到好块。因此不再需要 fix8 的坏块截断，也不怕同型号其它机器坏块位置不同。
3. **bootargs**：`ubi.mtd=ubi root=ubi0:rootfs rootfstype=ubifs`。内核启动后由 UBI 挂载 rootfs，不再用 `/dev/mtdblock3` + mtdsplit。
4. **经典镜像格式**：裸 uImage(kernel) + UBI，Breed 可直接 bootm（不是 FIT+UBI sysupgrade-tar）。

## 4. 关键实现

- **串口**：`console=ttyS0,115200`（Breed 与内核已统一）。
- **按键**：reset=GPIO8、WPS=GPIO6，均低有效（实机确认）。WPS 短按开启 AP WPS PBC，长按走 STA WPS；reset 长按 ≥5s 是恢复出厂，调试时勿直接按。
- **双色电源灯**（实测极性）：红灯 = GPIO4 高有效，绿灯 = GPIO3 高有效。DTS 两灯都 `default-on`，所以内核 LED 驱动起来时红绿同亮；随后 `/usr/bin/wtc181-netled` 接管：
  - 正在获取上级 IP / PPPoE 拨号 / 无默认路由：绿灯灭，红灯闪（1s 亮 / 1s 灭）；
  - 外网可达（有默认路由且能 ping 通 `223.5.5.5`）：红灯灭，绿灯常亮；
  - 拔线、拨号失败、无外网超过 120 秒：红灯常亮，绿灯灭。
  - **WISP（WiFi 连上级）**：状态机同时检查 `wwan` 与 `wan`，任一个 up 且能 ping 通即切绿灯；所以用 WiFi 上网时灯同样会变绿。
  - 注意：Breed 阶段的灯由 Breed 自己控制，固件无法改变。
- **其它 LED**：wan-orange=GPIO14、wan-green=GPIO45 跟 WAN link；lan=GPIO15 跟 LAN1 link；wifi5g=GPIO16(phy1tpt)、wifi2g=GPIO18(phy0tpt)。本轮未改动这些脚的极性。
- **LAN/WAN**：`switch0` port0 = WAN，port1/2/3 = LAN1/LAN2/LAN3，port4 未引出并禁用；br-lan 只桥接 lan1-lan3，系统里看不到 lan4。LAN IP `192.168.10.1`。
- **中文/主题**：`CONFIG_LUCI_LANG_zh_Hans=y` 一次性拉入全部简体中文翻译；默认主题 `/luci-static/argon`，bootstrap 保留作回退。
- **PPPoE**：`ppp`、`ppp-mod-pppoe`、`luci-proto-ppp` 均编译进去，LuCI 里可直接选 PPPoE。
- **USB**：全部 USB 内核模块已删除（机器无 USB 口），本地与 Actions 都会硬检查。
- **VPN（编译进去，默认关闭）**：WireGuard、OpenVPN(openssl)、IPsec/strongSwan 三套已编译，含 kmod、工具与 LuCI 界面。不预置任何 VPN 接口；strongSwan 服务由 `99-vpn-default-off` 显式 disable。用时在 LuCI 配置即可，无需重编。
- **VLAN / 单臂路由**：已加入 `kmod-8021q`，支持 802.1Q 子接口。
- **eeprom / MAC**：3584 字节正确 eeprom 内联进 DTS wifi 节点，LAN MAC 内联进 gmac0；art 分区被固件覆盖，故不再依赖 nvmem；hotplug 脚本为 no-op。
- **WiFi DBDC**：第二个 PHY 路径为完整 PCIe 路径 `0000:02:00.0+1`，避免 netifd 生成重复 radio。
- **ubihealthd**：按早前决定保持禁用（`98-wtc181-defaults` 首启禁用并自删）。**注意**：改用 UBI 后它重新有了实际用途（周期性 UBI 卷健康检查）；如需启用，删除 `files/etc/uci-defaults/98-wtc181-defaults` 再编译即可，包本身仍在镜像里。
- **温度**：MT7621 主线内核没有温度驱动，CPU 温度读不到；MT7915 有 hwmon 温度节点，但按需求本版不启用、不在 Web 显示。
- **系统备份**：不做独立备份脚本；如需备份配置，用 LuCI 自带“备份/升级”页。

## 5. 刷机（Breed）

1. 进 Breed，用默认的“固件更新”直接刷 `ubifs-sysupgrade.bin`（固定写 `0x200000`）；不要用编程器方式指定 `0x6c0000`。
2. 保留一份上次能用的 initramfs `.bin` 作救砖镜像。
3. **刷机前建议先在 Breed 里对 `ubi` 分区做一次擦除**（`flash erase` 对应分区 / Web 清掉旧 jffs2 数据），避免旧分区数据干扰 UBI 识别。不要碰 `factory_boot`。
4. 刷完重启，串口 115200 观察；看到 `UBI: attaching mtd2`、`UBIFS: mounted UBI device 0` 且能进 shell 即成功。

> 救砖：若新固件无法启动，进 Breed 用同样“固件更新”把保留的 initramfs `.bin` 刷回即可。Breed 在 `factory_boot`，只要不写它，机器不会真砖。

## 6. 启动后验证

```
cat /proc/mtd                                   # factory_boot / kernel / ubi 三块
cat /proc/cmdline                               # 含 ubi.mtd=ubi root=ubi0:rootfs rootfstype=ubifs
ubinfo -a                                        #ubi0: rootfs volume, autoresize
mount | grep -E 'ubi0|ubifs'                    # root 挂在 ubi0:rootfs (ubifs)
dmesg | grep -i eeprom                          # 应无输出
iw dev                                          # phy0 2.4G ch1 / phy1 5G ch36
ip -br link show type vlan                      # 有 wan 与 lan1-lan3，无 lan4
ip addr show br-lan                             # 192.168.10.1
cat /sys/class/leds/red:power/brightness        # 开机瞬间 1；外网通后 0
cat /sys/class/leds/green:power/brightness      # 开机瞬间 1；外网通后 1
ifstatus wan                                    # 确认 WAN 状态与灯一致
```

Web：`http://192.168.10.1`，默认无密码，登录后先设 root 密码。

**持久化验证**：在 Web 里改一项配置 → 保存 → `reboot` → 确认配置仍在。
**坏块自愈验证**：`ubinfo -a` 显示 `rootfs` volume 为 autoresize；`dmesg | grep -i 'bad block\|scrub'` 可看 UBI 是否正确跳过坏块。
