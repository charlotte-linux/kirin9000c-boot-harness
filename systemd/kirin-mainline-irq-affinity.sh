#!/usr/bin/env bash
# Distribute high-rate Kirin 9000C mainline IRQs off little core CPU0 onto
# middle/big cores (CPU4-9 middle cap=682, CPU10-11 big cap=1024).
set -euo pipefail

case "$(uname -r)" in
    *-kirin9000c-lts*|*-charlotte-w515x*) ;;
    *) exit 0 ;;
esac

set_irq_cpu() {
    local irq="$1"
    local cpu="$2"
    [[ -w "/proc/irq/${irq}/smp_affinity_list" ]] || return 0
    echo "$cpu" > "/proc/irq/${irq}/smp_affinity_list" 2>/dev/null || true
}

# 1. Spread the 8 UFS MCQ queues across middle/big cores CPU4..CPU11
ufs_cpus=(4 5 6 7 8 9 10 11)
ufs_idx=0
while read -r irq; do
    [[ -n "$irq" ]] || continue
    set_irq_cpu "$irq" "${ufs_cpus[$((ufs_idx % ${#ufs_cpus[@]}))]}"
    ufs_idx=$((ufs_idx + 1))
done < <(awk '/ufs-core/ {sub(/:$/, "", $1); print $1}' /proc/interrupts)

# 2. Pin DPU VSYNC/VACT0 IRQ to dedicated middle core CPU6
while read -r irq; do
    [[ -n "$irq" ]] || continue
    set_irq_cpu "$irq" 6
done < <(awk '/e8800000\.dpu/ {sub(/:$/, "", $1); print $1}' /proc/interrupts)

# 3. Pin Maleoon 910 HVGR IRQs (CQ on CPU8, others on CPU9)
hvgr_idx=0
while read -r irq; do
    [[ -n "$irq" ]] || continue
    if awk -v n="$irq" '$1 == (n ":") && /GICv3 659/' /proc/interrupts | grep -q .; then
        set_irq_cpu "$irq" 8
    else
        set_irq_cpu "$irq" 9
    fi
    hvgr_idx=$((hvgr_idx + 1))
done < <(awk '/e9fc0000\.hvgr/ {sub(/:$/, "", $1); print $1}' /proc/interrupts)

# 4. Pin USB3/XHCI to CPU4, PCIe/AHCI to CPU5, ASP audio DMAC to CPU7
while read -r irq; do
    [[ -n "$irq" ]] || continue
    set_irq_cpu "$irq" 4
done < <(awk '/xhci-hcd/ {sub(/:$/, "", $1); print $1}' /proc/interrupts)

while read -r irq; do
    [[ -n "$irq" ]] || continue
    set_irq_cpu "$irq" 5
done < <(awk '/ahci|PCIe PME/ {sub(/:$/, "", $1); print $1}' /proc/interrupts)

while read -r irq; do
    [[ -n "$irq" ]] || continue
    set_irq_cpu "$irq" 7
done < <(awk '/fab4b000\.audio/ {sub(/:$/, "", $1); print $1}' /proc/interrupts)

# 5. Enable s2idle wakeup along USB HID (keyboard/mouse) device + parent hub chain
for iface in /sys/bus/usb/devices/*:*/bInterfaceClass; do
    [[ -r "$iface" ]] || continue
    [[ "$(cat "$iface" 2>/dev/null)" == "03" ]] || continue
    dev_dir="$(dirname "$(dirname "$(readlink -f "$iface")")")"
    cur="$dev_dir"
    while [[ "$cur" == /sys/devices/* ]]; do
        if [[ -w "${cur}/power/wakeup" ]]; then
            echo enabled > "${cur}/power/wakeup" 2>/dev/null || true
        fi
        [[ "$(basename "$cur")" == efc00000.dwc3 ]] && break
        cur="$(dirname "$cur")"
    done
done

exit 0
