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
    flash_rejects(files[0])
    flash_lost_acks(files[0])
    test_kanaele()
    install_fake_bleak()
    flash_via_fake_ble(files[0])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
