# tools/fastfp - M10.4 fast FP multiply (docs/investigations/patched-rom.md).
# Gates (tools/gates.sh):
#   make harness-short   equivalence harness: 100000 pairs per ROM (~3 min)
#   make harness         2000000 D32, 1000000 D64 and CoCo pairs (~35 min;
#                        restart-safe: KEEP=1 resumes)
#   make pat             fastfp.pat (mkpat.py) into out/
# Needs lwasm ($D32_REF/tools/bin) and the reference XRoar (run.sh).
D32_REF ?= /home/claude/ref
export D32_REF
.PHONY: harness-short harness pat clean
harness-short:
	rm -rf out/100000
	sh harness.sh 100000
harness:
	[ -n "$(KEEP)" ] || rm -rf out/2000000 out/1000000
	sh harness.sh 2000000 d32
	sh harness.sh 1000000 d64 coco
pat:
	mkdir -p out
	python3 mkpat.py out/fastfp.pat
clean:
	rm -rf out
