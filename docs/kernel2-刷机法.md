# F7000MV3 从原厂刷入 ZWRT：kernel2 过渡法详细步骤

本文描述的是 2026-12-26 在真实 **ZTE ZXHN F7000MV3**（原厂 V2.3.0P1N3，U-Boot V2.0.0P1N18）上实际走通并验证过的刷机路径：**不拆机、不接 TTL**，先借原厂空闲的 `kernel2` 分区引导 ZWRT 的 initramfs，再在内存系统里把 ZWRT 写入 `kernel` + `ubi` 分区。

> 本文所有命令均在原厂 root telnet 或 ZWRT 的 SSH 中执行，PC 上的操作会单独标明。
> 刷机不可逆，动手前请务必确认已经保留**整片原厂备份**（256 MiB `flash.bin`）。仓库不包含任何设备密码、LOID、SN 或整片备份。

---

## 零、这次实际是怎么刷的，以及工具出处

**最终执行的步骤就是本文写的内容**，区别只是当时不是人工逐条敲命令：2026-12-26 刷机时，电脑端的临时脚本（起 HTTP 服务、登原厂 telnet、上传文件、回读校验、写 kernel2、改 env、重启后 SSH 写入系统）把第 1～7 步串起来自动跑了；操作者在真正不可逆的那一步（`ubiformat /dev/mtd4` + `sysupgrade -n`）做了确认。所以“确认一下就刷好了”的体感是正常的——脚本替你执行了下面这些命令，没有跳过任何一步。本文把这些步骤展开成可以手工复现的命令。

用到的工具出处如下（也都是这次实际使用的版本）：

| 工具 | 在本次刷机中的作用 | 出处 |
| --- | --- | --- |
| `zteonu.py`、`aes_ecb.py` | 在已知原厂超管账号的前提下开启临时 telnet，并固化为永久 telnet（`root / Zte521`） | [traceless/zte133-flash](https://github.com/traceless/zte133-flash) 的 `flash-script/`（本地使用版本 HEAD `d0ab356`，2026-12-23）。`zteonu.py` 是 zteOnu-adapt 的 Python 移植，协议逆向自 `fac_open_gui` / `Zte_Telnet_open1009.exe` |
| `mtdrw` | 原厂 telnet 下对 `/dev/mtdN` 做 raw MTD 的 `info/read/write/erase`：上传 `initramfs.itb` 后写 `kernel2`，以及读写 `0x280000` 的 env | 同仓库 `mtdrw/`，**直接取用上游现成的二进制文件**（本次刷机用的就是它，本仓库没有重新编译）。同目录的 `mtdrw.c` 是上游随附的、按原始二进制反汇编恢复的等价实现；`mtdrw` 可执行文件、源码和编译脚本已原样复制到本仓库 [`tools/mtdrw/`](../tools/mtdrw/)（二进制 SHA256 `14de0b9c…`） |
| `bootweb_env.py`（连同 `bootweb_mtdrw.py`、`boards.py`） | 本次实际用它读取设备当前 env、修改 `bootcmd` 并写回校验（写前自动备份 `env.orig.<时间>.bin`） | 同仓库 `flash-script/`。F7000MV3 与 F7005MV3 的 env 位置和大小相同（`0x280000`，128 KiB），所以直接用 `--board f7005mv3` 的默认参数加 `--value` 指定 F7000 的三段式命令 |
| `zteOnu.exe`（可选替代） | 已知超管账号时开启 telnet 的现成可执行程序 | [Septrum101/zteOnu](https://github.com/Septrum101/zteOnu)（`vhu231` 的修改编译版） |

`zteonu.py` 开 telnet 的典型命令（不含任何真实账号、密码和 MAC）：

```text
# 1) 只用超管账号开临时 telnet（不写永久配置）
python zteonu.py --ip 192.168.1.1 --user <原厂超管账号> --pass "<原厂超管密码>" --mac <电脑有线网卡MAC> --adapt
# 2) 确认临时 telnet 可登录后，固化为永久 telnet（root / Zte521，原地重启 telnetd，不重启光猫）
python zteonu.py --ip 192.168.1.1 --user <原厂超管账号> --pass "<原厂超管密码>" --mac <电脑有线网卡MAC> --adapt --solidify restart
```

- `--mac` 填**电脑有线网卡的 MAC**（Windows 上必须手填，格式如 `AA-BB-CC-DD-EE-FF`）；不知道超管密码时这些工具无法工作。
- 这些破解工具、超管密码都不在本仓库中，需要从上面的上游仓库自行获取并承担相应风险。
- 当时 `env` 是用 `bootweb_env.py` 从**设备当前 env** 修改 `bootcmd` 后写回的；本文 5.2 节给的“从整片备份生成 `env.new.bin`”是等价的手工方法（已核对三份原厂 env 完全一致：整片备份切片、分区切片、写前备份），任选其一即可，核心都是只替换 `bootcmd` 并重算 CRC32。

---

## 一、原理：为什么叫 kernel2 过渡法

F7000MV3 的原厂 SPI-NAND 分区表（`cat /proc/mtd`，共 14 个节点，大小/偏移与 F7005MV3 一致）：

| 节点 | 大小 | 起始偏移 | 名称 | 说明 |
| --- | --- | --- | --- | --- |
| mtd0 | `0x10000000` | 0 | whole flash | 整片聚合视图（可写，env 也在这里） |
| mtd1 | `0x00300000` | `0x00000000` | u-boot | U-Boot 本体，**不能擦写** |
| mtd2 | `0x00200000` | `0x00300000` | others | 原厂启动元数据，**不要动** |
| mtd3 | `0x00200000` | `0x00500000` | parameter tags | 光模块校准数据（JFFS2），**不要动** |
| mtd4 | `0x00200000` | `0x00700000` | wlan | 本机无 Wi-Fi |
| mtd5 | `0x00800000` | `0x00900000` | usercfg | 原厂用户配置 |
| mtd6 | `0x00600000` | `0x01100000` | middle | 原厂中间件 |
| mtd7 | `0x02800000` | `0x01700000` | kernel1 | 原厂主系统内核（40 MiB） |
| **mtd8** | `0x02800000` | `0x03f00000` | **kernel2** | **原厂备用内核槽，本次过渡用的就是它前 16 MiB** |
| mtd9 | `0x03200000` | `0x06700000` | osgi1 | 原厂系统 |
| mtd10 | `0x03200000` | `0x09900000` | osgi2 | 原厂系统 |
| mtd11 | `0x03500000` | `0x0cb00000` | plugin_data | 原厂插件数据 |
| mtd12 | `0x022c0000` | 运行时卷 | rootfs1 | 原厂运行时挂载的 rootfs |
| mtd13 | `0x02800000` | 运行时卷 | rootfs2 | 原厂运行时挂载的 rootfs |

思路：

1. 把 ZWRT 的 **initramfs.itb**（约 15.8 MB）写到原厂空闲的 `kernel2` 前 16 MiB；
2. 把 U-Boot 环境变量里的 `bootcmd` 改成三段式：
   ```text
   mtd read spi-nand0 0x88000000 0x700000 0x1000000; bootm 0x88000000#config-1; mtd read spi-nand0 0x88000000 0x3f00000 0x2800000; bootm 0x88000000#config-1; zxboot
   ```
   含义：先尝试启动 `kernel` 分区（此时还是原厂 kernel1 内容，会失败）→ 再读 `kernel2`（`0x3f00000`，40 MiB）启动 initramfs；原厂 `zxboot` 留作最后兜底；
3. 重启后 U-Boot 落到第二段，约 36 秒后进入 ZWRT 的 initramfs（SSH 22 和网页 80 上线）；
4. 在 initramfs 里擦除原来的 UBI 分区（`/dev/mtd4`，233 MiB，覆盖原厂 usercfg 之后的所有区域），再 `sysupgrade -n` 写入 ZWRT 的 `kernel`（16 MiB）和 `ubi`（233 MiB）；
5. 重启后第一段就能正常启动 ZWRT，`kernel2` 和 `zxboot` 两段只作为无害残留（它们指向的区域已经被 UBI 覆盖）。

整个过程中 **原厂 `u-boot` 本体（`0x0..0x280000`）从未被改写**，`others` 和 `parameter tags` 也从未被触碰；改动只有：kernel2 前 16 MiB、UBI 座落的 249 MiB 区域、以及 `0x280000` 开始的 128 KiB U-Boot env。

---

## 二、准备

### 2.1 需要的东西

| 项目 | 位置 / 说明 |
| --- | --- |
| 原厂整片备份 | 你自己的 `flash.bin`（256 MiB），并确认 `0x280000..0x2a0000` 里的原厂 env 完整可用 |
| `initramfs.itb` | 本仓库 [`firmware/kernel2/zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb`](../firmware/kernel2/zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb)（15,800,000 字节） |
| `squashfs-sysupgrade.bin` | 本仓库 [`firmware/kernel2/zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin`](../firmware/kernel2/zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin)（16,445,732 字节） |
| `mtdrw` | 本仓库 [`tools/mtdrw/mtdrw`](../tools/mtdrw/mtdrw)（AArch64 静态程序，348,168 字节） |
| 一台电脑 | 与光猫网线直连；系统带 SSH 客户端（Windows 10+ 自带）与 Python 3（仅用于可选地生成 env） |
| 原厂 root telnet | 已开启并可用（ZTE 原厂 telnet 默认为 `root / Zte521`；如改过请用实际密码）。开启原厂 telnet 属于破解步骤，本文不重复；请使用你自己的超管账号和本地归档的破解工具 |

校验值（与 `firmware/kernel2/SHA256SUMS.txt` 一致）：

```text
22e0b21dfe2f62ddee784313ef2ed63f7f1f88c51bb15019911f560d747b3118  zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb
9304d01de827a96949d95fee1146c105f832dfc70b4a3319dca3fdeb3ab1f3e8  zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin
```

`tools/mtdrw/mtdrw` 的 SHA256 是 `14de0b9c129f7df906b50a1935c22bd8f67a1e9d5ab5c98ee41a626ad6e1b88b`。

> 如果你想直接使用别的版本：`initramfs.itb` 这一步只负责把设备带进 ZWRT 内存系统（必须对应 F7000MV3）；最后的 `sysupgrade` 包可以用任何适用于 `zte_f7000mv3` 的版本（标准版、完整版、干净版等，见仓库 Releases）。本仓库 `firmware/kernel2/` 里的两份是首次真机验证时使用的原版文件，下文命令也按这组文件的大小编写。

### 2.2 电脑网络设置

- 把网线插到光猫的 **LAN2 口**（本次实测使用的口；LAN1 也可尝试）。
- 电脑的有线网卡设为静态 IP：`192.168.1.100`，掩码 `255.255.255.0`，**不设网关和 DNS**。
- 如果同时插着手机 USB 共享网络（RNDIS）之类可以上网的网卡，不影响访问光猫；但要注意默认路由不要干扰。最简单是只保留有线连接。
- 允许 Windows 防火墙放行 `python` 的入站连接（首次运行会弹窗，选择“允许专用网络”）。

### 2.3 在电脑上启动本地 HTTP 服务

光猫会从电脑拉取 `mtdrw`、`initramfs.itb`、`env.new.bin`、`sysupgrade.bin`。新建一个目录，把需要上传的文件放进去，例如：

```text
f7000-flash/
  mtdrw                     <- 复制自 tools/mtdrw/mtdrw
  initramfs.itb             <- 复制自 firmware/kernel2/zwrt-...-initramfs.itb，并改名为 initramfs.itb
  sysupgrade.bin            <- 复制自 firmware/kernel2/zwrt-...-squashfs-sysupgrade.bin，并改名为 sysupgrade.bin
```

在该目录里运行：

```text
python -m http.server 8000 --bind 192.168.1.100
```

保持这个窗口开着，直到刷机完成。先验证电脑上文件哈希与上面一致（Windows PowerShell 可用 `Get-FileHash -Algorithm SHA256 <文件>`）。

### 2.4 登录原厂 telnet

在电脑上打开终端：

```text
telnet 192.168.1.1
```

用 `root` 登录（密码 `Zte521`，如修改过用你的实际密码），看到 `/ #` 提示符后，先确认设备和分区：

```sh
cat /proc/mtd
cat /proc/device-tree/soc/bdinfo@0/board_info_name 2>/dev/null
```

`/proc/mtd` 应与第一节的 14 行一致，其中 `mtd8` 是 `kernel2`（大小 `02800000`）。如果不是这个布局，**停下**，不要继续。

先确认电脑上的 HTTP 服务可达（原厂系统自带 `curl`，实测可用）：

```sh
curl -sS -o /dev/null -w '%{http_code}\n' http://192.168.1.100:8000/mtdrw
```

应输出 `200`；如果超时，先检查电脑 IP、HTTP 服务是否还开着以及防火墙，再继续。

---

## 三、步骤 1：上传工具和 initramfs.itb

> 原厂 `/tmp` 只有 15 MiB，放不下 15.8 MB 的 initramfs；`/upgtempfile` 是 100 MiB 内存盘（tmpfs），所以 `initramfs.itb` 必须放这里。

在光猫的 telnet 中依次执行：

```sh
curl -f -sS -o /tmp/mtdrw http://192.168.1.100:8000/mtdrw
chmod +x /tmp/mtdrw
ls -l /tmp/mtdrw

mkdir -p /upgtempfile
curl -f -sS -o /upgtempfile/initramfs.itb http://192.168.1.100:8000/initramfs.itb
ls -l /upgtempfile/initramfs.itb
sha256sum /upgtempfile/initramfs.itb /tmp/mtdrw
```

核对输出：

- `/upgtempfile/initramfs.itb` 大小应为 `15800000`，SHA256 应为 `22e0b21d...d747b3118`
- `/tmp/mtdrw` 的 SHA256 应为 `14de0b9c...e1b88b`

---

## 四、步骤 2：把 initramfs 写入 kernel2（mtd8）

只擦写 `kernel2` 的前 16 MiB（`0x1000000`），保留其余原厂内容：

```sh
/tmp/mtdrw info /dev/mtd8
/tmp/mtdrw erase /dev/mtd8 0 0x1000000
/tmp/mtdrw write /dev/mtd8 0 0xF116C0 /upgtempfile/initramfs.itb
/tmp/mtdrw read /dev/mtd8 0 0xF116C0 /upgtempfile/verify.bin
sha256sum /upgtempfile/verify.bin /upgtempfile/initramfs.itb
```

说明：

- `0xF116C0` 就是 15,800,000 字节的十六进制（`initramfs.itb` 的长度）；
- `mtdrw write` **不会自动擦除**，必须先 `erase`；
- 最后两行是回读校验：`/upgtempfile/verify.bin` 和 `/upgtempfile/initramfs.itb` 的 SHA256 必须完全相同（都是 `22e0b21d...`）。不一致就不要继续。
- `/tmp/mtdrw info /dev/mtd8` 应显示 `erasesize=0x20000`、`size=0x2800000`（40 MiB）。

---

## 五、步骤 3：备份并改写 U-Boot 环境变量（bootcmd）

### 5.1 env 的位置和格式

F7000MV3 的 U-Boot env 位于整片闪存 `0x280000`，长度 `0x20000`（128 KiB），也就是原厂 `/dev/mtd0`（whole flash）的 `0x280000` 处。原厂整片备份 `flash.bin[0x280000:0x2a0000]` 里已经有一份原厂 env，而且它和 `bootweb_env.py` 之前备份的 `env.orig.bin` 完全一致。

格式（小端）：

```text
[0:4]     CRC32（小端，对后面 0x1FFFC 字节计算）
[4:...]   key=value\0key=value\0... 以 \0\0 结束，其余补 0，总长 0x20000
```

我们只改 `bootcmd` 这一个变量，其余变量（`mtdparts`、`mtdids`、`ethaddr`、`ipaddr` 等）保持原样。

目标 `bootcmd`（三段式，直接复制）：

```text
mtd read spi-nand0 0x88000000 0x700000 0x1000000; bootm 0x88000000#config-1; mtd read spi-nand0 0x88000000 0x3f00000 0x2800000; bootm 0x88000000#config-1; zxboot
```

### 5.2 生成 `env.new.bin`（在电脑上执行）

如果设备从备份之后没有改过 env（首次刷机就是这种情况），可以直接用原厂整片备份里的 env 来生成。把下面这段保存为 `make_env.py`，和 `flash.bin` 放在同一目录，运行 `python make_env.py`：

```python
import struct, zlib

BOOTCMD = (
    "mtd read spi-nand0 0x88000000 0x700000 0x1000000; bootm 0x88000000#config-1; "
    "mtd read spi-nand0 0x88000000 0x3f00000 0x2800000; bootm 0x88000000#config-1; zxboot"
)

flash = open("flash.bin", "rb").read()          # 你的原厂整片备份（256 MiB）
blob = flash[0x280000:0x2a0000]                 # 原厂 env（128 KiB）
assert len(blob) == 0x20000
data = blob[4:]
assert struct.pack("<I", zlib.crc32(data) & 0xFFFFFFFF) == blob[:4], "原厂 env CRC 不对"

end = data.find(b"\0\0")
body = data if end < 0 else data[:end]
pairs = []
for item in body.split(b"\0"):
    if not item:
        continue
    k, v = item.split(b"=", 1)
    if k == b"bootcmd":
        v = BOOTCMD.encode()
    pairs.append((k, v))
if not any(k == b"bootcmd" for k, _ in pairs):
    pairs.append((b"bootcmd", BOOTCMD.encode()))

new_data = b"".join(k + b"=" + v + b"\0" for k, v in pairs) + b"\0"
assert len(new_data) <= 0x1FFFC
new_data += b"\0" * (0x1FFFC - len(new_data))
new_blob = struct.pack("<I", zlib.crc32(new_data) & 0xFFFFFFFF) + new_data
open("env.new.bin", "wb").write(new_blob)
print("wrote env.new.bin")
```

把生成的 `env.new.bin` 放进前面启动 HTTP 服务的 `f7000-flash/` 目录（与 `mtdrw` 同目录）。

> 如果你之前用 `bootweb_env.py` 之类的工具改过 env，请以设备**当前** env 为准：先在光猫里执行
> `/tmp/mtdrw read /dev/mtd0 0x280000 0x20000 /upgtempfile/env.cur.bin`
> 再把 `env.cur.bin` 取回电脑替换上面脚本里的 `flash[0x280000:0x2a0000]`。
> 我们实测时也用过 `bootweb_env.py`（来自 [traceless/zte133-flash](https://github.com/traceless/zte133-flash)，F7000 与 F7005 的 env 偏移/大小相同：`0x280000`、128 KiB）：
> `bootweb_env.py --board f7005mv3 set-bootcmd --value "<上面的三段式>" --write --i-have-ttl`。

### 5.3 写入 env 并回读校验

先在电脑上算出 `env.new.bin` 的 SHA256 并记下来（`Get-FileHash -Algorithm SHA256 env.new.bin` 或 `sha256sum env.new.bin`）。

回到光猫 telnet（先确认 `env.new.bin` 已在 HTTP 目录里）：

```sh
curl -f -sS -o /upgtempfile/env.new.bin http://192.168.1.100:8000/env.new.bin
sha256sum /upgtempfile/env.new.bin

/tmp/mtdrw info /dev/mtd0
/tmp/mtdrw erase /dev/mtd0 0x280000 0x20000
/tmp/mtdrw write /dev/mtd0 0x280000 0x20000 /upgtempfile/env.new.bin
/tmp/mtdrw read /dev/mtd0 0x280000 0x20000 /upgtempfile/env.chk.bin
sha256sum /upgtempfile/env.chk.bin /upgtempfile/env.new.bin
```

要点：

- 这台原厂设备的 `/dev/mtd0`（whole flash）是可写的（`mtdrw info /dev/mtd0` 会显示 `flags=0x400`）。如果你的设备上 `/dev/mtd0` 不是 `flags=0x400`，不要写它；原厂 `u-boot` 分区 `/dev/mtd1` 的偏移同样是 `0x280000`，把它换成 `/dev/mtd1` 即可（前提是 `flags=0x400`）。
- `sha256sum /upgtempfile/env.chk.bin` 必须与电脑上 `env.new.bin` 的 SHA256 完全一致。
- 这一步是唯一有变砖风险的步骤：如果 env 写坏，U-Boot 会退回默认环境变量（原厂默认是 `zxboot`），因为原厂系统已被覆盖，设备会起不来，只能 TTL 或编程器写回 `flash.bin`。所以务必完成上面的回读校验再重启。
- 原厂 `flash.bin[0x280000:0x2a0000]` 就是原厂 env 的备份；整片备份在，随时可以恢复这一块。

---

## 六、步骤 4：重启进入 initramfs

在光猫 telnet 里执行：

```sh
sync
reboot
```

telnet 会断开，属正常。大约 **36 秒**后，initramfs 的 SSH（22 端口）上线。在电脑上执行（root 默认空密码，直接回车即可；首次连接提示主机密钥指纹输入 `yes`）：

```text
ssh root@192.168.1.1
```

如果以前用同一个 IP 连过 SSH 并提示 `REMOTE HOST IDENTIFICATION HAS CHANGED`，先执行 `ssh-keygen -R 192.168.1.1` 再连，或者用 `ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL root@192.168.1.1`（Windows）。

进入后确认：

```sh
cat /etc/openwrt_release
cat /proc/mtd
cat /tmp/sysinfo/model 2>/dev/null || cat /proc/device-tree/model
ls /sys/class/net
```

预期：

- `/etc/openwrt_release` 显示 `ZWRT 25.12-SNAPSHOT r0-13e8d55`（如果用的是本文固件）；
- `/proc/mtd` 是 **5 分区**：
  ```text
  mtd0: 00300000 00020000 "u-boot"
  mtd1: 00200000 00020000 "others"
  mtd2: 00200000 00020000 "parameter tags"
  mtd3: 01000000 00020000 "kernel"
  mtd4: 0e900000 00020000 "ubi"
  ```
- 型号是 `ZTE ZXHN F7000MV3`。

可以顺手检查一下光口校准和自检（可选）：

```sh
zte-ponctl ddm 2>/dev/null | head -n 20
zwrt-ppu-selftest --all 2>&1 | tail -n 6
```

如果重启后等了 1 分钟仍连不上 SSH，先看 telnet（23 端口）是否又回来了：如果 23 端口回来了而 22 没回来，说明 U-Boot 没有按预期进入 kernel2（回退到了原厂），重点检查步骤 2 的回读校验和步骤 3 的 bootcmd/CRC 是否正确。此时设备还在原厂系统，可以重新检查后再试，不要盲目重启。

---

## 七、步骤 5：写入闪存系统（kernel + UBI）

当前 initramfs 的 `/tmp` 足够放 16.4 MB 的 sysupgrade 包。在 SSH（initramfs）里：

```sh
wget -q -O /tmp/sysupgrade.bin http://192.168.1.100:8000/sysupgrade.bin
ls -l /tmp/sysupgrade.bin
sha256sum /tmp/sysupgrade.bin
```

`/tmp/sysupgrade.bin` 大小应为 `16445732`，SHA256 应为 `9304d01d...ab1f3e8`（如果你用的是别的版本，以你下载的 Release 里的 `SHA256SUMS.txt` 为准）。如果 `wget` 拉取失败，也可以用电脑上的 `scp` 传到 `/tmp/`。

核对无误后执行：

```sh
ubidetach -m 4 2>/dev/null || true
ubiformat /dev/mtd4 -y
sysupgrade -n /tmp/sysupgrade.bin
```

说明：

- 第一次从原厂切换过来必须先用 `ubiformat /dev/mtd4 -y` 清掉 233 MiB 的 UBI 分区（会输出擦除 1864 个块之类的进度），让新系统从干净分区创建根文件系统；`ubidetach -m 4` 是卸掉可能已挂载的旧 UBI（没有也不影响）。
- `sysupgrade -n` 写入新的 `kernel`（16 MiB @ `0x700000`）与 `ubi`（233 MiB @ `0x1700000`），**不保留配置**；
- 执行到 sysupgrade 时 SSH 会断开，这是正常现象。等待约 **60 秒**，新系统从闪存重启完成，SSH 重新上线（root 仍是空密码）。

---

## 八、步骤 6：首次登录与验收

电脑浏览器打开 `http://192.168.1.1`，用户名 `root`，密码留空；登录后**立刻设置密码**。需要接光纤上网时，在 PON 配置页填写你自己的 SN/LOID 和运营商参数（换机或重刷后需要重新核对）。

SSH 验收（如果电脑还是静态 IP，可继续使用）：

```sh
ssh root@192.168.1.1 'cat /etc/openwrt_release; cat /proc/mtd; df -k /overlay; cat /tmp/sysinfo/model'
ssh root@192.168.1.1 'ls /sys/class/leds'
ssh root@192.168.1.1 'zwrt-ppu-selftest --all 2>&1 | tail -n 6'
ssh root@192.168.1.1 'zte-ponctl ddm 2>/dev/null | head -n 20'
```

预期结果（与实测一致）：

- `DISTRIB_DESCRIPTION='ZWRT 25.12-SNAPSHOT r0-13e8d55'`，型号 `ZTE ZXHN F7000MV3`；
- `/proc/mtd` 5 分区（`u-boot`、`others`、`parameter tags`、`kernel`、`ubi`）；
- `/overlay` 挂载在 `/dev/ubi0_1`，可用约 189 MiB；
- 9 个 LED：`green:power`、`green:pon`、`red:los`、`green:lan1..4`、`green:usb1`、`green:usb2`；
- `zwrt-ppu-selftest --all` 摘要为 `PASS=8 FAIL=0 SKIP=2 TOTAL=10`；
- 接光纤后 PON 为 O5，`calib_status=applied`、`bob_GN28L96_gpon.bin`（mtd2），光模块读数正常；未插光纤时 O1/LOS=1 属正常。

### 首次固件（13e8d55）的小问题：幽灵 2.5G 端口

`firmware/kernel2/` 里这一版首次启动时，LuCI「端口状态」可能除了 `lan1`～`lan4` 外多显示一个 `eth0`（2.5GbE）。这是通用网络脚本把无载波的 NPPT 内部接口当成 LAN 端口导致的，不是硬件问题。可以手动修复（SSH）：

```sh
sed -i "/list ports 'eth0'/d" /etc/config/network
tr -d '\n' < /etc/board.json | sed 's/,[[:space:]]*"eth0"//g; s/"eth0",[[:space:]]*//g' > /tmp/board.json.new && mv /tmp/board.json.new /etc/board.json
/etc/init.d/network reload
```

等约 30 秒重新刷新 LuCI 端口状态页即可。或者刷完后直接升级到后续包含该修复的发布版本（`sysupgrade -n`，不保留配置）。

---

## 九、刷机后电脑侧收尾

- 断网线，把电脑有线网卡改回原来的自动获取 IP（DHCP）与自动跃点即可。
- 刷完后的分区布局已经变成 5 分区，之后升级或切换固件（标准版 / 完整版 / 干净版）只需要走普通 `sysupgrade`，不需要再碰 kernel2 和 env（本仓库 README 第四节有升级说明）。
- 原厂整片备份仍请妥善保存：这是回到原厂或救砖的唯一底牌（回原厂需要 TTL/编程器写回整片 256 MiB）。

---

## 十、常见问题与失败处理

| 现象 | 原因与处理 |
| --- | --- |
| `curl` 下载超时或 404 | 确认电脑 IP 是 `192.168.1.100`、HTTP 服务绑定在该 IP、Windows 防火墙放行了 python；文件名与 URL 一致 |
| `unable to open` / 写入 mtd8 报错 | 先 `mtdrw info /dev/mtd8` 看 `flags=0x400`、`size=0x2800000`；确认 `/proc/mtd` 布局与第一节一致 |
| `/upgtempfile/initramfs.itb` 写入 `/tmp` 失败 | `/tmp` 只有 15 MiB，镜像必须放 `/upgtempfile` |
| 重启后 SSH 连不上，telnet 23 恢复 | U-Boot 没进 initramfs，退回了原厂：检查步骤 2 的 sha256 回读、步骤 3 的 bootcmd 是否拼写正确/CRC 是否有效；设备仍在原厂，可重新来 |
| 重启后 22/23 都不通 | 可能 env 写坏或 kernel2 写入不完整；需要 TTL 串口或 SPI-NAND 编程器写回整片备份 |
| initramfs 里 `ssh` 提示 host key 变更 | 同 IP 的主机密钥变了，`ssh-keygen -R 192.168.1.1` 后重连 |
| `sysupgrade` 后长时间不回 SSH | 不要断电，再等 1～2 分钟；确认网线在 LAN2、电脑 IP 仍是 `192.168.1.100`；若仍不行，断电重启一次看是否正常启动 |
| 首次版端口状态多 `eth0` 2.5GbE | 见第八节的手动修复，或升级到后续版本 |

再次提醒：写 `kernel2`、`ubi` 和 U-Boot env 都不可逆，刷前保留整片原厂备份；每一步先把 SHA256 回读核对一致再继续。
