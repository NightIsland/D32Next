#!/bin/sh
# build.sh OUT: FIXCAS.DOT from fixcas.c with z88dk (sccz80, classic library, a
# "dotn" dot command: the program runs from RAM pages at 0x8000, where NextZXOS's
# file browser can read its buffers; a plain dot command's 0x2000 is DivMMC RAM,
# paged out during the browser call: "Not implemented"); stack below 0xC000 (the
# browser pages mmu 6, 7).  Z88DK = the z88dk tree (default ../../../../z88dk).
set -e
here=$(cd "$(dirname "$0")" && pwd)
Z=${Z88DK:-$here/../../../../z88dk}
export PATH="$Z/bin:$PATH" ZCCCFG="$Z/lib/config"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
(cd "$t" && zcc +zxn -compiler=sccz80 -clib=classic -subtype=dotn -pragma-define:REGISTER_SP=0xC000 -create-app -o fixcas "$here/fixcas.c" > build.log || { cat build.log; exit 1; })
cp "$t/FIXCAS" "$1"
