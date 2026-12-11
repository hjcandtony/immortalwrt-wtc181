# TP-Link WTC181 ImmortalWrt 定制固件（fix18 · UBI 自愈版 · 双镜像 · 中国本地化 · 快照 · 升级全链路统一）

目标：可持久化配置、且**坏块出现在任意位置都能自愈**的正式固件。
UBI/UBIFS 根（单一 autoresize `rootfs` volume），带 LuCI Web 管理界面，改配置重启不丢。**双镜像**：`breed.bin` 走 Breed 刷（覆盖），`sysupgrade.bin` 走系统内刷（保留配置）。

## fix18 相对 fix17 的变化（升级 compat 全链路统一 + README 版本更正）
- **升级永不报错**：把 `98-wtc181-defaults` 里 `compat_version` 从 `1.0` 改为 `1.1`。镜像 metadata 由 `$(Device/nand)` 继承 dsa-migration 已是 `1.1`，本机 UCI 也是 `1.1`，三者统一。本机升级、新固件升本机、新固件升新固件，全部 `1.1 → 1.1`，不再出现 `(1.0→1.1)` 红字，也无需 `IGNORE_MINOR_COMPAT`/`-n` 丢配置。
- 同步更正 `wtc181-device.mk` / `build.yml` / `build_local.sh` 中描述旧 1.0 的注释，源码内部一致；无编译断言拦截。
- 保留 fix17 全部内容：Web「备份与更新」页内的快照功能（初始化基线 / 创建 / 恢复 / 删除 / 上限 1-99 / 跨升级保留）、主题与语言下拉、无 mtdblock、CGI 与脚本 chmod。
- README 标题从 fix16 更正为 fix18（此前遗留旧标题导致仓库页面显示错版本）。
- 新系统首次进「备份与更新」需先点一次「初始化基线」，再创建快照才有恢复按钮。

## fix16 相对 fix15 的唯一变化（修复 fix15 编译在"验证产物"阶段失败）

fix15 用 GitHub Actions 编译到最后一步 `Verify artifacts (two images)` 失败：
`ERROR: could not read compat_version from image CONTROL`。原因是 fix15 加的断言从 sysupgrade-tar 的 `./CONTROL` 里读 `compat_version`，但 `./CONTROL` 是文件清单、不含该字段（metadata 在镜像 trailer 里），所以永远读到 `<unset>`，把本来正常的镜像误判为不可交付。

fix16 **只删掉那条多余断言**（build.yml），不改任何编译参数：
- compat_version 由编译配置保证 1.0（device.mk 去掉 dsa-migration → upstream 默认回落 1.0），运行系统 UCI 也钉在 1.0，两边天然一致，无需运行时断言。
- 固件功能、分区、WiFi/VPN/VLAN(NAT 用的 kmod-8021q 保留)、NTP 等与 fix15 完全相同。

## fix15 相对 fix14 的核心变化（系统内 Web 升级修复 + 精简，以本节为准）

1. **系统内升级彻底修复（对齐 compat 1.0）**：实机取证确认——旧镜像 metadata `compat_version=1.1`（`$(Device/dsa-migration)` 误打，本板从来是 DSA），而运行系统 UCI 是 `1.0`，fwtool 判定次版本不一致拒绝带配置升级。fix15 从 `wtc181-device.mk` 去掉 `$(Device/dsa-migration)`，镜像 metadata 回落 `1.0`；`98-wtc181-defaults` 把运行系统 compat 显式设为 `1.0`；build.yml/build_local.sh 断言镜像必须是 `1.0`。两边一致 → Web 界面直接刷 + 保留配置可成功。
2. **当前已刷机器同步修复（本次 SSH 实机已做）**：机器上的 `/lib/upgrade/platform.sh` 原本缺 `tplink,wtc181` 分支，Web 升级会走 `default_do_upgrade` 找不到 `firmware` 分区。已补进 `nand_do_upgrade` 分支组（备份 `/lib/upgrade/platform.sh.bak-fix15`），机器 compat 已是 `1.0`，无需改。
3. **删除无效的 opkg 源脚本**：实机确认 master 用 **apk**（`/usr/bin/apk`、`/etc/apk/repositories.d/distfeeds.list`），根本没有 `/etc/opkg/distfeeds.conf`，fix14 的 `97-wtc181-opkg-source` 及 USTC 断言完全无效 → 已删除。软件源如需换国内镜像，正确位置是 apk 的 `customfeeds.list`，本版不擅自替用户改源。
4. **VPN 精简**：只保留 OpenVPN + IPsec(strongSwan) + WireGuard 三类；**保留 `kmod-8021q`**（802.1Q VLAN 子接口，用户需要 VLAN / trunk / 单臂路由，不可删）。
5. **保留**：WiFi 初始无密码（`encryption none` 无 key）、root 初始空密码（`passwd -d root`）、NTP 阿里+腾讯、无 `cn.ntp.org.cn` 坏源、country CN、HE20/HE80、时区 CST-8。

> 下方 fix14/fix13 历史记录中"opkg 源切中科""compat 设 1.1"两条已被 fix15 作废，仅作历史留档。

fix14 相对 fix13 的核心变化（本机体检问题修复 + 中国本地化补齐）：
1. **WiFi 初始密码留空**：两个 AP 由 `psk2`+PMK 改为 `encryption none`、删除 `option key`。出厂无密码，进 LuCI 自行设置；SSID 与密码互不绑定，可随意改。
2. **root 初始密码留空**：源码不设 root 密码，并在 98-wtc181-defaults 里 `passwd -d root` 兜底。注意 dropbear 拒绝空密码登录，首次需用 LuCI/串口设一次密码后才能 SSH。
3. **修复 NTP 坏源**：`cn.ntp.org.cn`（实机解析为空、被 dnsmasq 每 4 分钟报 DNS-rebind 刷屏）替换为 `time.cloud.tencent.com`；保留 `ntp.aliyun.com`。两个均为腾讯云/阿里云官方公网 NTP。
4. **opkg 软件源切国内镜像**：新增 `97-wtc181-opkg-source` 首启脚本，把 `downloads.immortalwrt.org` / `mirrors.vsean.net/openwrt` 永久替换为中科大 `mirrors.ustc.edu.cn/immortalwrt`（ImmortalWrt 官方推荐的国内镜像；阿里云无 ImmortalWrt 镜像）。刷机/恢复出厂后自动生效。
5. **编译期校验同步**：去掉 PMK/密码断言，改为校验 WiFi open×2、无 key 行、国内 NTP×2、无坏 NTP 源、opkg 镜像脚本存在。
6. 信道保持 `auto`（按用户选择）：`ACS: Survey based ACS failed` 是 auto 模式下 hostapd 扫描失败自动回退到默认信道，属无害提示；如需彻底消除须改固定非 DFS 信道。

fix13 相对 fix12 的核心变化（fix12 实测仍刷不进去，真正修复）：
1. **放弃"删除上游 dsa-migration"的做法**：fix12 编译期试图从 mt7621.mk 删掉 `$(Device/dsa-migration)` 让 metadata 回落 1.0，实测无效——固件 metadata 仍是 1.1，而系统 UCI 被写成 1.0，`(1.0-1.1)` 不匹配被 fwtool 拒绝。fix13 保留上游标记（metadata 维持 1.1），改为把**运行系统 UCI 的 compat_version 无条件设为 1.1**，两边都是 1.1，带配置升级直接通过。
2. **修掉编译期断言的漏洞**：fix12 的 CONTROL 断言在提取失败时 `IMG_COMPAT` 为空就跳过检查，导致 1.1 固件被放行。fix13 改为：读不到 compat_version 直接编译失败；读到但不是 1.1 也失败。确保不会再交付刷不进去的固件。
4. **（已废弃）WiFi 密码改为 PMK 加密存储** —— fix14 起改回标准明文/留空，可在 LuCI 随意改 SSID 与密码，互不绑定。

3. 已刷 fix12 的机器需手动执行一次 `uci set system.@system[0].compat_version='1.1'; uci commit system`（uci-defaults 只在首启跑，不会自动纠正旧机）。

fix12 相对 fix11 的核心变化（修复系统内升级刷不进去）：
1. **移除上游 `$(Device/dsa-migration)` 标记**：上游 tplink_wtc181 设备定义带 dsa-migration，会给 sysupgrade metadata 打上 `compat_version=1.1`；而运行系统 UCI 无此字段、fwtool 读到 `1.0`，`1.0 != 1.1` 且保留配置时直接被拒（`Config cannot be migrated from swconfig to DSA`），强制更新 `-F` 也无法绕过该项。本板从一开始就是 DSA、无 swconfig→DSA 迁移，该标记是错误的。编译期在 mt7621.mk 的 wtc181 块内剔除它，metadata compat 回落 1.0，`sysupgrade.bin` 系统内刷 + 保留配置可直接升级成功。
2. **uci-defaults 显式写 `compat_version='1.0'`**：新系统 UCI 带明确值，长期与 metadata 1.0 对齐，杜绝再次出现版本不匹配。
3. 编译脚本（build.yml / build_local.sh）加断言确认 wtc181 块内无 dsa-migration，防回退。

fix11 相对 fix10 的核心变化（中国本地化，4 项，均在源码层且带编译期校验）：
1. **无线国家码 `country 'CN'`**（两个 radio）：从世界安全模式 `country 00` 切到中国法规域，5G 的 161/165、2G 的 12/13 恢复可选，发射功率按国内法规。
2. **WiFi 初始密码留空（open）**：出厂两个 AP 均为 `encryption none`、无 `option key`；首次进 LuCI 自行设置密码（PMK 方案已废弃）。
3. **时区 `CST-8`（POSIX UTC+8）**：不依赖未打包的 zoneinfo，`/etc/TZ` 由 `98-wtc181-defaults` 首启写入，解决 date/日志慢 8 小时。
4. **NTP 换国内源**：`ntp.aliyun.com` + `cn.ntp.org.cn`，移除国内不可达的 `time.google.com`。

注：5G 的 52–144 仍由 LuCI 前端过滤（MT7915 AP 不支持 DFS），与 `country CN` 无关。

fix10 相对 fix9 的核心变化：**同一套参数产出两个固件**——裸 `breed.bin` 给 Breed、标准 `sysupgrade-tar` 给系统内刷机（配套 `platform.sh` 支持 wtc181 的 `nand_do_upgrade`）；清理 `ipsec-vpnd` 启动报错。
fix9 相对 fix8 的核心变化：**放弃 squashfs+jffs2 overlay，改用 UBI/UBIFS**。
fix8 是按“这一台机器的坏块在 0x7dc0000”做的分区截断，属于定制解；同型号批量部署时坏块位置每台不同，截断救不了。
UBI 挂载时扫描全部 PEB、跳过坏块、用预留好块重映射（`-E 5`），坏块在任何位置都不影响系统 —— 这才是通用自愈解，也是原厂固件的做法。

## 1. 仓库内容

```
.github/workflows/build.yml          构建工作流（产出 breed + sysupgrade 两个固件，分两个 Artifact）
patches/mt7621_tplink_wtc181.dts     WTC181 DTS（kernel + ubi 双分区 + 内联 eeprom + 双色电源灯）
patches/wtc181-device.mk             设备定义（双镜像：breed 裸 bin + sysupgrade-tar）
patches/platform.sh                  升级脚本（wtc181 走 nand_do_upgrade，系统内刷机保留配置）
config/diffconfig.sysupgrade         正式固件编译配置（UBIFS + LuCI + PPPoE + VPN + 驱动）
config/diffconfig.initramfs          最小 initramfs 配置（仅作救砖备选）
files/etc/config/*                   网络/WiFi/LuCI 中文与 Argon 默认配置
files/usr/bin/wtc181-netled          双色电源灯 WAN 状态机脚本
files/etc/init.d/wtc181-netled       状态灯 procd 守护
files/etc/uci-defaults/98-wtc181-defaults  首启禁用 ubihealthd，自删（见 §4 说明）
files/etc/uci-defaults/99-vpn-default-off  首启禁用 strongSwan/ipsec/ipsec-vpnd 服务，自删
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
5. 完成后在 Artifacts 下载**两个**固件（名字标清用途）：
   - `wtc181-BREED-flash` → `*-breed.bin`：裸 `[uImage kernel][UBI]`，给 **Breed** 刷（首次刷机 / 救砖，覆盖清配置）。
   - `wtc181-SYSUPGRADE-flash` → `*-sysupgrade.bin`：标准 sysupgrade-tar + metadata，给**系统内** LuCI / `sysupgrade` 命令刷（升级保留配置）。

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
4. **双镜像（fix10）**：同一套 DTS/kernel/UBI 参数产出两个固件：
   - **breed.bin**：`append-kernel | pad-to KERNEL_SIZE | append-ubi` —— 裸 `[uImage][UBI]`，Breed 直接 bootm。
   - **sysupgrade.bin**：`sysupgrade-tar | append-metadata` —— 标准 OpenWrt tar 包（内含 `sysupgrade-tplink,wtc181/{CONTROL,kernel,root}` + fwtool metadata）。系统内刷机时 `platform.sh` 把 `tplink,wtc181` 走标准 `nand_do_upgrade`：kernel 写 mtd `kernel`、UBIFS 写 `rootfs` 卷、`/etc/config` 保留。`CI_KERNPART=kernel`/`CI_UBIPART=ubi`/`CI_ROOTPART=rootfs` 为 nand.sh 默认值，与 DTS 完全一致，无需额外设置。这两个镜像内容等价、可互相替换。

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
- **WiFi 6 默认 + 编译期保护**：2.4G 默认 `HE20`、5G 默认 `HE80`（802.11ax），手机搜索时会显示 WiFi 6 的"6"图标。workflow 与本地脚本在**编译时**强校验这两个值，被改成 VHT（WiFi 5）会直接编译失败，保证刷机即用。**这是编译期检查，不干涉运行时**：开机没有任何强制脚本，在 LuCI 里手动改 htmode/信道完全保留，重启不会被覆盖。（历史：曾因运行时改动/保留旧配置导致 5G 变成 `VHT80` 没有"6"图标，源码默认值本身一直正确。）
- **WiFi MAC**：编译输入框的 MAC 会 sed 进 `wifi-device` **和** `wifi-iface` 两段（MT76 只认 iface 段的 BSSID），同时替换 DTS 内联 eeprom 里的 MAC 字节，双保险。设备上一级阶层的例子：2.4G/5G BSSID 与输入框一致。
- **信道自动 + 屏蔽 DFS**：两个 radio 的 `channel` 均为 `auto`（ACS 自动选空闲信道）；5G 额外设 `acs_exclude_dfs=1`，ACS 自动跳过 DFS 信道。LuCI 无线页面的信道下拉框也已过滤掉 5G 的 52–144 DFS 信道（`files/www/.../wireless.js`），手动也选不到，彻底避免选到 DFS 后 AP 起不来。**注意**：MT7915 是 DBDC，一个 radio 只有一个信道，5G 设成 STA 客户端时该 radio 的 AP 无法共存（信道被客户端占用），这是硬件限制；删掉客户端接口后 AP 自动恢复。WISP 桥接建议 5G 连上级、2.4G 发热点（或反之），分开两个 radio。
- **ubihealthd**：按早前决定保持禁用（`98-wtc181-defaults` 首启禁用并自删）。**注意**：改用 UBI 后它重新有了实际用途（周期性 UBI 卷健康检查）；如需启用，删除 `files/etc/uci-defaults/98-wtc181-defaults` 再编译即可，包本身仍在镜像里。
- **温度**：MT7621 主线内核没有温度驱动，CPU 温度读不到；MT7915 有 hwmon 温度节点，但按需求本版不启用、不在 Web 显示。
- **系统备份**：不做独立备份脚本；如需备份配置，用 LuCI 自带“备份/升级”页。

## 5. 刷机（两种方式，各有专用固件）

### 方式 A：系统内升级（日常用，**保留配置**）
在当前固件已能进系统时用这个：
1. LuCI → 系统 → 备份/升级 → 上传 `*-sysupgrade.bin`，勾选“保留配置”，执行。
   或命令行：`sysupgrade -c /path/to/*-sysupgrade.bin`（`-c` 保留配置）。
2. 走标准 `nand_do_upgrade`：kernel 写 mtd `kernel`、UBIFS 写入 `rootfs` 卷，`/etc/config` 自动恢复。
3. 刷完自动重启，串口 115200 观察；看到 `UBI: attaching mtd2`、`UBIFS: mounted UBI device 0` 即成功。

> 这个 tar 镜像带 fwtool metadata 且 `platform.sh` 已支持 wtc181，校验能通过；不要再需要用 `-F` 强刷。

### 方式 B：Breed 刷机（首次 / 救砖，**覆盖清配置**）
系统进不去、或首次从原厂刷过来时用这个：
1. 进 Breed，用默认的“固件更新”直接刷 `*-breed.bin`（固定写 `0x200000`）；不要用编程器方式指定 `0x6c0000`，也不要指定 `0x6c0000` 的地址参数。
2. 保留一份上次能用的 initramfs `.bin` 作救砖镜像。
3. **刷机前建议先在 Breed 里对 `ubi` 分区做一次擦除**（`flash erase` 对应分区 / Web 清掉旧 jffs2 数据），避免旧分区数据干扰 UBI 识别。不要碰 `factory_boot`。
4. 刷完重启，串口 115200 观察，看到 `UBI: attaching mtd2`、`UBIFS: mounted UBI device 0` 且能进 shell 即成功。

> 救砖：若新固件无法启动，进 Breed 用同样“固件更新”把保留的 initramfs `.bin` 或 `*-breed.bin` 刷回即可。Breed 在 `factory_boot`，只要不写它，机器不会真砖。

> 注意：**不要用系统内方式刷 `*-breed.bin`**（它是裸 bin，没有 metadata，会被 sysupgrade 拒绝）；也**不要用 Breed 刷 `*-sysupgrade.bin`**（它是 tar 包，Breed 不认）。两个固件各走各的通道。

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
