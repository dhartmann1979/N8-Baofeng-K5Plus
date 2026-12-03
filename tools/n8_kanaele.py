#!/usr/bin/env python3
"""Kanalliste des K5Plus sichern und zurückspielen – mit Werks-Firmware und mit N8-K5Plus.

Die Sicherung ist eine **CHIRP-Datei** (`.img`, Modell *Baofeng K5-Plus*): CHIRP öffnet sie direkt,
und der N8-Flasher spielt sie wieder auf. Dazu kann eine Tabelle im CSV-Format von CHIRP
geschrieben werden (zum Ansehen, Bearbeiten und Importieren in CHIRP).

* **Werks-Firmware** spricht das Klon-Protokoll, das CHIRP für den K5-Plus nutzt
  (Treiber `baofeng_uv17Pro.py`, Klasse `BFK5Plus`): Kennung `PROGRAMBFNORMALU`, Blöcke zu 64 Byte,
  leichte XOR-Verschleierung. Abläufe, Tabellen und Bereiche sind von dort übernommen (GPL).
* **N8-K5Plus** spricht die eigene Programmier-Schnittstelle (`cps_proto.py`). Ein Kanal hat dort
  dieselben 32 Byte wie in der Werks-Firmware – deshalb passt eine Sicherung zu beiden.

Zurückgespielt wird nur die **Kanalliste** (1000 Speicherplätze). Einstellungen des Geräts bleiben,
wie sie sind: Bei der Werks-Firmware werden sie vorher vom Gerät gelesen und unverändert
mitgeschrieben, bei N8 werden nur Kanäle geschrieben, die sich unterscheiden.

  python3 tools/n8_kanaele.py sichern  <Anschluss> werk|n8 <Datei.img>
  python3 tools/n8_kanaele.py zurueck  <Anschluss> werk|n8 <Datei.img>
  python3 tools/n8_kanaele.py csv      <Datei.img> <Datei.csv>
"""
from __future__ import annotations

import base64
import csv
import io
import json
import struct
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

CHANNELS = 1000
CHAN_SIZE = 32
CHAN_BYTES = CHANNELS * CHAN_SIZE  # 0x7D00

# Bereiche des Geräte-Speichers (Adresse, Länge) – in dieser Reihenfolge liegen sie in der .img
SEGMENTS = [(0x0000, 0x8040), (0x9000, 0x0040), (0xA000, 0x02C0), (0xD000, 0x0040)]
MEM_TOTAL = sum(n for _, n in SEGMENTS)  # 0x8380
BLOCK = 0x40

# CHIRP-Bildformat (chirp_common.FileBackedRadio)
IMG_MAGIC = b"\x00\xffchirp\xeeimg\x00\x01"
IMG_META = {"rclass": "BFK5Plus", "vendor": "Baofeng", "model": "K5-Plus", "variant": "",
            "chirp_version": "py3dev"}
ACCEPT_MODELS = {("Baofeng", "K5-Plus"), ("Baofeng", "5RM")}

# Werks-Firmware (CHIRP baofeng_uv17Pro.py, UV17Pro/BF5RM/BFK5Plus)
WERK_IDENT = b"PROGRAMBFNORMALU"
WERK_MAGICS = [(b"\x46", 16), (b"\x4d", 15),
               (b"\x53\x45\x4E\x44\x21\x05\x0D\x01\x01\x01\x04\x11\x08\x05"
                b"\x0D\x0D\x01\x11\x0F\x09\x12\x09\x10\x04\x00", 1)]
WERK_SYMBOL = b"CO 7"  # tblEncrySymbol[1]
WERK_BAUD = 115200
ACK = 0x06

# Für die Tabelle (CHIRP BF5RM)
DTCS_CODES = tuple(sorted((
    23, 25, 26, 31, 32, 36, 43, 47, 51, 53, 54, 65, 71, 72, 73, 74, 114, 115, 116, 122, 125, 131,
    132, 134, 143, 145, 152, 155, 156, 162, 165, 172, 174, 205, 212, 223, 225, 226, 243, 244, 245,
    246, 251, 252, 255, 261, 263, 265, 266, 271, 274, 306, 311, 315, 325, 331, 332, 343, 346, 351,
    356, 364, 365, 371, 411, 412, 413, 423, 431, 432, 445, 446, 452, 454, 455, 462, 464, 465, 466,
    503, 506, 516, 523, 526, 532, 546, 565, 606, 612, 624, 627, 631, 632, 654, 662, 664, 703, 712,
    723, 731, 732, 734, 743, 754, 645)))
POWERS = ["8.0W", "1.0W", "5.0W"]  # High, Low, Medium
BANDS = [(108_000_000, 135_999_999), (136_000_000, 174_000_000), (200_000_000, 260_000_000),
         (400_000_000, 520_000_000), (350_000_000, 390_000_000)]
AIRBAND = BANDS[0]
CSV_HEADER = ["Location", "Name", "Frequency", "Duplex", "Offset", "Tone", "rToneFreq", "cToneFreq",
              "DtcsCode", "DtcsPolarity", "RxDtcsCode", "CrossMode", "Mode", "TStep", "Skip", "Power",
              "Comment", "URCALL", "RPT1CALL", "RPT2CALL", "DVCODE"]


class KanalFehler(RuntimeError):
    pass


# --- Datei ---------------------------------------------------------------------------------------
def make_img(mem: bytes, quelle: str) -> bytes:
    if len(mem) != MEM_TOTAL:
        raise KanalFehler(f"Speicherabbild hat {len(mem)} statt {MEM_TOTAL} Byte")
    meta = dict(IMG_META, n8_quelle=quelle, n8_zeit=time.strftime("%Y-%m-%d %H:%M"))
    return bytes(mem) + IMG_MAGIC + base64.b64encode(json.dumps(meta).encode())


def parse_img(data: bytes) -> tuple[bytes, dict]:
    meta = {}
    if IMG_MAGIC in data:
        i = data.index(IMG_MAGIC)
        try:
            meta = json.loads(base64.b64decode(data[i + len(IMG_MAGIC):]).decode())
        except ValueError:
            meta = {}
        data = data[:i]
    if len(data) != MEM_TOTAL:
        raise KanalFehler(f"Keine K5Plus-Sicherung: {len(data)} Byte statt {MEM_TOTAL}.")
    if meta and (meta.get("vendor"), meta.get("model")) not in ACCEPT_MODELS:
        raise KanalFehler(f"CHIRP-Datei für {meta.get('vendor')} {meta.get('model')} – passt nicht zum K5Plus.")
    return bytes(data), meta


def channels_of(mem: bytes) -> list[bytes]:
    return [mem[i * CHAN_SIZE:(i + 1) * CHAN_SIZE] for i in range(CHANNELS)]


def used(mem: bytes) -> int:
    return sum(1 for c in channels_of(mem) if c[0] != 0xFF)


# --- Tabelle (CHIRP-CSV) -------------------------------------------------------------------------
def _bcd(b: bytes) -> int:
    v = 0
    for x in reversed(b):
        v = v * 100 + (x >> 4) * 10 + (x & 0x0F)
    return v


def _tone(v: int):
    if v in (0, 0xFFFF):
        return None, 0, "N"
    if v >= 0x0258:
        return "Tone", v / 10.0, "N"
    if v > 0x69:
        return "DTCS", DTCS_CODES[(v - 0x6A) % len(DTCS_CODES)], "R"
    return "DTCS", DTCS_CODES[(v - 1) % len(DTCS_CODES)], "N"


def _in(f: int, band) -> bool:
    return band[0] <= f <= band[1]


def decode_channel(raw: bytes) -> dict | None:
    if raw[0] == 0xFF:
        return None
    freq = _bcd(raw[0:4]) * 10
    m = {"freq": freq, "duplex": "", "offset": 0, "tmode": "", "rtone": 88.5, "ctone": 88.5,
         "dtcs": 23, "rx_dtcs": 23, "pol": "NN", "cross": "Tone->Tone"}
    if raw[4:8] == b"\xff\xff\xff\xff":
        m["duplex"] = "off"
    else:
        tx = _bcd(raw[4:8]) * 10
        if tx != freq:
            if not any(_in(freq, b) and _in(tx, b) for b in BANDS):
                m["duplex"], m["offset"] = "split", tx
            else:
                m["duplex"], m["offset"] = ("+" if tx > freq else "-"), abs(tx - freq)
    rxt = struct.unpack("<H", raw[8:10])[0]
    txt = struct.unpack("<H", raw[10:12])[0]
    (tm, tv, tp), (rm, rv, rp) = _tone(txt), _tone(rxt)
    m["pol"] = tp + rp
    if not tm and not rm:
        pass
    elif tm == "Tone" and not rm:
        m["tmode"], m["rtone"] = "Tone", tv
    elif tm == rm == "Tone" and tv == rv:
        m["tmode"], m["ctone"] = "TSQL", tv
    elif tm == rm == "DTCS" and tv == rv:
        m["tmode"], m["dtcs"] = "DTCS", tv
    else:
        m["tmode"], m["cross"] = "Cross", f"{tm or ''}->{rm or ''}"
        if tm == "Tone":
            m["rtone"] = tv
        elif tm == "DTCS":
            m["dtcs"] = tv
        if rm == "Tone":
            m["ctone"] = rv
        elif rm == "DTCS":
            m["rx_dtcs"] = rv
    m["skip"] = "" if raw[15] & 0x04 else "S"
    m["power"] = POWERS[raw[14] & 0x03] if (raw[14] & 0x03) < len(POWERS) else POWERS[0]
    m["mode"] = "AM" if _in(freq, AIRBAND) else ("NFM" if raw[15] & 0x40 else "FM")
    name = raw[20:32].split(b"\xff")[0].split(b"\x00")[0]
    try:
        m["name"] = name.decode("gb2312").strip()
    except UnicodeDecodeError:
        m["name"] = name.decode("latin-1").strip()
    return m


def _mhz(hz: int) -> str:
    return f"{hz / 1e6:.6f}"


def to_csv(mem: bytes) -> str:
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\r\n")
    w.writerow(CSV_HEADER)
    for i, raw in enumerate(channels_of(mem)):
        m = decode_channel(raw)
        if not m:
            continue
        w.writerow([i + 1, m["name"], _mhz(m["freq"]), m["duplex"], _mhz(m["offset"]), m["tmode"],
                    f"{m['rtone']:.1f}", f"{m['ctone']:.1f}", f"{m['dtcs']:03d}", m["pol"],
                    f"{m['rx_dtcs']:03d}", m["cross"], m["mode"], "5.00", m["skip"], m["power"],
                    "", "", "", "", ""])
    return out.getvalue()


def summary(mem: bytes, limit: int = 8) -> list[str]:
    lines = []
    for i, raw in enumerate(channels_of(mem)):
        m = decode_channel(raw)
        if m:
            lines.append(f"  {i + 1:4d}  {m['freq'] / 1e6:10.5f} MHz  {m['name']}")
            if len(lines) >= limit:
                break
    return lines


# --- Anschluss -----------------------------------------------------------------------------------
def _open(port: str, baud: int, timeout: float):
    import n8_ble

    return n8_ble.open_port(port, baudrate=baud, timeout=timeout)


def _read_exact(ser, n: int, timeout: float = 2.0) -> bytes:
    deadline = time.monotonic() + timeout
    buf = bytearray()
    while len(buf) < n and time.monotonic() < deadline:
        chunk = ser.read(n - len(buf))
        if chunk:
            buf += chunk
    return bytes(buf)


def crypt(data: bytes, sym: bytes = WERK_SYMBOL) -> bytes:
    """Die Verschleierung der Werks-Firmware (beidseitig gleich)."""
    out = bytearray()
    for i, b in enumerate(data):
        s = sym[i % 4]
        if s != 32 and b not in (0, 255, s, s ^ 255):
            out.append(b ^ s)
        else:
            out.append(b)
    return bytes(out)


class WerkSession:
    """Klon-Protokoll der Werks-Firmware (wie CHIRP, Modell K5-Plus)."""

    def __init__(self, port: str):
        self.ser = _open(port, WERK_BAUD, 0.05)
        try:
            self._ident()
        except Exception:
            self.ser.close()
            raise

    def _ident(self) -> None:
        for _ in range(3):
            self.ser.reset_input_buffer()
            self.ser.write(WERK_IDENT)
            ack = _read_exact(self.ser, 1, 1.5)
            if ack == bytes([ACK]):
                for magic, n in WERK_MAGICS:
                    self.ser.write(magic)
                    if len(_read_exact(self.ser, n, 2.0)) != n:
                        raise KanalFehler("Gerät antwortet nicht vollständig auf die Anmeldung.")
                return
        raise KanalFehler("Keine Antwort von der Werks-Firmware – Gerät eingeschaltet (normal, nicht im "
                          "Flash-Modus)? Richtiger Anschluss? Läuft vielleicht N8-K5Plus?")

    def read(self, addr: int) -> bytes:
        self.ser.write(b"R" + struct.pack(">HB", addr, BLOCK))
        d = _read_exact(self.ser, BLOCK + 4)
        if len(d) != BLOCK + 4:
            raise KanalFehler(f"Lesen bei 0x{addr:04X}: keine vollständige Antwort.")
        return crypt(d[4:])

    def write(self, addr: int, data: bytes) -> None:
        self.ser.write(b"W" + struct.pack(">HB", addr, BLOCK) + crypt(data))
        if _read_exact(self.ser, 1) != bytes([ACK]):
            raise KanalFehler(f"Schreiben bei 0x{addr:04X}: Gerät hat nicht bestätigt.")

    def close(self) -> None:
        self.ser.close()


def _blocks():
    for start, size in SEGMENTS:
        for addr in range(start, start + size, BLOCK):
            yield addr


def read_werk(port: str, progress=None) -> bytes:
    s = WerkSession(port)
    try:
        total = MEM_TOTAL // BLOCK
        out = bytearray()
        for i, addr in enumerate(_blocks()):
            out += s.read(addr)
            if progress:
                progress(i + 1, total)
        return bytes(out)
    finally:
        s.close()


def write_werk(port: str, mem: bytes, progress=None) -> None:
    s = WerkSession(port)
    try:
        total = MEM_TOTAL // BLOCK
        for i, addr in enumerate(_blocks()):
            off = i * BLOCK
            s.write(addr, mem[off:off + BLOCK])
            if progress:
                progress(i + 1, total)
    finally:
        s.close()


# N8-K5Plus (cps_proto) --------------------------------------------------------------------------
N8_VFO = 0x8000
N8_CONTACTS = 0xA020
N8_CONTACT_SIZE = 16
N8_CONTACT_COUNT = 20


def _seg_offset(addr: int) -> int:
    off = 0
    for start, size in SEGMENTS:
        if start <= addr < start + size:
            return off + addr - start
        off += size
    raise ValueError(hex(addr))


def read_n8(port: str, progress=None) -> bytes:
    import cps_proto

    mem = bytearray(b"\xff" * MEM_TOTAL)
    # Einstellungen der Werks-Firmware gibt es bei N8 nicht: neutral mit 0 füllen, damit CHIRP sie liest
    for start, size in SEGMENTS[1:2] + SEGMENTS[3:]:
        o = _seg_offset(start)
        mem[o:o + size] = bytes(size)
    total = CHANNELS + 1 + N8_CONTACT_COUNT
    with cps_proto.CpsSession(port) as s:
        for n in range(CHANNELS):
            _, _, data = s.send(cps_proto.CMD_READ, n * CHAN_SIZE)
            if len(data) != CHAN_SIZE:
                raise KanalFehler(f"Kanal {n + 1}: {len(data)} statt {CHAN_SIZE} Byte")
            mem[n * CHAN_SIZE:(n + 1) * CHAN_SIZE] = data
            if progress:
                progress(n + 1, total)
        _, _, vfo = s.send(cps_proto.CMD_READ, N8_VFO)
        o = _seg_offset(N8_VFO)
        mem[o:o + len(vfo[:0x40])] = vfo[:0x40]
        for i in range(N8_CONTACT_COUNT):
            a = N8_CONTACTS + i * N8_CONTACT_SIZE
            _, _, c = s.send(cps_proto.CMD_READ, a)
            o = _seg_offset(a)
            mem[o:o + N8_CONTACT_SIZE] = c[:N8_CONTACT_SIZE].ljust(N8_CONTACT_SIZE, b"\xff")
            if progress:
                progress(CHANNELS + 2 + i, total)
    return bytes(mem)


def write_n8(port: str, mem: bytes, progress=None, log=print) -> int:
    """Schreibt nur Kanäle, die sich vom Gerät unterscheiden. Gibt deren Anzahl zurück."""
    import cps_proto

    want = channels_of(mem)
    changed = 0
    with cps_proto.CpsSession(port) as s:
        for n in range(CHANNELS):
            _, _, have = s.send(cps_proto.CMD_READ, n * CHAN_SIZE)
            if have != want[n]:
                s.send(cps_proto.CMD_WRITE, n * CHAN_SIZE, want[n])
                changed += 1
            if progress:
                progress(n + 1, CHANNELS)
    log(f"{changed} von {CHANNELS} Speicherplätzen geändert, die übrigen waren schon gleich.")
    return changed


# --- Verbindung prüfen ---------------------------------------------------------------------------
def _collect(ser, seconds: float) -> bytes:
    deadline = time.monotonic() + seconds
    buf = bytearray()
    while time.monotonic() < deadline:
        chunk = ser.read(64)
        if chunk:
            buf += chunk
            if buf[:1] == bytes([ACK]):
                break
    return bytes(buf)


def probe(port: str, log=print) -> str | None:
    """Fragt im Normalbetrieb, welche Firmware antwortet – nur Anmeldung, es wird nichts gelesen oder geschrieben.

    Gibt "werk", "n8" oder None zurück und schreibt Einzelheiten ins Protokoll (bei Bluetooth auch die
    empfangenen Bytes). Bei Bluetooth werden alle Datenkanäle des Adapters probiert und der funktionierende
    gemerkt."""
    import n8_ble

    if n8_ble.is_ble(port):
        return _probe_ble(port, log)
    return _probe_once(_open(port, WERK_BAUD, 0.05), log)


def _probe_ble(port: str, log) -> str | None:
    """Probiert jeden möglichen Datenkanal des Adapters; der funktionierende wird gemerkt."""
    import n8_ble

    addr = port[len(n8_ble.PREFIX):]
    first = n8_ble.BleSerial(port, timeout=0.05)
    if first.adapter:
        # TIDRADIO TD-BL-1: Datenkanal FF02/FF01 ist bekannt, die Baudrate wurde eben per AT-Befehl geprüft
        log(f"  Adapter erkannt: {first.adapter}")
        return _probe_once(first, log)
    try:
        pairs = n8_ble.candidates(first._client.services)
    finally:
        first.close()
    log(f"  {len(pairs)} mögliche Datenkanäle")
    for svc, wr, nt in pairs:
        log(f"Datenkanal schreiben {wr[4:8]} / melden {nt[4:8]}:")
        time.sleep(1.0)
        try:
            ser = n8_ble.BleSerial(port, timeout=0.05, channel=(wr, nt))
        except Exception as e:  # noqa: BLE001
            log(f"  nicht nutzbar: {e}")
            continue
        who = _probe_once(ser, log)
        if who:
            n8_ble.save_channel(addr, wr, nt)
            log(f"  → Dieser Datenkanal funktioniert und wird für {addr} gemerkt.")
            return who
    return None


def _probe_once(ser, log) -> str | None:
    import cps_proto

    try:
        if hasattr(ser, "describe"):
            log(ser.describe())
        answer = None
        for name, hello in (("werk", WERK_IDENT), ("n8", cps_proto.HANDSHAKE)):
            ser.reset_input_buffer()
            ser.write(hello)
            got = _collect(ser, 2.0)
            log(f"  Anmeldung {name}: {('Antwort ' + got[:16].hex(' ')) if got else 'keine Antwort'}")
            if got[:1] == bytes([ACK]):
                answer = name
                if name == "n8":
                    ser.write(cps_proto.encode_frame(cps_proto.CMD_END, 0, b""))  # N8: Sitzung beenden
                break
        if hasattr(ser, "stats"):
            log("  " + ser.stats())
        return answer
    finally:
        ser.close()


# --- Abläufe -------------------------------------------------------------------------------------
def backup(port: str, firmware: str, progress=None) -> bytes:
    mem = read_werk(port, progress) if firmware == "werk" else read_n8(port, progress)
    return make_img(mem, firmware)


def merge_channels(base: bytes, backup_mem: bytes) -> bytes:
    """Kanäle aus der Sicherung, alles andere (Einstellungen) vom Gerät."""
    return backup_mem[:CHAN_BYTES] + base[CHAN_BYTES:]


def convert_layout(mem: bytes, src: str, dst: str) -> bytes:
    """Kanäle von einer Firmware auf die andere umschreiben – unterscheidet sich nur in der Leistung
    (Werk: 1 = Niedrig, 2 = Mittel; N8: 1 = Mittel, 2 = Niedrig)."""
    if src == dst:
        return mem
    import n8_cps

    cp = n8_cps.Codeplug(mem, src)
    cp.set_layout(dst)
    return cp.to_mem()


def restore(port: str, firmware: str, img: bytes, progress=None, log=print, between=None) -> None:
    mem, meta = parse_img(img)
    src = meta.get("n8_layout") or meta.get("n8_quelle") or "werk"
    if src in ("werk", "n8") and src != firmware:
        log(f"Sicherung stammt von {'der Werks-Firmware' if src == 'werk' else 'N8-K5Plus'} – "
            "Leistungsstufen werden umgerechnet.")
        mem = convert_layout(mem, src, firmware)
    if firmware == "n8":
        write_n8(port, mem, progress, log)
        return
    log("Einstellungen vom Gerät lesen …")
    current = read_werk(port, progress)
    merged = merge_channels(current, mem)
    if between:
        between()  # z. B. „Gerät aus- und wieder einschalten“
    log("Kanalliste schreiben …")
    write_werk(port, merged, progress)


def main(argv: list[str]) -> int:
    if len(argv) == 5 and argv[1] == "sichern":
        img = backup(argv[2], argv[3], lambda d, t: print(f"\r{d}/{t}", end=""))
        Path(argv[4]).write_bytes(img)
        print(f"\nGesichert: {argv[4]} ({used(parse_img(img)[0])} belegte Kanäle)")
        return 0
    if len(argv) == 5 and argv[1] == "zurueck":
        restore(argv[2], argv[3], Path(argv[4]).read_bytes(), lambda d, t: print(f"\r{d}/{t}", end=""),
                between=lambda: input("\nGerät aus- und wieder einschalten, dann Enter … "))
        print("\nFertig.")
        return 0
    if len(argv) == 4 and argv[1] == "csv":
        mem, _ = parse_img(Path(argv[2]).read_bytes())
        Path(argv[3]).write_text(to_csv(mem), encoding="utf-8")
        return 0
    print(__doc__)
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
