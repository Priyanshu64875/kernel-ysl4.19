#!/usr/bin/env bash
set -euo pipefail

# Runs inside WSL2 Ubuntu on native Linux ext4 for fast, case-sensitive offline builds.
# Modes:
#   ./offline_compile.sh --setup          (One-time online setup: apt deps + ZyC Clang + AnyKernel3)
#   ./offline_compile.sh [KSU|NonKSU]     (100% offline compile using cached tools)

ACTION="${1:-KSU}"
EXTRA_FLAG="${2:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WIN_REPO_DIR="${WIN_REPO_DIR:-$SCRIPT_DIR}"
WIN_CACHE_DIR="$WIN_REPO_DIR/offline_cache"
WIN_BUILDS_DIR="$WIN_REPO_DIR/builds"

WSL_HOME_CACHE="$HOME/.cache/ysl-kernel-offline"
WSL_WORK_DIR="$HOME/ysl_kernel_build"
CLANG_CACHE="$WSL_HOME_CACHE/clang-zyc"
ANYKERNEL_CACHE="$WSL_HOME_CACHE/AnyKernel3"

install_offline_cache() {
    echo "[+] Installing Linux kernel build packages (sudo may ask for your WSL password)..."
    sudo apt-get update -y
    sudo apt-get install -y \
        bc bison flex cpio zip unzip curl wget zstd tar make git \
        build-essential libssl-dev libelf-dev zlib1g-dev liblz4-tool \
        python3 gcc-aarch64-linux-gnu gcc-arm-linux-gnueabi \
        gcc-arm-linux-gnueabihf binutils dos2unix kmod ccache

    mkdir -p "$WSL_HOME_CACHE" "$WIN_CACHE_DIR"

    if [ ! -x "$CLANG_CACHE/bin/clang" ]; then
        if [ -f "$WIN_CACHE_DIR/zyc-clang.tar.gz" ]; then
            echo "[+] Extracting ZyC Clang 12 from local Windows backup cache..."
            mkdir -p "$CLANG_CACHE"
            tar -xf "$WIN_CACHE_DIR/zyc-clang.tar.gz" -C "$CLANG_CACHE"
        else
            echo "[+] Downloading ZyC Clang 12 once for future offline builds..."
            CLANG_URL="$(curl -fsSL https://raw.githubusercontent.com/ZyCromerZ/Clang/main/Clang-12-link.txt)"
            curl -fsSL "$CLANG_URL" -o "$WIN_CACHE_DIR/zyc-clang.tar.gz"
            mkdir -p "$CLANG_CACHE"
            tar -xf "$WIN_CACHE_DIR/zyc-clang.tar.gz" -C "$CLANG_CACHE"
        fi
    else
        echo "[+] ZyC Clang 12 already cached at $CLANG_CACHE"
    fi

    if [ ! -d "$ANYKERNEL_CACHE/.git" ] && [ ! -f "$ANYKERNEL_CACHE/anykernel.sh" ]; then
        if [ -d "$WIN_CACHE_DIR/AnyKernel3" ]; then
            echo "[+] Copying AnyKernel3 from local Windows backup cache..."
            cp -a "$WIN_CACHE_DIR/AnyKernel3" "$ANYKERNEL_CACHE"
        else
            echo "[+] Downloading AnyKernel3 (mi8953) once for future offline builds..."
            git clone --depth=1 -b mi8953 https://github.com/rahmatsobrian/AnyKernel3.git "$ANYKERNEL_CACHE"
            cp -a "$ANYKERNEL_CACHE" "$WIN_CACHE_DIR/AnyKernel3"
        fi
    else
        echo "[+] AnyKernel3 already cached at $ANYKERNEL_CACHE"
    fi

    echo "[+] Offline setup complete! You can now disconnect internet and run compile_offline.bat."
}

sync_repo_to_ext4() {
    echo "[+] Syncing kernel source from Windows git repo onto WSL ext4 ($WSL_WORK_DIR)..."
    local BRANCH
    BRANCH="$(git -c safe.directory='*' -C "$WIN_REPO_DIR" rev-parse --abbrev-ref HEAD)"
    if [ "$BRANCH" = "HEAD" ] || [ -z "$BRANCH" ]; then
        BRANCH="$(git -c safe.directory='*' -C "$WIN_REPO_DIR" rev-parse HEAD)"
    fi

    # Clone/update purely from local filesystem (restores case-sensitive Linux netfilter files!)
    if [ ! -d "$WSL_WORK_DIR/.git" ]; then
        rm -rf "$WSL_WORK_DIR"
        git -c safe.directory='*' clone --local --no-hardlinks "$WIN_REPO_DIR" "$WSL_WORK_DIR"
    fi

    (
        cd "$WSL_WORK_DIR"
        git remote set-url origin "$WIN_REPO_DIR"
        git -c safe.directory='*' fetch --quiet origin
        git checkout --quiet -f FETCH_HEAD
        git reset --quiet --hard FETCH_HEAD
        git clean -fd --quiet -e out/ -e AnyKernel/

        # Layer any uncommitted Windows edits (excluding NTFS case-collision paths)
        local PATCH_FILE="/tmp/win_uncommitted_ysl.patch"
        git -c safe.directory='*' -C "$WIN_REPO_DIR" diff HEAD -- \
            ':!include/uapi/linux/netfilter/' \
            ':!include/uapi/linux/netfilter_ipv4/' \
            ':!include/uapi/linux/netfilter_ipv6/' \
            ':!net/netfilter/' \
            ':!tools/memory-model/' > "$PATCH_FILE" || true
        if [ -s "$PATCH_FILE" ]; then
            echo "[+] Applying uncommitted Windows workspace changes..."
            git apply --whitespace=nowarn "$PATCH_FILE"
        fi

        # Copy untracked non-ignored files from Windows repo (e.g. build_ysl.sh / new configs)
        while IFS= read -r relpath; do
            [ -z "$relpath" ] && continue
            [ -e "$WIN_REPO_DIR/$relpath" ] || continue
            mkdir -p "$(dirname "$WSL_WORK_DIR/$relpath")"
            cp -f "$WIN_REPO_DIR/$relpath" "$WSL_WORK_DIR/$relpath"
        done < <(git -c safe.directory='*' -C "$WIN_REPO_DIR" ls-files --others --exclude-standard)
    )
}

if [ "$ACTION" = "--setup" ]; then
    install_offline_cache
    exit 0
fi

# Allow running offline if caches exist either in WSL home or Windows offline_cache/
if [ ! -x "$CLANG_CACHE/bin/clang" ] && [ -f "$WIN_CACHE_DIR/zyc-clang.tar.gz" ]; then
    echo "[+] Restoring ZyC Clang from Windows offline_cache..."
    mkdir -p "$CLANG_CACHE"
    tar -xf "$WIN_CACHE_DIR/zyc-clang.tar.gz" -C "$CLANG_CACHE"
fi
if [ ! -f "$ANYKERNEL_CACHE/anykernel.sh" ] && [ -d "$WIN_CACHE_DIR/AnyKernel3" ]; then
    echo "[+] Restoring AnyKernel3 from Windows offline_cache..."
    mkdir -p "$WSL_HOME_CACHE"
    cp -a "$WIN_CACHE_DIR/AnyKernel3" "$ANYKERNEL_CACHE"
fi

if [ ! -x "$CLANG_CACHE/bin/clang" ] || [ ! -f "$ANYKERNEL_CACHE/anykernel.sh" ]; then
    echo "ERROR: Offline cache missing! Run setup_offline_wsl.ps1 once while online first." >&2
    exit 1
fi

for cmd in make bc bison flex zip cpio aarch64-linux-gnu-ld; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Missing Linux build tool '$cmd'. Run setup_offline_wsl.ps1 first." >&2
        exit 1
    fi
done

sync_repo_to_ext4

CLEAN_FLAG="0"
if [ "$EXTRA_FLAG" = "--clean" ] || [ ! -f "$WSL_WORK_DIR/out/.config" ]; then
    CLEAN_FLAG="1"
else
    # Clean automatically if switching between KSU and NonKSU
    if [ "$ACTION" = "NonKSU" ] && grep -qx "CONFIG_KSU=y" "$WSL_WORK_DIR/out/.config"; then
        CLEAN_FLAG="1"
    elif [ "$ACTION" != "NonKSU" ] && ! grep -qx "CONFIG_KSU=y" "$WSL_WORK_DIR/out/.config"; then
        CLEAN_FLAG="1"
    fi
fi

mkdir -p "$WIN_BUILDS_DIR"
LOG_FILE="$WIN_BUILDS_DIR/build-${ACTION}.log"

cd "$WSL_WORK_DIR"
chmod +x build_ysl.sh

echo "[+] Starting 100% OFFLINE compile for variant=$ACTION (CLEAN=$CLEAN_FLAG)..."
set -o pipefail
OFFLINE=1 \
CLEAN="$CLEAN_FLAG" \
USE_CCACHE=1 \
CLANG_DIR="$CLANG_CACHE" \
ANYKERNEL_CACHE_DIR="$ANYKERNEL_CACHE" \
KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-YSL}" \
KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-LocalPC}" \
    bash ./build_ysl.sh "$ACTION" 2>&1 | tee "$LOG_FILE"

echo "[+] Copying build outputs back to Windows folder: $WIN_BUILDS_DIR"
cp -f "$WSL_WORK_DIR"/AnyKernel/*.zip "$WIN_BUILDS_DIR"/
cp -f "$WSL_WORK_DIR"/out/arch/arm64/boot/Image.gz-dtb "$WIN_BUILDS_DIR/Image.gz-dtb-${ACTION}"

echo "[+] Offline build complete!"
ls -lh "$WIN_BUILDS_DIR"
