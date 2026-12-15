#!/usr/bin/env python3 -I
"""c3fix.py CASE DIR : write the card state for a C3 walk into DIR (the folder run.sh serves as C:).
CASE: finished | unfinished | unfinished-tmp (the run had made C:/tmp: a tmp record first) | undofails.  Journal records are the 20-byte records of journal.c."""
import os, sys

def rec(verb, core="D", name=""):
    return ("%-3s %s %-13s\n" % (verb, core, name)).encode()

def put(root, path, data):
    p = os.path.join(root, path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "wb").write(data if isinstance(data, bytes) else data.encode())

case, root = sys.argv[1], sys.argv[2]
j = "tmp/d32next/journal.txt"
if case == "finished":
    put(root, "machines/dragon/core3.bit", "NEW-BIT")
    put(root, "tmp/d32next/old/dragon/core3.bit", "OLD-BIT")
    put(root, j, rec("ver", "-", "1.2") + rec("old", "D", "1.1") + rec("mv", "D", "core3.bit") + rec("add", "D", "core3.bit") + rec("end", "-"))
elif case in ("unfinished", "unfinished-tmp"):
    for n, d in (("core3.bit", "NEW-BIT"), ("d32mon.bin", "NEW-MON"), ("d32next.cfg", "new=1\n"), ("keep.txt", "user")):
        put(root, "machines/dragon/" + n, d)
    os.makedirs(os.path.join(root, "machines/dragon/newdir"), exist_ok=True)
    for n, d in (("core3.bit", "OLD-BIT"), ("d32mon.bin", "OLD-MON"), ("d32next.cfg", "old=1\n")):
        put(root, "tmp/d32next/old/dragon/" + n, d)
    os.makedirs(os.path.join(root, "tmp/d32next/new/dragon"), exist_ok=True)
    put(root, j, (rec("tmp", "D") if case == "unfinished-tmp" else b"") + rec("ver", "-", "1.2") + rec("old", "D", "1.1") + rec("mv", "D", "core3.bit") + rec("mv", "D", "d32mon.bin") +
        rec("add", "D", "core3.bit") + rec("add", "D", "d32mon.bin") + rec("mv", "D", "d32next.cfg") + rec("cfg", "D", "d32next.cfg") +
        rec("dir", "D", "newdir"))
elif case == "undofails":   # the core folder is gone: the old file cannot be renamed back
    put(root, "tmp/d32next/old/dragon/core3.bit", "OLD-BIT")
    put(root, j, rec("ver", "-", "1.2") + rec("old", "D", "1.1") + rec("mv", "D", "core3.bit") + rec("add", "D", "d32mon.bin"))
else:
    sys.exit("case?")
