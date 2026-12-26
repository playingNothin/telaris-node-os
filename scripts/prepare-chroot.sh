#!/usr/bin/env bash
# prepare-chroot.sh — create/refresh the Alpine build chroot used by the
# Telaris build scripts.  Idempotent; safe to re-run.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
ALPINE_BRANCH="${ALPINE_BRANCH:-v3.25}"
ALPINE_VERSION="${ALPINE_VERSION:-3.25.1}"
CACHE="$REPO/build/cache"
ROOTFS="$REPO/build/alpine"
TARBALL="$CACHE/alpine-minirootfs-${ALPINE_VERSION}-x86_64.tar.gz"
URL="https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/releases/x86_64/alpine-minirootfs-${ALPINE_VERSION}-x86_64.tar.gz"

mkdir -p "$CACHE"

if [ ! -f "$TARBALL" ]; then
	echo ">> downloading $URL"
	curl -fL -o "$TARBALL" "$URL"
fi

if [ ! -f "$ROOTFS/.telaris-prepared" ]; then
	echo ">> extracting Alpine minirootfs into $ROOTFS"
	rm -rf "$ROOTFS"
	mkdir -p "$ROOTFS"
	tar -xzf "$TARBALL" -C "$ROOTFS"
	cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf" 2>/dev/null || true
	touch "$ROOTFS/.telaris-prepared"
fi

# Always reconcile the build toolchain (idempotent, fast).
"$REPO/scripts/chroot-run.sh" "$ROOTFS" apk add --no-cache \
	build-base bash flex bison perl bc openssl-dev elfutils-dev \
	ncurses-dev linux-headers xz cpio busybox-static pkgconf \
	squashfs-tools ffmpeg-dev sdl2-dev curl \
	grub grub-efi grub-bios xorriso mtools >/dev/null

echo ">> chroot ready: $ROOTFS"
