# The installer (docs/investigations/installer-c.md).
#   make test   host tests of flow.c (cc)
#   make nex    INSTALL.NEX (z88dk, +zxn); TEST=1 also reads INSTALL.TST
#               (env: ZCCCFG=/home/claude/ref/z88dk/lib/config, PATH has its bin)
ZCC = zcc
export ZCCCFG ?= /home/claude/ref/z88dk/lib/config
export PATH := /home/claude/ref/z88dk/bin:$(PATH)
build/test_flow: test_flow.c flow.c flow.h
	@mkdir -p build
	cc -std=c99 -Wall -Wextra -O1 -o $@ test_flow.c flow.c
test: build/test_flow
	build/test_flow
nex:
	@mkdir -p build
	$(ZCC) +zxn -vn -SO3 --opt-code-size -compiler=sccz80 -clib=new -startup=1 $(if $(TEST),-DTEST) main.c ui_zxn.c flow.c -o build/INSTALL -subtype=nex -create-app
	cp build/INSTALL.nex build/INSTALL.NEX
clean:
	rm -rf build
.PHONY: test nex clean
