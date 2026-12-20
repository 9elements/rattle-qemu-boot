#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the same BIOS with a handoff probe, malformed files and real Linux."""

import os
from pathlib import Path
import re
import selectors
import shlex
import struct
import subprocess
import sys
import time

CMDLINE = (b"earlycon=uart8250,io,0x3f8,115200n8 console=ttyS0,115200n8 "
           b"rdinit=/init acpi=off pci=off panic=-1")


def config(kernel, initrd, cmdline):
    return struct.pack("<4sHHIIQ", b"RTQ1", 1, len(cmdline), kernel.stat().st_size,
                       initrd.stat().st_size, 256 << 20) + cmdline


def command(folder, kernel, initrd, record, serial=False, machine="q35", bios="boot.rom"):
    folder.mkdir(exist_ok=True)
    (folder / "boot.cfg").write_bytes(record)
    args = ["qemu-system-x86_64", "-machine", machine, "-accel", "tcg", "-cpu", "max",
            "-smp", "1", "-m", "256M", "-nodefaults", "-display", "none", "-monitor",
            "none", "-no-reboot", "-bios", bios, "-debugcon", f"file:{folder}/actual",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04"]
    if folder.name == "probe":
        args += ["-d", "in_asm", "-D", f"{folder}/trace"]
    if serial:
        args += ["-chardev", "stdio,id=com1,signal=off", "-serial", "chardev:com1"]
    else:
        args += ["-serial", "none"]
    for key, path in (("boot", folder / "boot.cfg"), ("kernel", kernel), ("initrd", initrd)):
        args += ["-fw_cfg", f"name=opt/rattle/{key},file={path}"]
    (folder / "command").write_text(shlex.join(args) + "\n")
    return args


def check(folder, status, expected, code):
    (folder / "status").write_text(f"{status}\n")
    actual = (folder / "actual").read_bytes()
    print(f"{folder}  debugcon={actual.hex()}  status={status}", flush=True)
    if (actual, status) != (expected, code):
        raise SystemExit(f"expected {expected!r}, status {code}. See {folder}/qemu.stderr")


def probes():
    kernel, initrd = Path("payload"), Path("test-initrd")
    initrd.write_bytes(b"test")
    valid = config(kernel, initrd, b"probe")

    def run(name, expected, status=65, record=valid, image=kernel, machine="q35", bios="boot.rom"):
        folder = Path(name)
        args = command(folder, image, initrd, record, machine=machine, bios=bios)
        with (folder / "qemu.stderr").open("wb") as err:
            result = subprocess.run(args, stderr=err, timeout=10)
        check(folder, result.returncode, expected, status)

    run("probe", b"LP", 33)
    run("stage-rwx", b"V", bios="RWX.rom")
    run("ram-rwx", b"V", bios="RAM.rom")
    run("short-config", b"C", record=valid[:23])
    run("short-cmdline", b"C", record=valid[:-1])
    run("nul-cmdline", b"C", record=valid[:-1] + b"\0")
    run("long-config", b"F", 67, record=bytes(4097))
    run("split-ram", b"M", machine="q35,max-ram-below-4g=252M")
    bad = Path("short-image")
    bad.write_bytes(kernel.read_bytes()[:512])
    run("short-kernel", b"H", record=config(bad, initrd, b"probe"), image=bad)
    data = bytearray(kernel.read_bytes())
    struct.pack_into("<I", data, 0x260, (112 << 20) + 1)
    bad = Path("overlap-image")
    bad.write_bytes(data)
    run("kernel-overlap", b"S", image=bad)


def console(process, log):
    deadline = time.monotonic() + 60
    transcript = bytearray()
    sent = False
    with selectors.DefaultSelector() as selector:
        selector.register(process.stdout, selectors.EVENT_READ)
        while time.monotonic() < deadline and selector.select(deadline - time.monotonic()):
            chunk = os.read(process.stdout.fileno(), 8192)
            if not chunk:
                process.wait(timeout=5)
                return bytes(transcript).replace(b"\r", b"")
            log.write(chunk)
            transcript.extend(chunk)
            if not sent and b"Rattle serial shell ready" in transcript and b"/ # " in transcript:
                process.stdin.write(
                    b"echo SYSTEM $(uname -srm)\n"
                    b"echo PID1 $(cat /proc/1/comm)\n"
                    b"echo ARGS $(cat /proc/cmdline)\n"
                    b"echo running > /tmp/test && echo ROOTFS $(cat /tmp/test)\n"
                    b"cat /proc/interrupts\n"
                    b"reboot -f\n")
                process.stdin.flush()
                sent = True
    raise SystemExit("serial timeout. See guest/serial.log")


def linux(interactive):
    kernel, initrd = Path("vmlinuz"), Path("initrd")
    folder = Path("shell" if interactive else "guest")
    args = command(folder, kernel, initrd, config(kernel, initrd, CMDLINE), serial=True)
    if interactive:
        os.execvp(args[0], args)
    with (folder / "qemu.stderr").open("wb") as err, (folder / "serial.log").open("wb") as log:
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err) as vm:
            try:
                output = console(vm, log)
            finally:
                if vm.poll() is None:
                    vm.kill()
    check(folder, vm.returncode, b"L", 0)
    version = re.search(rb"Linux version (\S+)", output)
    if not version or b"Kernel panic" in output or b"reboot: Restarting system" not in output:
        raise SystemExit("expected Linux boot and reboot. See guest/serial.log")
    for irq, device in ((0, "timer"), (4, "ttyS0")):
        pattern = rf"^ *{irq}: +[1-9][0-9]* .*\b{device}\b"
        if not re.search(pattern.encode(), output, re.MULTILINE):
            raise SystemExit(f"no {device} interrupts. See guest/serial.log")
    for line in (b"SYSTEM Linux " + version[1] + b" x86_64", b"PID1 init",
                 b"ARGS " + CMDLINE, b"ROOTFS running"):
        if line not in output.splitlines():
            raise SystemExit(f"missing shell response {line!r}. See guest/serial.log")
        print(line.decode())


if __name__ == "__main__":
    if sys.argv[1] == "test":
        probes()
    linux(sys.argv[1] == "shell")
