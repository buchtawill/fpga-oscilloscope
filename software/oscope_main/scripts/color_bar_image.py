#!/usr/bin/env python3
"""Run color_bars, then scan an image into the live framebuffer over JTAG (make run APP=color_bar_image).

    color_bar_image.py [--image PATH] [--size WxH] [--mode auto|running|halt] [--nofpga]

1. Resize (fit within --size, keep aspect; tools/img_to_header.py) and convert to raw BGR24,
   width cropped to a multiple of 4 so every row is whole 32-bit words.
2. xsdb scripts/load_image.tcl: program the FPGA + run color_bars (scripts/run_app.tcl), wait
   for the app's DDR mailbox READY word, write the image centred, one row per mwr, with
   progress and the achieved JTAG bytes/s. HW_SERVER=<host>[:port] for a remote hw_server.
"""
import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
WS_ROOT = os.path.dirname(HERE)                         # software/oscope_main
REPO = os.path.dirname(os.path.dirname(WS_ROOT))
sys.path.insert(0, os.path.join(REPO, "tools"))
import img_to_header  # noqa: E402  (load(), to_bgr24())

TAG = "color_bar_image"
FB_W, FB_H = 1920, 1080


def log(func, msg, level="INFO"):
    print(f"{level} [{TAG}::{func}] {msg}", flush=True)


def convert(src, size, out):
    w, h = (int(v) for v in size.lower().split("x"))
    if not (0 < w <= FB_W and 0 < h <= FB_H):
        log("convert", f"--size {size} must fit in {FB_W}x{FB_H}", "ERROR")
        sys.exit(1)
    img = img_to_header.load(src, size)
    if img.width % 4:                                   # word-aligned rows: crop <= 3 px
        cw = img.width - img.width % 4
        left = (img.width - cw) // 2
        img = img.crop((left, 0, left + cw, img.height))
        log("convert", f"cropped width to {cw} (multiple of 4 for 32-bit row writes)")
    with open(out, "wb") as f:
        f.write(img_to_header.to_bgr24(img))
    x0 = ((FB_W - img.width) // 2) & ~3                 # 4-px aligned -> byte offset % 4 == 0
    y0 = (FB_H - img.height) // 2
    log("convert", f"{out}: {img.width}x{img.height} BGR24, {img.width * img.height * 3} B, "
                   f"placed at x={x0} y={y0}")
    return img.width, img.height, x0, y0


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--image", default=os.path.join(WS_ROOT, "assets", "mini_tc_quad_720.jpg"))
    ap.add_argument("--size", default="720x720", help="fit within WxH, keep aspect (default 720x720)")
    ap.add_argument("--mode", default="auto", choices=["auto", "running", "halt"],
                    help="running: write with the hart running (MDM AXI master); halt: stop/write/con; "
                         "auto: running if a probe passes, else halt")
    ap.add_argument("--ready-timeout", type=int, default=20, help="s to wait for the app's READY word")
    ap.add_argument("--nofpga", action="store_true", help="do not reprogram the FPGA")
    ap.add_argument("--raw", default=os.path.join(WS_ROOT, "logs", "color_bar_image.bgr24"),
                    help="where to write the converted raw image")
    a = ap.parse_args()

    if not os.path.isfile(a.image):
        log("main", f"image not found: {a.image}", "ERROR")
        return 1
    os.makedirs(os.path.dirname(os.path.abspath(a.raw)), exist_ok=True)
    w, h, x0, y0 = convert(a.image, a.size, a.raw)

    env_sh = os.path.join(REPO, "tools", "xilinx_env.sh")
    tcl = os.path.join(HERE, "load_image.tcl")
    args = [os.path.abspath(a.raw), str(w), str(h), str(x0), str(y0), a.mode, str(a.ready_timeout)]
    if a.nofpga:
        args.append("nofpga")
    cmd = ["bash", "-c", 'source "$0" vitis >/dev/null && exec xsdb "$@"', env_sh, tcl] + args
    log("main", f"xsdb {os.path.relpath(tcl, WS_ROOT)} {' '.join(args)}")
    rc = subprocess.call(cmd)                          # stdout inherited: live progress
    if rc:
        log("main", f"load_image.tcl failed (exit {rc})", "ERROR")
    return rc


if __name__ == "__main__":
    sys.exit(main())
