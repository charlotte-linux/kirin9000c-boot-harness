# kirin9000c-boot-harness

Standalone, kernel-version-agnostic **one-shot safe boot and automated diagnostic capture harness** for **HUAWEI QingYun W515x-B016** (HiSilicon Kirin 9000C) without a USB-TTL serial cable.

## Architecture

- **Never modifies stock GRUB config**: writes only `/boot/grub/custom.cfg` on `/dev/sdd3` and stores the one-shot state machine in FAT32 `/boot/efi/EFI/kirin-mainline/grubenv`.
- **Single-shot safety guarantee**: GRUB clears `kirin_oneshot` *before* booting the test kernel; whether the test kernel succeeds, panics (`panic=5`), or hits the `charlotte_soft_reboot` beacon, the very next reboot automatically returns to stock Fedora 45 (`5.10`).
- **Quiet boot + full capture**: keeps the screen clean (`quiet loglevel=3`) while `kirin-mainline-capture.service` saves full hardware diagnostics (`dmesg`, `lspci`, `lsblk`, `/dev/dri`, `i2c`, `thermal`, `hwmon`, `rtc`) to `/var/log/kirin-mainline/` and auto-returns.

## Usage

```bash
# Install & arm one-shot boot for any built kernel output directory
sudo ./bin/kirin-boot-harness arm ../linux-kirin9000c-lts/out/6.18

# Or via Makefile
make arm KERNEL_OUT=../linux-kirin9000c-lts/out/6.18

# Inspect captured boot logs after returning to stock OS
make collect

# Disarm manually if needed
make disarm
```
