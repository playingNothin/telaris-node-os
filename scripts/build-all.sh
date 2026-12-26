#!/usr/bin/env bash
# build-all.sh — build every Telaris Node OS artifact.
#
#   ./scripts/build-all.sh
#
# The whole build runs inside an Alpine chroot (created on demand by
# prepare-chroot.sh) so it works the same on an unprivileged developer
# machine (via `unshare -r`) and on a CI runner (as root).
#
# Artifacts land in build/out/:
#   kernel/bzImage
#   initramfs-linux.img
#   rootfs.squashfs
#   telaris-node-os-<version>-x86_64.iso (+ .sha256)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$REPO/build"

if [ "${TELARIS_IN_CHROOT:-0}" != "1" ]; then
	"$REPO/scripts/prepare-chroot.sh"
	export TELARIS_CHROOT_BINDS="$REPO=/repo"
	exec "$REPO/scripts/chroot-run.sh" "$BUILD/alpine" \
		env TELARIS_IN_CHROOT=1 TELARIS_REPO=/repo /repo/scripts/build-all.sh "$@"
fi

# --- inside the Alpine build chroot (root) ---------------------------------
REPO="${TELARIS_REPO:-/repo}"
cd "$REPO"

echo "=== Telaris Node OS build $(cat "$REPO/VERSION") ==="
"$REPO/scripts/build-rootfs.sh"
"$REPO/scripts/build-kernel.sh"
"$REPO/initramfs/build-initramfs.sh"
"$REPO/scripts/build-iso.sh"

echo
echo "=== artifacts ==="
find "$REPO/build/out" -maxdepth 2 -type f \( -name 'bzImage' -o -name '*.img' -o -name '*.squashfs' -o -name '*.iso' -o -name '*.sha256' \) \
	-exec ls -lh {} \; | awk '{print $5"\t"$9}'
