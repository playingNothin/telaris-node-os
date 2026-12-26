#!/usr/bin/env bash
# build-kernel.sh — build the Telaris Linux kernel (bzImage).
#
# Runs inside the Alpine build chroot as root.  Uses the committed resolved
# config (kernel/config.telaris) to stay reproducible; if it is missing the
# config is regenerated from x86_64_defconfig + kernel/config.fragment.
set -euo pipefail

REPO="${TELARIS_REPO:-/repo}"
BUILD="$REPO/build"
KVER="${KVER:-6.12.123}"
KDIR="$BUILD/kernel/linux-$KVER"
TARBALL="$BUILD/cache/linux-$KVER.tar.xz"
OUT="$BUILD/out/kernel"
JOBS="$(nproc)"

mkdir -p "$BUILD/kernel" "$OUT"

if [ ! -d "$KDIR" ]; then
	echo ">> [kernel] extracting $TARBALL"
	tar -xJf "$TARBALL" -C "$BUILD/kernel"
fi

echo ">> [kernel] preparing configuration"
cd "$KDIR"
if [ -f "$REPO/kernel/config.telaris" ]; then
	cp "$REPO/kernel/config.telaris" .config
	make -s olddefconfig
else
	make -s x86_64_defconfig
	bash scripts/kconfig/merge_config.sh -m .config "$REPO/kernel/config.fragment" >/dev/null
	make -s olddefconfig
	cp .config "$REPO/kernel/config.telaris"
fi

echo ">> [kernel] compiling with $JOBS jobs"
make -j"$JOBS" bzImage

cp arch/x86/boot/bzImage "$OUT/bzImage"
cp .config "$OUT/config.telaris"
echo ">> [kernel] done: $(ls -lh "$OUT/bzImage" | awk '{print $5}')"
