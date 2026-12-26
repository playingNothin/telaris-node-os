#!/usr/bin/env bash
# chroot-run.sh — run a command inside the Telaris Alpine build rootfs.
#
# Works two ways:
#   * as real root (CI runners, root shell): chroot directly;
#   * as an unprivileged user (local dev): via `unshare -r` user namespace.
#
# Usage: scripts/chroot-run.sh <rootfs-dir> <command> [args...]
set -euo pipefail

if [ $# -lt 2 ]; then
	echo "usage: $0 <rootfs-dir> <command> [args...]" >&2
	exit 2
fi

ROOT="$(cd "$1" && pwd)"
shift

for d in proc sys dev; do
	[ -d "$ROOT/$d" ] || mkdir -p "$ROOT/$d"
done

# Optional extra bind mounts, one per line: TELARIS_CHROOT_BINDS=$'src=dst\nsrc2=dst2'
# (dst is relative to the rootfs; the target directory must exist).
BINDS="${TELARIS_CHROOT_BINDS:-}"

# Inside the chroot, create a minimal /dev with bind-mounted host device
# files (mknod is not allowed for unprivileged user namespaces).
mount_mindev() {
	mount -t tmpfs -o mode=755,size=64k tmpfs "$ROOT/dev"
	mkdir -p "$ROOT/dev/pts" "$ROOT/dev/shm"
	for dev in null zero urandom random tty full; do
		if [ -e "/dev/$dev" ]; then
			: > "$ROOT/dev/$dev"
			mount --bind "/dev/$dev" "$ROOT/dev/$dev"
		fi
	done
	mount -t devpts devpts "$ROOT/dev/pts" 2>/dev/null || true
	mount -t tmpfs -o mode=1777 tmpfs "$ROOT/dev/shm" 2>/dev/null || true
	mkdir -p "$ROOT/dev/net" 2>/dev/null || true
}

run_as_root() {
	mountpoint -q "$ROOT/proc" || mount -t proc proc "$ROOT/proc"
	[ -e "$ROOT/dev/null" ] || mount_mindev
	while IFS= read -r b; do
		[ -n "$b" ] || continue
		src="${b%%=*}"; dst="$ROOT/${b#*=}"
		mkdir -p "$dst"
		mount --bind "$src" "$dst" 2>/dev/null || true
	done <<< "$BINDS"
	chroot "$ROOT" /usr/bin/env -i \
		HOME=/root TERM=dumb LANG=C \
		PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
		"$@"
}

if [ "$(id -u)" -eq 0 ] && [ -z "${TELARIS_FORCE_UNSHARE:-}" ]; then
	run_as_root "$@"
else
	# Unprivileged path: a user namespace maps our uid to root inside,
	# which lets us chroot and mount /proc and a tmpfs /dev for the build.
	unshare -r -m -p -f bash -c '
		set -euo pipefail
		ROOT="$1"; shift
		BINDS="$1"; shift
		mount -t proc proc "$ROOT/proc"
		mount -t tmpfs -o mode=755,size=64k tmpfs "$ROOT/dev"
		mkdir -p "$ROOT/dev/pts" "$ROOT/dev/shm"
		for dev in null zero urandom random tty full; do
			if [ -e "/dev/$dev" ]; then
				: > "$ROOT/dev/$dev"
				mount --bind "/dev/$dev" "$ROOT/dev/$dev"
			fi
		done
		mount -t devpts devpts "$ROOT/dev/pts" 2>/dev/null || true
		mount -t tmpfs -o mode=1777 tmpfs "$ROOT/dev/shm" 2>/dev/null || true
		while IFS= read -r b; do
			[ -n "$b" ] || continue
			src="${b%%=*}"; dst="$ROOT/${b#*=}"
			mkdir -p "$dst"
			mount --bind "$src" "$dst"
		done <<< "$BINDS"
		exec chroot "$ROOT" /usr/bin/env -i \
			HOME=/root TERM=dumb LANG=C \
			PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
			"$@"
	' bash "$ROOT" "$BINDS" "$@"
fi
