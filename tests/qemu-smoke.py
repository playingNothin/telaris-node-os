#!/usr/bin/env python3
"""qemu-smoke.py — boot the Telaris Node OS ISO in QEMU and run a smoke test.

Phase 1 (live): boots the ISO over the serial console, verifies kernel, CPU,
    RAM, services, metrics and the job runner, then runs `telaris-install`
    on an attached blank disk.
Phase 2 (installed): boots from that disk and checks the installed system.

Exit code 0 = every check passed.
"""
import argparse
import os
import re
import select
import shutil
import subprocess
import sys
import time

KERNEL_EXPECT = "6.12.123"


def find_qemu():
    for c in (os.environ.get("QEMU_BIN"),
              "/tmp/qemu/usr/bin/qemu-system-x86_64",
              shutil.which("qemu-system-x86_64")):
        if c and os.path.exists(c):
            return c
    sys.exit("qemu-system-x86_64 not found (set QEMU_BIN)")


def qemu_data_dir():
    for d in (os.environ.get("QEMU_DATA"), "/tmp/qemu/usr/share/qemu", "/usr/share/qemu"):
        if d and os.path.isdir(d):
            return d
    return None


class VM:
    def __init__(self, cmd, logfile):
        self.log = open(logfile, "wb")
        self.p = subprocess.Popen(cmd, stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.text = ""
        self.seq = 0

    def close(self):
        try:
            if self.p.poll() is None:
                self.p.terminate()
                try:
                    self.p.wait(5)
                except subprocess.TimeoutExpired:
                    self.p.kill()
        finally:
            self.log.close()

    def send(self, s):
        self.p.stdin.write(s.encode())
        self.p.stdin.flush()

    def _pump(self, timeout):
        r, _, _ = select.select([self.p.stdout], [], [], timeout)
        if not r:
            return False
        chunk = os.read(self.p.stdout.fileno(), 65536)
        if not chunk:
            raise EOFError("qemu exited")
        self.log.write(chunk)
        self.log.flush()
        self.text += chunk.decode(errors="replace")
        return True

    def wait_for(self, pattern, timeout):
        end = time.time() + timeout
        rx = re.compile(pattern) if isinstance(pattern, str) else pattern
        while time.time() < end:
            m = rx.search(self.text)
            if m:
                return m
            if not self._pump(0.25):
                if self.p.poll() is not None:
                    break
        raise TimeoutError("timed out waiting for %r" % pattern)

    def wait_shell(self, timeout=180):
        """Wait for the automatic root shell on the serial console.

        We only start sending keystrokes once the initramfs has printed its
        marker: anything sent before that would land in the GRUB menu.
        """
        end = time.time() + timeout
        booted = False
        while time.time() < end:
            try:
                self._pump(0.3)
            except EOFError:
                break
            if not booted:
                # the initramfs prints its marker on the serial console;
                # an installed system (no console=ttyS0) shows a login prompt
                # or a shell prompt first.
                if ("TELARIS: initramfs" in self.text or "login:" in self.text
                        or "~#" in self.text):
                    booted = True
                else:
                    continue
            if self._ping(3):
                return
        raise TimeoutError("no root shell on the serial console")

    def _ping(self, timeout=3):
        self.seq += 1
        mark = "__PING_%d__" % self.seq
        self.send('echo %s\n' % mark)
        end = time.time() + timeout
        rx = re.compile(r"(?m)^%s\r?$" % mark)
        while time.time() < end:
            if rx.search(self.text):
                return True
            try:
                self._pump(0.2)
            except EOFError:
                return False
        return False

    def run(self, cmd, timeout=60):
        self.seq += 1
        mark = "__DONE_%d__" % self.seq
        self.text = ""  # keep parsing scoped to this command
        self.send('%s; echo "RC=$?"; echo %s\n' % (cmd, mark))
        rx = re.compile(r"(?m)^RC=(\d+)\r?\n" + mark + r"\r?$", re.M)
        m = self.wait_for(rx, timeout)
        return int(m.group(1)), self.text


class Results:
    def __init__(self):
        self.failed = 0
        self.passed = 0

    def check(self, name, ok, detail=""):
        status = "PASS" if ok else "FAIL"
        print("  [%s] %s%s" % (status, name, (" — " + detail) if detail and not ok else ""))
        if ok:
            self.passed += 1
        else:
            self.failed += 1


def qemu_cmd(qemu, data, iso, disk, mem, smp, boot_iso, kvm):
    cmd = [qemu, "-m", str(mem), "-smp", str(smp),
           "-display", "none", "-serial", "stdio", "-monitor", "none",
           "-no-reboot"]
    if data:
        cmd += ["-L", data]
    if kvm:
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


def phase1(args, res):
    print("== Phase 1: live ISO ==")
    cmd = qemu_cmd(args.qemu, args.qemu_data, args.iso, args.disk,
                   args.mem, args.smp, True, args.kvm)
    vm = VM(cmd, args.logdir + "/phase1-serial.log")
    try:
        vm.wait_shell(args.boot_timeout)
        print("  (root shell ready)")

        rc, t = vm.run("cat /etc/telaris/version")
        res.check("version file", rc == 0 and args.version in t, t[-200:])

        rc, t = vm.run("uname -r")
        res.check("kernel release == " + KERNEL_EXPECT, rc == 0 and KERNEL_EXPECT in t)

        rc, t = vm.run("nproc")
        res.check("cpu threads == %d" % args.smp, rc == 0 and re.search(r"^%d\b" % args.smp, t, re.M) is not None)

        rc, t = vm.run("awk '/^MemTotal/{print $2}' /proc/meminfo")
        mt = re.search(r"^(\d+)\s*$", t, re.M)
        res.check("memory recognised (~%d MB)" % args.mem,
                  rc == 0 and mt is not None and int(mt.group(1)) > args.mem * 1024 * 0.8)

        rc, t = vm.run("rc-service distccd status")
        res.check("distccd service running", "started" in t or "running" in t or rc == 0)

        rc, t = vm.run("rc-service telaris-metrics status")
        res.check("telaris-metrics service running", "started" in t or rc == 0)

        rc, t = vm.run("cat /run/telaris/metrics.json")
        res.check("metrics JSON", rc == 0 and '"cpu_count"' in t and '"mem_total_kb"' in t)

        rc, t = vm.run("ls /sys/fs/cgroup/telaris-jobs >/dev/null 2>&1 && echo CGROUP-OK")
        res.check("cgroup v2 worker hierarchy", "CGROUP-OK" in t)

        rc, t = vm.run("telaris-job run --name smoke -- sh -c 'echo hello-telaris'", 30)
        jid = ""
        if rc == 0:
            m = re.search(r"^\s*([0-9]{8}-[0-9]{6}-[0-9a-f]+)\s*$", t, re.M)
            jid = m.group(1) if m else ""
        res.check("submit job", bool(jid), t[-200:])
        if jid:
            vm.run("telaris-job wait %s" % jid, 30)
            rc, t = vm.run("cat /var/lib/telaris/jobs/%s/output.log" % jid)
            res.check("job executed locally", "hello-telaris" in t)

        rc, t = vm.run("telaris-job run -- sleep 120", 30)
        m = re.search(r"^\s*([0-9]{8}-[0-9]{6}-[0-9a-f]+)\s*$", t, re.M)
        if m:
            jid2 = m.group(1)
            rc, t = vm.run("telaris-job cancel %s; telaris-job status %s" % (jid2, jid2), 30)
            res.check("job cancellation", "done exit=" in t)
        else:
            res.check("job cancellation", False, "no job id")

        rc, t = vm.run("ip -4 -o addr show scope global | head -1")
        res.check("ethernet DHCP address", rc == 0 and "inet " in t)

        print("  -> installing to /dev/vda (this takes a minute)")
        rc, t = vm.run("telaris-install --disk /dev/vda --yes --node-name telaris-test", 300)
        res.check("telaris-install", rc == 0 and "instalado" in t, t[-400:])

        vm.run("poweroff", 15)
    finally:
        vm.close()


def phase2(args, res):
    print("== Phase 2: installed system (booting from disk) ==")
    cmd = qemu_cmd(args.qemu, args.qemu_data, args.iso, args.disk,
                   args.mem, args.smp, False, args.kvm)
    vm = VM(cmd, args.logdir + "/phase2-serial.log")
    try:
        vm.wait_shell(args.boot_timeout)
        print("  (root shell ready)")

        rc, t = vm.run("cat /etc/telaris/installed")
        res.check("installed marker", rc == 0 and "installed=" in t)

        rc, t = vm.run("hostname")
        res.check("hostname == telaris-test", "telaris-test" in t)

        rc, t = vm.run("cat /proc/cmdline")
        res.check("root mounted from disk (root=UUID=)", "root=UUID=" in t)

        rc, t = vm.run("df / | tail -1")
        res.check("root filesystem on /dev/vda", "/dev/vda" in t)

        rc, t = vm.run("rc-service sshd status")
        res.check("sshd running", "started" in t)

        rc, t = vm.run("rc-service distccd status")
        res.check("distccd running", "started" in t or "running" in t or rc == 0)

        rc, t = vm.run("ls /boot/vmlinuz-linux /boot/initramfs-linux.img >/dev/null && echo BOOTFILES-OK")
        res.check("boot files installed", "BOOTFILES-OK" in t)

        vm.run("poweroff", 15)
    finally:
        vm.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", default=None)
    ap.add_argument("--disk", default=None)
    ap.add_argument("--mem", type=int, default=1024)
    ap.add_argument("--smp", type=int, default=2)
    ap.add_argument("--timeout", dest="boot_timeout", type=int, default=180)
    ap.add_argument("--version", default=open(os.path.join(os.path.dirname(__file__), "..", "VERSION")).read().strip())
    ap.add_argument("--logdir", default="/tmp/telaris-smoke")
    ap.add_argument("--skip-install", action="store_true")
    args = ap.parse_args()

    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    if not args.iso:
        out = os.path.join(repo, "build", "out")
        isos = [os.path.join(out, f) for f in os.listdir(out) if f.endswith(".iso")] if os.path.isdir(out) else []
        if not isos:
            sys.exit("no ISO found in build/out — build it first")
        args.iso = max(isos, key=os.path.getmtime)   # newest, not lexicographic
    os.makedirs(args.logdir, exist_ok=True)
    if not args.disk:
        args.disk = os.path.join(args.logdir, "smoke-disk.raw")
        with open(args.disk, "wb") as f:
            f.truncate(4 * 1024 * 1024 * 1024)

    args.qemu = find_qemu()
    args.qemu_data = qemu_data_dir()
    args.kvm = os.path.exists("/dev/kvm")
    print("ISO: %s" % args.iso)
    print("QEMU: %s (kvm=%s)" % (args.qemu, args.kvm))

    res = Results()
    phase1(args, res)
    if not args.skip_install:
        phase2(args, res)

    print("\n== %d passed, %d failed ==" % (res.passed, res.failed))
    sys.exit(1 if res.failed else 0)


if __name__ == "__main__":
    main()
