#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
#
# Snady Kernel overclock patch (msm8953 / ysl)
#
# Applied by build_ysl.sh only for the "OC-NoKSU" and "OC-KSU" build variants,
# on a fresh checkout, so Stock variants keep stock clocks and 60 Hz display.
#
#   CPU : add 2150.4 MHz / 2208 MHz to the speed-bin-0 DVFS table.
#         speed-bin-7 already carries both levels in-tree; bins 0 and 7 are
#         the two bins with 9 CPR corners (see msm8953-regulator.dtsi), so
#         only bin 0 gets them added. Bins 2/6 have 7 corners and are left
#         at 2016 MHz on purpose.
#   GPU : add a 775 MHz Adreno 506 power level at the top of
#         qcom,gpu-pwrlevels, the matching gpll3 entry in
#         ftbl_gfx3d_clk_src[] and the 775 MHz -> gfx corner 7 mapping in
#         qcom,gfxfreq-corner (the same Turbo corner 650 MHz already uses).
#
# The script is idempotent. Running it twice, or running it over a tree that
# was already patched, is a no-op. Use --root for a dry-run on a copy of the
# tree.

import argparse
import os
import sys

DTS = "arch/arm64/boot/dts/vendor/qcom/msm8953.dtsi"
GPU_DTS = "arch/arm64/boot/dts/vendor/qcom/msm8953-gpu.dtsi"
CLK = "drivers/clk/msm/clock-gcc-8953.c"
DISP_DTS = "arch/arm64/boot/dts/vendor/qcom/mi8953/ysl/display.dtsi"

CPU_BLOCK = "qcom,speed0-bin-v0-cl"
CPU_EXTRA = "< 2150400000 8>,\n\t\t\t< 2208000000 9>"

GPU_CORNER_BLOCK = "qcom,gfxfreq-corner"

CLK_TABLE = "ftbl_gfx3d_clk_src[]"
CLK_LINE = ("\tF_MM( 775000000,    1550000000,               gpll3,"
            "    1,    0,     0),")

GPU_LEVELS_BLOCK = "qcom,gpu-pwrlevels"
GPU_LEVEL_NEW = """\t\t\t/* TURBO OC */
\t\t\tqcom,gpu-pwrlevel@0 {
\t\t\t\treg = <0>;
\t\t\t\tqcom,gpu-freq = <775000000>;
\t\t\t\tqcom,bus-freq = <10>;
\t\t\t\tqcom,bus-min = <10>;
\t\t\t\tqcom,bus-max = <10>;
\t\t\t};

"""
GPU_LEVEL_NEW = GPU_LEVEL_NEW.rstrip("\n") + "\n"

def fail(msg):
    sys.exit("snady_oc: %s" % msg)


class Source(object):
    """Line-ending preserving text file."""

    def __init__(self, root, rel):
        self.path = os.path.join(root, rel)
        if not os.path.isfile(self.path):
            fail("%s not found" % rel)
        with open(self.path, "rb") as f:
            self.raw = f.read()
        self.crlf = b"\r\n" in self.raw
        self.text = self.raw.replace(b"\r\n", b"\n").decode("utf-8")
        self.rel = rel
        self.dirty = False

    def save(self):
        if not self.dirty:
            return
        data = self.text.replace("\n", "\r\n") if self.crlf else self.text
        with open(self.path, "wb") as f:
            f.write(data.encode("utf-8"))
        print("snady_oc: patched %s" % self.rel)


def block(text, start_marker, end_marker="};"):
    """Return (begin, end) slice bounds of a C/DTS statement."""
    begin = text.find(start_marker)
    if begin < 0:
        fail("%s not found" % start_marker)
    end = text.find(end_marker, begin)
    if end < 0:
        fail("closing '%s' for %s not found" % (end_marker, start_marker))
    return begin, end + len(end_marker)


def patch_cpu(dts):
    begin, end = block(dts.text, CPU_BLOCK, ";")
    body = dts.text[begin:end]
    if "2150400000" in body:
        return
    # body looks like: qcom,speed0-bin-v0-cl =\n\t\t\t<...>,\n...<2016000000 7>;
    semi = body.rfind(";")
    head = body[:semi].rstrip()
    if not head.endswith(">"):
        fail("unexpected %s layout" % CPU_BLOCK)
    dts.text = dts.text[:begin] + head + ",\n\t\t\t" + CPU_EXTRA + ";" \
        + dts.text[begin + semi + 1:]
    dts.dirty = True


def patch_corners(dts):
    import re
    begin, end = block(dts.text, GPU_CORNER_BLOCK, ";")
    eol = dts.text.find("\n", end)
    if eol > end:
        end = eol
    body = dts.text[begin:end]
    if "775000000" in body:
        return
    match = re.search(r"< 650000000\s+7 >;(\s*/\*[^\n]*\*/)", body)
    if not match:
        fail("unexpected %s layout" % GPU_CORNER_BLOCK)
    replacement = ("< 650000000   7 >,  /* Turbo     */\n"
                   "\t\t\t < 775000000   7 >;  /* Turbo OC  */")
    dts.text = dts.text[:begin] + body[:match.start()] + replacement \
        + body[match.end():] + dts.text[end:]
    dts.dirty = True


def patch_clock(clk):
    begin, end = block(clk.text, CLK_TABLE)
    body = clk.text[begin:end]
    if "775000000" in body:
        return
    anchor = body.find("650000000")
    if anchor < 0:
        fail("%s has no 650 MHz entry to anchor on" % CLK_TABLE)
    eol = body.find("\n", anchor)
    if eol < 0:
        fail("%s 650 MHz entry is not newline terminated" % CLK_TABLE)
    clk.text = clk.text[:begin + eol + 1] + CLK_LINE + "\n" \
        + clk.text[begin + eol + 1:]
    clk.dirty = True


def patch_gpu_levels(gpu):
    import re
    begin = gpu.text.find(GPU_LEVELS_BLOCK)
    if begin < 0:
        fail("%s not found" % GPU_LEVELS_BLOCK)
    end = gpu.text.find("\n\t\t};", begin)
    if end < 0:
        fail("closing brace for %s not found" % GPU_LEVELS_BLOCK)
    end += len("\n\t\t};")
    body = gpu.text[begin:end]
    if "775000000" in body:
        return

    # Shift the existing levels one slot down, keeping name and reg in sync.
    shifted = re.sub(r"qcom,gpu-pwrlevel@(\d+)",
                     lambda m: "qcom,gpu-pwrlevel@%d" % (int(m.group(1)) + 1),
                     body)
    shifted = re.sub(r"(reg = <)(\d+)(>;)",
                     lambda m: "%s%d%s" % (m.group(1), int(m.group(2)) + 1,
                                           m.group(3)),
                     shifted)

    # Child nodes must come after the container properties, so insert right
    # before the first (previously highest) power level node.
    anchor = re.search(r"[ \t]*/\*[^\n]*\*/\n[ \t]*qcom,gpu-pwrlevel@", shifted)
    if not anchor:
        fail("no power level node found inside %s" % GPU_LEVELS_BLOCK)
    shifted = shifted[:anchor.start()] + GPU_LEVEL_NEW + "\n" \
        + shifted[anchor.start():]

    gpu.text = gpu.text[:begin] + shifted + gpu.text[end:]
    gpu.dirty = True


def patch_display_75hz(disp):
    if "qcom,mdss-dsi-panel-framerate = <75>;" in disp.text:
        return
    anchors = [
        "&dsi_truly_hd720_vid {\n\tqcom,panel-supply-entries = <&dsi_panel_pwr_supply>;\n};",
        "&dsi_auo_hd720_vid {\n\tqcom,panel-supply-entries = <&dsi_panel_pwr_supply>;\n};",
        "&dsi_sc_ili9881c_hd720_video{\n\tqcom,panel-supply-entries = <&dsi_panel_pwr_supply>;\n};",
    ]
    dfps_props = (
        "\tqcom,mdss-dsi-panel-framerate = <75>;\n"
        "\tqcom,mdss-dsi-pan-enable-dynamic-fps;\n"
        "\tqcom,mdss-dsi-pan-fps-update = \"dfps_immediate_porch_mode_vfp\";\n"
        "\tqcom,mdss-dsi-min-refresh-rate = <30>;\n"
        "\tqcom,mdss-dsi-max-refresh-rate = <75>;\n"
    )
    for a in anchors:
        if a not in disp.text:
            fail("display anchor not found: %s" % a.splitlines()[0])
        disp.text = disp.text.replace(a, a[:-2] + dfps_props + "};", 1)
    disp.dirty = True


def main():
    default_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    parser = argparse.ArgumentParser(description="Snady Kernel msm8953 OC patch")
    parser.add_argument("--root", default=os.environ.get("OC_ROOT", default_root),
                        help="kernel tree root (defaults to the script's parent)")
    args = parser.parse_args()

    dts = Source(args.root, DTS)
    gpu = Source(args.root, GPU_DTS)
    clk = Source(args.root, CLK)
    disp = Source(args.root, DISP_DTS)

    patch_cpu(dts)
    patch_corners(dts)
    patch_clock(clk)
    patch_gpu_levels(gpu)
    patch_display_75hz(disp)

    dts.save()
    gpu.save()
    clk.save()
    disp.save()

    print("snady_oc: CPU 2208 MHz (speed-bin 0) + GPU 775 MHz + 75 Hz display OC (30-75 Hz DFPS) ready")


if __name__ == "__main__":
    main()
