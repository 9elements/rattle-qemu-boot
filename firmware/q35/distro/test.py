#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Boot a private disk, test the pinned kernel and preserve unfiltered FWTS results."""

import base64
import hashlib
import os
from pathlib import Path
import re
import selectors
import struct
import subprocess
import sys
import time
import uuid

SRC = Path(__file__).resolve().parent


def script(phase, token, digest):
    code = base64.encodebytes((SRC / "guest.sh").read_bytes()).decode()
    return (f"stty -echo\nbase64 -d > /run/check <<'END'\n{code}END\n"
            f"bash /run/check {phase} {os.environ['CPUS']} {os.environ['RAM_GIB']} {token} {digest}\n"
            "echo GUEST-EXIT=$?\nsync\nsystemctl poweroff\n").encode()


def console(vm, log, phase, token, digest):
    deadline = time.monotonic() + 540
    transcript = bytearray()
    sent = False
    with selectors.DefaultSelector() as selector:
        selector.register(vm.stdout, selectors.EVENT_READ)
        while time.monotonic() < deadline and selector.select(deadline - time.monotonic()):
            chunk = os.read(vm.stdout.fileno(), 8192)
            if not chunk:
                vm.wait(timeout=10)
                return bytes(transcript).replace(b"\r", b"")
            log.write(chunk)
            transcript.extend(chunk)
            if not sent and re.search(rb"\[root@rattle (?:~|root)\]# ", transcript):
                vm.stdin.write(script(phase, token, digest))
                vm.stdin.flush()
                sent = True
                print(f"{phase} reached the systemd console", flush=True)
    raise SystemExit(f"timeout in {phase}, see {phase}/serial.log")


def record(path, status):
    (path / "status").write_text(f"{status}\n")
    for item in ("actual", "command"):
        Path(item).replace(path / item)
    debug = (path / "actual").read_bytes()
    print(f"{path} debugcon={debug.hex()} QEMU exit={status}")
    return debug


def reject(name, expected):
    path = Path(name)
    path.mkdir()
    with (path / "qemu.stderr").open("wb") as err:
        vm = subprocess.run([SRC / "qemu.sh", ".", name], stdin=subprocess.DEVNULL,
                            stderr=err, timeout=30)
    if record(path, vm.returncode) != expected or vm.returncode != 65:
        raise SystemExit(f"unexpected firmware result for {name}")


def negatives():
    reject("no-disk", b"M")
    disk = Path("root.ext4")
    lba, length, _ = struct.unpack("<QI32s", Path("kernel.pin").read_bytes())
    # Corrupt one byte outside the setup header, then restore the private disk.
    with disk.open("r+b", buffering=0) as f:
        offset = 512 * lba + length // 2
        old = os.pread(f.fileno(), 1, offset)
        os.pwrite(f.fileno(), bytes([old[0] ^ 1]), offset)
        try:
            reject("corrupt", b"K")
        finally:
            os.pwrite(f.fileno(), old, offset)
    reject("short-disk", b"D")


def report(path, guest_file, host_file):
    output = path / host_file
    with output.open("wb") as log:
        subprocess.run(["debugfs", "-R", f"cat /root/{guest_file}", "root.ext4"],
                       stdout=log, check=True)
    return output.read_text(errors="replace")


def boot(phase, token, digest):
    path = Path(phase)
    path.mkdir(exist_ok=True)
    args = [SRC / "qemu.sh", ".", phase]
    with (path / "serial.log").open("wb", buffering=0) as log, (path / "qemu.stderr").open("wb") as err:
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err) as vm:
            try:
                output = console(vm, log, phase, token, digest)
            finally:
                if vm.poll() is None:
                    vm.kill()
    debug = record(path, vm.returncode)
    success = (b"ACPI: PM: Preparing to enter system sleep state S5", b"reboot: Power down")
    if vm.returncode or debug != b"L" or any(s not in output for s in success):
        raise SystemExit(f"bad boot or shutdown, see {path}/serial.log and qemu.stderr")
    for line in output.decode(errors="replace").splitlines():
        if re.search(r"MemTotal |Online CPUs |Verified one byte|Persistence verified|network challenge|FWTS exit |^Total:", line):
            print(line)
    if not re.search(rb"GUEST-EXIT=0\n", output) or b"Kernel panic" in output:
        raise SystemExit(f"guest checks failed, see {path}/serial.log")
    if phase == "normal":
        return 0
    if phase == "strict":
        stock = report(path, "stock.log", "stock.log")
        if "Total:" not in stock or b"Stock FWTS exit " not in output:
            raise SystemExit("missing stock FWTS report")
    match = re.search(rb"^FWTS exit (\d+)$", output, re.MULTILINE)
    if not match:
        raise SystemExit("missing FWTS status")
    status = int(match[1])
    (path / "fwts.status").write_text(f"{status}\n")
    validate(report(path, "rattle-fwts.log", "results.log"), phase, status)
    return status


def validate(report, phase, status):
    results = {}
    for line in report.splitlines():
        fields = [s.strip() for s in line.split("|")]
        if len(fields) == 8 and all(not n or n.isdecimal() for n in fields[1:7]):
            results[fields[0]] = [int(n or 0) for n in fields[1:7]]
    denied = (phase == "strict" and status == 1
              and "FAILED [MEDIUM] MMapUnmappable" in report
              and "mcfg: Cannot mmap PCI config space at 0xb0000000." in report
              and results.get("mcfg") == [1, 1, 0, 0, 0, 0])
    if status and not denied:
        raise SystemExit(f"{phase} FWTS failed with exit {status}")
    for name in ("Total:", "acpitables", "dmicheck", "ebda", "fadt", "madt", "mcfg",
                 "mtrr", "rsdp", "wakealarm", "xsdt", "hpet"):
        if name not in results:
            raise SystemExit(f"missing FWTS result for {name}")
        passed, failed, aborted, warnings, _, _ = results[name]
        expected = 1 if denied and name in ("Total:", "mcfg") else 0
        if not passed or failed != expected or warnings or (name != "Total:" and aborted):
            raise SystemExit(f"unexpected FWTS {name} result, see {phase}/results.log")
    if results["hpet"][0] < 5 or "HPET base matches that between DSDT and the kernel" not in report:
        raise SystemExit("missing HPET resource or register checks")
    for name, row in results.items():
        if name != "Total:" and row[2]:
            print(f"{name} aborted {row[2]}")
    if denied:
        print("Strict FWTS FAILED. Linux denied the MCFG /dev/mem mapping at 0xb0000000.")


if __name__ == "__main__":
    os.chdir(sys.argv[1])
    token = uuid.uuid4().hex
    Path("tftp").mkdir()
    Path("tftp/challenge").write_text(token)
    Path("short.raw").write_bytes(bytes(4096))
    digest = hashlib.sha256(Path("libfwtsiasl.so.1").read_bytes()).hexdigest()
    negatives()
    boot("normal", token, digest)
    status = boot("strict", token, digest)
    if sys.argv[2] == "diagnose":
        print("Separate diagnostic ROM, isolated guest with iomem=relaxed")
        status = boot("diagnostic", token, digest)
    sys.exit(status)
