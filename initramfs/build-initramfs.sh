#!/usr/bin/env bash
# build-initramfs.sh — build the Telaris initramfs (cpio + gzip).
#
# Runs inside the Alpine build chroot as root.
set -euo pipefail

REPO="${TELARIS_REPO:-/repo}"
BUILD="$REPO/build"
STAGE="$BUILD/initramfs/root"
OUT="$BUILD/out/initramfs-linux.img"

# The initramfs needs a *static* busybox: it must run before the root
# filesystem (and its libraries) are mounted.  Alpine's busybox-static
# package installs /bin/busybox.static.
BUSYBOX=""
for b in /bin/busybox.static /usr/bin/busybox.static; do
	if [ -x "$b" ]; then BUSYBOX="$b"; break; fi
done
if [ -z "$BUSYBOX" ]; then
	echo "build-initramfs: no static busybox found (install busybox-static)" >&2
	exit 1
fi

echo ">> [initramfs] staging (busybox: $BUSYBOX)"
rm -rf "$STAGE"
mkdir -p "$STAGE"/{bin,sbin,proc,sys,dev,etc,tmp,run,newroot,live,mnt/cd,lib}

cp "$BUSYBOX" "$STAGE/bin/busybox"
chmod 0755 "$STAGE/bin/busybox"

# symlink every applet so the init script can call commands by name
"$STAGE/bin/busybox" --list | while read -r applet; do
	[ -n "$applet" ] || continue
	ln -sf /bin/busybox "$STAGE/bin/$applet"
done

# Firmware for drivers built into the kernel (r8169 needs rtl_nic/*.fw at
# probe time; i915 needs its DMC/GuC firmware).  Without it the NIC is dead.
for fw in rtl_nic i915; do
	if [ -d "$BUILD/rootfs/lib/firmware/$fw" ]; then
		mkdir -p "$STAGE/lib/firmware/$fw"
		cp -a "$BUILD/rootfs/lib/firmware/$fw/." "$STAGE/lib/firmware/$fw/"
	fi
done

# Intel Wi-Fi 3160 firmware: iwlwifi is built-in, so it probes before the
# root filesystem (with its firmware) is mounted.  Must be in the initramfs.
if [ -f "$BUILD/rootfs/lib/firmware/intel/iwlwifi/iwlwifi-3160-17.ucode.zst" ]; then
	mkdir -p "$STAGE/lib/firmware/intel/iwlwifi"
	cp -a "$BUILD/rootfs/lib/firmware/intel/iwlwifi/iwlwifi-3160-17.ucode.zst" \
		"$STAGE/lib/firmware/intel/iwlwifi/"
	cp -a "$BUILD/rootfs/lib/firmware/iwlwifi-3160-17.ucode.zst" "$STAGE/lib/firmware/"
fi

install -m 0755 "$REPO/initramfs/init" "$STAGE/init"
echo "Telaris Node OS $(cat "$REPO/VERSION")" > "$STAGE/etc/telaris-release"

echo ">> [initramfs] packing"
mkdir -p "$(dirname "$OUT")"
(cd "$STAGE" && find . -print0 | cpio --null -o -H newc --quiet | gzip -9) > "$OUT"
echo ">> [initramfs] done: $(ls -lh "$OUT" | awk '{print $5}')"
