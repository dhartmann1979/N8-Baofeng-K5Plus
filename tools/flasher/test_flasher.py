#!/usr/bin/env python3
"""Tests für den N8-Flasher ohne Funkgerät: ein nachgebauter Bootloader an einer
Pseudo-Schnittstelle (Linux/macOS) nimmt das Abbild an, danach wird verglichen.

  python3 tools/flasher/test_flasher.py [N8-K5Plus.BF ...]
"""
import json
import os
import struct
import sys
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]
import flash as bootloader  # noqa: E402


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
        self.regions = {1: bytearray(0xF000), 2: bytearray(0x1000)}
        self.offset = 0  # wie der KDH-Bootloader: Schreibadresse, +1 KB nur nach erfolgreichem Schreiben
        self.declared = {}
        self.current = 1
        self.commands = []
        self.reject = []  # Argument-Fehlercodes für die nächsten Datenpakete (wie am Gerät: Antwort 0x03/0xE2)
        self.lose_ack = set()  # Paketnummern, deren Bestätigung (einmal) verloren geht – geschrieben wird trotzdem
        self.stall = 0  # so viele Datenpakete kommen gar nicht an (Verbindung hängt)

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
            if cmd == bootloader.CMD_PROBE:  # Funktest: heil → 0xE5; bei Funkpausen zerschnitten → 0xE1
                os.write(self.fd, bootloader._pack(cmd, 0xE1 if LINK["pausen"] else 0xE5, b""))
                continue
            if cmd == bootloader.CMD_UPDATE_DATA_PACKAGES:
                self.current, self.declared[1], self.offset = 1, data[0], 0
            elif cmd == bootloader.CMD_UPDATE_DATA_PACKAGES2:
                self.current, self.declared[2], self.offset = 2, data[0], 0
            elif cmd == bootloader.CMD_UPDATE:
                if self.stall:
                    self.stall -= 1
                    continue
                if self.reject:
                    os.write(self.fd, bootloader._pack(cmd, self.reject.pop(0), b""))
                    continue
                if args << 10 != self.offset:
                    os.write(self.fd, bootloader._pack(cmd, 0xE2, b""))
                    continue
                self.regions[self.current][self.offset:self.offset + len(data)] = data
                self.offset += len(data)
                if args in self.lose_ack:
                    self.lose_ack.discard(args)
                    continue
            os.write(self.fd, bootloader._pack(cmd, bootloader.ACK, b""))
            if cmd == bootloader.CMD_UPDATE_END:
                return


def flash_rejects(bf_path: Path) -> None:
    """Abgelehnte Pakete: 0x03/0xE2 wird wiederholt, 0x03/0xE3 bricht mit klarer Meldung ab."""
    master, slave = os.openpty()
    fake = FakeBootloader(master)
    fake.reject = [0xE2, 0xE2]
    fake.start()
    bootloader.flash(str(bf_path), os.ttyname(slave), log=lambda m: None, progress=lambda d, t: None)
    fake.join(5)
    raw = bf_path.read_bytes()
    _, l1, _ = struct.unpack(">BII", raw[:9])
    assert bytes(fake.regions[1][:l1]) == raw[16:16 + l1], "nach Wiederholung weicht Bereich 1 ab"
    master, slave = os.openpty()
    fake = FakeBootloader(master)
    fake.reject = [0xE3]
    fake.start()
    try:
        bootloader.flash(str(bf_path), os.ttyname(slave), log=lambda m: None, progress=lambda d, t: None)
        raise AssertionError("hätte abbrechen müssen")
    except RuntimeError as e:
        assert "0x03/0xE3" in str(e) and "address" in str(e), e
    print("ok  Bootloader-Ablehnung: 0x03/0xE2 wird wiederholt, 0x03/0xE3 bricht verständlich ab")


def flash_lost_acks(bf_path: Path) -> None:
    """Verlorene Bestätigungen und hängende Verbindung: das Abbild muss trotzdem lückenlos ankommen."""
    raw = bf_path.read_bytes()
    _, l1, _ = struct.unpack(">BII", raw[:9])
    old = bootloader.FRAME_TIMEOUT_S
    bootloader.FRAME_TIMEOUT_S = 0.3
    try:
        master, slave = os.openpty()
        fake = FakeBootloader(master)
        fake.lose_ack = {3, 17, 40}
        fake.start()
        lines = []
        bootloader.flash(str(bf_path), os.ttyname(slave), log=lines.append, progress=lambda d, t: None)
        fake.join(5)
        assert bytes(fake.regions[1][:l1]) == raw[16:16 + l1], "verlorene Bestätigung: Bereich 1 weicht ab"
        assert bootloader.STATS["bestaetigung_verloren"] == 3, bootloader.STATS

        master, slave = os.openpty()
        fake = FakeBootloader(master)
        fake.stall = bootloader.MAX_RETRIES  # ein Paket kommt 5-mal nicht an → ganze Übertragung neu
        fake.start()
        lines = []
        bootloader.flash(str(bf_path), os.ttyname(slave), log=lines.append, progress=lambda d, t: None)
        fake.join(5)
        assert bytes(fake.regions[1][:l1]) == raw[16:16 + l1], "nach Neustart: Bereich 1 weicht ab"
        assert bootloader.STATS["neustarts"] == 1 and any("neu ab Paket 0" in m for m in lines), lines
    finally:
        bootloader.FRAME_TIMEOUT_S = old
    print("ok  verlorene Bestätigungen (3) erkannt, hängende Verbindung → Übertragung neu, Abbild lückenlos")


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


FAKE = {"factory": lambda fd: FakeBootloader(fd)}
LINK = {"pausen": False, "mit_bestaetigung": 0}  # Bluetooth-Nachbau: Funkpausen > 10 ms?


def Client_u(x: str) -> str:
    return f"0000{x}-0000-1000-8000-00805f9b34fb"


class Silent(threading.Thread):
    """Gegenstelle, die nie antwortet (Gerät nicht im Flash-Modus oder Adapter reicht nicht durch)."""

    def __init__(self, fd):
        super().__init__(daemon=True)
        self.fd = fd

    def run(self):
        while True:
            os.read(self.fd, 64)

    def join(self, timeout=None):
        pass


def install_fake_bleak() -> None:
    """Ersetzt `bleak` durch einen Nachbau des TIDRADIO TD-BL-1 vor dem Funkgeräte-Nachbau."""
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

        # Wie der TIDRADIO TD-BL-1 (am Gerät gemessen): Dienst FF00, Daten FF02→FF01, AT-Befehle an den
        # Adapter FF22→FF21. Die UART-Baudrate merkt sich der Adapter (ab Werk 9600); bei falscher Baudrate
        # kommt beim Funkgerät nur Unsinn an. BlueZ liefert jede Meldung doppelt (DUP).
        u = "0000{}-0000-1000-8000-00805f9b34fb"
        BAUD = {"jetzt": 9600, "neu": None}
        DUP = True
        CODES = {"2": 9600, "5": 38400, "6": 57600, "7": 115200}

        def __init__(self, address):
            self.address, self.is_connected, self.cbs = address, False, {}

        async def connect(self):
            master, self.slave = os.openpty()
            tty.setraw(self.slave)
            self.fake = FAKE["factory"](master)
            self.fake.start()
            self.is_connected = True
            threading.Thread(target=self._pump, daemon=True).start()

        def _notify(self, uuid, data):
            cb = self.cbs.get(self.u.format(uuid))
            if cb:
                for _ in range(2 if self.DUP else 1):
                    cb(None, bytearray(data))

        def _pump(self):
            while self.is_connected:
                try:
                    data = os.read(self.slave, 20)  # BLE-Pakete höchstens 20 Byte
                except OSError:
                    return
                self._notify("ff01", data)

        @property
        def services(self):
            u = "0000{}-0000-1000-8000-00805f9b34fb"
            return [Service(u.format("1800"), [Char(u.format("2a00"), ["read"])]),
                    Service(u.format("ff00"), [Char(u.format("ff02"), ["write-without-response", "write"]),
                                               Char(u.format("ff01"), ["notify"]),
                                               Char(u.format("ff21"), ["notify"]),
                                               Char(u.format("ff22"), ["write-without-response", "write"])]),
                    Service("00010203-0405-0607-0809-0a0b0c0d1911",
                            [Char("00010203-0405-0607-0809-0a0b0c0d2b12", ["read", "write-without-response"])])]

        async def start_notify(self, uuid, cb):
            self.cbs[uuid] = cb

        async def write_gatt_char(self, uuid, data, response=False):
            assert len(data) <= 20, "zu großes BLE-Paket"
            assert not uuid.startswith("00010203"), "OTA-Dienst darf nie beschrieben werden"
            if uuid == self.u.format("ff02"):
                if response and len(data) == 20:
                    LINK["mit_bestaetigung"] += 1
                if self.BAUD["jetzt"] == 115200:
                    os.write(self.slave, bytes(data))
                else:
                    self._notify("ff01", b"\xe8")  # falsche Baudrate: Funkgerät versteht nichts
            elif uuid == self.u.format("ff22"):
                cmd = bytes(data).decode().strip()
                if cmd == "AT+NAME?":
                    self._notify("ff21", b"+NAME: TIDRADIO BluetoothProg\r\n")
                    self._notify("ff21", b"OK\r\n")
                elif cmd == "AT+BAUD?":
                    self._notify("ff21", f"+BAUD: {self.BAUD['jetzt']}bps\r\n".encode())
                elif cmd.startswith("AT+BAUD=") and cmd[8:] in self.CODES:
                    self.BAUD["neu"] = self.CODES[cmd[8:]]
                    self._notify("ff21", b"OK\r\n")
                elif cmd == "AT+RST":
                    self._notify("ff21", b"OK\r\n")
                    if self.BAUD["neu"]:
                        self.BAUD["jetzt"] = self.BAUD["neu"]
                    self.is_connected = False
                else:
                    self._notify("ff21", b"ERROR\r\n")

        async def disconnect(self):
            self.is_connected = False

    async def discover(timeout=5):
        return [types.SimpleNamespace(address="AA:BB:CC:DD:EE:FF", name="TIDRADIO KIT")]

    install_fake_bleak.Client = Client
    mod = types.ModuleType("bleak")
    mod.BleakClient = Client
    mod.BleakScanner = types.SimpleNamespace(discover=discover)
    sys.modules["bleak"] = mod
    _ = asyncio


def flash_via_fake_ble(bf_path: Path) -> None:
    import tempfile

    import n8_ble

    os.environ["N8_FLASHER_CACHE"] = tempfile.mkdtemp()
    found = n8_ble.scan(0.1)
    assert found[0][1] == "TIDRADIO KIT"
    port = "ble:" + found[0][0]

    # 1) Wie bei Daniel: Adapter steht auf 9600, BlueZ meldet doppelt. „Verbindung prüfen“ stellt per
    #    AT-Befehl auf 115200 um, filtert die Doppel und erkennt die Werks-Firmware über FF02/FF01.
    werk_mem = bytearray(b"\x00" * K.MEM_TOTAL)
    werk_mem[:K.CHAN_BYTES] = _fake_channels(7)  # viele leere Kanäle = gleiche 20-Byte-Pakete hintereinander
    FAKE["factory"] = lambda fd: FakeWerk(fd, werk_mem)
    lines = []
    assert K.probe(port, log=lines.append) == "werk", "\n".join(lines)
    text = "\n".join(lines)
    assert "umgestellt von 9600" in text and "doppelte Meldungen gefiltert" in text, text
    assert "ff02" in text and n8_ble.saved_channel(found[0][0]) is None, text
    print("ok  Bluetooth wie TD-BL-1: Baudrate 9600 → 115200 per AT gestellt, Doppelmeldungen gefiltert")
    # 2) Sichern über Bluetooth: Kanalspeicher Byte für Byte gleich (trotz doppelter Meldungen)
    mem, _ = K.parse_img(K.backup(port, "werk"))
    assert mem == bytes(werk_mem), "Sicherung über Bluetooth weicht ab"
    img = K.backup(port, "werk")
    werk_mem[:K.CHAN_BYTES] = _fake_channels(8)
    K.restore(port, "werk", img, log=lambda t: None, between=lambda: None)
    assert bytes(werk_mem[:K.CHAN_BYTES]) == mem[:K.CHAN_BYTES], "Zurückspielen über Bluetooth weicht ab"
    print(f"ok  Kanalliste über Bluetooth gesichert und zurückgespielt: {K.used(mem)} Kanäle, Speicher identisch")
    # 3) Ohne doppelte Meldungen geht es genauso
    install_fake_bleak.Client.DUP = False
    mem, _ = K.parse_img(K.backup(port, "werk"))
    assert mem == bytes(werk_mem)
    install_fake_bleak.Client.DUP = True
    FAKE["factory"] = lambda fd: FakeBootloader(fd)
    # 4) Funktest: bei Funkpausen (am Gerät mit Bestätigung) zerschnitten → nichts schreiben
    LINK["pausen"] = True
    holder = {}
    def last(fd):
        holder["fake"] = FakeBootloader(fd)
        return holder["fake"]

    FAKE["factory"] = last
    lines = []
    assert bootloader.bt_flash_test(port, lines.append) == (0, bootloader.BT_TEST_FRAMES), lines
    try:
        bootloader.flash(str(bf_path), port, log=lambda m: None, progress=lambda d, t: None)
        raise AssertionError("hätte abbrechen müssen")
    except RuntimeError as e:
        assert "nicht bestanden" in str(e) and "nichts geschrieben" in str(e), e
    assert bootloader.CMD_UPDATE_DATA_PACKAGES not in holder["fake"].commands, "es wurde etwas angekündigt"
    LINK["pausen"] = False
    print("ok  Bluetooth-Flashtest: bei Funkpausen 0/8 heil, Flashen bricht vor dem ersten Schreiben ab")
    lines = []
    assert bootloader.bt_flash_test(port, lines.append) == (8, 8), lines
    FAKE["factory"] = lambda fd: FakeBootloader(fd)
    LINK["mit_bestaetigung"] = 0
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
    assert LINK["mit_bestaetigung"] == 0, "beim Flashen per Bluetooth muss ohne Bestätigung geschrieben werden"
    print(f"ok  {bf_path.name} über Bluetooth-Nachbau: {l1} Byte, Pakete ≤ 20 Byte")

    # Keine Antwort über Bluetooth: klare Meldung, nichts geschrieben
    FAKE["factory"] = Silent
    bootloader.FRAME_TIMEOUT_S, old = 0.3, bootloader.FRAME_TIMEOUT_S
    try:
        bootloader.flash(str(bf_path), "ble:" + found[0][0], log=lambda m: None, progress=lambda d, t: None)
        raise AssertionError("hätte scheitern müssen")
    except RuntimeError as e:
        assert "unverändert" in str(e) and "gar nichts zurück" in str(e), e
    finally:
        FAKE["factory"] = lambda fd: FakeBootloader(fd)
        bootloader.FRAME_TIMEOUT_S = old
    print("ok  Bluetooth ohne Antwort: klare Meldung, Gerät unverändert")


# --- Kanalliste: nachgebaute Funkgeräte -----------------------------------------------------------
import n8_kanaele as K  # noqa: E402
import cps_proto  # noqa: E402


def _fake_channels(seed: int) -> bytearray:
    import random

    rnd = random.Random(seed)
    mem = bytearray(b"\xff" * K.CHAN_BYTES)
    for n in rnd.sample(range(K.CHANNELS), 40):
        f = rnd.choice([145_500_000, 439_000_000, 446_006_250, 433_500_000]) // 10
        bcd = bytes(((f // 10 ** (2 * i + 1)) % 10) << 4 | (f // 10 ** (2 * i)) % 10 for i in range(4))
        raw = bcd + bcd + struct.pack("<HH", 885, rnd.choice([0, 885, 23])) + bytes([0, 0, n % 3, 0x44, 0, 0, 0, 0])
        raw += f"N8-{n:03d}".encode().ljust(12, b"\xff")
        mem[n * 32:(n + 1) * 32] = raw
    return mem


class FakeWerk(threading.Thread):
    """Werks-Firmware: Klon-Protokoll wie CHIRP (Kennung, Magie, R/W-Blöcke, Verschleierung)."""

    def __init__(self, fd: int, mem: bytearray):
        super().__init__(daemon=True)
        self.fd, self.mem, self.idents, self.writes = fd, mem, 0, 0

    def read(self, n):
        buf = b""
        while len(buf) < n:
            buf += os.read(self.fd, n - len(buf))
        return buf

    def run(self):
        while True:
            c = self.read(1)
            if c == b"P":
                assert b"P" + self.read(15) == K.WERK_IDENT
                self.idents += 1
                os.write(self.fd, b"\x06")
            elif c == b"\x46":
                os.write(self.fd, b"5RHNRF-V0.14\x00\x00\x00\x00")
            elif c == b"\x4d":
                os.write(self.fd, bytes(15))
            elif c == b"S":
                self.read(24)
                os.write(self.fd, b"\x06")
            elif c in (b"R", b"W"):
                addr, ln = struct.unpack(">HB", self.read(3))
                o = K._seg_offset(addr)
                if c == b"R":
                    os.write(self.fd, c + struct.pack(">HB", addr, ln) + K.crypt(bytes(self.mem[o:o + ln])))
                else:
                    self.mem[o:o + ln] = K.crypt(self.read(ln))
                    self.writes += 1
                    os.write(self.fd, b"\x06")


class FakeN8(threading.Thread):
    """N8-K5Plus: Programmier-Schnittstelle (Handshake, A6-Rahmen) mit 1000 Kanälen."""

    def __init__(self, fd: int, chans: bytearray):
        super().__init__(daemon=True)
        self.fd, self.chans, self.writes = fd, chans, 0

    def read(self, n):
        buf = b""
        while len(buf) < n:
            buf += os.read(self.fd, n - len(buf))
        return buf

    def run(self):
        win = b""
        while True:
            win = (win + self.read(1))[-len(cps_proto.HANDSHAKE):]
            if win != cps_proto.HANDSHAKE:
                continue
            win = b""
            os.write(self.fd, b"\x06")
            while True:
                while self.read(1)[0] != cps_proto.HEADER:
                    pass
                head = self.read(5)
                cmd, addr, ln = struct.unpack(">BHH", head)
                data = self.read(ln)
                assert struct.unpack(">H", self.read(2))[0] == cps_proto.crc16_xmodem(head + data)
                if cmd == cps_proto.CMD_READ and addr < 0x8000:
                    out = bytes(self.chans[addr:addr + 32])
                elif cmd == cps_proto.CMD_READ and addr == 0x8000:
                    out = bytes(range(64))
                elif cmd == cps_proto.CMD_READ:
                    out = b"DL0N8" + bytes(11)
                elif cmd == cps_proto.CMD_WRITE:
                    self.chans[addr:addr + 32] = data
                    self.writes += 1
                    out = b""
                else:
                    out = b""
                os.write(self.fd, cps_proto.encode_frame(cmd, addr, out))
                if cmd == cps_proto.CMD_END:
                    break


def test_kanaele() -> None:
    werk_mem = bytearray(b"\x00" * K.MEM_TOTAL)
    werk_mem[:K.CHAN_BYTES] = _fake_channels(1)
    werk_mem[K.CHAN_BYTES:] = bytes((i * 7) & 0xFF for i in range(K.MEM_TOTAL - K.CHAN_BYTES))
    m, s = os.openpty()
    fw = FakeWerk(m, werk_mem)
    fw.start()
    port = os.ttyname(s)

    img = K.backup(port, "werk")
    mem, meta = K.parse_img(img)
    assert mem == bytes(werk_mem) and meta["model"] == "K5-Plus" and meta["rclass"] == "BFK5Plus"
    assert K.used(mem) == 40
    csv_text = K.to_csv(mem)
    assert csv_text.startswith("Location,Name,Frequency") and csv_text.count("\r\n") == 41
    assert K.crypt(K.crypt(bytes(range(256)))) == bytes(range(256))

    # Gerät verändern, dann zurückspielen: Kanäle wie gesichert, Einstellungen bleiben die neuen
    werk_mem[:K.CHAN_BYTES] = _fake_channels(2)
    werk_mem[K.CHAN_BYTES + 5] ^= 0xFF
    settings_now = bytes(werk_mem[K.CHAN_BYTES:])
    K.restore(port, "werk", img, log=lambda t: None, between=lambda: None)
    assert bytes(werk_mem[:K.CHAN_BYTES]) == mem[:K.CHAN_BYTES], "Werk: Kanäle weichen ab"
    assert bytes(werk_mem[K.CHAN_BYTES:]) == settings_now, "Werk: Einstellungen verändert"
    print(f"ok  Kanalliste Werks-Firmware: sichern ({K.used(mem)} Kanäle, CHIRP-Datei) und zurückspielen, "
          f"{fw.writes} Blöcke")

    # N8: gleiche Sicherung zurückspielen (Werk → N8) und wieder sichern
    m2, s2 = os.openpty()
    n8 = FakeN8(m2, _fake_channels(3) + bytearray(0x8000 - K.CHAN_BYTES))
    n8.start()
    port2 = os.ttyname(s2)
    n = K.write_n8(port2, mem, log=lambda t: None)
    assert bytes(n8.chans[:K.CHAN_BYTES]) == mem[:K.CHAN_BYTES], "N8: Kanäle weichen ab"
    img2 = K.backup(port2, "n8")
    mem2, meta2 = K.parse_img(img2)
    assert mem2[:K.CHAN_BYTES] == mem[:K.CHAN_BYTES] and meta2["n8_quelle"] == "n8"
    assert K.write_n8(port2, mem2, log=lambda t: None) == 0
    print(f"ok  Kanalliste N8-K5Plus: zurückspielen ({n} geänderte Plätze), sichern, nichts doppelt geschrieben")

    # Verbindung prüfen: wer antwortet?
    m3, s3 = os.openpty()
    FakeWerk(m3, bytearray(K.MEM_TOTAL)).start()
    assert K.probe(os.ttyname(s3), log=lambda t: None) == "werk"
    m4, s4 = os.openpty()
    FakeN8(m4, bytearray(0x8000)).start()
    assert K.probe(os.ttyname(s4), log=lambda t: None) == "n8"
    m5, s5 = os.openpty()  # niemand am anderen Ende
    assert K.probe(os.ttyname(s5), log=lambda t: None) is None
    print("ok  Verbindung prüfen: Werks-Firmware, N8-K5Plus und „keine Antwort“ werden erkannt")


def test_cps() -> None:
    """Kanallisten-Editor (n8_cps): Kodierung, Vorlagen, Raster, Relais, CSV – ohne Gerät."""
    import n8_cps as P

    # Jeder Subton hin und zurück, Schreibweisen
    for t in P.TONES:
        assert P.tone_decode(P.tone_encode(t)) == t, t
    assert P.norm_tone("88,5 Hz") == "88.5" and P.norm_tone("D23") == "D023N" and P.norm_tone("023I") == "D023I"
    assert P.parse_mhz("145,5") == 145_500_000 and P.parse_mhz("446006250") == 446_006_250

    # Leistung: Werk 0/1/2 = H/L/M, N8 0/1/2 = H/M/L; unbekannte Bits bleiben
    c = P.Channel(rx=145_500_000, power="L", scramble=2)
    assert c.encode("werk")[14] == 0x21 and c.encode("n8")[14] == 2
    raw = bytearray(c.encode("werk"))
    raw[15] |= 0x81
    raw[16:20] = b"\x12\x34\x56\x78"
    d = P.Channel.decode(bytes(raw), "werk")
    assert d.power == "L" and d.scramble == 2 and d.encode("werk") == bytes(raw)

    # Bytes passen zur bisherigen Kanalsicherung (n8_kanaele.decode_channel)
    rep = P.Channel(rx=439_087_500, name="DB0TST")
    rep.set_tx(431_487_500)
    rep.tone_tx = "67.0"
    m = K.decode_channel(rep.encode("werk"))
    assert (m["freq"], m["duplex"], m["offset"], m["tmode"], m["rtone"], m["name"]) == \
        (439_087_500, "-", 7_600_000, "Tone", 67.0, "DB0TST")
    assert K.decode_channel(P.Channel(rx=446_006_250, duplex="off").encode())["duplex"] == "off"

    # Vorlagen, Datei, Ziel-Firmware wechseln, CSV
    cp = P.Codeplug(layout="werk")
    n = 0
    for key in P.TEMPLATES:
        n += len(cp.place(P.template(key)))
    assert cp.used() == n and n > 150
    assert {c.rx for c in P.template("pmr446")} == {446_006_250 + i * 12_500 for i in range(16)}
    assert all(c.tx == c.rx and c.narrow and c.power == "L" for c in P.template("freenet") + P.template("pmr446"))
    assert all(c.tx is None for c in P.template("seefunk"))
    pmr = P.template("pmr446")[3]
    assert any("CE+PMR/FN" in t for t in P.check(pmr))
    off = pmr.copy()
    off.rx += 6_250
    assert any("nicht auf einem PMR" in t for t in P.check(off))
    dup = pmr.copy()
    dup.duplex, dup.offset = "+", 12_500
    assert any("nur simplex" in t for t in P.check(dup))
    assert P.template("relais70")[0].tx == 431_050_000
    cp.channels[0].power = "M"
    img = cp.to_img()
    back = P.Codeplug.from_img(img)
    assert back.layout == "werk" and back.to_mem() == cp.to_mem() and back.channels[0].power == "M"
    assert img[:K.MEM_TOTAL][K.CHAN_BYTES:] == cp.mem[K.CHAN_BYTES:], "Einstellungen verändert"
    conv = K.convert_layout(cp.to_mem(), "werk", "n8")
    assert conv[14] == 1 and K.convert_layout(conv, "n8", "werk") == cp.to_mem()
    back.set_layout("n8")
    assert back.to_mem()[14] == 1 and P.Codeplug.from_img(back.to_img()).channels[0].power == "M"
    rows = P.csv_to_channels(cp.to_csv())
    assert len(rows) == n
    for (slot, a), b in zip(rows, [c for c in cp.channels if c]):
        assert (a.rx, a.tx, a.tone_tx, a.tone_rx, a.name, a.narrow, a.scan, a.power) == \
            (b.rx, b.tx, b.tone_tx, b.tone_rx, b.name, b.narrow, b.scan, b.power), (a, b)

    # Sortieren, Lücken, Doppelte, Prüfung
    cp.channels[300] = cp.channels[0].copy()
    assert any(0 in g and 300 in g for g in cp.duplicates())
    cp.compact()
    assert cp.channels[cp.used() - 1] and cp.channels[cp.used()] is None
    cp.sort("freq")
    fs = [c.rx for c in cp.channels if c]
    assert fs == sorted(fs)
    bad = P.Channel(rx=156_800_000)
    assert any("gesperrt" in t for t in P.check(bad)) and not P.check(P.template("relais2m")[0])

    # Raster und Bandplan
    r = P.raster(144_000_000, 146_000_000, 25_000, "R", "-", 600_000)
    assert len(r) == 81 and r[-1].rx == 146_000_000 and r[0].tx == 143_400_000 and r[0].name == "R1"
    assert len(P.raster(118_000_000, 118_100_000, 8_333)) == 13

    # Relais: Locator, Entfernung, OpenStreetMap, repeatermap.de, Tabelle
    lat, lon = P.locator_to_latlon("JO31OK")
    assert P.latlon_to_locator(lat, lon) == "JO31OK"
    assert abs(P.distance_km((52.52, 13.405), (48.137, 11.575)) - 504) < 3
    osm = {"elements": [
        {"type": "node", "lat": 51.45, "lon": 7.25, "tags": {
            "communication:amateur_radio:repeater": "yes", "communication:amateur_radio:callsign": "DB0TA",
            "communication:amateur_radio:repeater:frequency_out": "145712500",
            "communication:amateur_radio:repeater:shift": "-600000",
            "communication:amateur_radio:repeater:ctcss": "71.9"}},
        {"type": "way", "center": {"lat": 51.6, "lon": 7.1}, "tags": {
            "communication:amateur_radio:callsign": "DB0TB",
            "communication:amateur_radio:repeater:frequency_out": "439.1875 MHz"}},
        {"type": "node", "lat": 51.4, "lon": 7.2, "tags": {
            "communication:amateur_radio:callsign": "DB0TC", "communication:amateur_radio:dmr": "yes",
            "communication:amateur_radio:repeater:frequency_out": "439.4"}},
        {"type": "node", "lat": 53.5, "lon": 10.0, "tags": {
            "communication:amateur_radio:callsign": "DB0TD",
            "communication:amateur_radio:repeater:frequency_out": "145.6"}}]}
    reps = P.filter_repeaters(P.parse_osm(json.dumps(osm)), (lat, lon), 50)
    assert [x.call for x in reps] == ["DB0TA", "DB0TB"], reps
    ch = reps[1].to_channel()
    assert ch.rx == 439_187_500 and ch.tx == 431_587_500 and "DB0TB" in ch.comment
    ch = reps[0].to_channel("call", tone_rx=True)
    assert ch.tx == 145_112_500 and ch.tone_tx == ch.tone_rx == "71.9"
    page = ('<table><tr><th>Rufzeichen</th><th>RX (MHz)</th><th>TX (MHz)</th><th>Mode</th><th>QTH</th>'
            '<th>Locator</th><th>Entfernung (km)</th><th>Karte</th></tr>'
            '<tr><td><a href="detail.php?callsign=DB0RM">DB0RM</a></td><td>145.08750</td><td>145.68750</td><td>FM</td>'
            '<td>K&ouml;ln</td><td>JO31OK</td><td>3.2</td><td><a href="index.php#12/51.44/7.21">x</a></td></tr>'
            '<tr><td>DB0DM</td><td>431.5</td><td>439.1</td><td>DMR</td><td>X</td><td>JO31OK</td><td>1</td><td></td></tr>'
            '</table>')
    rm = P.parse_repeatermap_search(page)
    assert len(rm) == 1 and rm[0].out == 145_687_500 and rm[0].shift == -600_000 and rm[0].lat == 51.44, rm
    assert rm[0].city == "Köln"
    det = ('<table><tr><th>TX (MHz)</th><th>RX (MHz)</th><th>Offset</th><th>Mode</th><th>Modus-Details</th>'
           '<th>Bemerkungen</th></tr><tr><td>145.68750</td><td>145.08750</td><td>-0.60000</td><td>FM</td>'
           '<td>—</td><td>CTCSS 88,5 Hz, Tonruf 1750 Hz</td></tr></table>')
    assert P.parse_repeatermap_detail(det) == {145_687_500: "88.5"}
    assert P.tone_from_text("1750 Hz") == "" and P.repeatermap_locator("jo41or") == "JO41OR"
    tab = P.parse_repeater_csv("Rufzeichen;QRG;Ablage;CTCSS;Ort;Locator\nDB0CSV;439,2125;-7,6;123,0;Ort;JO31OK\n")
    assert tab[0].input == 431_612_500 and tab[0].ctcss == "123.0"
    assert P.parse_repeater_csv(P.repeater_csv(reps))[0].call == "DB0TA"
    print(f"ok  Kanal-Editor: {len(P.TONES)} Subtöne, {len(P.TEMPLATES)} Frequenzlisten ({n} Kanäle), "
          f"{len(P.BANDLIST)} Bänder, Relais aus OSM/repeatermap.de/CSV, Werk↔N8-Leistung")


def main() -> int:
    files = [Path(p) for p in sys.argv[1:]] or sorted((HERE.parent.parent / "build/out").glob("*.BF"))
    if not files:
        print("keine .BF-Dateien – erst tools/build.sh")
        return 1
    for f in files:
        flash_via_fake(f)
    flash_rejects(files[0])
    flash_lost_acks(files[0])
    test_kanaele()
    test_cps()
    install_fake_bleak()
    flash_via_fake_ble(files[0])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
