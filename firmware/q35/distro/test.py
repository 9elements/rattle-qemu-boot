#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Boot the same scratch disk twice, check persistence and collect the full FWTS report."""

import base64
import os
from pathlib import Path
import re
import selectors
import subprocess
import sys
import time
import uuid

SRC = Path(__file__).resolve().parent


def script(phase, token):
    code = base64.encodebytes((SRC / "guest.sh").read_bytes()).decode()
    return (f"stty -echo\nbase64 -d > /run/check <<'END'\n{code}END\n"
            f"bash /run/check {phase} {os.environ['CPUS']} {os.environ['RAM_GIB']} {token}\n"
            "echo GUEST-EXIT=$?\nsync\nsystemctl poweroff\n").encode()


def console(vm, log, phase, token):
    deadline = time.monotonic() + 360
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
                vm.stdin.write(script(phase, token))
                vm.stdin.flush()
                sent = True
                print(f"{phase} reached the systemd console", flush=True)
    raise SystemExit(f"timeout in {phase}, see {phase}/serial.log")


def record(path, status):
    (path / "status").write_text(f"{status}\n")
    for item in ("actual", "command", "boot.cfg"):
        Path(item).replace(path / item)
    debug = (path / "actual").read_bytes()
    print(f"{path} debugcon={debug.hex()} QEMU exit={status}")
    return debug


def no_disk():
    path = Path("no-disk")
    path.mkdir()
    with (path / "qemu.stderr").open("wb") as err:
        vm = subprocess.run([SRC / "qemu.sh", ".", "no-disk"], stdin=subprocess.DEVNULL,
                            stderr=err, timeout=15)
    if record(path, vm.returncode) != b"M" or vm.returncode != 65:
        raise SystemExit("firmware did not reject missing VirtIO storage")


def boot(phase, token):
    path = Path(phase)
    path.mkdir(exist_ok=True)
    args = [SRC / "qemu.sh", ".", phase]
    with (path / "serial.log").open("wb", buffering=0) as log, (path / "qemu.stderr").open("wb") as err:
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err) as vm:
            try:
                output = console(vm, log, phase, token)
            finally:
                if vm.poll() is None:
                    vm.kill()
    debug = record(path, vm.returncode)
    success = (b"ACPI: PM: Preparing to enter system sleep state S5", b"reboot: Power down")
    if vm.returncode or debug != b"L" or any(s not in output for s in success):
        raise SystemExit(f"bad boot or shutdown, see {path}/serial.log and qemu.stderr")
    for line in output.decode(errors="replace").splitlines():
        if re.search(r"MemTotal |Online CPUs |Verified one byte|Persistence verified|FWTS exit |^Total:", line):
            print(line)
    if phase == "fwts":
        with (path / "results.log").open("wb") as report:
            subprocess.run(["debugfs", "-R", "cat /root/rattle-fwts.log", "root.ext4"],
                           stdout=report, check=True)
        validate((path / "results.log").read_text(errors="replace"))
    if not re.search(rb"GUEST-EXIT=0\n", output) or b"Kernel panic" in output:
        raise SystemExit(f"guest checks failed, see {path}/serial.log")


def validate(report):
    results = {}
    for line in report.splitlines():
        fields = [s.strip() for s in line.split("|")]
        if len(fields) == 8 and all(not n or n.isdecimal() for n in fields[1:7]):
            results[fields[0]] = [int(n or 0) for n in fields[1:7]]
    for name in ("Total:", "acpitables", "dmicheck", "ebda", "fadt", "madt", "mcfg",
                 "mtrr", "rsdp", "wakealarm", "xsdt"):
        if name not in results:
            raise SystemExit(f"missing FWTS result for {name}")
        passed, failed, aborted, warnings, _, _ = results[name]
        if not passed or failed or warnings or (name != "Total:" and aborted):
            raise SystemExit(f"FWTS {name} did not pass, see fwts/results.log")
    for name, row in results.items():
        if name != "Total:" and row[2]:
            print(f"{name} aborted {row[2]}")


if __name__ == "__main__":
    os.chdir(sys.argv[1])
    token = uuid.uuid4().hex
    no_disk()
    boot("normal", token)
    boot("fwts", token)
