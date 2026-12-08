# Snady Kernel Changelog

## v1.10.1 — Pre-release

Xiaomi Redmi Y2 / Redmi S2 (`ysl`, MSM8953), Linux 4.19.325-cip137-st21. This pre-release builds KSU and NonKSU flashable packages for testing on Android 15–17 ROMs, including Android 17 ROMs.

### Networking and Wi-Fi
- Made IPv4, IPv6/464XLAT, advanced routing, iptables NAT, RMNET/IPA, eBPF, and CUBIC explicit in the YSL config; build scripts now stop if required networking options are missing.
- Made the Qualcomm CFG80211 and WCNSS/Pronto WLAN driver path explicit and added build-time checks for those options.
- Retained Android 15–17 464XLAT (`clatd`) support, eBPF traffic actions and schedulers, IPv4/IPv6 socket matching, IPv6 SIT/tunnel, and the `sk_psock_from_strp()` declaration-order fix.
- Kept the `5.10.256` uname spoof limited to `bpfloader`, `netbpfload`, `netd`, and `uprobestats`, separate from SuSFS uname spoofing.
- Wi-Fi firmware and regulatory calibration continue to control transmit power. No blanket RF power override is applied; hotspot range also depends on firmware, calibration, and local regulatory limits.
- For Jio IPv6-only SIMs, set APN protocol to IPv4/IPv6 (`IPV4V6`); an IPv4-only APN can prevent Android from starting Nat464Xlat.

### Charging and USB
- Disabled the conflicting DWC3 MSM and QPNP Type-C paths so YSL uses the legacy DWC3 USB path.
- Restored DP/DM charger wiring, HVDCP/APSD settings, forced AICL reruns, and the 5-second floating-charger detection guard.
- Restored hardware AICL behavior with a 2 A DCP input limit and staged thermal current limits (`2000/1500/1200/800/500/0 mA`).

### Camera, touch, and stability
- Removed the conflicting YSL camera sensor include and matched camera power sequencing, the `pm8953_l2` regulator range, flash binding, and 24 MHz sensor clock to the working camera/torch setup.
- Kept safe ION cache-access behavior and reverted risky PMI8940 regulator properties associated with boot loops.
- Includes the TD4310 hardware reset/resume recovery fix and Synaptics configuration-update support.

### CPU, GPU, battery, and storage
- Preserves the stock silicon-bin-filtered CPU operating points, schedutil governor, Adreno 506 GPU power levels, and thermal controls. It does not force maximum clocks or bypass thermal protection.
- CPU operating points include 652.8–2208 MHz as allowed by silicon bins; GPU levels range from 19.2 to 650 MHz.
- Retains BFQ, LZ4 ZRAM with writeback and ZSTD support, plus EROFS, F2FS, EXT4, exFAT, NTFS, SquashFS, OverlayFS, and IncrementalFS.

### Root variants and release packaging
- KSU package includes KernelSU-Next with SuSFS v1.5.5 using the 4.19 manual-hook setup; KPROBES hooks remain disabled.
- NonKSU package omits KernelSU and SuSFS.
- The build scripts stamp the selected version into kernel localversion, ZIP names, and installer metadata.
- GitHub Actions builds both variants and publishes release notes from this changelog. Version and pre-release status can be set through workflow dispatch.

### Build details
- ZyC Clang 12 with the GNU/LLVM cross-toolchain.
- Version: `1.10.1` (pre-release).
- Device target: `ysl` / `mi8953`.
