#!/bin/sh
# KS1/KS2 fit estimates: yosys synth_xilinx of ks3_top in several configurations.
# Restart-safe: a config already in results.txt is skipped.  Logs go to build/ (gitignored).
# Usage: sh docs/investigations/ks12/synth.sh [config ...]
#   config = <family>_<machine>_<variant>[_h]   family xc7|xc6s, machine d|c,
#   variant full | nodbg | nommu | noturbo | min (= nodbg+nommu+noturbo)
#   suffixes: _f = -flatten (constants cross module ports; needed for noturbo/min to drop the
#   turbo logic), _n = plain abc instead of abc9 (xc6s always uses plain abc).
#   Without _f the run is hierarchical and build/<cfg>/stat.txt has the per-module breakdown.
set -u
D=$(cd "$(dirname "$0")" && pwd); R=$(cd "$D/../../.." && pwd); B=$D/build
mkdir -p $B; touch $D/results.txt
CFGS=${*:-"xc7_d_full xc7_d_min xc6s_d_min xc7_d_min_n xc7_d_min_f xc6s_d_min_f xc7_c_min xc7_c_min_f xc6s_c_min_f xc7_d_noturbo_f xc7_d_full_f"}
DEFS="-DD32_CORE_MEDIA -DD32_CORE_TAPE -DD32_CORE_DOS"
for c in $CFGS; do
  grep -q "^$c " $D/results.txt && { echo "skip $c"; continue; }
  fam=${c%%_*}; rest=${c#*_}; m=${rest%%_*}; v=${rest#*_}; f=0; n=0
  case $v in *_n) n=1; v=${v%_n};; esac
  case $v in *_f) f=1; v=${v%_f};; esac
  o=$B/$c; mkdir -p $o
  # scratch copy of the board file: turbo tied off for noturbo/min
  sed 's/\.turbo(h_turbo\[2:0\]), \.fast_media(h_turbo\[3\])/.turbo(3'"'"'d0), .fast_media(1'"'"'b0)/' $R/rtl/board/ks3_board.v > $o/ks3_board_nt.v
  bf=$R/rtl/board/ks3_board.v; [ $v = noturbo -o $v = min ] && bf=$o/ks3_board_nt.v
  cp=""; [ $v = nodbg -o $v = min ] && cp="$cp chparam -set DEBUG 0 dragon_core;"
  [ $v = nommu -o $v = min ] && cp="$cp chparam -set MMU 0 dragon_core;"
  md=""; [ $m = c ] && md="-DD32_COCO=1"
  fl=""; [ $f = 1 ] && fl="-flatten"
  a9="-abc9"; [ $fam = xc6s -o $n = 1 ] && a9=""
  cat > $o/s.ys <<EOT
ghdl --std=08 -frelaxed -fsynopsys $R/rtl/board/next/membrane.vhd -e membrane
ghdl --std=08 -fsynopsys $R/rtl/board/next/md6_joystick_connector_x2.vhd -e md6_joystick_connector_x2
read_verilog $R/sim/board/synth_stubs.v
read_verilog $R/rtl/mc6809i.v $R/rtl/sam6883.v $R/rtl/vdg6847.v $R/rtl/pia6821.v $R/rtl/dragon_core.v $R/rtl/wd2797.v $R/rtl/cas_player.v
read_verilog $R/rtl/board/helper/picorv32.v $R/rtl/board/helper/helper.v $R/rtl/board/helper/osd_font.v
read_verilog -DGHDL_GENERICS $DEFS $md $R/rtl/board/sram_ctl.v $R/rtl/board/diag_rom.v $bf $R/rtl/board/hdmi_tx.v $R/rtl/board/sd_dac.v $R/rtl/board/ks3_top.v
$cp
scratchpad -set abc9.D 200000
synth_xilinx -family $fam -top ks3_top $a9 $fl
tee -o $o/stat.txt stat
EOT
  t0=$(date +%s)
  if (cd $o && yosys -m ghdl -q -l $o/log.txt $o/s.ys >/dev/null 2>&1); then
    sed -n '/=== design hierarchy ===/,$p' $o/stat.txt > $o/tot.txt; [ -s $o/tot.txt ] || cp $o/stat.txt $o/tot.txt
    lut=$(grep -E "^ +LUT[1-6] " $o/tot.txt | awk '{s+=$2} END{print s}')
    br=$(grep -E "^ +RAMB" $o/tot.txt | awk '{printf "%s=%s ", $1, $2}')
    ff=$(grep -E "^ +FD" $o/tot.txt | awk '{s+=$2} END{print s}')
    echo "$c LUT=$lut FF=$ff $br t=$(( $(date +%s) - t0 ))s" >> $D/results.txt
  else
    echo "$c FAIL t=$(( $(date +%s) - t0 ))s" >> $D/results.txt
  fi
  tail -n 1 $D/results.txt
done
echo DONE
