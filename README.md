# 中兴 F7000MV3 的 ZWRT 固件自动编译仓库

适用机型：中国移动 **中兴 ZXHN F7000MV3**（硬件 V3.0，板型识别 `vid=11`）
上游固件：[fxfall/ZWRT](https://github.com/fxfall/ZWRT)（基于 ImmortalWrt）的 `next` 分支
当前状态（2026-12-26）：**首个自动编译的固件已在真机成功刷入、重启并从闪存启动**，日常使用正常。详见下方「目前成果」。

本仓库不修改上游源码，只在自动编译时注入板级文件和一个首次启动修复脚本：

- `board/zx279133-zte-f7000mv3.dts` → `target/linux/zte/files/arch/arm64/boot/dts/zte/`
- `board/zte_f7000mv3.mk` → `target/linux/zte/image/boards/community/`
- `files/` → 上游 `files/` 覆盖层

---

## 一、目前成果

### 1.1 首次刷机已经成功

| 项目 | 实测结果 |
| --- | --- |
| 刷入固件 | 首次自动编译的「干净默认版」，上游 `fxfall/ZWRT` `next` @ `13e8d55` |
| 构建记录 | GitHub Actions 运行 `51950227406`，Release `zwrt-F7000MV3-20261226-13e8d55` |
| 系统版本 | `ZWRT 25.12-SNAPSHOT r0-13e8d55`，机型 `ZTE ZXHN F7000MV3` |
| 闪存分区 | `/proc/mtd` 为 5 个分区：`u-boot 3M / others 2M / parameter tags 2M / kernel 16M / ubi 233M` |
| 文件系统 | UBI 1864 个可用擦除块、0 坏块；`/overlay` 可用约 189 MiB（193,624 KB） |
| 内存 | 总计 448,128 kB，可用约 329 MiB |
| 有线网口 | `lan1`、`lan2`、`lan3`、`lan4` 全部注册（对应 SMAC0..3）；接在 `lan2` 的电脑协商 1000 Mb/s 全双工 |
| 光模块 | GN28L97 XG-PON；校准状态 `calib_status=applied`，来源 `bob_GN28L96_gpon.bin`，分区 `mtd2`；2026-12-27 接光纤实测正常：PON O5、LOID 认证成功、OMCI 就绪，收光 -18.45 dBm、发光 1.69 dBm、模块温度 55.3 °C、供电 3.328 V |
| USB | 两个 xHCI 控制器均正常；实测插入 64 GB U 盘识别为 `/dev/sda`（SuperSpeed） |
| 指示灯 | 9 个逻辑灯全部注册：`green:power`、`green:pon`、`red:los`、`green:lan1..4`、`green:usb1`、`green:usb2` |
| 芯片自检 | `zwrt-ppu-selftest --all`：通过 8 项、失败 0 项、跳过 2 项 |
| 日志 | 启动日志中无 `error`、`fail`、`oops`、`panic`、`warn` |

刷机路径：从原厂 V2.3.0P1N3（U-Boot V2.0.0P1N18）经 kernel2 过渡进入 initramfs，再 `sysupgrade -n` 写入，**未拆机、未用 TTL**。

### 1.2 首次固件发现的小问题：多了一个不存在的 2.5G 端口

- **现象**：刷完后 LuCI「端口状态」里除了 `lan1`～`lan4`，还多出一个 `eth0`，被显示成 2.5GbE。
- **原因**：F7000MV3 只有 4 个千兆口。但上游通用的网络初始化脚本 `/etc/board.d/02_network` 会把 NPPT 控制器 `&nppt` 对应的 `eth0` 当作一个 LAN 端口写进 `/etc/board.json` 和网桥 `br-lan`；而 `&nppt` 在这块板上没有接 2.5G 物理层芯片（PHY），该接口没有载波，驱动却上报 `speed=2500`，于是被网页画成了 2.5GbE。
- **处理**：已新增首次启动脚本 `files/etc/uci-defaults/99-f7000mv3-drop-nppt-eth0`，开机时自动把 `eth0` 从 `/etc/board.json` 和 `/etc/config/network` 的网桥端口列表里移除。内核里的 `eth0` 网卡仍然存在（无载波、不桥接），不影响任何功能。
- **现状**：`1198e3e` 之后的所有构建都自带这个修复；首次刷入的那台设备已手动修好，刷新 LuCI 后端口列表只剩 `lan1`～`lan4`。首次 Release 的文件本身仍是修复前的版本。

### 1.3 其他已知问题与待验证项

| 项目 | 现状 |
| --- | --- |
| 指示灯 | 9 个逻辑灯全部注册，**实测物理指示灯全部正常**（2026-12-26 核对） |
| Reset 键引脚 | 仍沿用 F7005MV3/F7015MV3 的候选值（gpio0.4），未单独验证长按触发行为（目前也没有可用 bootweb）；不影响日常使用 |
| USB 自检 | `zwrt-ppu-selftest` 里 USB 一项显示跳过，但两个 xHCI 都工作，插 U 盘能识别为块设备。默认包集只带 `kmod-usb-storage`，没有自动挂载和文件系统模块，U 盘需要手动挂载 |
| 光口实测 | 2026-12-27 已接光纤实测正常：PON O5（Operation）、业务通道就绪、LOID 认证成功、OMCI 就绪；收光 -18.45 dBm、发光 1.69 dBm，光模块温度 55.3 °C、电压 3.328 V，校准状态 `applied`（`bob_GN28L96_gpon.bin`，mtd2）。未插纤时状态 O1、LOS=1 属正常 |
| 网口插线 | 只实测了 `lan2` 接电脑千兆；`lan1`、`lan3`、`lan4` 驱动均注册但未逐一插线 |
| U-Boot 环境变量 | 仍保留刷机时的三段式（kernel → kernel2 → zxboot）。第一段直接成功，后两段指向的区域已被覆盖，属无害残留；新系统下这几个分区只读，清理需要进 U-Boot 控制台 |
| bootweb | **目前没有可用版本**，详见第六节 |

---

## 二、F7000MV3 与 F7005MV3 的对比

结论先说：**两机在平台层几乎就是同一台机器，唯一实质性的硬件差异是有线网口**。F7000MV3 是 4 个千兆口（内部 GE PHY），F7005MV3 是 1 个 2.5G 口（RTL8221B）+ 3 个千兆口。其余差异都在固件版本和本机配置数据上。

### 2.1 可检查的相同点

以下事实都可以直接拿两台机器的原厂整片备份、原厂系统输出或刷机后的系统输出核对：

| 对比项 | 两机实测情况 | 怎么检查 |
| --- | --- | --- |
| 主控 | 都是 ZX279133（双核 Cortex-A53），512 MiB 内存，256 MiB SPI-NAND | 原厂启动日志、设备树、内存容量 |
| 原厂闪存布局 | 14 个分区节点，各分区的偏移和大小完全一致 | 两份原厂备份的分区表或原厂 `/proc/mtd` |
| 第三方 5 分区布局 | 两机刷入 ZWRT 后都是：`u-boot` 3M@`0x0`、`others` 2M@`0x300000`、`parameter tags` 2M@`0x500000`、`kernel` 16M@`0x700000`、`ubi` 233M@`0x1700000` | 刷机后 `cat /proc/mtd` |
| U-Boot 环境变量位置 | 都在 `0x280000`，长度都是 128 KiB；`mtdparts`、`mtdids`、`ethaddr`、`ipaddr`、`serverip` 等条目一致 | 读原厂备份 `0x280000` 起始的 128 KiB |
| 原厂环境变量差异 | 只有 3 项不同：`bootargs` 的 `vid`（11 对 5）、`versioninfo`（P1N18 对 P1N19）、`fdtcontroladdr` | 解出两份 env 文本逐行比对 |
| 原厂系统 | 都是 Linux 5.4.196 + JFFS2 根文件系统；解包后 1079 个共同文件的内容逐字节相同 | 解包两份原厂 `rootfs` 后做文件哈希比对 |
| 板级引脚初始化脚本 | 原厂 `etc/rcS.d/S45BSP_power_and_driver_cap` 对 `vid=5` 和 `vid=11` 写入相同的四组光口/时钟寄存器值 | 查看原厂 rootfs 的同名脚本 |
| 光模块 | 都是 GN28L97 XG-PON；光 I2C 在 gpio0.9/gpio0.10；激光控制脚 gpio2.2 低有效；F7000MV3 接纤实测 O5、校准确认 `applied` | 原厂启动日志 `GN28L97 found`、原厂设备树；刷机后 `zte-ponctl ddm` |
| 光校准数据 | `parameter tags` 里的 JFFS2 都包含同名、同大小、同格式的 `bob_GN28L96_gpon.bin`（1028 字节）。F7000MV3 的 JFFS2 在分区内偏移 `0xa0000`，F7005MV3 在 `0x20000`；ZWRT 的读取代码会遍历所有擦除块自动寻找，不写死偏移 | 解包参数区 JFFS2；刷机后 `zte-ponctl ddm` 看是否 `applied` |
| 光校准模板文件 | 原厂 rootfs 自带的 `BOB_GN28L96_GPON_ZX279133_11.bin` 与 `_5.bin` 哈希完全相同，只是通用模板 | 比对两份 rootfs 里的模板文件 |
| USB | 都是 USB 3.0 + USB 2.0 两个 xHCI 控制器（寄存器基址 `15008000` 与 `15010000`） | 原厂启动日志、刷机后 `dmesg` 和 `/sys/bus/usb/devices` |
| 指示灯名称 | 都是 9 个逻辑灯：电源、PON、LOS、LAN1～4、USB1、USB2；F7000MV3 实测全部正常 | 刷机后 `ls /sys/class/leds` 并与实际灯位核对 |
| U-Boot 版本线 | 都是 U-Boot 2021.01 的 ZTE 定制构建：F7000MV3 为 V2.0.0P1N18（2023-12-29），F7005MV3 为 V2.0.0P1N19（2024-05-07）；镜像均为加密容器 | 原厂 env 的 `versioninfo`、原厂 `u-boot` 分区 |
| 原厂系统版本 | 都是 V2.3.0P1Nx 系列：F7000MV3 为 V2.3.0P1N3，F7005MV3 为 V2.3.0P1N11 | 原厂网页或 `/etc/version` |

刷机后的验证结果也互相印证：F7000MV3 的 PON 校准能自动加载（`calib_status=applied`、`calibrated=1`、`ddm_valid=1`），4 个 LAN 口对应 SMAC0～3，双 USB、9 个 LED 和 NPU 自检都通过，说明平台层复用是成立的。

### 2.2 唯一的实质硬件差异：网口

| 对比项 | F7000MV3 | F7005MV3 |
| --- | --- | --- |
| 2.5G 口 | **没有**。原厂日志先报 `r8226b_phy_probe`，随后两次 `r8226b init failed!`，再报 `xmac0 not support phy type 0`，说明 2.5G 物理层芯片和 XMAC0 的 SerDes 都没有接 | 1 个，RTL8221B（MDIO0 上 PHY 1） |
| 千兆口 | 4 个，全部是芯片内部 GE PHY，地址 `0xa`、`0xb`、`0xc`、`0xd`，对应 `lan1`～`lan4` | 3 个（PHY `0xb`～`0xd`） |
| 原厂日志证据 | `smac_init mac = 0x0/0x1/0x2/0x3`、`all ports 5`、`portmask 0x8f` | 2.5G 口正常初始化 |
| 对设备树的影响 | `&mdio0` 下挂 `0xa`～`0xd` 四个内部 PHY，走 `direct_ge_ports` 的 `port@0..3`；`&nppt` 只保留 `label = "eth0"` 和 `managed = "in-band-status"`（沿用已验证的 4×千兆板 SK-D849L 写法），使驱动能正常打开且保持无载波，不参与网桥 | 照常配置 2.5G PHY 和 `&nppt` |

正因为这块板没有 2.5G 物理层，才出现了 1.2 节说的「幽灵 2.5G 端口」：`eth0` 这个网络设备是芯片 NPPT 控制器自身的接口，不是面板上的物理口。

### 2.3 其他差异（不影响移植）

- 两台机器的 `others` 分区只有第一个 4 KiB 块不同（原厂启动元数据），其余相同；尾部 `0x4C0000` 起的 256 KiB（bootweb 槽位）在两台原厂备份里都是空白。
- 原厂 rootfs 里 F7005MV3 多出 10 个文件，均为地区版本或旧插件内容（例如甘肃配置、`vasdocker`、3 个管理插件页面），与硬件无关。
- 光校准 JFFS2 所在的擦除块偏移不同（见上表），因为每个分区大小一样但数据摆放不同；设备树里两个分区的位置和大小是一致的。

---

## 三、固件种类与选择

本仓库通过 GitHub Actions 编译以下几种固件，文件都发布在仓库的 Releases 页面。

### 3.1 四种固件一览

| 种类 | 包集 | 文件特征 | 适合谁 |
| --- | --- | --- | --- |
| **干净默认版（clean）** | 上游默认 ONU 包集，共 258 个包；不含审计、频率调节和任何额外插件 | 发布名 `zwrt-F7000MV3-clean-<日期>-<提交>`；含 `initramfs-clean.itb` 和 `squashfs-sysupgrade-clean.bin`；自带 `eth0` 修复 | 想要最小、最接近上游默认的人，也是**日常想保持干净时的首选**。首次发布 `zwrt-F7000MV3-20261226-13e8d55` 是它的前身（尚未包含 `eth0` 修复；当前设备已手动修好） |
| **标准版（plain）** | 干净默认版 + `luci-app-zte-oc`（含中文语言包）+ `luci-app-zte-audit` + `zte-audit`，共 262 个包 | 发布名带 `-plainfull`；`squashfs-sysupgrade.bin`、`initramfs.itb`、`.manifest` | **日常使用推荐**。比默认版多一个频率/超频调节页面和审计工具，其他都与上游默认一致；自带 `eth0` 修复 |
| **完整版（full）** | 标准版 + 11 个显式选中的插件包：`luci-app-zte-iptv`、`zte-iptv-omcproxy`、`zte-iptv-msd`、`luci-app-prism`、`luci-app-flowproxy`、`mcfast`、`luci-app-lumen`、`luci-app-zmesh`、`zmeshd`、`zmeshd-ir`、`zmesh-ctl`，加上依赖后共 285 个包；**不生成** `initramfs.itb` | 发布名带 `-plainfull`；升级文件带 `-full` 后缀：`...-squashfs-sysupgrade-full.bin` | 需要 IPTV、Prism、FlowProxy、Lumen、ZMesh 等插件的人。包集与 F7005MV3 的「完整版」对应 |
| **开权限安装版（rw）** | 与干净默认版相同的 258 包（不含审计、频率调节和插件），但设备树去掉了 `u-boot` 和 `others` 两个分区的只读属性 | 发布名带 `-rw`；升级文件带 `-rw` 后缀：`...-squashfs-sysupgrade-rw.bin`；发布页附有编译后设备树的只读属性检查结果 | **只用于给安装 bootweb 或改 U-Boot 环境变量做准备的临时固件**，不推荐日常使用；刷完后应刷回普通版本 |

> 说明：上游默认包集里已经包含 LuCI、dropbear SSH、PPP、PON 工具、NPU/SQM 和 USB 存储等 ONU 基础功能。标准版和完整版都带 `99-f7000mv3-drop-nppt-eth0` 首次启动脚本，不会再出现幽灵 2.5G 端口。

### 3.2 怎么选

- **只想稳定日常用、想有审计和频率调节**：选**标准版（plain）**。
- **需要 IPTV、Prism、FlowProxy、Lumen、ZMesh 等插件**：选**完整版（full）**。
- **想尽量少装东西、贴近上游默认**：选**干净默认版（clean）**；后续构建已自带 `eth0` 修复。
- **准备将来装 bootweb 或改 U-Boot 环境变量**：才用**开权限安装版（rw）**；目前没有可用 bootweb，普通用户不用选它。
- 文件超过 15 MiB 是正常的（内核 16 MiB 分区 + 233 MiB UBI 分区布局，升级包里是内核加根文件系统）。

---

## 四、刷机说明

### 4.0 刷前必读

- 刷机会把原厂系统覆盖掉，**不可逆**；回到原厂需要 TTL 串口或编程器写回整片备份。
- 刷机前必须先做原厂整片备份（256 MiB），并校验备份的 SHA256 与切片回读结果；备份文件里含本机 SN、LOID、宽带账号等敏感数据，不要外传。
- 刷机全程不要动 `parameter tags`（光校准分区）；`u-boot` 和 `others` 在普通固件里保持只读，不需要写。
- 下文所有 `...` 的文件名请替换为你实际下载的文件名；刷前先核对 Release 里的 `SHA256SUMS.txt`。
- 本仓库不包含任何设备密码、超管账号、LOID/SN 或整片备份；开原厂 telnet 的凭据和步骤请以你自己的本地归档为准。

### 4.1 从原厂首次刷入（2026-12-26 实测路径，免拆机、免 TTL）

> **完整详细步骤见 [`docs/kernel2-刷机法.md`](docs/kernel2-刷机法.md)**（含每一步的命令、预期输出、env 构造方法、失败处理）。下面只是摘要。
> kernel2 刷机法实测用到的两份固件已放在 [`firmware/kernel2/`](firmware/kernel2/)：`zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb`（15,800,000 字节，SHA256 `22e0b21d…`）和 `zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin`（16,445,732 字节，SHA256 `9304d01d…`），原厂 telnet 阶段使用的 `mtdrw` 在 [`tools/mtdrw/`](tools/mtdrw/)。原厂解锁 telnet 实际使用 [traceless/zte133-flash](https://github.com/traceless/zte133-flash) 的 `zteonu.py`（`--adapt` 开临时 telnet、`--solidify restart` 固化为 `root/Zte521`），`bootweb_env.py` 与 `mtdrw` 也出自同一仓库；详见 `docs/kernel2-刷机法.md` 第零节。

条件：原厂系统仍能登录并已打开 root telnet（原厂开临时 telnet 并固化为永久 telnet 的做法属于破解步骤，本仓库不展开，且相关凭据不在仓库里）。

1. **连接电脑**：网线接光猫 `lan2`，电脑有线网卡设为静态 `192.168.1.100/24`，不设网关（实测用 `lan2` 成功）。确认 `http://192.168.1.1` 或 telnet 能通。
2. **准备文件**：使用 `firmware/kernel2/` 里的 `initramfs.itb`（约 15.8 MB）和 `squashfs-sysupgrade.bin`（约 16.4 MB），先核对文件大小和 SHA256（见 `firmware/kernel2/SHA256SUMS.txt`）。在电脑上起一个本地 HTTP 服务（例如 `python -m http.server 8000 --bind 192.168.1.100`），让光猫用 `curl` 拉取 `mtdrw`、`initramfs.itb` 和 `sysupgrade.bin`。
3. **上传引导镜像**：把 `mtdrw` 传到 `/tmp/mtdrw` 并 `chmod +x`；把 `initramfs.itb` 传到 `/upgtempfile/initramfs.itb`。注意原厂 `/tmp` 只有 15 MiB，放不下 15.8 MB 的镜像，所以 `initramfs.itb` 要传到 `/upgtempfile`（100 MiB 内存盘）。上传后先核对两端 SHA256 一致。
4. **把引导镜像写入空闲的 kernel2 分区**（原厂分区表里的 `/dev/mtd8`，物理偏移 `0x3F00000`）：
   ```sh
   /tmp/mtdrw erase /dev/mtd8 0 0x1000000
   /tmp/mtdrw write /dev/mtd8 0 0xF116C0 /upgtempfile/initramfs.itb
   /tmp/mtdrw read /dev/mtd8 0 0xF116C0 /upgtempfile/verify.bin
   sha256sum /upgtempfile/verify.bin /upgtempfile/initramfs.itb
   ```
   其中 `0xF116C0` 就是 15,800,000 字节（本次镜像的大小）；回读 SHA256 必须与本地一致。
5. **改写 U-Boot 环境变量中的启动命令**（env 位于 `/dev/mtd0` 的 `0x280000`，长 128 KiB；先备份原 env，再修改 `bootcmd` 并回读校验。详细格式、校验方法和可复制的生成代码见 `docs/kernel2-刷机法.md` 第五节）：
   ```text
   mtd read spi-nand0 0x88000000 0x700000 0x1000000; bootm 0x88000000#config-1; mtd read spi-nand0 0x88000000 0x3f00000 0x2800000; bootm 0x88000000#config-1; zxboot
   ```
   含义：先启动 kernel 分区里的系统；失败则启动 kernel2 里的引导镜像；再失败走原厂 `zxboot`。第一次重启时 kernel 分区还是原厂内容，会失败落到第二段进入 initramfs。
6. **重启进入内存系统**：`reboot` 后约 36 秒，SSH（22 端口）和网页（80 端口）重新上线，确认系统是 `ZWRT 25.12-SNAPSHOT r0-13e8d55`、`cat /proc/mtd` 已是 5 分区。可以先检查 4 个 LAN 口、`zte-ponctl ddm`（校准应为 `applied`）、`zwrt-ppu-selftest --all`。
7. **写入闪存系统**：把 `squashfs-sysupgrade.bin` 传到 `/tmp/sysupgrade.bin` 并核对 SHA256，然后执行：
   ```sh
   ubidetach -m 4 2>/dev/null || true
   ubiformat /dev/mtd4 -y
   sysupgrade -n /tmp/sysupgrade.bin
   ```
   第一次从原厂切换过来必须先用 `ubiformat /dev/mtd4` 擦掉旧的 UBI 分区，让新系统从干净分区建立根文件系统。写入过程中 SSH 会断开，约 60 秒后新系统重新上线。
8. **首次登录**：浏览器打开 `http://192.168.1.1`，用户 `root`，默认空密码；登录后立刻设置密码。需要接光纤上网时，在 PON 配置页填写你的 SN/LOID 和上网参数。本首发版本（13e8d55）首次启动可能多显示一个 `eth0` 2.5GbE 幽灵端口，手动修复命令或升级到后续版本的做法见 `docs/kernel2-刷机法.md` 第八节。

如果走 TTL 串口方式，也可以在 U-Boot 控制台直接 `tftpboot` 加载 `initramfs.itb` 后 `bootm`，后续从第 6 步开始相同；本仓库实测的是上面的 kernel2 过渡法。

### 4.2 已经是 ZWRT 时升级或切换版本

普通版本之间（干净默认、标准版、完整版）互相切换，**不需要** `ubiformat`，直接升级即可：

- **网页方式**：LuCI → 系统 → 备份/升级 → 刷写新固件，上传 `...-squashfs-sysupgrade.bin`（完整版是 `...-squashfs-sysupgrade-full.bin`）。从没有 `eth0` 修复的首次版升级到后续版本时，建议不勾选「保留配置」，让首次启动脚本重新生成干净的 `/etc/board.json` 和网络配置。
- **SSH 方式**：
  ```sh
  # 先把升级包传到 /tmp，核对 SHA256 后：
  sysupgrade -n /tmp/xxx-squashfs-sysupgrade.bin   # 不保留配置
  # 或想保留现有配置：
  sysupgrade /tmp/xxx-squashfs-sysupgrade.bin
  ```
- 刷完后约 1 分钟设备重启完成，配置被清空时页面会回到首次设置状态。
- 如果当前设备还是首次版且不想重刷，也可以手动去掉幽灵端口：
  ```sh
  sed -i "/list ports 'eth0'/d" /etc/config/network
  tr -d '\n' < /etc/board.json | sed 's/,[[:space:]]*"eth0"//g; s/"eth0",[[:space:]]*//g' > /tmp/board.json.new && mv /tmp/board.json.new /etc/board.json
  /etc/init.d/network reload
  ```
  等待约 30 秒后刷新 LuCI 端口状态页即可（操作前建议备份这两个文件）。

### 4.3 开权限安装版（rw）的用途与操作

rw 版只做一件事：让 Linux 能写 `u-boot` 和 `others` 分区，为将来安装 bootweb、写入新的 U-Boot 环境变量做准备。**目前还没有可用的 F7000MV3 bootweb，所以刷了 rw 版之后没有后续写入步骤，不建议现在刷。**

如果你将来需要用到它：

1. 用和普通升级相同的方式刷入 `...-sysupgrade-rw.bin`（`sysupgrade -n`）。
2. 启动后确认权限已经放开：
   ```sh
   cat /sys/class/mtd/mtd0/flags   # 应为 0x0（可写）；0x400 表示只读
   cat /sys/class/mtd/mtd1/flags   # 应为 0x0
   ```
3. 写入任何内容前先整块备份：
   ```sh
   dd if=/dev/mtd0 of=/tmp/mtd0.backup bs=128k
   dd if=/dev/mtd1 of=/tmp/mtd1.backup bs=128k
   ```
   把备份取回电脑保存。
4. 后续装 bootweb 时的目标位置（仅供参考，现在不要写）：
   - bootweb 槽位：`/dev/mtd1` 内偏移 `0x1C0000`（物理 flash `0x4C0000`），大小 256 KiB；
   - U-Boot 环境变量：`/dev/mtd0` 内偏移 `0x280000`，长度 128 KiB，写前必须先备份原 128 KiB、构造带正确 CRC 的新环境变量、写完回读校验。
5. 装完后刷回标准版或完整版等正常固件；正常固件的设备树仍然保持 `u-boot`/`others` 只读，不影响 U-Boot 里配置好的 bootweb 启动链。

> 风险提示：写 U-Boot 环境变量是单点风险。环境变量损坏时 U-Boot 会退回默认命令 `zxboot`，而原厂系统已被覆盖，设备将无法启动，只能靠 TTL 或编程器写回整片备份。所以在有可用 bootweb 和充分测试之前，不建议动环境变量。

### 4.4 如何回到原厂

软件层面没有回退命令。回到原厂需要：

- 用 TTL 串口进入 U-Boot 控制台重写分区，或
- 用 SPI-NAND 编程器把原厂整片备份（256 MiB，`flash.bin`）写回闪存。

原厂整片备份的 SHA256 校验值和切片文件请以本地归档记录为准。

### 4.5 刷坏了怎么办

- 系统/内核/UBI 写坏：如果 U-Boot 还能进控制台（TTL）或 TFTP，可以用 `initramfs.itb` 重新引导再刷；没有 TTL 时只能拆机接串口或上编程器。
- U-Boot 环境变量写坏：同上，必须 TTL 或编程器。
- 光校准区 `parameter tags` 平时不写，不需要恢复；即使误操作，整片备份里也有原始数据。
- 重申：**整片原厂备份是唯一的底牌**，请至少在电脑和离线介质各留一份。

---

## 五、固件文件与命名速查

| 文件 | 含义 |
| --- | --- |
| `zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb` | 标准版（plain）附带的引导镜像，用于首次从原厂迁移或救砖（内存运行） |
| `zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin` | 标准版（plain）的闪存升级包 |
| `zwrt-zte-zx279133-zte_f7000mv3-initramfs-clean.itb` | 干净默认版（clean）附带的引导镜像 |
| `zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade-clean.bin` | 干净默认版（clean）的闪存升级包 |
| `zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade-full.bin` | 完整版（full）的闪存升级包 |
| `zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade-rw.bin` | 开权限安装版（rw）的闪存升级包，仅用于装 bootweb 前准备 |
| `*.manifest` | 该固件包含的软件包清单，可用来核对包数和版本（文件名带 `-clean` / `-full` / `-rw` 后缀或没有后缀） |
| `SHA256SUMS.txt` | 发布文件的 SHA256 校验值，刷前核对 |
| `f7000mv3-clean.compiled.dts`、`clean-dtb-check.txt`；`f7000mv3-rw.compiled.dts`、`rw-dtb-check.txt` | clean 版和 rw 版发布页里附带的设备树反编译结果与只读属性检查结论 |

---

## 六、关于 bootweb：目前没有可用版本

- F7005MV3 的预编译 bootweb（`bootweb-f7005-ubi.img`）不能用于 F7000MV3：它只认 F7005MV3 的板型和 U-Boot 指纹（N19/N22），而 F7000MV3 的 U-Boot 是 V2.0.0P1N18，`flash[0:0x20000]` 的 SHA256 为 `ffa88a072e85ac1dfe423d0144858003eda6d5a6d0fabf7cd7b0cb82117660ed`，不在白名单里；bootweb 内部还要求升级包板型为 `zte_f7005mv3`。
- 为 F7000MV3 适配 bootweb 需要实机确认 U-Boot 重定位基址、`eth0`（内部千兆口）驱动结构、Reset 按键引脚，而且要在 U-Boot 环境变量里加入「先加载 bootweb 再启动内核」的启动链。在没有 TTL 串口、且当前系统下 `u-boot`/`others` 只读（改不了环境变量）的情况下做这些验证风险过高，已暂缓。
- **本仓库目前不提供 bootweb 镜像**；第四节第 3 小节的 rw 开权限安装版只是为了将来有条件时做准备，它本身不包含 bootweb。
- 如果哪天真要安装 bootweb，基本思路是：刷 rw 版打开写权限 → 把适配并验证过的 bootweb 镜像写到 `others` 尾部 `0x4C0000` → 修改 U-Boot 环境变量让启动命令先尝试 bootweb、失败或正常返回后再启动内核 → 刷回正常固件。

---

## 七、自动编译方式

### 7.1 工作流

仓库里有三套 GitHub Actions 工作流，都运行在 `ubuntu-22.04` 上：

| 工作流文件 | 触发条件 | 产物 |
| --- | --- | --- |
| `.github/workflows/build-f7000mv3.yml` | 推送到 `main` 且改动 `board/**`、`files/**` 或该工作流文件；也可在 Actions 页面手动运行 | 同时编译**标准版（plain）**和**完整版（full）**两个任务；成功后由 `publish` 任务合并发布 Release，标签形如 `zwrt-F7000MV3-<日期>-<提交>-plainfull` |
| `.github/workflows/build-f7000mv3-clean.yml` | 推送到 `main` 且改动该工作流文件；也可手动运行 | 只编译**干净默认版（clean）**；成功后发布 Release，标签形如 `zwrt-F7000MV3-clean-<日期>-<提交>` |
| `.github/workflows/build-f7000mv3-rw.yml` | 推送到 `main` 且改动 `rw/**` 或该工作流文件；也可手动运行 | 只编译**开权限安装版（rw）**；成功后发布 Release，标签形如 `zwrt-F7000MV3-rw-<日期>-<提交>` |

共同步骤：清理磁盘、加 12 GiB 交换分区、安装编译依赖、浅克隆 `fxfall/ZWRT` 的 `next` 分支、注入板级文件和 `files/` 覆盖层（rw 工作流用 `rw/zx279133-zte-f7000mv3-rw.dts` 覆盖普通设备树）、更新并安装软件源、复用下载缓存和编译缓存、生成配置、下载源码、并行编译、收集产物并发布。标准版/完整版的配置与 F7005MV3 的构建仓库一致；干净默认版和 rw 版使用同一套「干净默认」配置（上游默认 ONU 包 + initramfs），工作流里会显式检查插件类配置均未开启。干净默认版和 rw 版在收集产物时都会反编译编译出来的设备树，逐分区检查只读属性：干净默认版要求 `u-boot`、`others`、`parameter tags` 全部只读，rw 版要求 `u-boot`、`others` 可写而 `parameter tags` 只读，任何一项不符就让构建失败。

注意：工作流每次实时克隆上游 `next` 分支，不固定上游提交；同一配置在不同日期编译可能得到不同的上游代码。需要复现某次固件时，以对应 Release 里记录的提交号为准。

### 7.2 自行触发编译

- 在 Actions 页面选择对应工作流，点击「Run workflow」并选择 `main` 分支；
- 或者修改对应路径下的文件后推送到 `main`。注意不要随意改 `board/`、`files/` 或 `rw/`，否则会自动触发新的编译；干净默认版工作流只监听自己的文件，改动其他路径不会触发它。

### 7.3 本地目录结构

```text
board/
  zx279133-zte-f7000mv3.dts         F7000MV3 设备树（4×GE 内部 PHY、PON、USB、5 分区）
  zte_f7000mv3.mk                   镜像配置（板型名、分区大小、支持设备标识）
files/
  etc/uci-defaults/99-f7000mv3-drop-nppt-eth0
                                    首次启动从 board.json 和 br-lan 去掉幽灵 eth0
rw/
  zx279133-zte-f7000mv3-rw.dts      开权限版设备树：仅去掉 u-boot、others 的只读属性
  README.md                         说明该变体的差异和用途
firmware/
  README.md                         实测固件说明
  kernel2/
    zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb           写 kernel2 用的内存引导镜像
    zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin 写入闪存的系统包
    SHA256SUMS.txt                  上述两份固件的 SHA256
tools/
  mtdrw/                            原厂 telnet 阶段使用的 mtdrw（可执行文件、源码、编译脚本）
docs/
  kernel2-刷机法.md                 从原厂首次刷入的详细步骤（命令、env 修改、验收、排错）
.github/workflows/
  build-f7000mv3.yml                标准版 + 完整版
  build-f7000mv3-clean.yml          干净默认版
  build-f7000mv3-rw.yml             开权限安装版
README.md                           本文件
```

---

## 八、版本记录

| 日期 | 提交 | 内容 |
| --- | --- | --- |
| 2026-12-26 | `5650b96` | 最初的 F7000MV3 移植文件和编译工作流 |
| 2026-12-26 | `0943f62` | 固定运行环境为 `ubuntu-22.04`；构建成功，产物为**干净默认版**（258 包，含 initramfs），随后在真机首次刷入成功（Release `zwrt-F7000MV3-20261226-13e8d55`） |
| 2026-12-26 | `1198e3e` | 新增 `99-f7000mv3-drop-nppt-eth0` 首次启动脚本，修复幽灵 2.5G 端口 |
| 2026-12-26 | `2b22e7b` | 编译工作流扩展为标准版（plain）和完整版（full）双版本，包集与 F7005MV3 对应 |
| 2026-12-26 | `4060928` | 新增开权限安装版（rw）工作流，用于将来安装 bootweb 前打开 `u-boot`/`others` 写权限 |
| 2026-12-26 | `1d4adaf` | 用中文重写 README：目前成果、与 F7005MV3 的对比、固件选择、刷机说明、bootweb 现状 |
| 2026-12-26 | 本次 | 新增干净默认版（clean）工作流，持续自动编译 258 包干净默认固件；README 更新为指示灯实测全部正常 |
| 2026-12-27 | 本次 | 接光纤实测正常（PON O5、LOID 认证成功、OMCI 就绪，收光 -18.45 dBm、发光 1.69 dBm，校准 `applied`）；README 已知问题与验收状态更新 |
| 2026-12-27 | 本次 | 新增 kernel2 刷机法详细文档 `docs/kernel2-刷机法.md`；把实测使用的固化固件放入 `firmware/kernel2/`，原厂阶段使用的 `mtdrw` 放入 `tools/mtdrw/`；README 第四节目录同步 |

最新构建和产物请以仓库 Actions 与 Releases 页面为准。

---

## 九、安全与凭据说明

- 本仓库是公开仓库，**不包含**任何原厂超管密码、普通用户密码、telnet 密码、LOID、SN、MAC 地址或整片闪存备份。
- 原厂整片备份（`flash.bin`）包含本机所有配置和密钥，请只保存在本地或私有位置，不要上传到公开仓库或公开网盘。
- 刷机、尤其是开权限安装版和将来可能的环境变量写入，都有变砖风险；请确认自己已经理解第四节的风险提示并保留好备份。

---

## 十、致谢与参考

- 上游固件：[fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt 分支，含新设备适配指南）
- 编译工作流结构参考：[NARIO520/zwrt-f7005mv3](https://github.com/NARIO520/zwrt-f7005mv3)
- 4×千兆无 2.5G 的 ZX279133 设备树写法参考：上游 `zx279133-skyworth-sk-d849l.dts`
- ZTE ONU 系列设备树与候选引脚参考：上游 `zx279133-zte-f7005mv3.dts`、`zx279133-zte-f7015mv3.dts`
- 原厂解锁 telnet 与刷机工具参考：[traceless/zte133-flash](https://github.com/traceless/zte133-flash)（`zteonu.py`、`aes_ecb.py`、`bootweb_env.py`、`mtdrw` 出处）与 [Septrum101/zteOnu](https://github.com/Septrum101/zteOnu)（`zteOnu.exe`）
- 刷机工具与 bootweb 相关研究参考：同上
