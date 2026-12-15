# The installer (docs/investigations/installer-c.md).
#   make test   host tests of flow.c (cc)
#   make nex    INSTALL.NEX (z88dk, +zxn); TEST=1 also reads INSTALL.TST
#               (env: ZCCCFG=/home/claude/ref/z88dk/lib/config, PATH has its bin)
ZCC = zcc
export ZCCCFG ?= /home/claude/ref/z88dk/lib/config
export PATH := /home/claude/ref/z88dk/bin:$(PATH)
build/test_flow: test_flow.c flow.c flow.h ui_zxn.c ui.h test_ui.h
	@mkdir -p build
	cc -std=c99 -Wall -Wextra -O1 -o $@ test_flow.c flow.c
build/test_crc: test_crc.c crc.c crc.h
	@mkdir -p build
	cc -std=c99 -Wall -Wextra -O1 -o $@ test_crc.c crc.c
build/test_journal: test_journal.c journal.c journal.h flow.h winmap.h
	@mkdir -p build
	cc -std=c99 -Wall -Wextra -O1 -o $@ test_journal.c journal.c
build/test_chooser: test_chooser.c chooser.c rom.c crc.c chooser.h rom.h flow.h winmap.h journal.h ui_zxn.c ui.h test_ui.h
	@mkdir -p build
	cc -std=c99 -Wall -Wextra -O1 -o $@ test_chooser.c chooser.c rom.c crc.c
build/tz/stamp: mktestzips.py
	@mkdir -p build/tz
	python3 -I mktestzips.py build/tz
	@touch $@
build/test_work: test_work.c unzip.c steps.c work.h journal.c journal.h crc.c crc.h flow.h ui.h winmap.h
	@mkdir -p build
	cc -std=c99 -Wall -Wextra -O1 -o $@ test_work.c unzip.c steps.c journal.c crc.c
test: build/test_flow build/test_crc build/test_journal build/test_chooser build/test_work build/tz/stamp
	build/test_work build/tz
	build/test_flow
	build/test_journal
	build/test_chooser
	build/test_crc > build/crc.out
	python3 -I -c "import zlib;b=bytes((i*7+(i>>8)+3)&255 for i in range(70000));[print(n,'%08x'%zlib.crc32(b[:n])) for n in (0,1,9,1000,70000)]" | cmp - build/crc.out && echo crc ok
nex:
	@mkdir -p build
	$(ZCC) +zxn -vn -SO3 --opt-code-size -compiler=sccz80 -clib=new -startup=31 -pragma-define:CLIB_STDIO_HEAP_SIZE=0 -pragma-define:CRT_ORG_PAGE_80=0x6000 -pragma-define:CRT_ORG_PAGE_81=0x6000 -pragma-define:CRT_ORG_PAGE_82=0x6000 -pragma-define:CRT_ORG_PAGE_84=0x6000 -pragma-define:CRT_ORG_PAGE_86=0x6000 $(if $(TEST),-DTEST) -m win.asm main.c ui_zxn.c flow.c chooser.c rom.c journal.c jfile_zxn.c unzip.c steps.c crc_zxn.asm crc_nib.asm winmove.asm -o build/INSTALL -subtype=nex -create-app
	cp build/INSTALL.nex build/INSTALL.NEX
clean:
	rm -rf build
.PHONY: test nex clean
