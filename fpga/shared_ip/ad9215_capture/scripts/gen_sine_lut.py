#!/usr/bin/env python3
"""gen_sine_lut.py: quarter-wave sine table of rtl/ad9215_sine_lut.sv.

Writes rtl/ad9215_sine_lut.mem ($readmemh, one 5-digit hex word per line, 1024 lines):
    ROM[i] = round(65536 * sin((2i + 1) * pi / 4096)),  i = 0..1023
Centred on each of the 1024 bins of the first quadrant (half-bin offset), so the
mirrored quadrant index is simply ~i and the worst-case phase error is half a bin
(pi / 4096 rad). Values 50..65536 (17 bit; +1.0 = 65536, Q2.16).
The .mem file is committed (regenerate only if this formula changes):
    python3 scripts/gen_sine_lut.py [out.mem]
"""
import math
import sys

N = 1024


def table():
    return [int(math.floor(65536.0 * math.sin((2 * i + 1) * math.pi / (4 * N)) + 0.5))
            for i in range(N)]


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "rtl/ad9215_sine_lut.mem"
    t = table()
    assert all(0 < v <= 65536 for v in t)
    with open(out, "w", newline="\n") as f:
        f.write("".join(f"{v:05X}\n" for v in t))


if __name__ == "__main__":
    main()
