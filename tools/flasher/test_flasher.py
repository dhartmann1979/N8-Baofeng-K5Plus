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


def install_fake_bleak() -> None:
    """Ersetzt `bleak` durch einen Adapter-Nachbau: BLE-Merkmale ffe0/ffe1 vor dem Bootloader-Nachbau."""
    import asyncio
    import tty
    import types

    class Char:
        def __init__(self, uuid, props):
            self.uuid, self.properties = uuid, props

    class Service:
        def __init__(self, uuid, chars):
            self.uuid, self.characteristics = uuid, chars

    class Client:
        mtu_size = 23

        def __init__(self, address):
            self.address, self.is_connected, self.cb = address, False, None

        async def connect(self):
            master, self.slave = os.openpty()
            tty.setraw(self.slave)
            self.fake = FakeBootloader(master)
            self.fake.start()
            self.is_connected = True
            threading.Thread(target=self._pump, daemon=True).start()

        def _pump(self):
            while self.is_connected:
                try:
                    data = os.read(self.slave, 20)  # BLE-Pakete höchstens 20 Byte
                except OSError:
                    return
                if self.cb:
                    self.cb(None, bytearray(data))

        @property
        def services(self):
            u = "0000{}-0000-1000-8000-00805f9b34fb"
            return [Service(u.format("1800"), [Char(u.format("2a00"), ["read"])]),
                    Service(u.format("ffe0"), [Char(u.format("ffe1"), ["read", "write-without-response", "notify"])])]

        async def start_notify(self, uuid, cb):
            self.cb = cb

        async def write_gatt_char(self, uuid, data, response=False):
            assert len(data) <= 20, "zu großes BLE-Paket"
            os.write(self.slave, bytes(data))

        async def disconnect(self):
            self.is_connected = False

    async def discover(timeout=5):
        return [types.SimpleNamespace(address="AA:BB:CC:DD:EE:FF", name="TIDRADIO KIT")]

    mod = types.ModuleType("bleak")
    mod.BleakClient = Client
    mod.BleakScanner = types.SimpleNamespace(discover=discover)
    sys.modules["bleak"] = mod
    _ = asyncio


def flash_via_fake_ble(bf_path: Path) -> None:
    import n8_ble

    found = n8_ble.scan(0.1)
    assert found[0][1] == "TIDRADIO KIT"
    holder = {}
    orig = n8_ble.BleSerial.__init__

    def spy(self, *a, **k):
        orig(self, *a, **k)
        holder["fake"] = self._client.fake

    n8_ble.BleSerial.__init__ = spy
    try:
        bootloader.flash(str(bf_path), "ble:" + found[0][0], log=lambda m: None, progress=lambda d, t: None)
    finally:
        n8_ble.BleSerial.__init__ = orig
    fake = holder["fake"]
    fake.join(5)
    raw = bf_path.read_bytes()
    _, l1, _ = struct.unpack(">BII", raw[:9])
    assert bytes(fake.regions[1][:l1]) == raw[16:16 + l1], "Bereich 1 weicht ab (BLE)"
    print(f"ok  {bf_path.name} über Bluetooth-Nachbau: {l1} Byte, Pakete ≤ 20 Byte")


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
    install_fake_bleak()
    flash_via_fake_ble(files[0])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
