# tools/next - the Next packages and the 1.2 installer (docs/investigations/installer-1.2.md).
# Gates (tools/gates.sh):
#   make test_install   host test: release.sh on fake bitstreams, the zips,
#                       MANIFEST/VERSION, INSTALL.TXT checks, the ROM table (~1 min)
#   make emu            + the ZEsarUX runs (tools/next/emu.py; ZEsarUX and the
#                       NextZXOS card from /home/claude/chernandezba; ~30 min)
# TXT2BAS: txt2bas 1.22.3 (MIT), as package.sh.
J ?= 1
TXT2BAS ?= /home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas
export TXT2BAS
.PHONY: test_install emu
test_install:
	sh test_install.sh
emu:
	sh test_install.sh emu
