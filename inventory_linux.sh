#!/bin/bash
# Read-only local inventory; optional utilities are never installed.
export LC_ALL=C
umask 077
COMPUTER_ID="${1:-}"
DESTINATION="${2:-}"
if [ -z "$COMPUTER_ID" ]; then read -r -p 'Computer ID: ' COMPUTER_ID; fi
case "$COMPUTER_ID" in
  ''|*[\\/:*?\"\<\>\|]*|*.) echo 'Invalid computer ID: use a valid file name.' >&2; exit 1 ;;
esac
if [ -z "$DESTINATION" ]; then read -r -p 'Destination folder (Enter for current folder): ' DESTINATION; fi
DESTINATION="${DESTINATION:-$PWD}"
REPORT_NAME="${COMPUTER_ID}_$(date +%Y%m%d_%H%M%S).txt"
OUT=$(mktemp "${TMPDIR:-/tmp}/inventory.XXXXXXXX") || exit 1
exec 3>&1
exec > "$OUT" 2>&1 || exit 1
run(){ printf '\n--- %s ---\n' "$*"; if command -v "$1" >/dev/null 2>&1; then if command -v timeout >/dev/null; then timeout 30 "$@"; else "$@"; fi; r=$?; [ "$r" = 0 ] || echo "Unavailable or failed: $r"; else echo 'Command unavailable'; fi; }
SECTION_NUMBER=0
section(){ SECTION_NUMBER=$((SECTION_NUMBER+1)); printf '[%s/11] %s\n' "$SECTION_NUMBER" "$*" >&3; printf '\n========== %s ==========\n' "$*"; }
section '01 SYSTEM / BIOS / BOARD'; run date -Is; run hostname; run id; for f in /sys/class/dmi/id/{sys_vendor,product_name,product_version,product_serial,product_uuid,chassis_vendor,chassis_serial,chassis_type,bios_vendor,bios_version,bios_date,board_vendor,board_name,board_serial,board_version}; do printf '%s: ' "${f##*/}"; cat "$f"; done
[ -d /sys/firmware/efi ] && echo UEFI || echo 'Legacy or EFI unavailable'; run dmidecode -t 0,1,2,3,9
section '02 CPU'; run lscpu; run cat /proc/cpuinfo; run sensors
section '03 PCI'; run lspci -nnk; run ls -l /sys/bus/pci/slots
section '04 RAM'; run free -b; run cat /proc/meminfo; run dmidecode -t 16,17
section '05 STORAGE'; run lsblk -b -o NAME,TYPE,SIZE,MODEL,SERIAL,TRAN,ROTA,FSTYPE,UUID,MOUNTPOINT; run lsblk; run df -hT; run blkid; run findmnt -o TARGET,SOURCE,FSTYPE; run cat /proc/mdstat; for d in /sys/block/*; do case "${d##*/}" in loop*|ram*|zram*|dm-*) continue;; esac; for f in "$d"/device/{model,vendor,rev,serial} "$d"/queue/rotational; do [ ! -e "$f" ] || run cat "$f"; done; [ ! -b "/dev/${d##*/}" ] || run smartctl -a "/dev/${d##*/}"; done
section '06 DISPLAY'; run xrandr --verbose; for d in /sys/class/drm/card*-*; do [ -f "$d/status" ] || continue; run cat "$d/status"; run cat "$d/modes"; [ ! -s "$d/edid" ] || run od -An -tx1 -v "$d/edid"; done
section '07 NETWORK'; run ip -details address; run ip route show table all; run ip -6 route; run ip neigh; run cat /etc/resolv.conf; run nmcli -f GENERAL,IP4,IP6,DHCP4,DHCP6 device show; run iw dev; run ss -tunap; for d in /sys/class/net/*; do run ethtool "${d##*/}"; done; run realm list; run testparm -s --parameter-name=workgroup; run testparm -s --parameter-name=realm
section '08 OS'; run cat /etc/os-release; run uname -a; run uptime; run who -b; run locale; run timedatectl; printf 'Desktop: %s\n' "$XDG_CURRENT_DESKTOP"; run cat /etc/altlinux-release; run cat /etc/redos-release
section '09 USERS'; run cut -d: -f1,3,4,7 /etc/passwd; run cut -d: -f1,3,4 /etc/group; run who; run last -n 20; run passwd -Sa
section '10 PERIPHERALS'; run lpstat -t; run lpinfo -v; run lsusb; run lsusb -t; run cat /proc/bus/input/devices; run cat /proc/asound/cards; run arecord -l; run aplay -l; run ls -l /dev/v4l/by-id /dev/video*; run bluetoothctl list; run upower -d; for d in /sys/class/power_supply/*; do [ ! -f "$d/uevent" ] || run cat "$d/uevent"; done
section '11 SOFTWARE / SECURITY'; run rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n'; run dpkg-query -W; run ps -eo pid,user,comm; run systemctl list-units --type=service --all --no-pager; run systemctl list-unit-files --no-pager; run systemctl list-timers --all --no-pager; run lsmod; run mokutil --sb-state; run ls -l /dev/tpm*; run firewall-cmd --state; run ufw status; run nft list ruleset; run iptables -S; run ls /etc/cron.d /etc/xdg/autostart; run crontab -l; run ls /etc/ssl/certs; run journalctl --disk-usage; run journalctl --list-boots --no-pager; run testparm -s --section-name=global --parameter-name=security
printf '\nCollection complete.\n'
if cp -- "$OUT" "$DESTINATION/$REPORT_NAME"; then
  rm -f -- "$OUT"
  printf 'Report saved: %s\n' "$DESTINATION/$REPORT_NAME" >&3
else
  printf 'Could not save report to destination. Report retained locally: %s\n' "$OUT" >&3
  exit 1
fi
