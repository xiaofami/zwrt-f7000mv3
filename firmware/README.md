# kernel2 刷机法使用的固件与工具

## 固件（`kernel2/`）

`kernel2/` 里是 2026-12-26 在真机上通过 kernel2 过渡法实际刷入成功的同一组固件，对应发布：

<https://github.com/xiaofami/zwrt-f7000mv3/releases/tag/zwrt-F7000MV3-20261226-13e8d55>

| 文件 | 大小 | 用途 |
| --- | --- | --- |
| `zwrt-zte-zx279133-zte_f7000mv3-initramfs.itb` | 15,800,000 字节 | 写入原厂 `kernel2` 分区，重启后进入内存系统（initramfs） |
| `zwrt-zte-zx279133-zte_f7000mv3-squashfs-sysupgrade.bin` | 16,445,732 字节 | 在 initramfs 中擦除 UBI 并写入闪存，得到可从闪存启动的 ZWRT |

SHA256 见同目录 `SHA256SUMS.txt`。这是**干净默认版**（上游默认 ONU 包集，258 个包，不含审计、频率调节和额外插件），上游为 `fxfall/ZWRT` `next @ 13e8d55`。

> 说明：这是首次刷机验证时使用的版本，还没有包含后来加入的 `eth0` 幽灵端口修复。刷完后 LuCI「端口状态」可能多显示一个不存在 2.5GbE 的 `eth0`，可按刷机文档里的命令手动修复，或者再升级到后续包含修复的发布版本。

## 工具（`../tools/mtdrw/`）

- `mtdrw`：AArch64 静态可执行文件，**直接取自 `traceless/zte133-flash` 仓库的 `mtdrw/`（上游二进制，非本仓库重新编译）**；原厂 telnet 阶段上传到光猫 `/tmp/mtdrw`，用于对 `/dev/mtdN` 做 `info / read / write / erase`（原厂实测使用）。
- `mtdrw.c`、`build.sh`、`README.md`：上游随附的源码（按原始二进制反汇编恢复的等价实现）、交叉编译脚本和说明，原样保留；本仓库未用它们重新编译验证。

完整操作步骤见 [`../docs/kernel2-刷机法.md`](../docs/kernel2-刷机法.md)。
