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
KERNEL_URL="${KERNEL_URL:-https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$KVER.tar.xz}"
KERNEL_SHA256="${KERNEL_SHA256:-392e4f76ff9c70efabf4dc6d35ed340934b8b8c58e1c02fe8e19c53d842d37d5}"
KDIR="$BUILD/kernel/linux-$KVER"
TARBALL="$BUILD/cache/linux-$KVER.tar.xz"
OUT="$BUILD/out/kernel"
JOBS="$(nproc)"

mkdir -p "$BUILD/kernel" "$OUT" "$BUILD/cache"

if [ ! -d "$KDIR" ]; then
	if [ ! -f "$TARBALL" ]; then
		echo ">> [kernel] downloading $KERNEL_URL"
		curl -fL -o "$TARBALL" "$KERNEL_URL"
	fi
	echo "$KERNEL_SHA256  $TARBALL" | sha256sum -c - || {
		echo "build-kernel: kernel tarball checksum mismatch!" >&2
		exit 1
	}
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
