#!/usr/bin/env python3
"""mmcm_chain.py - brute-force a two-MMCM clock chain for the KS3 (xc7a35t-2)
(D32Next, GPLv3; docs/BOARD.md "Clocking").

usage: mmcm_chain.py CLK_SYS_MHZ RATIO MAX_PPM
  e.g. mmcm_chain.py 28.636363636 143/152 0.05   (NTSC CoCo, 480p genlock)
       mmcm_chain.py 28.475068 18/19 400          (PAL CoCo, 576p genlock)

MMCM3: 50 MHz x M3 / D3 (VCO 600-1440 MHz, PFD >= 10 MHz, M in steps of
1/8), clk_sys = VCO3 / O0 (CLKOUT0, fractional), clk_x = VCO3 / Ox; MMCM4:
clk_x x M4 / D4, clk_pix = VCO4 / Op (integer, a multiple of 5 so that
clk_pix5 = VCO4 / (Op / 5) is exact), clk_pix / clk_sys = RATIO exactly.
Prints the sets within MAX_PPM of CLK_SYS, highest VCO3 then VCO4 first.
"""
import sys
import sys
from fractions import Fraction as F
from fractions import Fraction as F
target = F(sys.argv[1])          # clk_sys MHz
ratio = F(sys.argv[2])           # clk_pix / clk_sys
best = []
for d3 in range(1, 6):
    for m8 in range(16, 513):     # M 2..64 step 1/8
        M3 = F(m8, 8)
        pfd = F(50) / d3
        if pfd < 10: continue
        vco = 50 * M3 / d3
        if not (600 <= vco <= 1440): continue
        o0 = vco / target
        k = round(o0 * 8)
        if k < 16 or k > 1024: continue
        O0 = F(k, 8)
        sysf = vco / O0
        ppm = float((sysf / target - 1) * 1e6)
        if abs(ppm) > max(float(sys.argv[3]), 1): continue
        for ox in range(1, 129):
            cx = vco / ox
            if cx < 10 or cx > 450: continue
            for d4 in range(1, 20):
                pfd4 = cx / d4
                if pfd4 < 10: continue
                for m48 in range(16, 513):
                    M4 = F(m48, 8)
                    v4 = cx * M4 / d4
                    if not (600 <= v4 <= 1440): continue
                    op = v4 / (sysf * ratio)
                    if op.denominator != 1: continue
                    op = int(op)
                    if op % 5 or op > 128: continue
                    pix = v4 / op
                    best.append((abs(ppm), ppm, float(vco), d3, float(M3), float(O0), ox, d4, float(M4), op, float(v4), float(sysf), float(pix)))
best = [b for b in best if abs(b[1]) < float(sys.argv[3])]; best.sort(key=lambda b: (-b[2], -b[10]))
for b in best[:15]: print("ppm %+.1f vco3 %.3f D3 %d M3 %.3f O0 %.3f Ox %d | D4 %d M4 %.3f Op %d vco4 %.3f | sys %.6f pix %.6f" % b[1:])
print(len(best))
