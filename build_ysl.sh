#!/usr/bin/env bash
set -euo pipefail

VARIANT="${1:-Stock-KSU}"
case "$VARIANT" in
    Stock-KSU|Stock-NoKSU|OC-NoKSU|OC-KSU) ;;
    *)
        echo "ERROR: unknown variant '$VARIANT' (use Stock-KSU, Stock-NoKSU, OC-NoKSU, or OC-KSU)" >&2
        exit 1
        ;;
esac
DEFCONFIG="vendor/msm8953-perf_defconfig"
FRAGMENT="vendor/mi8953.config"
ROOTDIR="$(pwd)"
OUTDIR="$ROOTDIR/out"
BOOTDIR="$OUTDIR/arch/arm64/boot"
ANYKERNEL_DIR="${ANYKERNEL_DIR:-$ROOTDIR/AnyKernel}"
ANYKERNEL_CACHE_DIR="${ANYKERNEL_CACHE_DIR:-}"
CLANG_DIR="${CLANG_DIR:-$ROOTDIR/clang-zyc}"
OFFLINE="${OFFLINE:-0}"
CLEAN="${CLEAN:-1}"
USE_CCACHE="${USE_CCACHE:-0}"
KERNEL_NAME="Snady-Kernel-v2.0"
DEVICE="ysl"

if [ -d "$CLANG_DIR/bin" ]; then
    export PATH="$CLANG_DIR/bin:$PATH"
fi

if ! command -v clang >/dev/null 2>&1; then
    echo "ERROR: clang not found in PATH (install clang or place ZyC Clang in $CLANG_DIR)" >&2
    exit 1
fi

CC_BIN="clang"
if [ "$USE_CCACHE" = "1" ] && command -v ccache >/dev/null 2>&1; then
    CC_BIN="ccache clang"
fi

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-Snady}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-Snady}"

echo "[+] Preparing kernel config for variant: $VARIANT"
if [ "$CLEAN" = "1" ]; then
    rm -rf "$OUTDIR"
fi
mkdir -p "$OUTDIR"

make O=out ARCH=arm64 "$DEFCONFIG" "$FRAGMENT"

case "$VARIANT" in
    OC-NoKSU|OC-KSU)
        echo "[+] Applying overclock patch (CPU 2208 MHz / GPU 775 MHz / 75 Hz display OC)"
        python3 scripts/snady_oc.py
        ;;
esac

case "$VARIANT" in
    *-KSU)
        if [ ! -f drivers/kernelsu/Kconfig ]; then
            echo "ERROR: drivers/kernelsu/Kconfig not found for $VARIANT (run KernelSU setup.sh first)" >&2
            exit 1
        fi
        echo "[+] Enabling KernelSU (CONFIG_KSU=y, CONFIG_KSU_TAMPER_SYSCALL_TABLE=y) for $VARIANT"
        ./scripts/config --file out/.config -e KSU -e KSU_TAMPER_SYSCALL_TABLE -d KSU_DEBUG
        make O=out ARCH=arm64 olddefconfig
        ;;
esac

echo "[+] Verifying YSL WLAN, IPv4 / 464XLAT, and eBPF options in out/.config"
REQUIRED_NET_OPTS=(
    CONFIG_CFG80211=y
    CONFIG_CFG80211_INTERNAL_REGDB=y
    CONFIG_WCNSS_MEM_PRE_ALLOC=y
    CONFIG_WCNSS_CORE=y
    CONFIG_WCNSS_CORE_PRONTO=y
    CONFIG_PRONTO_WLAN=y
    CONFIG_INET=y
    CONFIG_IPV6=y
    CONFIG_IP_ADVANCED_ROUTER=y
    CONFIG_IP_MULTIPLE_TABLES=y
    CONFIG_IP_NF_IPTABLES=y
    CONFIG_IP_NF_NAT=y
    CONFIG_IP_NF_TARGET_MASQUERADE=y
    CONFIG_RMNET=y
    CONFIG_RMNET_IPA=y
    CONFIG_BPF_SYSCALL=y
    CONFIG_CGROUP_BPF=y
    CONFIG_NET_CLS_BPF=y
    CONFIG_NET_ACT_BPF=y
    CONFIG_DEFAULT_BBR=y
    CONFIG_NET_ACT_GACT=y
    CONFIG_NET_ACT_MIRRED=y
    CONFIG_NET_ACT_SKBEDIT=y
    CONFIG_NET_SCH_MULTIQ=y
    CONFIG_NET_SCH_FQ=y
    CONFIG_NET_SCH_FQ_CODEL=y
    CONFIG_NETFILTER_XT_TARGET_DSCP=y
    CONFIG_NETFILTER_XT_TARGET_CT=y
    CONFIG_NF_SOCKET_IPV4=y
    CONFIG_NF_SOCKET_IPV6=y
    CONFIG_BPF_STREAM_PARSER=y
    CONFIG_CGROUP_NET_CLASSID=y
    CONFIG_CGROUP_NET_PRIO=y
    CONFIG_NET_CLS_CGROUP=y
    CONFIG_IPV6_SIT=y
    CONFIG_IPV6_TUNNEL=y
    CONFIG_BT=y
    CONFIG_MSM_BT_POWER=y
    CONFIG_BTFM_SLIM=y
    CONFIG_BTFM_SLIM_WCN3990=y
    CONFIG_SLIMBUS_MSM_NGD=y
    CONFIG_SERIAL_MSM_HS=y
)
for opt in "${REQUIRED_NET_OPTS[@]}"; do
    if ! grep -qx "$opt" out/.config; then
        echo "ERROR: Required WLAN/network option missing after config merge: $opt" >&2
        exit 1
    fi
done

# Bluetooth must stay on the stock userspace-HCI layout: Android's bt_power/hciattach
# owns the controller over ttyHS0. Enabling the in-kernel host stack or hci_uart would
# grab the controller and break HFP/SCO call audio.
REQUIRED_BT_OFF_OPTS=(
    "# CONFIG_BT_BREDR is not set"
    "# CONFIG_BT_LE is not set"
    "# CONFIG_BT_HCIUART is not set"
    "# CONFIG_SERIAL_DEV_BUS is not set"
)
for opt in "${REQUIRED_BT_OFF_OPTS[@]}"; do
    if ! grep -qx "$opt" out/.config; then
        echo "ERROR: Bluetooth must keep the userspace HCI layout: $opt" >&2
        exit 1
    fi
done

echo "[+] Verifying variant root & kallsyms options in out/.config"
for kp_opt in CONFIG_KALLSYMS=y CONFIG_KALLSYMS_ALL=y; do
    if ! grep -qx "$kp_opt" out/.config; then
        echo "ERROR: Required kallsyms option missing after config merge: $kp_opt" >&2
        exit 1
    fi
done
case "$VARIANT" in
    *-KSU)
        for ksu_opt in CONFIG_KSU=y CONFIG_KSU_TAMPER_SYSCALL_TABLE=y; do
            if ! grep -qx "$ksu_opt" out/.config; then
                echo "ERROR: Required KSU option missing after config merge: $ksu_opt" >&2
                exit 1
            fi
        done
        ;;
    *-NoKSU)
        if grep -qx "CONFIG_KSU=y" out/.config; then
            echo "ERROR: CONFIG_KSU=y must not be enabled for rootless variant $VARIANT" >&2
            exit 1
        fi
        ;;
esac

echo "[+] Building Image.gz-dtb with clang..."
START_TS=$(date +%s)
make -j"$(nproc --all)" \
    ARCH=arm64 \
    O=out \
    CC="$CC_BIN" \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
    Image.gz-dtb
END_TS=$(date +%s)
echo "[+] Build finished in $(( (END_TS - START_TS) / 60 ))m $(( (END_TS - START_TS) % 60 ))s"

VERSION=$(awk '/^VERSION =/ {print $3}' Makefile)
PATCHLEVEL=$(awk '/^PATCHLEVEL =/ {print $3}' Makefile)
SUBLEVEL=$(awk '/^SUBLEVEL =/ {print $3}' Makefile)
KERNEL_VERSION="${VERSION}.${PATCHLEVEL}.${SUBLEVEL}"
BUILD_DATE=$(date -u +"%Y%m%d-%H%M")
ZIP_NAME="${KERNEL_NAME}-${VARIANT}-${DEVICE}-${KERNEL_VERSION}-${BUILD_DATE}.zip"

if [ ! -d "$ANYKERNEL_DIR" ]; then
    if [ -n "$ANYKERNEL_CACHE_DIR" ] && [ -d "$ANYKERNEL_CACHE_DIR" ]; then
        echo "[+] Copying cached AnyKernel from $ANYKERNEL_CACHE_DIR..."
        cp -a "$ANYKERNEL_CACHE_DIR" "$ANYKERNEL_DIR"
    else
        echo "ERROR: Local AnyKernel directory not found at $ANYKERNEL_DIR" >&2
        exit 1
    fi
fi

rm -f "$ANYKERNEL_DIR"/Image* "$ANYKERNEL_DIR"/*.zip
echo "$VARIANT" > "$ANYKERNEL_DIR/variant"

if [ -f "$BOOTDIR/Image.gz-dtb" ]; then
    cp "$BOOTDIR/Image.gz-dtb" "$ANYKERNEL_DIR/Image.gz-dtb"
elif [ -f "$BOOTDIR/Image.gz" ]; then
    cp "$BOOTDIR/Image.gz" "$ANYKERNEL_DIR/Image.gz"
else
    echo "ERROR: No kernel image found under $BOOTDIR" >&2
    exit 1
fi

(
    cd "$ANYKERNEL_DIR"
    rm -f ./*.zip
    zip -r9 "$ZIP_NAME" . -x ".git*" "README.md"
)
rm -f "$ANYKERNEL_DIR/variant"

echo "[+] Created AnyKernel3 package: $ANYKERNEL_DIR/$ZIP_NAME"
