#!/usr/bin/env bash
# build-rootfs.sh — assemble the Telaris Node OS root filesystem.
#
# Runs inside the Alpine build chroot as root (build-all.sh re-execs there).
# Produces build/out/rootfs.squashfs (also used by the ISO).
set -euo pipefail

REPO="${TELARIS_REPO:-/repo}"
BUILD="$REPO/build"
TARGET="$BUILD/rootfs"
OUT="$BUILD/out"
ALPINE_VERSION="${ALPINE_VERSION:-3.25.1}"
TARBALL="$BUILD/cache/alpine-minirootfs-${ALPINE_VERSION}-x86_64.tar.gz"
VERSION="$(cat "$REPO/VERSION")"

echo ">> [rootfs] assembling $TARGET"
rm -rf "$TARGET"
mkdir -p "$TARGET" "$OUT"
tar -xzf "$TARBALL" -C "$TARGET"
cp /etc/resolv.conf "$TARGET/etc/resolv.conf" 2>/dev/null || true

echo ">> [rootfs] installing packages"
# --scripts=no: apk's package triggers call `unshare` which is not available
# inside an unprivileged user namespace (local builds).  The few triggers
# that matter are run explicitly below.
apk --root "$TARGET" --initdb --no-cache --scripts=no add \
	alpine-base openssh distcc \
	ffmpeg ffmpeg-libs sdl2 \
	libva-intel-driver intel-media-driver mesa-gbm \
	e2fsprogs util-linux parted dosfstools \
	grub grub-efi grub-bios \
	rsync curl ca-certificates ifupdown-ng iproute2 pciutils tzdata shadow ethtool \
	wpa_supplicant wpa_supplicant-openrc iw alsa-utils \
	linux-firmware-intel linux-firmware-rtlwifi linux-firmware-rtw88 \
	linux-firmware-ath10k linux-firmware-brcm \
	linux-firmware-rtl_nic linux-firmware-i915 \
	avahi avahi-openrc dbus dbus-openrc \
	|| echo "note: apk reported non-fatal warnings (owner preservation in userns)"

# verify the packages really landed
for bin in /usr/sbin/sshd /usr/bin/distccd /usr/sbin/grub-install /sbin/openrc-run /bin/busybox; do
	[ -e "$TARGET$bin" ] || { echo "build-rootfs: missing $bin after apk add" >&2; exit 1; }
done

# manual equivalents of the skipped triggers
if [ -x "$TARGET/usr/sbin/update-ca-certificates" ]; then
	chroot "$TARGET" /usr/sbin/update-ca-certificates >/dev/null 2>&1 || true
fi
if [ -x "$TARGET/usr/bin/gio-querymodules" ]; then
	chroot "$TARGET" /usr/bin/gio-querymodules /usr/lib/gio/modules >/dev/null 2>&1 || true
fi

echo ">> [rootfs] copying overlay"
cp -a "$REPO/rootfs/overlay/." "$TARGET/"

# cp -a from the repo carries our umask-created 775 directory modes over
# Alpine's (e.g. /etc, /root).  sshd StrictModes refuses group-writable
# directories, so strip group/other write from every directory.
find "$TARGET" -type d -exec chmod go-w {} +
# /tmp and /var/tmp must stay world-writable (distccd runs as user distcc)
chmod 1777 "$TARGET/tmp" "$TARGET/var/tmp" 2>/dev/null || true

install -m 0755 "$REPO/compute/telaris-job" "$TARGET/usr/local/bin/telaris-job"
install -m 0755 "$REPO/display/telaris-display" "$TARGET/usr/local/bin/telaris-display"
install -m 0755 "$REPO/installer/telaris-install" "$TARGET/usr/local/bin/telaris-install"
install -m 0755 "$REPO/scripts/hardware-discovery.sh" "$TARGET/usr/local/bin/hardware-discovery.sh"

echo ">> [rootfs] building the display receiver"
CFLAGS="-O2 -Wall -Wextra"
gcc $CFLAGS -o "$TARGET/usr/local/bin/telaris-display-recv" \
	"$REPO/display/telaris-display-recv.c" \
	$(pkg-config --cflags --libs libavformat libavcodec libavutil libswscale sdl2)
strip "$TARGET/usr/local/bin/telaris-display-recv" 2>/dev/null || true

# Optional: Wi-Fi PSK baked at build time via env var (never committed to git).
if [ -n "${TELARIS_WIFI_PSK:-}" ]; then
	sed -i "s|^TELARIS_WIFI_PSK=.*|TELARIS_WIFI_PSK=\"${TELARIS_WIFI_PSK}\"|" "$TARGET/etc/telaris/telaris.conf"
fi

echo "$VERSION" > "$TARGET/etc/telaris/version"
mkdir -p "$TARGET/root/.ssh" "$TARGET/etc/telaris" "$TARGET/var/log/telaris" \
	"$TARGET/var/lib/telaris/jobs" "$TARGET/run/telaris" "$TARGET/media/cdrom"
chmod 700 "$TARGET/root/.ssh"
touch "$TARGET/etc/telaris/authorized_keys"
chmod 755 "$TARGET/etc/telaris"
chmod 600 "$TARGET/etc/telaris/authorized_keys"

# The distcc package creates its unprivileged user in a .pre-install script,
# which we skipped (apk --scripts=no).  Recreate it here.
chroot "$TARGET" sh -c 'getent group distcc >/dev/null 2>&1 || addgroup -S distcc 2>/dev/null;
	getent passwd distcc >/dev/null 2>&1 || adduser -S -D -H -h /dev/null -s /sbin/nologin -G distcc -g distcc distcc 2>/dev/null; true'

echo ">> [rootfs] enabling services"
# rc-update needs a working /proc inside the target for some scripts
for spec in "sshd default" "networking boot" "telaris-tweaks boot" \
	    "telaris-metrics default" "telaris-display default" "distccd default" \
	    "dbus default" "avahi-daemon default" "syslog default" \
	    "telaris-diag default" "telaris-wifi default" "telaris-audio default"; do
	set -- $spec
	if [ -x "$TARGET/etc/init.d/$1" ]; then
		chroot "$TARGET" rc-update add "$1" "$2" >/dev/null 2>&1 || \
			ln -sf "/etc/init.d/$1" "$TARGET/etc/runlevels/$2/$1"
	else
		echo "   (no init script for $1 — creating runlevel link anyway)"
		mkdir -p "$TARGET/etc/runlevels/$2"
		ln -sf "/etc/init.d/$1" "$TARGET/etc/runlevels/$2/$1" 2>/dev/null || true
	fi
done

# Root: empty password on the local console is the Alpine default (physical
# access only).  SSH is key-only (PermitRootLogin prohibit-password).
if [ -f "$TARGET/etc/shadow" ]; then
	sed -i 's|^root:[^:]*:|root::|' "$TARGET/etc/shadow"
fi

echo ">> [rootfs] creating squashfs"
mksquashfs "$TARGET" "$OUT/rootfs.squashfs" -noappend -comp gzip -quiet
ls -lh "$OUT/rootfs.squashfs"
echo ">> [rootfs] done ($(du -sh "$TARGET" | cut -f1) uncompressed)"
