#!/usr/bin/env bash
# check-scripts.sh — static sanity checks (no root, no network needed).
# Runs in CI and locally before a release.
set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"
fail=0

ok()   { echo "  [PASS] $*"; }
bad()  { echo "  [FAIL] $*"; fail=1; }

echo "== syntax checks =="
for f in $(git ls-files 2>/dev/null || find . -path ./build -prune -o -type f -print); do
	case "$f" in
		*.sh|*/scripts/*|*/initramfs/init|*/installer/telaris-install|\
		compute/telaris-job|compute/telaris-node|display/telaris-display|\
		display/telaris-display-master|\
		rootfs/overlay/usr/local/bin/*|rootfs/overlay/etc/init.d/*)
			[ -f "$f" ] || continue
			head1="$(head -1 "$f" 2>/dev/null || true)"
			case "$head1" in
				*"bash"*)  bash -n "$f" 2>/dev/null && ok "bash -n $f" || bad "syntax $f" ;;
				*"sh"*)    sh -n "$f" 2>/dev/null && ok "sh -n $f" || bad "syntax $f" ;;
			esac
			;;
	esac
done

echo "== required files =="
for f in \
	kernel/config.telaris kernel/config.fragment \
	initramfs/init initramfs/build-initramfs.sh \
	rootfs/overlay/etc/telaris/telaris.conf \
	rootfs/overlay/etc/init.d/telaris-tweaks \
	rootfs/overlay/etc/init.d/telaris-display \
	rootfs/overlay/etc/init.d/telaris-metrics \
	rootfs/overlay/usr/local/bin/telaris-metrics \
	rootfs/overlay/usr/local/bin/telaris-recovery \
	display/telaris-display-recv.c display/telaris-display-master \
	display/telaris-display \
	compute/telaris-job compute/telaris-node \
	installer/telaris-install \
	scripts/build-all.sh scripts/build-iso.sh scripts/build-kernel.sh \
	scripts/build-rootfs.sh scripts/hardware-discovery.sh \
	scripts/prepare-chroot.sh scripts/chroot-run.sh \
	boot/iso-grub.cfg \
	documentation/02-guia-instalacao-pt-BR.md; do
	[ -e "$f" ] && ok "exists: $f" || bad "missing: $f"
done

echo "== kernel config requirements =="
for opt in \
	CONFIG_DRM_I915=y CONFIG_DRM_SIMPLEDRM=y CONFIG_E1000=y CONFIG_E1000E=y \
	CONFIG_R8169=y CONFIG_SATA_AHCI=y CONFIG_BLK_DEV_SD=y CONFIG_EXT4_FS=y \
	CONFIG_SQUASHFS=y CONFIG_OVERLAY_FS=y CONFIG_ISO9660_FS=y CONFIG_VFAT_FS=y \
	CONFIG_CGROUPS=y CONFIG_MEMCG=y CONFIG_CPUSETS=y CONFIG_SECCOMP=y \
	CONFIG_SERIAL_8250_CONSOLE=y CONFIG_EFI_STUB=y CONFIG_EFI_PARTITION=y \
	CONFIG_USB_STORAGE=y CONFIG_USB_XHCI_HCD=y CONFIG_VT_CONSOLE=y; do
	grep -qx "$opt" kernel/config.telaris && ok "$opt" || bad "kernel config missing: $opt"
done
grep -q '^CONFIG_SOUND=y' kernel/config.telaris && bad "sound should be disabled" || ok "sound disabled"
grep -q '^CONFIG_WLAN=y' kernel/config.telaris && bad "wifi should be disabled" || ok "wifi disabled"

echo "== executable bits =="
for f in scripts/build-all.sh scripts/build-iso.sh scripts/build-kernel.sh \
	 scripts/build-rootfs.sh scripts/prepare-chroot.sh scripts/chroot-run.sh \
	 initramfs/build-initramfs.sh installer/telaris-install \
	 compute/telaris-job compute/telaris-node display/telaris-display-master \
	 display/telaris-display tests/check-scripts.sh tests/qemu-smoke.py; do
	[ -x "$f" ] && ok "executable: $f" || bad "not executable: $f"
done

echo "== secrets scan =="
if grep -rnE "BEGIN (RSA|OPENSSH|EC) PRIVATE KEY|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}" \
	--exclude-dir=.git --exclude-dir=build --exclude-dir=build . 2>/dev/null | head -3 | grep -q .; then
	bad "possible secret committed"
else
	ok "no obvious secrets"
fi

if [ "$fail" = 0 ]; then
	echo "== all static checks passed =="
else
	echo "== static checks FAILED =="
fi
exit "$fail"
