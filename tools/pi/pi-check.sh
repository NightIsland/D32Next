#!/bin/sh
# tools/pi/pi-check.sh - D32Next stage P0: facts about the Raspberry Pi in a
# ZX Spectrum Next (NextPi / DietPi or AlpineNext), for the DriveWire server
# plan (docs/investigations/pi-storage-network.md).  Read-only: it changes
# nothing, needs no network and no root (as root it sees a little more).
# POSIX sh (busybox ash).  Usage (docs/GUIDE.md "DriveWire"):
#   sh pi-check.sh            report on the screen and in pi-report.txt,
#                             written beside this script (on the FAT boot
#                             partition, a PC can read it), else in the
#                             current directory, else in /tmp
# Copyright (C) 2026 D32Next. GPLv3.
D=$(cd "$(dirname "$0")" 2> /dev/null && pwd)
R=$D/pi-report.txt
( : > "$R" ) 2> /dev/null || R=$PWD/pi-report.txt
( : > "$R" ) 2> /dev/null || R=/tmp/pi-report.txt
have() { command -v "$1" > /dev/null 2>&1; }
h() { echo; echo "== $*"; }
{
echo "D32Next pi-check, $(date 2> /dev/null)"

h "Pi model"
tr -d '\0' < /proc/device-tree/model 2> /dev/null; echo
grep -E '^(Hardware|Revision|Model)' /proc/cpuinfo 2> /dev/null
echo "memory: $(grep MemTotal /proc/meminfo 2> /dev/null)"
uname -a

h "Operating system"
OS=unknown
if [ -f /etc/alpine-release ]; then OS=alpine; echo "Alpine $(cat /etc/alpine-release) (AlpineNext?)"; fi
if [ -d /boot/dietpi ] || [ -f /boot/dietpi.txt ] || [ -d /DietPi ]; then OS=dietpi; echo "DietPi (NextPi?)"; fi
grep -E '^(PRETTY_NAME|VERSION)=' /etc/os-release 2> /dev/null
for f in /etc/nextpi* /etc/*NextPi* /boot/nextpi* /boot/NextPi* /NextPi* /opt/nextpi* /etc/alpinenext* /boot/*alpinenext* \
         /media/mmcblk0p1/*alpinenext* /media/mmcblk0p1/*version* /boot/dietpi/.version; do
	[ -e "$f" ] || continue
	echo "-- $f"; [ -f "$f" ] && head -5 "$f"
done
grep -rih 'nextpi\|alpinenext' /etc/motd /etc/issue 2> /dev/null | head -5
echo "uptime (s): $(cut -d' ' -f1 /proc/uptime)"
have systemd-analyze && systemd-analyze 2> /dev/null | head -2

h "Storage"
df -h / /boot /media/mmcblk0p1 /tmp 2> /dev/null
echo "mounts of / and the boot partition:"
grep -E ' / | /boot | /media/mmcblk0p1 ' /proc/mounts
[ -w / ] && echo "/ is writable by this user" || echo "/ is not writable by this user"

h "Init and packages"
P1=$(cat /proc/1/comm 2> /dev/null); echo "pid 1: $P1"
if have systemctl && [ "$P1" = systemd ]; then INIT=systemd; elif have rc-status || [ -x /sbin/openrc ]; then INIT=openrc; else INIT=$P1; fi
echo "init: $INIT"
if have apk; then echo "apk: $(apk --version 2> /dev/null)"; apk info 2> /dev/null | wc -l | sed 's/^/installed packages: /'
	echo "repositories:"; cat /etc/apk/repositories 2> /dev/null
	ls /etc/apk/cache /var/cache/apk 2> /dev/null | head -3; fi
if have apt-get; then echo "apt: $(apt-get --version 2> /dev/null | head -1)"
	echo "lists: $(ls /var/lib/apt/lists 2> /dev/null | wc -l) files; cached .debs: $(ls /var/cache/apt/archives/*.deb 2> /dev/null | wc -l)"
	apt-get -s install python3 2> /dev/null | tail -2; fi
echo "network: $(ip -o -4 addr 2> /dev/null | grep -v ' lo ' | awk '{print $2, $4}' | tr '\n' ' ')"
ip route 2> /dev/null | grep -q default && echo "default route: yes" || echo "default route: none (no network)"
ls /sys/class/net 2> /dev/null | tr '\n' ' '; echo

h "Serial port (Pi GPIO 14/15)"
for t in /dev/serial0 /dev/serial1 /dev/ttyAMA0 /dev/ttyS0; do
	[ -e "$t" ] || continue
	echo "$t -> $(readlink -f "$t")"
done
echo "processes holding a serial device:"
for p in /proc/[0-9]*; do
	for fd in "$p"/fd/*; do
		l=$(readlink "$fd" 2> /dev/null) || continue
		case $l in /dev/ttyAMA*|/dev/ttyS*|/dev/serial*)
			echo "  pid ${p#/proc/} $(cat "$p/comm" 2> /dev/null): $l  [$(tr '\0' ' ' < "$p/cmdline" 2> /dev/null)]"; break ;;
		esac
	done
done
echo "inittab lines on a serial tty:"
grep -nE 'ttyAMA|ttyS[0-9]|serial' /etc/inittab 2> /dev/null | grep -v '^[0-9]*:#'
if [ "$INIT" = systemd ]; then
	echo "systemd units (getty, serial, nextpi):"
	systemctl list-units --all --no-pager 2> /dev/null | grep -iE 'getty|serial|nextpi|tty' | head -10
fi
for c in /boot/cmdline.txt /boot/firmware/cmdline.txt /media/mmcblk0p1/cmdline.txt; do
	[ -f "$c" ] && echo "$c: $(cat "$c")"
done
for c in /boot/config.txt /boot/firmware/config.txt /media/mmcblk0p1/config.txt /media/mmcblk0p1/usercfg.txt; do
	[ -f "$c" ] && { echo "$c (uart, spi, overlays):"; grep -iE 'uart|spi|dtoverlay|dtparam|core_freq|init_uart' "$c" | grep -v '^#' | sed 's/^/  /'; }
done
echo "How to free the UART for DriveWire (for the user; this script does none of it):"
echo "  - a 'console=serial0,...' or 'console=ttyAMA0,...' in cmdline.txt sends kernel messages there: remove it"
if [ "$INIT" = systemd ]; then
	echo "  - stop the getty/service named above: systemctl stop <unit>  (systemctl disable <unit> to keep it off)"
else
	echo "  - comment out the inittab line above (put # in front), then: kill -HUP 1"
fi
echo "  - stop any process listed as holding the port (its service, or kill <pid>)"

h "SPI (stage P7)"
ls -l /dev/spidev* 2> /dev/null || echo "no /dev/spidev* (SPI0 off)"
lsmod 2> /dev/null | grep -i spi

h "Python, Java, compilers"
for x in python2 python2.7 pypy python3 python java gcc cc tcc; do
	have $x || { echo "$x: no"; continue; }
	v=$($x --version 2>&1 | head -1); [ $x = java ] && v=$(java -version 2>&1 | head -1)
	echo "$x: $v ($(command -v $x))"
done
for x in python2 python3; do
	have $x && echo "$x pyserial: $($x -c 'import serial; print(serial.VERSION)' 2>&1 | tail -1)"
done

h "pyDriveWire"
F=$(find / -xdev -maxdepth 5 -name pyDriveWire.py 2> /dev/null | head -1)
if [ -z "$F" ]; then echo "not found (searched / to depth 5)"
else
	echo "found: $F"
	for x in python2 pypy python; do
		have $x || continue
		echo "$x $F --help:"
		(cd "$(dirname "$F")" && timeout 20 $x pyDriveWire.py --help 2>&1 | head -15)
		break
	done
fi
echo
echo "End of report."
} 2>&1 | tee "$R"
echo "(saved to $R)"
