# Per-module LUT / LUTRAM / BRAM from a hierarchical yosys stat (build/<cfg>/stat.txt).
# Usage: python3 blocks.py build/<cfg>/stat.txt   (own cells per module x instance count)
import re, sys
mods, cur = {}, None
for line in open(sys.argv[1]):
    m = re.match(r'^=== (.*) ===$', line)
    if m:
        cur = m.group(1); mods[cur] = {}; continue
    m = re.match(r'^\s+(\S+)\s+(\d+)$', line)
    if m and cur and cur != 'design hierarchy':
        mods[cur][m.group(1)] = int(m.group(2))
def short(n):
    n = n.split('\\')[-1] if '\\' in n else n
    return n.split('=')[0]
names = {k: short(k) for k in mods if k != 'design hierarchy'}
# instance counts: walk from ks3_top
cnt = {}
def walk(k, mult):
    cnt[k] = cnt.get(k, 0) + mult
    for c, v in mods[k].items():
        for kk in names:
            if c == kk or c == '\\' + kk or c == kk.lstrip('\\'):
                walk(kk, mult * v)
walk('ks3_top', 1)
lutram_w = {'RAM32M': 4, 'RAM64M': 4, 'RAM32X1D': 2, 'RAM64X1D': 2, 'RAM128X1D': 4, 'RAM256X1S': 4, 'RAM64X1S': 1, 'RAM32X1S': 1, 'SRL16E': 1, 'SRLC32E': 1}
rows, tot = [], [0, 0, 0.0]
for k, n in cnt.items():
    c = mods[k]
    lut = sum(v for t, v in c.items() if re.match(r'LUT[1-6]$', t))
    lr = sum(v * lutram_w[t] for t, v in c.items() if t in lutram_w)
    br = c.get('RAMB36E1', 0) + 0.5 * c.get('RAMB18E1', 0) + 0.5 * c.get('RAMB16BWER', 0) + 0.25 * c.get('RAMB8BWER', 0)
    ff = sum(v for t, v in c.items() if t.startswith('FD'))
    rows.append((names[k], n, lut * n, lr * n, br * n, ff * n))
    tot[0] += lut * n; tot[1] += lr * n; tot[2] += br * n
for r in sorted(rows, key=lambda r: -r[2]):
    print('%-28s x%d LUT %6d LUTRAM %5d BRAM36eq %5.1f FF %5d' % r)
print('TOTAL LUT %d LUTRAM %d (logic+mem %d) BRAM36eq %.1f' % (tot[0], tot[1], tot[0] + tot[1], tot[2]))
