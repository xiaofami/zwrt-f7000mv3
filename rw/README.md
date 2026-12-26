# F7000MV3 RW-installer DTS

`zx279133-zte-f7000mv3-rw.dts` 与 `../board/zx279133-zte-f7000mv3.dts` 仅差两处：

- `u-boot`（3 MiB @ `0x0`）去掉 `read-only;` —— 让 Linux 可以写 `0x280000` 的 U-Boot env；
- `others`（2 MiB @ `0x300000`）去掉 `read-only;` —— 让 Linux 可以写尾部 256 KiB（flash `0x4C0000..0x500000`）的 bootweb 槽。

`parameter tags`（光校准）保持只读不变；`kernel`、`ubi` 本就无 `read-only`。

由 `.github/workflows/build-f7000mv3-rw.yml` 使用：构建时用它覆盖上游树里的 `zx279133-zte-f7000mv3.dts`。
包集沿用首次成功构建的「干净默认」上游 ONU 包集（无 audit / oc / 插件），并带 `files/` 里的 eth0 幽灵口修复。

> 这个变体只用于「装 bootweb 前开写权限」，装好后请刷回正常固件。
> 文件单独放在 `rw/`，所以 push 不会触发 plain/full 工作流。
