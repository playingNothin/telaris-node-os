#!/usr/bin/env bash
# build-iso.sh — assemble the bootable Telaris Node OS ISO (BIOS + UEFI).
#
# Runs inside the Alpine build chroot as root.  Inputs:
#   build/out/kernel/bzImage
#   build/out/initramfs-linux.img
#   build/out/rootfs.squashfs
#
# Output: build/out/telaris-node-os-<version>-x86_64.iso
set -euo pipefail

REPO="${TELARIS_REPO:-/repo}"
BUILD="$REPO/build"
OUT="$BUILD/out"
STAGE="$BUILD/iso-root"
VERSION="$(cat "$REPO/VERSION")"
ISO="$OUT/telaris-node-os-${VERSION}-x86_64.iso"

for f in "$OUT/kernel/bzImage" "$OUT/initramfs-linux.img" "$OUT/rootfs.squashfs"; do
	[ -f "$f" ] || { echo "build-iso: missing $f (run build-all.sh)" >&2; exit 1; }
done

echo ">> [iso] staging $STAGE"
rm -rf "$STAGE"
mkdir -p "$STAGE/boot/grub" "$STAGE/live"

cp "$OUT/kernel/bzImage" "$STAGE/boot/vmlinuz-linux"
cp "$OUT/initramfs-linux.img" "$STAGE/boot/initramfs-linux.img"
cp "$OUT/rootfs.squashfs" "$STAGE/live/rootfs.squashfs"
cp "$REPO/boot/iso-grub.cfg" "$STAGE/boot/grub/grub.cfg"
echo "Telaris Node OS $VERSION" > "$STAGE/telaris-release"

echo ">> [iso] building $ISO (grub-mkrescue, BIOS + UEFI)"
rm -f "$ISO"
grub-mkrescue -o "$ISO" "$STAGE" -- -volid TELARIS_LIVE

echo ">> [iso] done: $(ls -lh "$ISO" | awk '{print $5}')"
sha256sum "$ISO" | tee "$ISO.sha256"
