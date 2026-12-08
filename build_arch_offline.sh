#!/usr/bin/env bash
# Offline kernel build script for Xiaomi Redmi Y2 (ysl / mi8953) on Arch Linux.
# Zero network calls during build. Supports KSU (KernelSU-Next + SuSFS) and NonKSU.
#
# Required Arch Linux packages (install once while online):
#   sudo pacman -S --needed base-devel bc bison flex cpio zip unzip zstd tar \
#     openssl libelf zlib python clang lld llvm aarch64-linux-gnu-binutils \
#     aarch64-linux-gnu-gcc dtc
#
# Usage:
#   ./build_arch_offline.sh                  # builds KSU-Next + SuSFS variant
#   ./build_arch_offline.sh NonKSU           # builds NonKSU variant
#   CLANG_DIR=/opt/zyc-clang ./build_arch_offline.sh KSU
#   ANYKERNEL_DIR=/path/to/AnyKernel3 ./build_arch_offline.sh KSU

set -euo pipefail

VARIANT="${1:-KSU}"
VERSION_NAME="${VERSION_NAME:-1.10.1}"
VERSION_NAME="${VERSION_NAME#v}"
if [[ ! "$VERSION_NAME" =~ ^[0-9]+(\.[0-9]+){1,2}(-[[:alnum:]][[:alnum:].-]*)?$ ]]; then
    echo "ERROR: Invalid VERSION_NAME value: $VERSION_NAME" >&2
    exit 1
fi
ROOTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOTDIR"

DEFCONFIG="vendor/msm8953-perf_defconfig"
FRAGMENT="vendor/mi8953.config"
OUTDIR="${OUTDIR:-$ROOTDIR/out}"
BOOTDIR="$OUTDIR/arch/arm64/boot"
DISTDIR="${DISTDIR:-$ROOTDIR/dist}"
ANYKERNEL_DIR="${ANYKERNEL_DIR:-$ROOTDIR/AnyKernel}"
KERNEL_NAME="Snady-Kernel-${VERSION_NAME}"
DEVICE="ysl"
JOBS="${JOBS:-$(nproc)}"

# Force offline safety: prevent accidental git/curl fetches from child scripts
export GIT_TERMINAL_PROMPT=0

if [ "$VARIANT" != "KSU" ] && [ "$VARIANT" != "NonKSU" ]; then
    echo "ERROR: Invalid variant '$VARIANT'. Use 'KSU' or 'NonKSU'." >&2
    exit 1
fi

# 1. Toolchain discovery (local custom Clang first, then system Arch Clang)
if [ -n "${CLANG_DIR:-}" ]; then
    if [ ! -x "$CLANG_DIR/bin/clang" ]; then
        echo "ERROR: CLANG_DIR='$CLANG_DIR' does not contain bin/clang" >&2
        exit 1
    fi
    export PATH="$CLANG_DIR/bin:$PATH"
else
    for candidate in \
        "$ROOTDIR/clang-zyc/bin" \
        "$ROOTDIR/clang/bin" \
        "$HOME/toolchains/clang-zyc/bin" \
        "$HOME/toolchains/clang/bin" \
        "/opt/clang-zyc/bin"; do
        if [ -x "$candidate/clang" ]; then
            export PATH="$candidate:$PATH"
            break
        fi
    done
fi

# 2. Verify Arch Linux offline prerequisites
MISSING_CMDS=()
for cmd in make clang bc bison flex cpio zstd python3 aarch64-linux-gnu-as; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        MISSING_CMDS+=("$cmd")
    fi
done

if ! command -v ld.lld >/dev/null 2>&1 && ! command -v aarch64-linux-gnu-ld >/dev/null 2>&1; then
    MISSING_CMDS+=("lld_or_aarch64-linux-gnu-ld")
fi

if [ "${#MISSING_CMDS[@]}" -gt 0 ]; then
    echo "ERROR: Missing required offline build tools: ${MISSING_CMDS[*]}" >&2
    echo "Install them on Arch Linux (when online) with:" >&2
    echo "  sudo pacman -S --needed base-devel bc bison flex cpio zip unzip zstd tar openssl libelf zlib python clang lld llvm aarch64-linux-gnu-binutils aarch64-linux-gnu-gcc" >&2
    exit 1
fi

# 3. Assemble make flags for Arch Linux (LLVM + aarch64-linux-gnu binutils, no AUR arm32-glibc needed when ld.lld is used)
MAKE_ARGS=(
    "-j$JOBS"
    "ARCH=arm64"
    "O=$OUTDIR"
    "CC=clang"
    "HOSTCC=clang"
    "HOSTCXX=clang++"
    "CROSS_COMPILE=aarch64-linux-gnu-"
)

if command -v ld.lld >/dev/null 2>&1; then
    MAKE_ARGS+=(
        "LD=ld.lld"
        "AR=llvm-ar"
        "NM=llvm-nm"
        "OBJCOPY=llvm-objcopy"
        "OBJDUMP=llvm-objdump"
        "READELF=llvm-readelf"
        "STRIP=llvm-strip"
    )
fi

if command -v arm-linux-gnueabi-ld >/dev/null 2>&1; then
    MAKE_ARGS+=("CROSS_COMPILE_ARM32=arm-linux-gnueabi-")
elif command -v arm-none-eabi-ld >/dev/null 2>&1; then
    MAKE_ARGS+=("CROSS_COMPILE_ARM32=arm-none-eabi-")
fi

if [ "${LLVM_IAS:-0}" = "1" ]; then
    MAKE_ARGS+=("LLVM_IAS=1")
fi

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-Priyanshu}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-Snady}"

echo "[+] Toolchain:"
echo "    clang : $(command -v clang) ($(clang --version | head -n1))"
echo "    ld    : $(command -v ld.lld || command -v aarch64-linux-gnu-ld)"
echo "    jobs  : $JOBS"
echo "    out   : $OUTDIR"

# 4. Clean previous output if CLEAN=1 (default clean when switching variants)
if [ "${CLEAN:-0}" = "1" ]; then
    echo "[+] Cleaning $OUTDIR..."
    rm -rf "$OUTDIR"
fi
mkdir -p "$OUTDIR" "$DISTDIR"

# 5. Merge defconfig + MI8953/YSL fragment
echo "[+] Configuring kernel ($DEFCONFIG + $FRAGMENT) for variant: $VARIANT"
make ARCH=arm64 "O=$OUTDIR" "$DEFCONFIG" "$FRAGMENT"

if [ "$VARIANT" = "NonKSU" ]; then
    echo "[+] Disabling KernelSU + SuSFS for NonKSU build"
    ./scripts/config --file "$OUTDIR/.config" -d KSU -d KSU_SUSFS
    make ARCH=arm64 "O=$OUTDIR" olddefconfig
fi

# Stamp the requested kernel version after merging the base config fragment.
./scripts/config --file "$OUTDIR/.config" --set-str LOCALVERSION "-Snady-Kernel-${VERSION_NAME}"
make ARCH=arm64 "O=$OUTDIR" olddefconfig

# 6. Fail-fast config verification (YSL WLAN, IPv4 / 464XLAT + KernelSU manual hooks)
echo "[+] Verifying YSL WLAN, IPv4 / 464XLAT, and eBPF options in $OUTDIR/.config..."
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
    CONFIG_DEFAULT_CUBIC=y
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
)
for opt in "${REQUIRED_NET_OPTS[@]}"; do
    if ! grep -qx "$opt" "$OUTDIR/.config"; then
        echo "ERROR: Required WLAN/network option missing in .config: $opt" >&2
        exit 1
    fi
done

if [ "$VARIANT" = "KSU" ]; then
    for ksu_opt in CONFIG_KSU=y CONFIG_KSU_SUSFS=y; do
        if ! grep -qx "$ksu_opt" "$OUTDIR/.config"; then
            echo "ERROR: Required KernelSU option missing in .config: $ksu_opt" >&2
            exit 1
        fi
    done
    if grep -qx "CONFIG_KSU_KPROBES_HOOK=y" "$OUTDIR/.config"; then
        echo "ERROR: CONFIG_KSU_KPROBES_HOOK must stay disabled on 4.19 manual hooks" >&2
        exit 1
    fi
fi

# 7. Compile Image.gz-dtb offline
echo "[+] Compiling Image.gz-dtb..."
START_TS=$(date +%s)
make "${MAKE_ARGS[@]}" Image.gz-dtb
END_TS=$(date +%s)
echo "[+] Build finished in $(( (END_TS - START_TS) / 60 ))m $(( (END_TS - START_TS) % 60 ))s"

# 8. Package output strictly offline
VERSION=$(awk '/^VERSION =/ {print $3}' Makefile)
PATCHLEVEL=$(awk '/^PATCHLEVEL =/ {print $3}' Makefile)
SUBLEVEL=$(awk '/^SUBLEVEL =/ {print $3}' Makefile)
KERNEL_VERSION="${VERSION}.${PATCHLEVEL}.${SUBLEVEL}"
BUILD_DATE=$(date +"%Y%m%d-%H%M")
ZIP_NAME="${KERNEL_NAME}-${VARIANT}-${DEVICE}-${KERNEL_VERSION}-${BUILD_DATE}.zip"

if [ -f "$BOOTDIR/Image.gz-dtb" ]; then
    KIMG_FILE="$BOOTDIR/Image.gz-dtb"
elif [ -f "$BOOTDIR/Image.gz" ]; then
    KIMG_FILE="$BOOTDIR/Image.gz"
else
    echo "ERROR: Compiled kernel image not found under $BOOTDIR" >&2
    exit 1
fi

cp "$KIMG_FILE" "$DISTDIR/$(basename "$KIMG_FILE")-${VARIANT}"
echo "[+] Copied kernel image to $DISTDIR/$(basename "$KIMG_FILE")-${VARIANT}"

# Keep installer text in sync with the selected build version.
if [ -f "$ANYKERNEL_DIR/anykernel.sh" ]; then
    sed -i \
        -e "s|^kernel.string=.*|kernel.string=Snady Kernel ${VERSION_NAME} by Priyanshu (@Priyanshu64875)|" \
        -e "s|^### Snady Kernel .* Ramdisk Mod Script$|### Snady Kernel ${VERSION_NAME} Ramdisk Mod Script|" \
        "$ANYKERNEL_DIR/anykernel.sh"
fi
if [ -f "$ANYKERNEL_DIR/banner" ]; then
    sed -i "s|^Snady Kernel .*|Snady Kernel ${VERSION_NAME}|" "$ANYKERNEL_DIR/banner"
fi
if [ -f "$ANYKERNEL_DIR/META-INF/com/google/android/update-binary" ]; then
    sed -i "s|Snady Kernel v1 Installer by Priyanshu (@Priyanshu64875)|Snady Kernel ${VERSION_NAME} Installer by Priyanshu (@Priyanshu64875)|" "$ANYKERNEL_DIR/META-INF/com/google/android/update-binary"
fi

if [ -d "$ANYKERNEL_DIR" ] && [ -f "$ANYKERNEL_DIR/anykernel.sh" ]; then
    if ! command -v zip >/dev/null 2>&1; then
        echo "WARN: 'zip' command not found; skipping AnyKernel3 zip creation." >&2
    else
        echo "[+] Packing flashable zip using local AnyKernel3 ($ANYKERNEL_DIR)..."
        rm -f "$ANYKERNEL_DIR/Image" "$ANYKERNEL_DIR/Image.gz" "$ANYKERNEL_DIR/Image.gz-dtb"
        cp "$KIMG_FILE" "$ANYKERNEL_DIR/$(basename "$KIMG_FILE")"
        (
            cd "$ANYKERNEL_DIR"
            zip -r9 "$DISTDIR/$ZIP_NAME" . -x ".git*" "README.md" "*.zip"
        )
        echo "[+] Flashable AnyKernel3 zip ready: $DISTDIR/$ZIP_NAME"
    fi
else
    echo "[i] Local AnyKernel3 folder not found at $ANYKERNEL_DIR (skipping offline zip)."
    echo "    To produce a flashable zip offline, place AnyKernel3 (mi8953 branch) at $ANYKERNEL_DIR and re-run."
fi
