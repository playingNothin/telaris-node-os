#!/usr/bin/env python3
"""qemu-uefi.py — UEFI (OVMF) boot + install test for the Telaris ISO.

Boots the ISO under OVMF, verifies the live system is in UEFI mode, runs
telaris-install, then boots the installed disk under UEFI again.  Requires
an OVMF.fd file (set OVMF env or pass --ovmf).
"""
import argparse
import importlib.util
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("qemu_smoke", os.path.join(HERE, "qemu-smoke.py"))
smoke = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smoke)


def uefi_cmd(qemu, data, ovmf, iso, disk, mem, smp, boot_iso):
    cmd = [qemu, "-m", str(mem), "-smp", str(smp),
           "-display", "none", "-serial", "stdio", "-monitor", "none",
           "-no-reboot", "-bios", ovmf]
    if data:
        cmd += ["-L", data]
    if os.path.exists("/dev/kvm"):
        cmd += ["-enable-kvm", "-cpu", "host"]
    else:
        cmd += ["-cpu", "max"]
    if boot_iso:
        cmd += ["-drive", "file=%s,media=cdrom,readonly=on" % iso, "-boot", "d"]
    else:
        cmd += ["-boot", "c"]
    cmd += ["-drive", "file=%s,if=virtio,format=raw,cache=unsafe" % disk]
    cmd += ["-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0"]
    return cmd


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--ovmf", default=os.environ.get("OVMF", ""))
    ap.add_argument("--disk", default="/tmp/telaris-uefi-disk.raw")
    ap.add_argument("--logdir", default="/tmp/telaris-uefi")
    ap.add_argument("--timeout", type=int, default=240)
    args = ap.parse_args()

    if not args.ovmf or not os.path.exists(args.ovmf):
        sys.exit("OVMF firmware not found (set OVMF=/path/OVMF.fd)")
    os.makedirs(args.logdir, exist_ok=True)
    with open(args.disk, "wb") as f:
        f.truncate(4 * 1024 * 1024 * 1024)

    qemu = smoke.find_qemu()
    data = smoke.qemu_data_dir()
    res = smoke.Results()
    print("== UEFI phase 1: live ISO (OVMF) ==")
    vm = smoke.VM(uefi_cmd(qemu, data, args.ovmf, args.iso, args.disk,
                          1024, 2, True), args.logdir + "/uefi1-serial.log")
    try:
        vm.wait_shell(args.timeout)
        rc, t = vm.run("[ -d /sys/firmware/efi ] && echo UEFI-OK")
        res.check("live system running in UEFI mode", "UEFI-OK" in t)
        rc, t = vm.run("telaris-install --disk /dev/vda --yes --node-name telaris-uefi", 300)
        res.check("telaris-install (UEFI, includes grub-install x86_64-efi)", rc == 0 and "instalado" in t, t[-400:])
        vm.run("poweroff", 15)
    finally:
        vm.close()

    print("== UEFI phase 2: installed disk (OVMF) ==")
    vm = smoke.VM(uefi_cmd(qemu, data, args.ovmf, args.iso, args.disk,
                          1024, 2, False), args.logdir + "/uefi2-serial.log")
    try:
        vm.wait_shell(args.timeout)
        rc, t = vm.run("hostname")
        res.check("installed disk boots under UEFI", "telaris-uefi" in t)
        rc, t = vm.run("[ -d /sys/firmware/efi ] && echo UEFI-OK")
        res.check("installed system in UEFI mode", "UEFI-OK" in t)
        rc, t = vm.run("ls /boot/efi/EFI/BOOT/BOOTX64.EFI >/dev/null 2>&1 && echo REMOVABLE-OK")
        res.check("removable UEFI loader present", "REMOVABLE-OK" in t)
        vm.run("poweroff", 15)
    finally:
        vm.close()

    print("\n== %d passed, %d failed ==" % (res.passed, res.failed))
    sys.exit(1 if res.failed else 0)


if __name__ == "__main__":
    main()
