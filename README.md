# kirin9000c-boot-harness

适用于麒麟 9000C PC 的无串口单次安全引导、启动日志抓取与 IRQ/存储调优工具集，配合 [linux-kirin9000c-lts](https://github.com/charlotte-linux/linux-kirin9000c-lts) 使用。

在没有 USB-TTL 串口线的情况下，测试自编译内核最怕修改默认引导项后启动失败无法回退。本工具利用 FAT32 EFI 分区上的独立 `grubenv` 实现单次试启动状态机，不改动原厂 `grub.cfg`，任何情况下重启都会自动回到原系统。

> 本项目为非官方社区工具（GPL-2.0-only），请在了解本机分区结构与 GRUB 引导链后再使用。

## 工作机制

1. **只写 `custom.cfg`，不改原厂配置**：通过 GRUB 的 `41_custom` 加载外置 `/boot/grub/custom.cfg`，不触碰原厂系统的 `grub.cfg` 与内核文件。
2. **FAT32 单次状态机**：Btrfs 分区无法在 GRUB 阶段执行 `save_env`，因此状态变量存放在 `/boot/efi/EFI/kirin-mainline/grubenv`。
   - 执行 `arm` 后，下一次重启 GRUB 会**先清空标志再引导测试内核**；
   - 无论测试内核正常启动、触发 `panic=2` 或 `charlotte_soft_reboot` 超时，再下一次重启都会自动切回原系统，方便通过 `systemd-pstore` 查看 `console-ramoops-0`。
3. **仅在主线内核生效的运行时服务**：
   - `kirin-mainline-capture.service`：仅在测试启动（命令行含 `charlotte_soft_reboot=`）时记录 `dmesg`、PCI/UFS/DRM/I2C/温控状态到 `/var/log/kirin-mainline/`；日常启动直接跳过。
   - `kirin-mainline-irq-affinity.service` 与 `61-kirin9000c-tuning.rules`：将 UFS、DPU、GPU、USB、SATA 中断从 CPU0 分散到中大核（CPU4–11），为非旋转盘（UFS）设置 `mq-deadline`（机械硬盘保留 `bfq`），并为 USB HID 键鼠及其上游 Hub 链开启 `s2idle` 唤醒。
4. **S4 休眠支持**：`install` 会为 initramfs 自动加入 `dracut` `resume` 模块并探测 swap 分区 UUID 写入日常菜单的 `resume=UUID=...`；单次测试菜单保留 `noresume` 作为紧急逃生通道。

## 使用方式

```bash
# 仅安装内核、initramfs 与 GRUB 菜单项（不自动切换，保持默认系统启动）
make install KERNEL_OUT=../linux-kirin9000c-lts/out/6.18

# 安装并武装一次单次安全试启动（重启一次测试，下一次自动回退）
make arm KERNEL_OUT=../linux-kirin9000c-lts/out/6.18

# 手动取消单次试启动
make disarm

# 查看当前状态、抓取日志与 ramoops 崩溃记录
make status
make collect
```

## 环境变量覆盖（适配不同分区/发行版）

`bin/kirin-boot-harness` 默认通过 `findmnt` 自动探测 `/boot/efi` 与 `/` 的分区 UUID，并支持通过环境变量覆盖：

| 变量 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `KIRIN_GRUB_DEV` | `/dev/sdd3` | 存放 `/boot/grub/custom.cfg` 的分区设备 |
| `KIRIN_EFI_UUID` | 自动探测 | FAT32 ESP 分区 UUID |
| `KIRIN_ROOT_UUID` | 自动探测 | 目标根分区 UUID |
| `KIRIN_RESUME_UUID` | 自动探测 | S4 休眠使用的 swap 分区 UUID（若存在则写入 `resume=UUID=...`） |
| `KIRIN_ROOTFLAGS` | Btrfs 自动设置 | 根分区挂载参数 |
| `KIRIN_RETURN_ENTRY` | `fedora-45-<ROOT_UUID>` | 单次测试结束后自动返回的目标 GRUB menuentry ID |
| `KIRIN_MENU_TITLE` | `Fedora 45` | GRUB 菜单显示名称前缀 |

## 许可证

[GPL-2.0-only](LICENSE)
