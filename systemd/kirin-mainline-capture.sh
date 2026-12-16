#!/usr/bin/env bash
set -uo pipefail

# Runs ONLY on *-charlotte-w515x test kernels (enforced by systemd ConditionKernelVersion).
# On permanent daily boots (no charlotte_soft_reboot= on cmdline), exit immediately
# without arming any soft_reboot timer.
if ! grep -q "charlotte_soft_reboot=" /proc/cmdline 2>/dev/null; then
    exit 0
fi

# 1. Captures comprehensive hardware & dmesg diagnostics to /var/log/kirin-mainline/
# 2. Waits 90 seconds so an operator can SSH in and `touch /run/kirin-keep`
# 3. If /run/kirin-keep is absent, disarms wdt_v500 deadman and reboots cleanly back to 5.10.

LOG_DIR="/var/log/kirin-mainline"
mkdir -p "$LOG_DIR"
STAMP="$(date -u +%Y%m%d-%H%M%S)"
LOG="${LOG_DIR}/boot-${STAMP}-$(uname -r).log"

GRAPHICAL_MODE=0
if grep -q "systemd.unit=graphical.target" /proc/cmdline 2>/dev/null; then
    GRAPHICAL_MODE=1
fi

# Extend soft_reboot beacon immediately upon reaching userspace capture
if [[ -w /sys/kernel/charlotte_deadman/soft_reboot ]]; then
    if [[ "$GRAPHICAL_MODE" == "1" ]]; then
        echo 240 > /sys/kernel/charlotte_deadman/soft_reboot || true
    else
        echo 150 > /sys/kernel/charlotte_deadman/soft_reboot || true
    fi
fi

{
    echo "============================================================"
    echo "Kirin 9000C Mainline Boot Capture — ${STAMP} UTC"
    echo "============================================================"
    echo "--- uname -a ---"
    uname -a
    echo "--- /proc/cmdline ---"
    cat /proc/cmdline
    echo "--- uptime & free ---"
    uptime
    free -h
    echo "--- lscpu ---"
    lscpu 2>&1 || true
    echo "--- cpufreq ---"
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$p" ] || continue
        echo "$(basename "$p"): cpus=$(cat "$p/related_cpus" 2>/dev/null) drv=$(cat "$p/scaling_driver" 2>/dev/null) cur=$(cat "$p/scaling_cur_freq" 2>/dev/null) min=$(cat "$p/cpuinfo_min_freq" 2>/dev/null) max=$(cat "$p/cpuinfo_max_freq" 2>/dev/null)"
    done
    echo "--- charlotte_deadman ---"
    cat /sys/kernel/charlotte_deadman/timeout 2>/dev/null || echo "not present"
    echo "--- lsblk ---"
    lsblk -o NAME,SIZE,TYPE,TRAN,MODEL 2>&1 || true
    echo "--- lspci -nnk ---"
    lspci -nnk 2>&1 || true
    echo "--- lsusb -t ---"
    lsusb -t 2>&1 || true
    echo "--- ip addr ---"
    ip -br addr 2>&1 || true
    echo "--- /dev/dri & /dev/hvgr* & /dev/fb* ---"
    ls -la /dev/dri /dev/hvgr* /dev/fb* 2>&1 || true
    for c in /sys/class/drm/card*-*; do
        [ -d "$c" ] && echo "$(basename "$c"): status=$(cat "$c/status" 2>/dev/null) modes=$(tr '\n' ' ' < "$c/modes" 2>/dev/null)"
    done
    if [[ -r /sys/devices/platform/e8800000.dpu/hw_state ]]; then
        echo "--- hisi-dpu hw_state ---"
        cat /sys/devices/platform/e8800000.dpu/hw_state 2>&1 || true
    fi
    if [[ -e /dev/dri/renderD128 ]] && command -v python3 >/dev/null 2>&1; then
        echo "--- hisi-dpu GEM_CREATE & PRIME dma-buf test ---"
        python3 - <<'PYEOF' 2>&1 || true
import fcntl, os, struct
fd = os.open("/dev/dri/renderD128", os.O_RDWR)
# DRM_IOCTL_VERSION = 0xc0406400
# DRM_IOCTL_HISI_GEM_CREATE = 0xc0106440 (u64 size, u32 flags, u32 handle)
buf = bytearray(struct.pack("<QII", 1920 * 1080 * 4, 0, 0))
fcntl.ioctl(fd, 0xc0106440, buf)
size, flags, handle = struct.unpack("<QII", buf)
# DRM_IOCTL_PRIME_HANDLE_TO_FD = 0xc00c642d (u32 handle, u32 flags, s32 fd)
pbuf = bytearray(struct.pack("<IIi", handle, 0x2, -1))
fcntl.ioctl(fd, 0xc00c642d, pbuf)
_, _, dmabuf_fd = struct.unpack("<IIi", pbuf)
print(f"HISI_GEM_CREATE ok: size={size} handle={handle} dmabuf_fd={dmabuf_fd}")
if dmabuf_fd >= 0:
    os.close(dmabuf_fd)
os.close(fd)
PYEOF
    fi
    echo "--- /proc/asound/cards ---"
    cat /proc/asound/cards 2>&1 || true
    echo "--- thermal ---"
    for t in /sys/class/thermal/thermal_zone*; do
        [ -d "$t" ] && echo "$(basename "$t"): $(cat "$t/type" 2>/dev/null) = $(cat "$t/temp" 2>/dev/null)"
    done
    echo "--- hwmon ---"
    for h in /sys/class/hwmon/hwmon*; do
        [ -d "$h" ] || continue
        echo "$(basename "$h"): name=$(cat "$h/name" 2>/dev/null)"
        for f in "$h"/*_input "$h"/*_label; do
            [ -r "$f" ] && echo "  $(basename "$f") = $(cat "$f" 2>/dev/null)"
        done
    done
    echo "--- rtc ---"
    for r in /sys/class/rtc/rtc*; do
        [ -d "$r" ] && echo "$(basename "$r"): name=$(cat "$r/name" 2>/dev/null) date=$(cat "$r/date" 2>/dev/null) time=$(cat "$r/time" 2>/dev/null)"
    done
    echo "--- gpiochips ---"
    ls -la /dev/gpiochip* 2>&1 || true
    for g in /sys/bus/gpio/devices/gpiochip*; do
        [ -e "$g" ] && echo "$(basename "$g"): dev=$(readlink -f "$g/of_node" 2>/dev/null || basename "$(readlink -f "$g")")"
    done
    echo "--- regulators ---"
    for r in /sys/class/regulator/regulator.*; do
        [ -d "$r" ] && echo "$(basename "$r"): name=$(cat "$r/name" 2>/dev/null) state=$(cat "$r/state" 2>/dev/null) users=$(cat "$r/num_users" 2>/dev/null)"
    done
    echo "--- i2c buses & safe probe (3, 4, 7) ---"
    i2cdetect -l 2>&1 || true
    for bus in 3 4 7; do
        if [ -e "/dev/i2c-${bus}" ]; then
            echo "  [i2c-${bus}]"
            i2cdetect -y -r "$bus" 2>&1 || true
        fi
    done
    echo "--- dmesg ---"
    dmesg
} > "$LOG" 2>&1

ln -sf "$(basename "$LOG")" "${LOG_DIR}/latest.log"
sync

# Safe post-sync FF-A IP regulator toggle test (ONLY when GPU is not active!)
if [[ "$GRAPHICAL_MODE" != "1" && ! -e /dev/hvgr0 && -r /sys/devices/platform/charlotte-ip-regulators/self_test ]]; then
    {
        echo "--- charlotte-ip-regulators self_test ---"
        cat /sys/devices/platform/charlotte-ip-regulators/self_test 2>&1 || true
    } >> "$LOG" 2>&1
    sync
fi

# Post-sync DPU v700 60Hz VSYNC test & LT9611UX HDMI bridge I2C probe (i2c-4 0x2b)
if [[ "$GRAPHICAL_MODE" != "1" && -w /sys/devices/platform/e8800000.dpu/probe_stage ]]; then
    {
        echo "--- DPU VSYNC 100ms live test ---"
        echo irq > /sys/devices/platform/e8800000.dpu/probe_stage 2>&1 || true
        cat /sys/devices/platform/e8800000.dpu/hw_state 2>&1 || true
        echo "--- /dev/fb* & drm dmesg ---"
        ls -la /dev/fb* 2>&1 || true
        dmesg | grep -iE "charlotte-dpu|hisi-dpu|fb0|drm" | tail -n 20
    } >> "$LOG" 2>&1
    sync
fi

if [[ -e /dev/i2c-4 ]] && command -v i2cset >/dev/null 2>&1; then
    {
        echo "--- LT9611UX HDMI bridge @ i2c-4 0x2b probe ---"
        i2cset -y 4 0x2b 0xff 0x81 2>&1 && \
            echo "chip_id: $(i2cget -y 4 0x2b 0x00 2>&1) $(i2cget -y 4 0x2b 0x01 2>&1)"
        i2cset -y 4 0x2b 0xff 0xb0 2>&1 && \
            echo "fw_ver:  $(i2cget -y 4 0x2b 0x00 2>&1) $(i2cget -y 4 0x2b 0x01 2>&1) hpd_0x23=$(i2cget -y 4 0x2b 0x23 2>&1)"
    } >> "$LOG" 2>&1
    sync
fi

# Phase 3: Maleoon 910 GPU (hvgr_kmd) + GBM/EGL/OpenGL ES 3D hardware verification
{
    echo "--- Maleoon 910 GPU (/dev/hvgr0 & /dev/dri/hvgr0) ---"
    ls -la /dev/hvgr* /dev/dri/hvgr* 2>&1 || true
    if [[ -e /dev/hvgr0 ]] && command -v python3 >/dev/null 2>&1; then
        python3 -c '
import os, fcntl, struct
fd = os.open("/dev/hvgr0", os.O_RDWR)
buf = bytearray(40)
fcntl.ioctl(fd, 0xc0285100, buf, True)
vals = struct.unpack("<IIII", buf[:16])
print("HVGR_IOCTL_VERSION ok:", [hex(v) for v in vals])
os.close(fd)
' 2>&1 || true
    fi
    dmesg | grep -iE "hvgr|Maleoon|Fcp load" | tail -n 20
} >> "$LOG" 2>&1
sync

if [[ "$GRAPHICAL_MODE" != "1" && -e /dev/hvgr0 && -e /dev/dri/card0 ]] && command -v eglinfo >/dev/null 2>&1; then
    {
        echo "--- Maleoon 910 GBM/EGL eglinfo -B ---"
        timeout 10 eglinfo -B 2>&1 || true
    } >> "$LOG" 2>&1
    sync
fi

if [[ "$GRAPHICAL_MODE" != "1" && -e /dev/hvgr0 && -e /dev/dri/card0 ]] && command -v python3 >/dev/null 2>&1; then
    {
        echo "--- Maleoon 910 OpenGL ES 3D Hardware Render Smoke Test (GBM+EGL+GLES2) ---"
        timeout 15 python3 -c '
import os, ctypes
libgbm = ctypes.CDLL("libgbm.so.1")
libegl = ctypes.CDLL("libEGL.so.1")
libgles = ctypes.CDLL("libGLESv2.so.2")

libgbm.gbm_create_device.argtypes = [ctypes.c_int]
libgbm.gbm_create_device.restype = ctypes.c_void_p
libgbm.gbm_bo_create.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32]
libgbm.gbm_bo_create.restype = ctypes.c_void_p
libgbm.gbm_bo_get_fd.argtypes = [ctypes.c_void_p]
libgbm.gbm_bo_get_fd.restype = ctypes.c_int
libegl.eglGetDisplay.argtypes = [ctypes.c_void_p]
libegl.eglGetDisplay.restype = ctypes.c_void_p
libegl.eglInitialize.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int)]
libegl.eglBindAPI.argtypes = [ctypes.c_uint]
libegl.eglChooseConfig.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_void_p), ctypes.c_int, ctypes.POINTER(ctypes.c_int)]
libegl.eglCreateContext.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
libegl.eglCreateContext.restype = ctypes.c_void_p
libegl.eglCreatePbufferSurface.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
libegl.eglCreatePbufferSurface.restype = ctypes.c_void_p
libegl.eglMakeCurrent.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
libegl.eglQueryString.argtypes = [ctypes.c_void_p, ctypes.c_int]
libegl.eglQueryString.restype = ctypes.c_char_p
libgles.glGetString.argtypes = [ctypes.c_uint]
libgles.glGetString.restype = ctypes.c_char_p
libgles.glClearColor.argtypes = [ctypes.c_float, ctypes.c_float, ctypes.c_float, ctypes.c_float]
libgles.glClear.argtypes = [ctypes.c_uint]
libgles.glFinish.argtypes = []
libgles.glReadPixels.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint, ctypes.c_void_p]

fd = os.open("/dev/dri/card0", os.O_RDWR)
gbm = libgbm.gbm_create_device(fd)
assert gbm, "gbm_create_device failed"
# Test GBM BO + dmabuf export (XR24 = 0x34325258, SCANOUT|RENDERING = 5)
bo = libgbm.gbm_bo_create(gbm, 256, 256, 0x34325258, 5)
bo_fd = libgbm.gbm_bo_get_fd(bo) if bo else -1
print(f"GBM BO ok: bo={bo:#x} dmabuf_fd={bo_fd}")
if bo_fd >= 0: os.close(bo_fd)

dpy = libegl.eglGetDisplay(gbm)
maj, minv = ctypes.c_int(), ctypes.c_int()
assert libegl.eglInitialize(dpy, ctypes.byref(maj), ctypes.byref(minv)), "eglInitialize failed"
print(f"EGL init ok: {maj.value}.{minv.value} vendor={libegl.eglQueryString(dpy, 0x3053).decode()}")
libegl.eglBindAPI(0x30A0) # EGL_OPENGL_ES_API
cfg_attrs = (ctypes.c_int * 9)(0x3040, 4, 0x3033, 1, 0x3024, 8, 0x3023, 8, 0x3038)
cfg = ctypes.c_void_p()
ncfg = ctypes.c_int()
assert libegl.eglChooseConfig(dpy, cfg_attrs, ctypes.byref(cfg), 1, ctypes.byref(ncfg)) and ncfg.value > 0
ctx_attrs = (ctypes.c_int * 3)(0x3098, 2, 0x3038)
ctx = libegl.eglCreateContext(dpy, cfg, None, ctx_attrs)
surf_attrs = (ctypes.c_int * 5)(0x3057, 64, 0x3056, 64, 0x3038)
surf = libegl.eglCreatePbufferSurface(dpy, cfg, surf_attrs)
assert libegl.eglMakeCurrent(dpy, surf, surf, ctx), "eglMakeCurrent failed"
print("GL_VENDOR:  ", libgles.glGetString(0x1F00).decode())
print("GL_RENDERER:", libgles.glGetString(0x1F01).decode())
print("GL_VERSION: ", libgles.glGetString(0x1F02).decode())
libgles.glClearColor(0.25, 0.5, 0.75, 1.0)
libgles.glClear(0x4000)
libgles.glFinish()
px = (ctypes.c_ubyte * 4)()
libgles.glReadPixels(32, 32, 1, 1, 0x1908, 0x1401, px)
print(f"GPU glReadPixels(32,32) RGBA = ({px[0]}, {px[1]}, {px[2]}, {px[3]}) [expected ~(64,128,191,255)]")
os.close(fd)
' 2>&1 || true
    } >> "$LOG" 2>&1
    sync
fi

if [[ "$GRAPHICAL_MODE" == "1" ]]; then
    {
        echo "--- graphical.target status (plasmalogin) ---"
        systemctl status display-manager --no-pager 2>&1 || true
    } >> "$LOG" 2>&1
    sync
    echo "kirin-mainline-capture: graphical.target active; saved ${LOG}. Safety soft_reboot armed for 240s (run 'sudo touch /run/kirin-keep' or 'echo 0 | sudo tee /sys/kernel/charlotte_deadman/soft_reboot' to stay up indefinitely)."
    exit 0
fi

# Extend deadman & soft_reboot beacon while waiting briefly for optional /run/kirin-keep
if [[ -w /sys/kernel/charlotte_deadman/timeout ]]; then
    echo 180 > /sys/kernel/charlotte_deadman/timeout || true
fi
if [[ -w /sys/kernel/charlotte_deadman/soft_reboot ]]; then
    echo 150 > /sys/kernel/charlotte_deadman/soft_reboot || true
fi

echo "kirin-mainline-capture: saved ${LOG}; waiting 10s for /run/kirin-keep before auto-reboot..."
for _ in $(seq 1 2); do
    if [[ -e /run/kirin-keep ]]; then
        echo "kirin-mainline-capture: /run/kirin-keep detected — disarming deadman & soft_reboot and staying up."
        if [[ -w /sys/kernel/charlotte_deadman/timeout ]]; then
            echo 0 > /sys/kernel/charlotte_deadman/timeout || true
        fi
        if [[ -w /sys/kernel/charlotte_deadman/soft_reboot ]]; then
            echo 0 > /sys/kernel/charlotte_deadman/soft_reboot || true
        fi
        exit 0
    fi
    sleep 5
done

echo "kirin-mainline-capture: auto-returning to stock 5.10 Fedora 45..."
sync
if [[ -w /sys/kernel/charlotte_deadman/timeout ]]; then
    echo 0 > /sys/kernel/charlotte_deadman/timeout || true
fi
if [[ -w /sys/kernel/charlotte_deadman/soft_reboot ]]; then
    echo 0 > /sys/kernel/charlotte_deadman/soft_reboot || true
fi
systemctl reboot
