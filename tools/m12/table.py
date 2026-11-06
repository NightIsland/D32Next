#!/usr/bin/env python3
# M12: markdown tables from tools/m12/out/*.summary and out/nm.txt (GPLv3, D32Next)
import re, sys, glob, os
O = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')
order = 'boot for arith fp print str gfx sort dosdir dosload dossave os9boot os9dir'.split()
nm = {}
if os.path.exists(O + '/nm.txt'):
    for l in open(O + '/nm.txt'):
        f = l.split()
        if len(f) == 4:
            nm[f[0]] = int(f[3])
rows, sp, fl = [], [], []
for n in order:
    p = '%s/%s.summary' % (O, n)
    if not os.path.exists(p):
        continue
    s = open(p).read()
    g = lambda r: re.search(r, s, re.M)
    tot = int(g(r'^cycles (\d+)').group(1))
    cpi = g(r'CPI ([\d.]+)').group(1)
    pc = {k: g(r'^  %s +\d+ +([\d.]+)%%' % k).group(1) for k in ('fetch', 'read', 'write', 'dead', 'dummy')}
    io = int(g(r'^  io +(\d+)').group(1))
    wt = g(r'^wait loops: +([\d.]+)%').group(1)
    rows.append('| %s | %.2f | %s | %s | %s | %s | %s | %s | %s | %d | %s |' % (
        n, tot / 890000.0, cpi, pc['fetch'], pc['read'], pc['write'], pc['dead'], pc['dummy'],
        '%.1f' % (float(pc['dead']) + float(pc['dummy'])), io, wt))
    m = dict(re.findall(r'(\([a-z]\).*?) ([\d.]+)(?=, \(|$)', g(r'^speed-up vs 1x: (.*)$').group(1)))
    k6 = '%.2f' % (tot / float(nm[n])) if n in nm else '-'
    sp.append('| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |' % (
        n, m['(a)2x'], m['(a)4x'], m['(a)8x'], m['(a)16x'], m['(a)16x+posted IO writes'],
        m['(b)16x+dead@1clk'], m['(b)16x+dead@0'], k6, m['(e)decoded-inst cache'], m['(d)1clk/mem,no dead']))
    f = dict(re.findall(r'^  ([CVZNH]) written +\d+: dead +([\d.]+)%', s, re.M))
    ad = g(r'all overwritten unread: \d+ = ([\d.]+)%').group(1)
    fw = g(r'flag-writing instructions \d+ \(([\d.]+)%').group(1)
    fl.append('| %s | %s | %s | %s | %s | %s | %s | %s |' % (n, fw, ad, f['C'], f['V'], f['Z'], f['N'], f['H']))
print('| workload | 1x s | CPI | fetch % | read % | write % | dead % | dummy % | dead+dummy % | I/O acc. | wait % |')
print('|---|---|---|---|---|---|---|---|---|---|---|')
print('\n'.join(rows))
print()
print('| workload | (a) 2x | 4x | 8x | 16x | 16x + posted I/O writes | (b) 16x + dead @1 clk | (b) 16x + dead @0 | (c) 6309 native at 1x | (e) decoded-inst cache | (d) 1 clk/mem, no dead |')
print('|---|---|---|---|---|---|---|---|---|---|---|')
print('\n'.join(sp))
print()
print('| workload | flag writers % of inst. | all results dead % | C dead % | V dead % | Z dead % | N dead % | H dead % |')
print('|---|---|---|---|---|---|---|---|')
print('\n'.join(fl))
