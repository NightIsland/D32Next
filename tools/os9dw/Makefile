# tools/os9dw - plan P3/P4: OS-9 and NitrOS-9 with DriveWire over the Becker
# port, in XRoar 1.12.1 (README: test.sh header).  Gates (tools/gates.sh):
#   make short     n9coco1 n9l2 v12 t200 v12-ns  (~10 min)
#   make all       every scenario: n9coco1 n9l2 n9d64, Dragon OS-9 V1.2/V2.0,
#                  Tandy OS-9 L1 V1.00/V1.01/V2.00/V2.01, each original also
#                  without a server (-ns)  (~35 min)
#   make nitros9 | os9 | tandy   the P3 / Dragon / Tandy subsets
# Scenarios whose inputs (ROMs, the user's OS-9 disks in OS9D / OS9T, the
# NitrOS-9 checkout) are missing are skipped, with the reason.  Each target
# starts afresh; KEEP=1 sh test.sh ... resumes an interrupted run.
# Real time: XRoar runs rate-limited (run.sh), so J is ignored.
J ?= 1
.PHONY: all short nitros9 os9 tandy clean
all:
	sh test.sh
short:
	sh test.sh n9coco1 n9l2 v12 t200 v12-ns
nitros9:
	sh test.sh n9coco1 n9l2 n9d64
os9:
	sh test.sh v12 v20 v12-ns v20-ns
tandy:
	sh test.sh t100 t101 t200 t201 t100-ns t101-ns t200-ns t201-ns
clean:
	rm -rf out
