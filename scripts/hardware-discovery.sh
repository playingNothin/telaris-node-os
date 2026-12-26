#!/bin/sh
# hardware-discovery.sh — collect the real hardware profile of the LG 22V240.
#
# Read-only.  Run it on the LG's current Linux installation (or from the
# Telaris live ISO) and keep the report:
#
#   sh scripts/hardware-discovery.sh                 # report on stdout
#   sh scripts/hardware-discovery.sh -o report.txt   # also save to a file
#
# The report is used to confirm/complete the Telaris kernel configuration
# (drivers, firmware mode, GPU, Ethernet, storage, thermal/turbo limits).
# Nothing here changes the system.
set -u

OUT=""
[ "${1:-}" = "-o" ] && OUT="$2"

if [ -n "$OUT" ]; then
	echo "gerando relatório em $OUT ..." >&2
	sh "$0" > "$OUT" 2>&1
	echo "relatório salvo em $OUT"
	exit 0
fi

run() { # run <label> <command...> — run if the command exists
	label="$1"; shift
	if command -v "$1" >/dev/null 2>&1; then
		echo "### $label"
		"$@" 2>&1 | sed 's/^/    /'
	else
		echo "### $label"
		echo "    [ferramenta '$1' não disponível — instale-a para obter este dado]"
	fi
}

echo "======================================================================"
echo " Telaris Node OS — relatório de descoberta de hardware"
echo " data: $(date '+%Y-%m-%d %H:%M:%S')   host: $(hostname 2>/dev/null)"
echo "======================================================================"

echo
echo "## Identificação do sistema (DMI)"
for f in sys_vendor product_name product_version board_vendor board_name bios_vendor bios_version bios_date; do
	v="$(cat "/sys/class/dmi/id/$f" 2>/dev/null || true)"
	printf '    %-16s %s\n' "$f:" "${v:-<indisponível>}"
done

echo
echo "## Modo de firmware"
if [ -d /sys/firmware/efi ]; then
	echo "    UEFI (EFI ativo)"
	[ -d /sys/firmware/efi/efivars ] && echo "    efivars: presente (Secure Boot possível)"
	[ -r /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c ] && \
		od -An -tu1 -j4 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | \
		awk '{print "    SecureBoot:", ($1==1?"ligado":"desligado")}'
else
	echo "    BIOS legado (sem /sys/firmware/efi)"
fi

echo
echo "## CPU"
grep -m1 '^model name' /proc/cpuinfo | sed 's/^/    /'
grep -m1 '^Hardware' /proc/cpuinfo | sed 's/^/    /'
echo "    threads: $(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo)"
echo "    flags relevantes: $(grep -m1 '^flags' /proc/cpuinfo | tr ' ' '\n' | grep -E '^(lm|sse4_2|avx|avx2|vmx|svm)$' | tr '\n' ' ')"
run "lscpu" lscpu
run "frequências (policy)" sh -c 'for p in /sys/devices/system/cpu/cpufreq/policy*; do [ -d "$p" ] && { printf "%s: " "$p"; cat "$p/scaling_driver" "$p/scaling_governor" 2>/dev/null | tr "\n" " "; cat "$p/cpuinfo_max_freq" 2>/dev/null; }; done'

echo
echo "## Memória"
awk '/^MemTotal|^MemAvailable|^SwapTotal/{print "    "$0}' /proc/meminfo
run "dmidecode -t memory (configuração física)" sh -c 'command -v dmidecode >/dev/null && dmidecode -t memory | grep -E "Size|Speed|Locator|Type:|Manufacturer" | head -60'

echo
echo "## GPU / vídeo"
run "lspci (display)" sh -c 'lspci -nn | grep -iE "vga|display|3d"'
run "driver de vídeo em uso" sh -c 'lspci -k | grep -A3 -iE "vga|display|3d"'
run "cartões DRM" sh -c 'for c in /sys/class/drm/card[0-9]*; do echo "$c -> $(cat $c/device/driver/module/drivers 2>/dev/null || cat $c/device/uevent 2>/dev/null | head -1)"; done'
run "saídas de vídeo / backlight" sh -c 'ls /sys/class/backlight 2>/dev/null; for o in /sys/class/drm/card*-*/status; do echo "$o: $(cat $o)"; done'
run "aceleração de vídeo (VAAPI)" sh -c 'command -v vainfo >/dev/null && vainfo 2>&1 | head -20 || ls /dev/dri 2>/dev/null'
run "decodificação suportada pelo ffmpeg" sh -c 'command -v ffmpeg >/dev/null && ffmpeg -hide_banner -hwaccels 2>/dev/null || echo "ffmpeg não instalado"'

echo
echo "## Rede (Ethernet)"
run "interfaces" sh -c 'ip -o link show 2>/dev/null | grep -v " lo"'
run "endereços" sh -c 'ip -4 -o addr show scope global 2>/dev/null'
run "controlador Ethernet" sh -c 'lspci -nnk 2>/dev/null | grep -A3 -iE "ethernet"'
run "drivers de rede carregados" sh -c 'ls /sys/class/net/*/device/driver 2>/dev/null | sed "s|/sys/class/net/||;s|/device/driver||"'

echo
echo "## Armazenamento"
run "lsblk" sh -c 'lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,FSTYPE,MOUNTPOINTS 2>/dev/null || lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,FSTYPE 2>/dev/null'
run "controlador SATA/NVMe" sh -c 'lspci -nnk 2>/dev/null | grep -A3 -iE "sata|nvme|ide"'
run "tabela de partições" sh -c 'for d in /dev/sd? /dev/nvme?n1 /dev/vd?; do [ -b "$d" ] && { echo "-- $d"; fdisk -l "$d" 2>/dev/null | head -20 || parted -s "$d" print 2>/dev/null | head -20; }; done'

echo
echo "## Áudio / outros"
run "lspci (áudio)" sh -c 'lspci -nn 2>/dev/null | grep -iE "audio|multimedia"'

echo
echo "## Térmico e energia"
run "zonas térmicas" sh -c 'for z in /sys/class/thermal/thermal_zone*; do [ -d "$z" ] && echo "$z: $(cat $z/type 2>/dev/null) = $(cat $z/temp 2>/dev/null)"; done'
run "sensores (hwmon)" sh -c 'for h in /sys/class/hwmon/hwmon*; do [ -d "$h" ] && echo "$h: $(cat $h/name 2>/dev/null)"; done'
run "ACPI" sh -c 'ls /sys/firmware/acpi/tables 2>/dev/null | head -20'

echo
echo "## Kernel e sistema atual"
echo "    kernel: $(uname -r)"
[ -f /etc/os-release ] && sed 's/^/    /' /etc/os-release | head -5

echo
echo "## Boot atual"
run "entradas EFI" sh -c 'command -v efibootmgr >/dev/null && efibootmgr -v 2>/dev/null | head -20 || echo "efibootmgr não disponível"'
run "GRUB" sh -c 'ls /boot/grub/grub.cfg /boot/efi/EFI 2>/dev/null'

echo
echo "======================================================================"
echo " Fim do relatório. Guarde este arquivo e anexe-o à documentação"
echo " (documentation/06-descoberta-hardware.md) para confirmar os drivers."
echo "======================================================================"
