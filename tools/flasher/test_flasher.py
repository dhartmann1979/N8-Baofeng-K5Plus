#!/usr/bin/env python3
"""Tests für den N8-Flasher ohne Funkgerät: ein nachgebauter Bootloader an einer
Pseudo-Schnittstelle (Linux/macOS) nimmt das Abbild an, danach wird verglichen.

  python3 tools/flasher/test_flasher.py [N8-K5Plus.BF ...]
"""
import os
import struct
import sys
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]
import flash as bootloader  # noqa: E402
import n8_flasher as F  # noqa: E402


class _PtySerial(bootloader.serial.Serial):
    """Pseudo-Schnittstellen kennen kein DTR/RTS – das Setzen wird hier übergangen."""

    def _update_dtr_state(self):
        pass

    def _update_rts_state(self):
        pass


bootloader.serial.Serial = _PtySerial


class FakeBootloader(threading.Thread):
    """Antwortet auf jeden Rahmen mit ACK und sammelt die Pakete je Bereich."""

    def __init__(self, fd: int):
        super().__init__(daemon=True)
        self.fd = fd
        self.regions = {1: bytearray(), 2: bytearray()}
        self.declared = {}
        self.current = 1
        self.commands = []

    def read(self, n: int) -> bytes:
        buf = b""
        while len(buf) < n:
            buf += os.read(self.fd, n - len(buf))
        return buf

    def run(self) -> None:
        while True:
            if self.read(1)[0] != bootloader.HEADER:
                continue
            cmd, args, hi, lo = self.read(4)
            data = self.read((hi << 8) | lo)
            crc = self.read(2)
            self.read(1)
            body = bytes([cmd, args, hi, lo]) + data
            assert bootloader._crc16_xmodem(body) == (crc[0] << 8 | crc[1]), "CRC"
            self.commands.append(cmd)
            if cmd == bootloader.CMD_UPDATE_DATA_PACKAGES:
                self.current, self.declared[1] = 1, data[0]
            elif cmd == bootloader.CMD_UPDATE_DATA_PACKAGES2:
                self.current, self.declared[2] = 2, data[0]
            elif cmd == bootloader.CMD_UPDATE:
                self.regions[self.current] += data
            os.write(self.fd, bootloader._pack(cmd, bootloader.ACK, b""))
            if cmd == bootloader.CMD_UPDATE_END:
                return


def flash_via_fake(bf_path: Path) -> None:
    master, slave = os.openpty()
    fake = FakeBootloader(master)
    fake.start()
    steps = []
    bootloader.flash(str(bf_path), os.ttyname(slave), log=lambda m: None,
                     progress=lambda d, t: steps.append((d, t)))
    fake.join(5)
    raw = bf_path.read_bytes()
    parts, l1, l2 = struct.unpack(">BII", raw[:9])
    r1 = raw[16:16 + l1]
    assert bytes(fake.regions[1][:l1]) == r1, "Bereich 1 weicht ab"
    assert fake.declared[1] == -(-l1 // 1024)
    if parts == 2:
        assert bytes(fake.regions[2][:l2]) == raw[16 + l1:16 + l1 + l2], "Bereich 2 weicht ab"
    assert steps and steps[-1][0] == steps[-1][1]
    print(f"ok  {bf_path.name}: {l1} + {l2} Byte übertragen, {len(fake.commands)} Rahmen")


def main() -> int:
    files = [Path(p) for p in sys.argv[1:]] or sorted((HERE.parent.parent / "build/out").glob("*.BF"))
    if not files:
        print("keine .BF-Dateien – erst tools/build.sh")
        return 1
    for f in files:
        bf = f.read_bytes()
        kind = "datei"
        variant = "NRF" if b"NRF" in f.name.encode() else "YP07"
        print("    " + F.check_image(bf, kind, variant) if struct.unpack(">B", bf[:1])[0] == 1
              else "    (Werks-Abbild, Prüfung im Flasher per SHA-256)")
        flash_via_fake(f)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
