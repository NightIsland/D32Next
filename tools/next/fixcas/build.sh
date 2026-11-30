#!/bin/sh
# build.sh OUT: FIXCAS.DOT from fixcas.c with z88dk (sccz80, new C library, dot
# command); Z88DK = the z88dk tree (default ../../../../z88dk beside the repo).
set -e
here=$(cd "$(dirname "$0")" && pwd)
Z=${Z88DK:-$here/../../../../z88dk}
export PATH="$Z/bin:$PATH" ZCCCFG="$Z/lib/config"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
(cd "$t" && zcc +zxn -startup=30 -clib=new -SO3 -subtype=dot -create-app -o fixcas "$here/fixcas.c")
cp "$t/FIXCAS" "$1"
