#!/usr/bin/env python3
"""N8-CPS – Kanallisten-Editor (Codeplug) für das Baofeng K5Plus, ohne Fenster.

Baut auf der Kanalsicherung auf (`n8_kanaele.py`): Eine Codeplug-Datei ist die **CHIRP-Datei**
(`.img`, Modell *Baofeng K5-Plus*). Der Editor ändert nur die 1000 Kanäle zu je 32 Byte ab Adresse
0x0000; alle anderen Bytes (Einstellungen der Werks-Firmware, VFO, Kontakte) bleiben unverändert.
Bits im Kanal, die der Editor nicht kennt, bleiben ebenfalls erhalten.

Kanal (32 Byte, wie Werks-Firmware und N8-K5Plus):
  0–3  RX-Frequenz, BCD (10 Hz)           4–7  TX-Frequenz, BCD (FF FF FF FF = Senden aus)
  8–9  RX-Subton   10–11 TX-Subton        (0 = aus, ≥ 600 = CTCSS in 0,1 Hz, 1–105 DCS normal,
                                           106–210 DCS invertiert; Index in die DCS-Tabelle + 1)
  12   S-Code / ANI-Kontakt   13 PTT-ID   14 Leistung (+ Verschlüsselung Bit 4–5 bei Werk)
  15   Flags: 0x40 schmal (12,5 kHz), 0x08 Sperre bei Belegt (BCL), 0x04 im Suchlauf
  16–19 frei   20–31 Name (12 Zeichen, mit FF aufgefüllt)

Leistung ist die einzige Stelle, an der sich die Firmwares unterscheiden:
  Werks-Firmware (CHIRP BF5RM): 0 = Hoch, 1 = Niedrig, 2 = Mittel
  N8-K5Plus (src/app/convert.rs): 0 = Hoch, 1 = Mittel, 2 = Niedrig
Der Editor hält die Leistung als H/M/L und schreibt sie passend zur gewählten Firmware.

Dazu: Frequenzlisten (Vorlagen), Bandlisten mit Bandplan und Raster-Erzeuger, analoge Relais aus
OpenStreetMap, repeatermap.de (Suche nach QTH-Locator) oder Tabellen (CSV), Prüfung und CSV-Austausch.

  python3 tools/n8_cps.py info     <Datei.img>
  python3 tools/n8_cps.py vorlagen
  python3 tools/n8_cps.py vorlage  <Datei.img> <Vorlage> [ab Platz]     (neue Datei, wenn nicht vorhanden)
  python3 tools/n8_cps.py relais   <Datei.img> <Locator> [Radius km] [ab Platz]   (OpenStreetMap)
  python3 tools/n8_cps.py pruefen  <Datei.img>
  python3 tools/n8_cps.py csv      <Datei.img> <Datei.csv>          (Export, CHIRP-Format)
  python3 tools/n8_cps.py import   <Datei.img> <Datei.csv> [ab Platz]
"""
from __future__ import annotations

import base64
import copy
import csv
import html as _html
import io
import json
import math
import re
import ssl
import struct
import sys
import time
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import n8_kanaele as K  # noqa: E402

CHANNELS = K.CHANNELS
CHAN_SIZE = K.CHAN_SIZE
NAME_LEN = 12

CTCSS = (67.0, 69.3, 71.9, 74.4, 77.0, 79.7, 82.5, 85.4, 88.5, 91.5, 94.8, 97.4, 100.0, 103.5, 107.2,
         110.9, 114.8, 118.8, 123.0, 127.3, 131.8, 136.5, 141.3, 146.2, 151.4, 156.7, 159.8, 162.2, 165.5,
         167.9, 171.3, 173.8, 177.3, 179.9, 183.5, 186.2, 189.9, 192.8, 196.6, 199.5, 203.5, 206.5, 210.7,
         218.1, 225.7, 229.1, 233.6, 241.8, 250.3, 254.1)
DCS = K.DTCS_CODES  # 105 Codes, sortiert – gleiche Tabelle wie src/app/settings.rs
TONES = [""] + [f"{t:.1f}" for t in CTCSS] + [f"D{c:03d}N" for c in DCS] + [f"D{c:03d}I" for c in DCS]

POWER = ("H", "M", "L")
POWER_TEXT = {"H": "Hoch", "M": "Mittel", "L": "Niedrig"}
POWER_RAW = {"werk": {"H": 0, "L": 1, "M": 2}, "n8": {"H": 0, "M": 1, "L": 2}}
PTTID = ("Aus", "Anfang", "Ende", "Beides")
SCRAMBLE = ("Aus", "1", "2", "3")
DUPLEX = ("", "+", "-", "split", "off")
DUPLEX_TEXT = {"": "Simplex", "+": "+ Ablage", "-": "− Ablage", "split": "Getrennt", "off": "Nur Empfang"}
LAYOUTS = {"werk": "Werks-Firmware", "n8": "N8-K5Plus"}

# Empfangsbereiche des Geräts (CHIRP BF5RM) und Senden ab Werk (FLOCK = CE HAM, src/device/radio.rs)
RX_BANDS = [(108_000_000, 135_999_999), (136_000_000, 174_000_000), (200_000_000, 260_000_000),
            (350_000_000, 390_000_000), (400_000_000, 520_000_000)]
AIRBAND = RX_BANDS[0]
TX_CE_HAM = [(144_000_000, 146_000_000), (430_000_000, 440_000_000)]
# Ab Firmware 0.9.2 zusätzlich mit FLOCK = CE+PMR/FN: nur diese Kanalfrequenzen, simplex, schmal, ≤ 0,5 W
PMR_CHANNELS = tuple(446_006_250 + i * 12_500 for i in range(16))
FREENET_CHANNELS = (149_025_000, 149_037_500, 149_050_000, 149_087_500, 149_100_000, 149_112_500)
PMR_FN_CHANNELS = PMR_CHANNELS + FREENET_CHANNELS
PMR_FN_HINT = ("Senden auf PMR/Freenet nur mit FLOCK = CE+PMR/FN (ab Firmware 0.9.2): exakte Kanäle, simplex, "
               "schmal, höchstens 0,5 W, 180 s am Stück. Die Allgemeinzuteilung verlangt eine fest angebrachte "
               "Antenne.")


class CpsFehler(ValueError):
    pass


# ================================================================================================
# Kanal
# ================================================================================================
@dataclass
class Channel:
    rx: int                       # Hz
    name: str = ""
    duplex: str = ""              # "", "+", "-", "split", "off"
    offset: int = 0               # Hz; bei "split" die TX-Frequenz
    tone_tx: str = ""             # "", "88.5", "D023N", "D023I"
    tone_rx: str = ""
    power: str = "H"              # H, M, L
    narrow: bool = False
    scan: bool = True
    bcl: bool = False
    pttid: int = 0
    scode: int = 0
    scramble: int = 0
    comment: str = ""
    raw: bytes = field(default=b"", repr=False)  # unbekannte Bits bleiben erhalten

    # --- Ableitungen --------------------------------------------------------------------------
    @property
    def tx(self) -> int | None:
        if self.duplex == "off":
            return None
        if self.duplex == "split":
            return self.offset
        if self.duplex == "+":
            return self.rx + self.offset
        if self.duplex == "-":
            return self.rx - self.offset
        return self.rx

    @property
    def mode(self) -> str:
        if in_band(self.rx, AIRBAND):
            return "AM"
        return "NFM" if self.narrow else "FM"

    def set_tx(self, tx: int | None) -> None:
        """TX-Frequenz setzen und Ablage daraus ableiten (wie CHIRP)."""
        if tx is None:
            self.duplex, self.offset = "off", 0
        elif tx == self.rx:
            self.duplex, self.offset = "", 0
        elif not any(in_band(self.rx, b) and in_band(tx, b) for b in RX_BANDS):
            self.duplex, self.offset = "split", tx
        else:
            self.duplex, self.offset = ("+" if tx > self.rx else "-"), abs(tx - self.rx)

    def copy(self) -> Channel:
        return copy.copy(self)

    # --- Bytes --------------------------------------------------------------------------------
    @classmethod
    def decode(cls, raw: bytes, layout: str = "werk") -> Channel | None:
        if len(raw) != CHAN_SIZE or raw[0] == 0xFF or raw[:4] == b"\x00\x00\x00\x00":
            return None
        rx = _bcd(raw[0:4]) * 10
        ch = cls(rx=rx, raw=bytes(raw))
        if raw[4:8] == b"\xff\xff\xff\xff":
            ch.set_tx(None)
        else:
            ch.set_tx(_bcd(raw[4:8]) * 10)
        ch.tone_rx = tone_decode(struct.unpack("<H", raw[8:10])[0])
        ch.tone_tx = tone_decode(struct.unpack("<H", raw[10:12])[0])
        ch.scode = raw[12]
        ch.pttid = raw[13] if raw[13] < len(PTTID) else 0
        p = raw[14] if layout == "n8" else raw[14] & 0x03
        ch.power = {v: k for k, v in POWER_RAW[layout].items()}.get(p, "H")
        ch.scramble = (raw[14] >> 4) & 0x03 if layout == "werk" else 0
        ch.narrow = bool(raw[15] & 0x40)
        ch.bcl = bool(raw[15] & 0x08)
        ch.scan = bool(raw[15] & 0x04)
        name = raw[20:32].split(b"\xff")[0].split(b"\x00")[0]
        try:
            ch.name = name.decode("ascii").strip()
        except UnicodeDecodeError:
            try:
                ch.name = name.decode("gb2312").strip()
            except UnicodeDecodeError:
                ch.name = name.decode("latin-1").strip()
        return ch

    def encode(self, layout: str = "werk") -> bytes:
        base = bytearray(self.raw if len(self.raw) == CHAN_SIZE and self.raw[0] != 0xFF
                         else b"\x00" * 16 + b"\xff" * 16)
        base[0:4] = _to_bcd(self.rx // 10)
        tx = self.tx
        base[4:8] = b"\xff\xff\xff\xff" if tx is None else _to_bcd(tx // 10)
        base[8:10] = struct.pack("<H", tone_encode(self.tone_rx))
        base[10:12] = struct.pack("<H", tone_encode(self.tone_tx))
        base[12] = self.scode & 0xFF
        base[13] = self.pttid & 0x03
        p = POWER_RAW[layout].get(self.power, 0)
        if layout == "n8":
            base[14] = p  # N8 liest das ganze Byte
        else:
            base[14] = (base[14] & 0xCC) | ((self.scramble & 0x03) << 4) | p
        f = base[15] & ~(0x40 | 0x08 | 0x04) & 0xFF
        base[15] = f | (0x40 if self.narrow else 0) | (0x08 if self.bcl else 0) | (0x04 if self.scan else 0)
        base[20:32] = name_bytes(self.name)
        return bytes(base)


def _bcd(b: bytes) -> int:
    v = 0
    for x in reversed(b):
        v = v * 100 + (x >> 4) * 10 + (x & 0x0F)
    return v


def _to_bcd(v: int) -> bytes:
    if not 0 <= v <= 99_999_999:
        raise CpsFehler(f"Frequenz {v * 10} Hz nicht darstellbar")
    out = bytearray()
    for _ in range(4):
        d = v % 100
        out.append(((d // 10) << 4) | (d % 10))
        v //= 100
    return bytes(out)


def name_bytes(name: str) -> bytes:
    clean = clean_name(name).encode("ascii")
    return clean.ljust(NAME_LEN, b"\xff")


UMLAUTE = str.maketrans({"ä": "ae", "ö": "oe", "ü": "ue", "Ä": "AE", "Ö": "OE", "Ü": "UE", "ß": "ss"})


def clean_name(name: str) -> str:
    """Nur druckbare ASCII-Zeichen, höchstens 12 (Umlaute werden umschrieben)."""
    s = name.translate(UMLAUTE)
    s = "".join(c if 32 <= ord(c) < 127 else "_" for c in s)
    return s.strip()[:NAME_LEN]


def tone_decode(v: int) -> str:
    if v in (0, 0xFFFF):
        return ""
    if v >= 0x0258:
        return f"{v / 10.0:.1f}"
    if v > 0x69:
        i = v - 0x6A
        return f"D{DCS[i]:03d}I" if i < len(DCS) else ""
    i = v - 1
    return f"D{DCS[i]:03d}N" if 0 <= i < len(DCS) else ""


def tone_encode(t: str) -> int:
    t = norm_tone(t)
    if not t:
        return 0
    if t.startswith("D"):
        code, pol = int(t[1:4]), t[4]
        i = DCS.index(code)
        return i + 1 + (0x69 if pol == "I" else 0)
    return int(round(float(t) * 10))


def norm_tone(t) -> str:
    """Nimmt 88.5, "88,5", "D23", "D023N", "023I", "aus" … und gibt die Schreibweise der Liste zurück."""
    if t is None:
        return ""
    if isinstance(t, (int, float)):
        t = f"{float(t):.1f}"
    s = str(t).strip().upper().replace(",", ".").replace("HZ", "").strip()
    if s in ("", "AUS", "OFF", "NONE", "-", "0", "0.0", "KEIN"):
        return ""
    m = re.fullmatch(r"(?:DCS|D)\s*(\d{1,3})\s*([NIR]?)", s) or re.fullmatch(r"(0\d{2})\s*([NIR]?)", s) \
        or re.fullmatch(r"(\d{3})\s*([NIR])", s)
    if m:
        code, pol = int(m.group(1)), m.group(2) or "N"
        if code not in DCS:
            raise CpsFehler(f"DCS-Code {code:03d} gibt es nicht")
        return f"D{code:03d}{'I' if pol in ('I', 'R') else 'N'}"
    try:
        f = float(s)
    except ValueError:
        raise CpsFehler(f"Subton „{t}“ unbekannt") from None
    best = min(CTCSS, key=lambda c: abs(c - f))
    if abs(best - f) > 0.15:
        raise CpsFehler(f"CTCSS {f:.1f} Hz gibt es nicht")
    return f"{best:.1f}"


def in_band(f: int, band) -> bool:
    return band[0] <= f <= band[1]


def tx_allowed(f: int | None, ranges=TX_CE_HAM) -> bool:
    return f is not None and any(in_band(f, r) for r in ranges)


def mhz(hz: int | None, digits: int = 5) -> str:
    return "" if hz is None else f"{hz / 1e6:.{digits}f}"


def parse_mhz(text) -> int:
    """'145,500' / '145.5' / '145500000' / '145500 kHz' → Hz"""
    s = str(text).strip().lower().replace(",", ".").replace(" ", "")
    if not s:
        raise CpsFehler("Frequenz fehlt")
    mult = None
    for unit, m in (("mhz", 1e6), ("khz", 1e3), ("hz", 1)):
        if s.endswith(unit):
            s, mult = s[: -len(unit)], m
            break
    try:
        v = float(s)
    except ValueError:
        raise CpsFehler(f"„{text}“ ist keine Frequenz") from None
    if mult is None:
        mult = 1e6 if v < 10_000 else (1e3 if v < 10_000_000 else 1)
    hz = int(round(v * mult))
    return int(round(hz / 10.0)) * 10


# ================================================================================================
# Codeplug (Datei)
# ================================================================================================
class Codeplug:
    def __init__(self, mem: bytes | None = None, layout: str = "n8", meta: dict | None = None):
        if mem is None:
            mem = blank_mem()
        if len(mem) != K.MEM_TOTAL:
            raise CpsFehler(f"Speicherabbild hat {len(mem)} statt {K.MEM_TOTAL} Byte")
        self.mem = bytes(mem)
        self.layout = layout if layout in LAYOUTS else "werk"
        self.meta = dict(meta or {})
        self.channels: list[Channel | None] = [
            Channel.decode(raw, self.layout) for raw in K.channels_of(self.mem)]
        for i, c in (self.meta.get("n8_kommentare") or {}).items():
            try:
                ch = self.channels[int(i)]
            except (ValueError, IndexError):
                continue
            if ch:
                ch.comment = str(c)

    # --- Datei --------------------------------------------------------------------------------
    @classmethod
    def from_img(cls, data: bytes, layout: str | None = None) -> Codeplug:
        mem, meta = K.parse_img(data)
        layout = layout or meta.get("n8_layout") or meta.get("n8_quelle") or "werk"
        return cls(mem, layout, meta)

    def to_mem(self) -> bytes:
        out = bytearray(self.mem)
        for i, ch in enumerate(self.channels):
            out[i * CHAN_SIZE:(i + 1) * CHAN_SIZE] = ch.encode(self.layout) if ch else b"\xff" * CHAN_SIZE
        return bytes(out)

    def to_img(self) -> bytes:
        meta = dict(K.IMG_META)
        for k in ("n8_quelle",):
            if k in self.meta:
                meta[k] = self.meta[k]
        meta["n8_layout"] = self.layout
        meta["n8_zeit"] = time.strftime("%Y-%m-%d %H:%M")
        comments = {str(i): c.comment for i, c in enumerate(self.channels) if c and c.comment}
        if comments:
            meta["n8_kommentare"] = comments
        return self.to_mem() + K.IMG_MAGIC + base64.b64encode(json.dumps(meta).encode())

    def set_layout(self, layout: str) -> None:
        """Ziel-Firmware wechseln: Kanäle bleiben gleich (H/M/L), nur die Leistung wird anders kodiert."""
        if layout not in LAYOUTS:
            raise CpsFehler(layout)
        if layout == "n8":
            for c in self.channels:
                if c:
                    c.scramble = 0  # kennt N8 nicht
        self.layout = layout

    # --- Abfragen -----------------------------------------------------------------------------
    def used(self) -> int:
        return sum(1 for c in self.channels if c)

    def free_slots(self, start: int = 0) -> list[int]:
        return [i for i in range(start, CHANNELS) if self.channels[i] is None]

    def place(self, chans: list[Channel], start: int = 0, overwrite: bool = False) -> list[int]:
        """Kanäle ab Platz `start` (0-basiert) einfügen – in freie Plätze oder überschreibend.
        Gibt die belegten Plätze zurück."""
        slots = (list(range(start, min(CHANNELS, start + len(chans)))) if overwrite
                 else self.free_slots(start)[:len(chans)])
        if len(slots) < len(chans):
            raise CpsFehler(f"Nicht genug Platz: {len(chans)} Kanäle, aber nur {len(slots)} freie Plätze "
                            f"ab {start + 1}.")
        for s, c in zip(slots, chans):
            self.channels[s] = c.copy()
        return slots

    def compact(self) -> None:
        full = [c for c in self.channels if c]
        self.channels = full + [None] * (CHANNELS - len(full))

    def sort(self, key: str = "freq", slots: list[int] | None = None) -> None:
        slots = sorted(slots) if slots else [i for i, c in enumerate(self.channels) if c]
        chans = [self.channels[i] for i in slots]
        full = [c for c in chans if c]
        k = {"freq": lambda c: (c.rx, c.name), "name": lambda c: (c.name.lower(), c.rx),
             "ton": lambda c: (c.tone_rx, c.rx)}[key]
        full.sort(key=k)
        ordered = full + [None] * (len(chans) - len(full))
        for i, c in zip(slots, ordered):
            self.channels[i] = c

    def duplicates(self) -> list[list[int]]:
        seen: dict[tuple, list[int]] = {}
        for i, c in enumerate(self.channels):
            if c:
                seen.setdefault((c.rx, c.tx, c.tone_tx, c.tone_rx), []).append(i)
        return [v for v in seen.values() if len(v) > 1]

    def stats(self) -> dict[str, int]:
        out: dict[str, int] = {}
        for c in self.channels:
            if c:
                b = band_of(c.rx)
                out[b] = out.get(b, 0) + 1
        return out

    # --- CSV ----------------------------------------------------------------------------------
    def to_csv(self) -> str:
        return channels_to_csv([(i, c) for i, c in enumerate(self.channels) if c])


def blank_mem() -> bytes:
    mem = bytearray(b"\xff" * K.MEM_TOTAL)
    for start, size in K.SEGMENTS[1:]:
        o = K._seg_offset(start)
        mem[o:o + size] = bytes(size)
    return bytes(mem)


def check(ch: Channel, tx_ranges=TX_CE_HAM) -> list[str]:
    """Hinweise zu einem Kanal (leer = alles gut)."""
    out = []
    if not any(in_band(ch.rx, b) for b in RX_BANDS):
        out.append(f"RX {mhz(ch.rx)} MHz liegt außerhalb der Empfangsbereiche des Geräts")
    tx = ch.tx
    if tx is not None:
        if not any(in_band(tx, b) for b in RX_BANDS):
            out.append(f"TX {mhz(tx)} MHz liegt außerhalb des Geräts")
        elif in_band(tx, (446_000_000, 446_200_000)) or in_band(tx, (149_000_000, 149_125_000)):
            if tx not in PMR_FN_CHANNELS:
                out.append(f"TX {mhz(tx)} MHz liegt nicht auf einem PMR-/Freenet-Kanal – auch mit FLOCK = CE+PMR/FN "
                           "gesperrt")
            elif tx != ch.rx:
                out.append("PMR/Freenet nur simplex (TX = RX) – sonst auch mit FLOCK = CE+PMR/FN gesperrt")
            else:
                out.append("Senden nur mit FLOCK = CE+PMR/FN (sonst gesperrt); Gerät sendet dort schmal mit "
                           "höchstens 0,5 W")
        elif not tx_allowed(tx, tx_ranges):
            out.append(f"TX {mhz(tx)} MHz außerhalb der Amateurfunkbänder – mit FLOCK = CE HAM gesperrt "
                       "(besser „Nur Empfang“)")
    if ch.rx % 2500 and ch.rx % 3125 and ch.rx % 4166:
        out.append("Frequenz liegt auf keinem üblichen Raster (2,5 / 6,25 / 8,33 kHz)")
    if ch.name != clean_name(ch.name):
        out.append("Name wird gekürzt oder enthält Sonderzeichen")
    if ch.mode == "AM" and tx is not None:
        out.append("Flugfunk (AM) – Senden nicht möglich")
    return out


def check_all(cp: Codeplug) -> list[tuple[int, str]]:
    out = []
    for i, c in enumerate(cp.channels):
        if c:
            out += [(i, t) for t in check(c)]
    for group in cp.duplicates():
        nums = ", ".join(str(i + 1) for i in group)
        for i in group[1:]:
            out.append((i, f"doppelt (gleich wie Platz {group[0] + 1}; alle: {nums})"))
    out.sort()
    return out


# ================================================================================================
# CSV (CHIRP-Format, dazu tolerantes Einlesen fremder Tabellen)
# ================================================================================================
def channels_to_csv(items) -> str:
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\r\n")
    w.writerow(K.CSV_HEADER)
    for i, c in items:
        tm, rtone, ctone, dtcs, rxdtcs, pol, cross = chirp_tone(c)
        w.writerow([i + 1, c.name, f"{c.rx / 1e6:.6f}", c.duplex,
                    f"{(c.offset if c.duplex in ('+', '-', 'split') else 0) / 1e6:.6f}", tm,
                    f"{rtone:.1f}", f"{ctone:.1f}", f"{dtcs:03d}", pol, f"{rxdtcs:03d}", cross, c.mode, "5.00",
                    "" if c.scan else "S", {"H": "8.0W", "M": "5.0W", "L": "1.0W"}[c.power], c.comment,
                    "", "", "", ""])
    return out.getvalue()


def chirp_tone(c: Channel):
    """Kanal-Subtöne → CHIRP-Felder (Tone, rToneFreq, cToneFreq, DtcsCode, RxDtcsCode, Polarität, CrossMode)."""
    t, r = c.tone_tx, c.tone_rx
    rtone = ctone = 88.5
    dtcs = rxdtcs = 23
    pol = "NN"

    def kind(x):
        return "" if not x else ("DTCS" if x.startswith("D") else "Tone")

    kt, kr = kind(t), kind(r)
    if kt == "DTCS":
        dtcs = int(t[1:4])
    if kr == "DTCS":
        rxdtcs = int(r[1:4])
    pol = (t[4] if kt == "DTCS" else "N").replace("I", "R") + (r[4] if kr == "DTCS" else "N").replace("I", "R")
    if not kt and not kr:
        return "", rtone, ctone, dtcs, rxdtcs, pol, "Tone->Tone"
    if kt == "Tone" and not kr:
        return "Tone", float(t), ctone, dtcs, rxdtcs, pol, "Tone->Tone"
    if kt == kr == "Tone" and t == r:
        return "TSQL", rtone, float(t), dtcs, rxdtcs, pol, "Tone->Tone"
    if kt == kr == "DTCS" and t[1:4] == r[1:4]:
        return "DTCS", rtone, ctone, dtcs, dtcs, pol, "Tone->Tone"
    if kt == "Tone":
        rtone = float(t)
    if kr == "Tone":
        ctone = float(r)
    return "Cross", rtone, ctone, dtcs, rxdtcs, pol, f"{kt}->{kr}"


def _hdr(row: dict, *names) -> str:
    for n in names:
        for k, v in row.items():
            if k and k.strip().lower() == n:
                return (v or "").strip()
    return ""


def csv_to_channels(text: str) -> list[tuple[int | None, Channel]]:
    """Liest CHIRP-CSV (auch aus anderen Geräten) – Rückgabe (Platz oder None, Kanal)."""
    text = text.lstrip("﻿")
    sample = text[:2000]
    delim = ";" if sample.count(";") > sample.count(",") else ","
    rows = list(csv.DictReader(io.StringIO(text), delimiter=delim))
    out = []
    for row in rows:
        freq = _hdr(row, "frequency", "frequenz", "rx", "qrg", "rx freq", "receive frequency")
        if not freq:
            continue
        try:
            ch = Channel(rx=parse_mhz(freq))
        except CpsFehler:
            continue
        ch.name = clean_name(_hdr(row, "name", "kanalname", "call", "rufzeichen"))
        dup = _hdr(row, "duplex").lower()
        off = _hdr(row, "offset", "ablage", "shift")
        if dup in ("+", "-", "split"):
            ch.duplex = dup
            ch.offset = abs(parse_mhz(off)) if off else 0
            if dup == "split":
                ch.offset = parse_mhz(off)
        elif dup == "off":
            ch.duplex = "off"
        elif _hdr(row, "tx", "tx freq", "transmit frequency"):
            ch.set_tx(parse_mhz(_hdr(row, "tx", "tx freq", "transmit frequency")))
        tm = _hdr(row, "tone")
        pol = (_hdr(row, "dtcspolarity") or "NN").ljust(2, "N")
        rt, ct = _hdr(row, "rtonefreq") or "88.5", _hdr(row, "ctonefreq") or "88.5"
        dc, rdc = _hdr(row, "dtcscode") or "023", _hdr(row, "rxdtcscode") or ""
        rdc = rdc or dc

        def d(code, p):
            return f"D{int(code):03d}{'I' if p == 'R' else 'N'}"

        try:
            if tm == "Tone":
                ch.tone_tx = norm_tone(rt)
            elif tm == "TSQL":
                ch.tone_tx = ch.tone_rx = norm_tone(ct)
            elif tm == "DTCS":
                ch.tone_tx, ch.tone_rx = d(dc, pol[0]), d(dc, pol[1])
            elif tm == "Cross":
                a, _, b = (_hdr(row, "crossmode") or "Tone->Tone").partition("->")
                ch.tone_tx = norm_tone(rt) if a == "Tone" else (d(dc, pol[0]) if a == "DTCS" else "")
                ch.tone_rx = norm_tone(ct) if b == "Tone" else (d(rdc, pol[1]) if b == "DTCS" else "")
            elif _hdr(row, "ctcss", "subton", "tone tx"):
                ch.tone_tx = norm_tone(_hdr(row, "ctcss", "subton", "tone tx"))
        except (CpsFehler, ValueError):
            pass
        mode = _hdr(row, "mode").upper()
        ch.narrow = mode == "NFM"
        ch.scan = _hdr(row, "skip").upper() != "S"
        pw = _hdr(row, "power").upper().replace(",", ".")
        if pw:
            try:
                w = float(pw.rstrip("W"))
                ch.power = "H" if w >= 6 else ("M" if w >= 2.5 else "L")
            except ValueError:
                ch.power = {"HIGH": "H", "MID": "M", "MEDIUM": "M", "LOW": "L"}.get(pw, "H")
        ch.comment = _hdr(row, "comment", "kommentar", "bemerkung")
        loc = _hdr(row, "location", "platz", "nr")
        try:
            slot = int(loc) - 1 if loc else None
        except ValueError:
            slot = None
        out.append((slot, ch))
    return out


# ================================================================================================
# Frequenzlisten (Vorlagen)
# ================================================================================================
def _ch(f_mhz: float, name: str, **kw) -> Channel:
    c = Channel(rx=int(round(f_mhz * 1e6 / 10)) * 10, name=name)
    for k, v in kw.items():
        setattr(c, k, v)
    if c.duplex == "off":
        c.offset = 0
    return c


def _rx_only(**kw):
    return dict(duplex="off", **kw)


def _pmr446():
    return [Channel(rx=f, name=f"PMR {i + 1}", narrow=True, power="L", comment="PMR446 – Senden nur mit "
                    "FLOCK = CE+PMR/FN") for i, f in enumerate(PMR_CHANNELS)]


def _freenet():
    return [Channel(rx=f, name=f"Freenet {i + 1}", narrow=True, power="L", comment="Freenet – Senden nur mit "
                    "FLOCK = CE+PMR/FN") for i, f in enumerate(FREENET_CHANNELS)]


def _lpd():
    return [_ch(433.075 + i * 0.025, f"LPD {i + 1}", **_rx_only(narrow=True)) for i in range(69)]


def _simplex_2m():
    out = []
    for n in range(16, 47):  # V16 … V46: 145,200 … 145,575 MHz
        f = 145.0 + n * 0.0125
        out.append(_ch(f, "S20 Anruf" if n == 40 else f"V{n}", narrow=False))
    return out


def _simplex_70cm():
    out = []
    for n in range(272, 289):  # U272 … U288: 433,400 … 433,600 MHz
        f = 430.0 + n * 0.0125
        out.append(_ch(f, "U280 Anruf" if n == 280 else f"U{n}"))
    return out


def _relais_2m():
    out = []
    for n in range(48, 64):  # RV48 … RV63: Ausgabe 145,600 … 145,7875, Eingabe −600 kHz
        f = 145.0 + n * 0.0125
        out.append(_ch(f, f"RV{n}", duplex="-", offset=600_000))
    return out


def _relais_70cm():
    out = []
    n = 692  # RU692 = 438,650 MHz … RU754 = 439,425 MHz, Eingabe −7,6 MHz (Deutschland)
    while n <= 754:
        out.append(_ch(430.0 + n * 0.0125, f"RU{n}", duplex="-", offset=7_600_000))
        n += 2  # 25-kHz-Raster
    return out


def _anruf():
    return [
        _ch(145.500, "2m Anruf"), _ch(433.500, "70cm Anruf"),
        _ch(144.800, "APRS", **_rx_only()), _ch(145.800, "ISS Sprache", **_rx_only()),
        _ch(145.825, "ISS APRS", **_rx_only()), _ch(437.800, "ISS Relais", duplex="split", offset=145_990_000,
                                                    tone_tx="67.0"),
        _ch(145.575, "Echolink"),
    ]


def _marine():
    simplex = (6, 8, 9, 10, 13, 15, 16, 17, 67, 69, 72, 73, 77)
    out = []
    for n in simplex:
        f = 156.050 + (n - 1) * 0.05 if n < 60 else 156.025 + (n - 60) * 0.05
        out.append(_ch(f, "Kanal 16 Not" if n == 16 else f"Seefunk {n}", **_rx_only()))
    return out


def _flugfunk():
    return [_ch(121.500, "Luft Notfall", **_rx_only()), _ch(123.450, "Luft-Luft", **_rx_only()),
            _ch(122.475, "Segelflug 1", **_rx_only()), _ch(123.500, "Segelflug 2", **_rx_only())]


TEMPLATES: dict[str, tuple[str, callable]] = {
    "anruf": ("Anruf & Satelliten – 2 m/70 cm Anruf, APRS, ISS", _anruf),
    "simplex2m": ("2 m FM-Simplex V16–V46 (12,5-kHz-Raster, S20 = 145,500)", _simplex_2m),
    "simplex70": ("70 cm FM-Simplex U272–U288 (433,400–433,600)", _simplex_70cm),
    "relais2m": ("2 m Relaisraster RV48–RV63 (−600 kHz)", _relais_2m),
    "relais70": ("70 cm Relaisraster RU692–RU754 (−7,6 MHz, Deutschland)", _relais_70cm),
    "pmr446": ("PMR446 – 16 Kanäle, schmal, Niedrig (Senden: FLOCK = CE+PMR/FN)", _pmr446),
    "freenet": ("Freenet – 6 Kanäle (149 MHz), schmal, Niedrig (Senden: FLOCK = CE+PMR/FN)", _freenet),
    "lpd": ("LPD 433 – 69 Kanäle, nur Empfang", _lpd),
    "seefunk": ("Seefunk – Simplexkanäle, nur Empfang", _marine),
    "flugfunk": ("Flugfunk – Notfall, Segelflug (AM), nur Empfang", _flugfunk),
}


def template(key: str) -> list[Channel]:
    if key not in TEMPLATES:
        raise CpsFehler(f"Vorlage „{key}“ gibt es nicht. Vorhanden: {', '.join(TEMPLATES)}")
    return TEMPLATES[key][1]()


# ================================================================================================
# Bandlisten (Bandplan, Raster)
# ================================================================================================
@dataclass
class Band:
    key: str
    name: str
    start: int
    end: int
    step: int
    tx: bool                     # darf ab Werk (FLOCK = CE HAM) senden
    segments: list = field(default_factory=list)  # (von MHz, bis MHz, Nutzung)
    hinweis: str = ""


BANDLIST = [
    Band("2m", "2 m Amateurfunk", 144_000_000, 146_000_000, 12_500, True, [
        (144.000, 144.150, "Telegrafie, EME"), (144.150, 144.400, "SSB, Telegrafie"),
        (144.400, 144.490, "Baken"), (144.500, 144.794, "Digitale Betriebsarten, SSTV"),
        (144.800, 144.800, "APRS"), (144.800, 144.990, "Digital"), (145.200, 145.575, "FM-Simplex V16–V46"),
        (145.500, 145.500, "Anruf S20"), (145.600, 145.7875, "Relais-Ausgaben (−600 kHz)"),
        (145.800, 146.000, "Satelliten")]),
    Band("70cm", "70 cm Amateurfunk", 430_000_000, 440_000_000, 12_500, True, [
        (430.000, 432.000, "Digital, Relais-Eingaben (+7,6 MHz)"), (432.000, 432.100, "Telegrafie, EME"),
        (432.100, 432.400, "SSB, Telegrafie"), (432.400, 432.490, "Baken"), (432.500, 432.975, "Digital"),
        (433.000, 433.375, "Relais-Eingaben (+1,6 MHz)"), (433.400, 433.600, "FM-Simplex U272–U288"),
        (433.500, 433.500, "Anruf"), (434.600, 435.000, "Relais-Ausgaben (−1,6 MHz)"),
        (435.000, 438.000, "Satelliten"), (438.650, 439.425, "Relais-Ausgaben (−7,6 MHz)"),
        (439.800, 440.000, "Digital")]),
    Band("pmr", "PMR446", 446_006_250, 446_193_750, 12_500, False, [(446.00625, 446.19375, "16 Kanäle")],
         PMR_FN_HINT),
    Band("freenet", "Freenet", 149_025_000, 149_112_500, 12_500, False, [(149.025, 149.1125, "6 Kanäle")],
         PMR_FN_HINT),
    Band("lpd", "LPD 433", 433_075_000, 434_775_000, 25_000, False, [(433.075, 434.775, "69 Kanäle")],
         "Liegt im 70-cm-Band; LPD-Kanäle nur empfangen."),
    Band("flug", "Flugfunk (AM)", 118_000_000, 136_975_000, 8_333, False,
         [(118.000, 136.975, "Sprechfunk, 8,33-kHz-Raster"), (121.500, 121.500, "Notfall")], "Nur Empfang, AM."),
    Band("see", "Seefunk", 156_000_000, 162_025_000, 25_000, False, [(156.800, 156.800, "Kanal 16 Not/Anruf")],
         "Nur Empfang."),
]
BANDS = {b.key: b for b in BANDLIST}


def band_of(f: int) -> str:
    for b in BANDLIST:
        if b.start <= f <= b.end:
            return b.name
    if in_band(f, AIRBAND):
        return "Flugfunk (AM)"
    return "Sonstige"


def raster(start: int, end: int, step: int, prefix: str = "", duplex: str = "", offset: int = 0,
           rx_only: bool = False, narrow: bool = False, tone: str = "", limit: int = CHANNELS) -> list[Channel]:
    if step <= 0:
        raise CpsFehler("Schrittweite muss größer als 0 sein")
    if end < start:
        raise CpsFehler("Ende liegt vor dem Anfang")
    n = (end - start) // step + 1
    if n > limit:
        raise CpsFehler(f"Das wären {n} Kanäle – höchstens {limit}.")
    out = []
    for i in range(n):
        f = int(round((start + i * step) / 10.0)) * 10
        name = f"{prefix}{i + 1}" if prefix else f"{f / 1e6:.4f}".rstrip("0").rstrip(".")
        c = Channel(rx=f, name=clean_name(name), narrow=narrow, tone_tx=norm_tone(tone))
        if rx_only:
            c.duplex = "off"
        elif duplex in ("+", "-"):
            c.duplex, c.offset = duplex, offset
        out.append(c)
    return out


# ================================================================================================
# Relais (analog FM)
# ================================================================================================
@dataclass
class Repeater:
    call: str
    out: int                  # Ausgabe des Relais = Empfangsfrequenz am Gerät (Hz)
    shift: int                # Eingabe − Ausgabe (Hz), meist negativ
    ctcss: str = ""
    city: str = ""
    locator: str = ""
    lat: float | None = None
    lon: float | None = None
    mode: str = "FM"
    source: str = ""
    distance: float | None = None
    note: str = ""

    @property
    def input(self) -> int:
        return self.out + self.shift

    def band(self) -> str:
        if 144_000_000 <= self.out <= 148_000_000:
            return "2m"
        return "70cm" if 420_000_000 <= self.out <= 450_000_000 else "?"

    def to_channel(self, name_style: str = "call", tone_rx: bool = False) -> Channel:
        if name_style == "call+ort" and self.city:
            name = f"{self.call} {self.city}"
        elif name_style == "ort" and self.city:
            name = self.city
        else:
            name = self.call
        c = Channel(rx=self.out, name=clean_name(name))
        c.set_tx(self.input)
        c.tone_tx = norm_tone(self.ctcss) if self.ctcss else ""
        c.tone_rx = c.tone_tx if tone_rx else ""
        c.narrow = self.mode.upper() == "NFM"
        bits = [self.call]
        if self.city:
            bits.append(self.city)
        if self.locator:
            bits.append(self.locator)
        if self.distance is not None:
            bits.append(f"{self.distance:.0f} km")
        if self.source:
            bits.append(self.source)
        c.comment = " · ".join(bits)
        return c


def locator_to_latlon(loc: str) -> tuple[float, float]:
    """Maidenhead-Locator (4, 6 oder 8 Stellen) → Mitte des Feldes (Breite, Länge)."""
    s = loc.strip().upper()
    if not re.fullmatch(r"[A-R]{2}\d{2}([A-X]{2}(\d{2})?)?", s):
        raise CpsFehler(f"„{loc}“ ist kein QTH-Locator (z. B. JO31OK)")
    lon = (ord(s[0]) - 65) * 20 - 180
    lat = (ord(s[1]) - 65) * 10 - 90
    lon += int(s[2]) * 2
    lat += int(s[3])
    w, h = 2.0, 1.0
    if len(s) >= 6:
        w, h = w / 24, h / 24
        lon += (ord(s[4]) - 65) * w
        lat += (ord(s[5]) - 65) * h
    if len(s) == 8:
        w, h = w / 10, h / 10
        lon += int(s[6]) * w
        lat += int(s[7]) * h
    return lat + h / 2, lon + w / 2


def latlon_to_locator(lat: float, lon: float) -> str:
    lon += 180
    lat += 90
    a = chr(65 + int(lon // 20)) + chr(65 + int(lat // 10))
    lon %= 20
    lat %= 10
    b = f"{int(lon // 2)}{int(lat // 1)}"
    lon %= 2
    lat %= 1
    c = chr(65 + int(lon / (2 / 24))) + chr(65 + int(lat / (1 / 24)))
    return a + b + c


def position(text: str) -> tuple[float, float]:
    """'JO31OK' oder '51.43, 7.01' → (Breite, Länge)."""
    s = text.strip()
    m = re.fullmatch(r"(-?\d+(?:[.,]\d+)?)\s*[;, ]\s*(-?\d+(?:[.,]\d+)?)", s.replace(", ", ";"))
    if m:
        lat, lon = float(m.group(1).replace(",", ".")), float(m.group(2).replace(",", "."))
        if -90 <= lat <= 90 and -180 <= lon <= 180:
            return lat, lon
    return locator_to_latlon(s)


def distance_km(a: tuple[float, float], b: tuple[float, float]) -> float:
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 6371.0 * 2 * math.asin(math.sqrt(min(1.0, h)))


def _freq_any(v) -> int | None:
    if v in (None, ""):
        return None
    s = str(v).split(";")[0].strip().lower().replace(",", ".")
    try:
        return parse_mhz(s)
    except CpsFehler:
        return None


def _shift_any(v, out: int) -> int | None:
    """Ablage: '-0.6', '-600 kHz', '-7600000', '−7,6 MHz' → Hz (mit Vorzeichen)."""
    if v in (None, ""):
        return None
    s = str(v).strip().lower().replace(",", ".").replace("−", "-").replace(" ", "")
    sign = -1 if s.startswith("-") else 1
    s = s.lstrip("+-")
    mult = None
    for unit, m in (("mhz", 1e6), ("khz", 1e3), ("hz", 1)):
        if s.endswith(unit):
            s, mult = s[: -len(unit)], m
    try:
        x = float(s)
    except ValueError:
        return None
    if mult is None:
        mult = 1e6 if x < 50 else (1e3 if x < 50_000 else 1)
    return sign * int(round(x * mult))


def _std_shift(out: int) -> int:
    if 145_550_000 <= out <= 146_000_000:
        return -600_000
    if 438_000_000 <= out <= 440_000_000:
        return -7_600_000
    if 434_500_000 <= out <= 435_000_000:
        return -1_600_000
    return 0


DIGITAL_KEYS = ("dmr", "dstar", "d-star", "c4fm", "ysf", "fusion", "tetra", "m17", "p25", "nxdn")


def parse_osm(data: bytes | str | dict) -> list[Repeater]:
    """Antwort der Overpass-API (OpenStreetMap) → Relais (nur analog FM)."""
    d = json.loads(data) if isinstance(data, (bytes, str)) else data
    out = []
    p = "communication:amateur_radio:"
    for el in d.get("elements", []):
        t = el.get("tags", {})
        call = (t.get(p + "callsign") or t.get("name") or "").strip().upper()
        f = _freq_any(t.get(p + "repeater:frequency_out") or t.get(p + "frequency_out")
                      or t.get(p + "repeater:frequency") or t.get("frequency"))
        if not call or f is None:
            continue
        mod = (t.get(p + "repeater:modulation") or "").upper()
        digital = any(t.get(p + k) == "yes" or t.get(p + "repeater:" + k) == "yes" for k in DIGITAL_KEYS) or \
            any(k.upper() in mod for k in DIGITAL_KEYS)
        if digital and "F3E" not in mod and t.get(p + "analog") != "yes":
            continue
        shift = _shift_any(t.get(p + "repeater:shift"), f)
        if shift is None:
            fin = _freq_any(t.get(p + "repeater:frequency_in"))
            shift = (fin - f) if fin else _std_shift(f)
        lat = el.get("lat", (el.get("center") or {}).get("lat"))
        lon = el.get("lon", (el.get("center") or {}).get("lon"))
        ctcss = t.get(p + "repeater:ctcss") or t.get(p + "ctcss") or ""
        try:
            ctcss = norm_tone(ctcss) if ctcss else ""
        except CpsFehler:
            ctcss = ""
        out.append(Repeater(call=call, out=f, shift=shift, ctcss=ctcss,
                            city=(t.get("addr:city") or t.get("description") or "").strip()[:40],
                            locator=(t.get(p + "locator") or (latlon_to_locator(lat, lon) if lat is not None else "")),
                            lat=lat, lon=lon, mode="NFM" if "11K" in mod else "FM", source="OSM"))
    return out


def html_text(s: str) -> str:
    """HTML-Schnipsel → reiner Text."""
    s = re.sub(r"<br\s*/?>", " ", s, flags=re.I)
    s = _html.unescape(re.sub(r"<[^>]*>", " ", s))
    return re.sub(r"\s+", " ", s).strip()


def html_rows(page: str) -> list[tuple[list[str], str, bool]]:
    """Tabellenzeilen: (Zellentexte, Roh-HTML, Kopfzeile?)."""
    out = []
    for tr in re.finditer(r"<tr\b[^>]*>(.*?)</tr\s*>", page, flags=re.I | re.S):
        raw = tr.group(1)
        cells = list(re.finditer(r"<t([hd])\b[^>]*>(.*?)(?=<t[hd]\b|$)", raw, flags=re.I | re.S))
        if not cells:
            continue
        out.append(([html_text(re.sub(r"</t[hd]\s*>", "", c.group(2), flags=re.I)) for c in cells], raw,
                    all(c.group(1).lower() == "h" for c in cells)))
    return out


def _columns(head: list[str], keys: dict) -> dict:
    m = {}
    for i, h in enumerate(head):
        h = h.lower()
        for k, prefixes in keys.items():
            if k not in m and any(h.startswith(p) for p in prefixes):
                m[k] = i
                break
    return m


def tone_from_text(text: str) -> str:
    """Subton aus freiem Text („CTCSS 67Hz“, „Subton: 71,9“) – sonst ''. 1750 Hz und DCS zählen nicht."""
    cands = re.findall(r"(?:ctcss|sub-?ton|pl-?ton|pl|tone?|ton)\b[^0-9]{0,12}?(\d{2,3}(?:[.,]\d{1,2})?)(?!\d)",
                       text, flags=re.I)
    cands += re.findall(r"(?<![\d.,])(\d{2,3}(?:[.,]\d{1,2})?)\s*hz", text, flags=re.I)
    for c in cands:
        try:
            t = norm_tone(c)
        except CpsFehler:
            continue
        if t and not t.startswith("D"):
            return t
    return ""


def _analog_fm(mode: str) -> bool:
    m = mode.lower()
    return not any(k in m for k in DIGITAL_KEYS) and ("fm" in m or "analog" in m)


def parse_repeatermap_search(page: str | bytes) -> list[Repeater]:
    """Suchseite von repeatermap.de (search.php?q=JO41OR) → Relais (nur analog FM).
    Spalten: Rufzeichen, RX (Eingabe des Relais), TX (Ausgabe), Mode, QTH, Locator, Entfernung, Karte."""
    if isinstance(page, bytes):
        page = page.decode("utf-8", "replace")
    keys = {"call": ("rufzeichen", "callsign", "call"), "rx": ("rx",), "tx": ("tx",), "mode": ("mode", "betriebsart"),
            "qth": ("qth", "ort", "standort"), "loc": ("locator", "loc"), "km": ("entfernung", "distance", "km")}
    col = {"call": 0, "rx": 1, "tx": 2, "mode": 3, "qth": 4, "loc": 5, "km": 6}
    out = []
    for cells, raw, head in html_rows(page):
        if head or any(c.lower().startswith("rufzeichen") or c.lower() == "callsign" for c in cells):
            m = _columns(cells, keys)
            if "call" in m and "tx" in m:
                col = m
            continue

        def cell(k):
            i = col.get(k)
            return cells[i] if i is not None and i < len(cells) else ""
        call = cell("call").upper()
        outf, inf = _freq_any(cell("tx")), _freq_any(cell("rx"))
        if not call or outf is None or not re.fullmatch(r"[A-Z0-9/]{3,}", call) or not _analog_fm(cell("mode")):
            continue
        lat = lon = None
        pos = re.search(r"#\d+/(-?\d+(?:\.\d+)?)/(-?\d+(?:\.\d+)?)", raw)
        if pos:
            lat, lon = float(pos.group(1)), float(pos.group(2))
        loc = cell("loc").upper()
        if lat is None and loc:
            try:
                lat, lon = locator_to_latlon(loc)
            except CpsFehler:
                pass
        try:
            dist = float(cell("km").replace(",", "."))
        except ValueError:
            dist = None
        out.append(Repeater(call=call, out=outf, shift=(inf - outf) if inf else _std_shift(outf),
                            city=cell("qth")[:40], locator=loc, lat=lat, lon=lon,
                            mode="NFM" if cell("mode").upper() == "NFM" else "FM", source="repeatermap.de",
                            distance=dist))
    return out


def parse_repeatermap_detail(page: str | bytes) -> dict[int, str]:
    """Detailseite (detail.php?callsign=DB0UG) → {Ausgabe (Hz): CTCSS} aus „Modus-Details“/„Bemerkungen“."""
    if isinstance(page, bytes):
        page = page.decode("utf-8", "replace")
    keys = {"tx": ("tx",), "rx": ("rx",), "off": ("offset", "ablage", "shift"), "mode": ("mode", "betriebsart")}
    col = {"tx": 0, "rx": 1, "off": 2, "mode": 3}
    out: dict[int, str] = {}
    for cells, _raw, head in html_rows(page):
        if head:
            m = _columns(cells, keys)
            if "tx" in m:
                col = m
            continue
        if col["tx"] >= len(cells):
            continue
        f = _freq_any(cells[col["tx"]])
        if f is None or f < 1_000_000:
            continue
        rest = " ".join(c for j, c in enumerate(cells) if j not in (col.get("tx"), col.get("rx"), col.get("off")))
        tone = tone_from_text(rest)
        if tone:
            out.setdefault(f, tone)
    return out


def parse_repeater_csv(text: str) -> list[Repeater]:
    """Relaisliste als Tabelle (CSV, Komma oder Semikolon). Erkannte Spalten (beliebige Reihenfolge):
    Rufzeichen/Call, Ausgabe/QRG/Frequenz/TX, Eingabe/RX, Ablage/Shift, CTCSS/Subton, Ort/QTH,
    Locator, Lat/Breite, Lon/Länge, Mode/Betriebsart. Auch CHIRP-CSV wird verstanden."""
    text = text.lstrip("﻿")
    sample = text[:2000]
    delim = ";" if sample.count(";") > sample.count(",") else ("\t" if sample.count("\t") > sample.count(",")
                                                               else ",")
    rows = list(csv.DictReader(io.StringIO(text), delimiter=delim))
    if rows and "Location" in rows[0] and "Duplex" in rows[0]:  # CHIRP-CSV
        out = []
        for _, c in csv_to_channels(text):
            sh = (c.tx - c.rx) if c.tx is not None else 0
            out.append(Repeater(call=c.name, out=c.rx, shift=sh, ctcss=c.tone_tx, source="CSV", note=c.comment))
        return out
    out = []
    for r in rows:
        mode = _hdr(r, "mode", "betriebsart", "modus", "typ", "type").upper()
        if mode and not any(m in mode for m in ("FM", "ANALOG")):
            continue
        call = _hdr(r, "call", "callsign", "rufzeichen", "relais", "name").upper()
        a = _freq_any(_hdr(r, "ausgabe", "output", "qrg", "frequenz", "frequency", "tx", "downlink", "out"))
        b = _freq_any(_hdr(r, "eingabe", "input", "rx", "uplink", "in"))
        if not call or a is None:
            continue
        sh = _shift_any(_hdr(r, "ablage", "shift", "offset"), a)
        if sh is None:
            sh = (b - a) if b is not None else _std_shift(a)
        lat = _hdr(r, "lat", "breite", "latitude")
        lon = _hdr(r, "lon", "lng", "länge", "laenge", "longitude")
        try:
            latf, lonf = (float(lat.replace(",", ".")), float(lon.replace(",", "."))) if lat and lon else (None, None)
        except ValueError:
            latf = lonf = None
        loc = _hdr(r, "locator", "qth-locator", "loc")
        if latf is None and loc:
            try:
                latf, lonf = locator_to_latlon(loc)
            except CpsFehler:
                pass
        tone = _hdr(r, "ctcss", "subton", "ton", "tone")
        try:
            tone = norm_tone(tone) if tone else ""
        except CpsFehler:
            tone = ""
        out.append(Repeater(call=call, out=a, shift=sh, ctcss=tone, city=_hdr(r, "ort", "qth", "city", "standort"),
                            locator=loc, lat=latf, lon=lonf, source="CSV"))
    return out


def filter_repeaters(reps: list[Repeater], home: tuple[float, float] | None = None, radius_km: float | None = None,
                     bands=("2m", "70cm"), tx_ranges=TX_CE_HAM) -> list[Repeater]:
    out, seen = [], set()
    for r in reps:
        if r.band() not in bands:
            continue
        if not tx_allowed(r.input, tx_ranges) and r.shift != 0:
            r.note = "Eingabe außerhalb CE HAM"
        if home and r.lat is not None:
            r.distance = distance_km(home, (r.lat, r.lon))
            if radius_km and r.distance > radius_km:
                continue
        elif home and radius_km:
            continue  # ohne Position nicht einzuordnen
        key = (r.call, r.out)
        if key in seen:
            continue
        seen.add(key)
        out.append(r)
    out.sort(key=lambda r: (r.distance if r.distance is not None else 1e9, r.out))
    return out


def repeater_csv(reps: list[Repeater]) -> str:
    out = io.StringIO()
    w = csv.writer(out, delimiter=";", lineterminator="\r\n")
    w.writerow(["Rufzeichen", "Ausgabe", "Ablage", "CTCSS", "Ort", "Locator", "Lat", "Lon", "Entfernung", "Quelle"])
    for r in reps:
        w.writerow([r.call, f"{r.out / 1e6:.4f}", f"{r.shift / 1e6:+.3f}", r.ctcss, r.city, r.locator,
                    "" if r.lat is None else f"{r.lat:.5f}", "" if r.lon is None else f"{r.lon:.5f}",
                    "" if r.distance is None else f"{r.distance:.1f}", r.source])
    return out.getvalue()


# --- Online-Quellen ------------------------------------------------------------------------------
OVERPASS = ("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter")
REPEATERMAP_SEARCH = "https://repeatermap.de/search.php"
REPEATERMAP_DETAIL = "https://repeatermap.de/detail.php"
UA = "N8-K5Plus-CPS"


def http(url: str, data: bytes | None = None, ctx: ssl.SSLContext | None = None, timeout: float = 60) -> bytes:
    req = urllib.request.Request(url, data=data, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout, context=ctx) as r:
        return r.read()


def overpass_query(lat: float, lon: float, radius_km: float) -> str:
    r = int(min(radius_km, 300) * 1000)
    return (f'[out:json][timeout:90];nwr["communication:amateur_radio:repeater"="yes"](around:{r},{lat:.5f},{lon:.5f});'
            "out center tags;")


def fetch_osm(lat: float, lon: float, radius_km: float, ctx=None, log=print) -> list[Repeater]:
    q = urllib.parse.urlencode({"data": overpass_query(lat, lon, radius_km)}).encode()
    last = None
    for url in OVERPASS:
        try:
            log(f"OpenStreetMap (Overpass) fragen: {urllib.parse.urlparse(url).netloc} …")
            return parse_osm(http(url, q, ctx, timeout=120))
        except Exception as e:  # noqa: BLE001
            last = e
            log(f"  nicht erreichbar: {e}")
    raise CpsFehler(f"OpenStreetMap nicht erreichbar: {last}")


def repeatermap_locator(text: str) -> str:
    """Locator für repeatermap.de: immer 6 Stellen (dort Umkreis fest 50 km)."""
    s = text.strip().upper()
    if re.match(r"[A-R]{2}\d{2}[A-X]{2}", s):
        return s[:6]
    lat, lon = position(text)
    return latlon_to_locator(lat, lon)


def fetch_repeatermap(where: str, tones: bool = True, ctx=None, log=print) -> list[Repeater]:
    """Relais um einen Locator von repeatermap.de (öffentliche Suche, ohne Token), Subton von den Detailseiten."""
    loc = repeatermap_locator(where)
    log(f"repeatermap.de: Relais um {loc} (50 km) suchen …")
    reps = parse_repeatermap_search(http(f"{REPEATERMAP_SEARCH}?{urllib.parse.urlencode({'q': loc, 'lang': 'de'})}",
                                         None, ctx))
    if tones:
        calls = list(dict.fromkeys(r.call for r in reps if r.band() != "?"))
        for i, call in enumerate(calls, 1):
            try:
                t = parse_repeatermap_detail(http(
                    f"{REPEATERMAP_DETAIL}?{urllib.parse.urlencode({'callsign': call, 'lang': 'de'})}", None, ctx, 30))
            except Exception:  # noqa: BLE001
                continue
            for r in reps:
                if r.call == call and r.out in t:
                    r.ctcss = t[r.out]
            log(f"repeatermap.de: Subtöne {i}/{len(calls)} …")
    return reps


# ================================================================================================
# Kommandozeile
# ================================================================================================
def _load(path: str) -> Codeplug:
    p = Path(path)
    return Codeplug.from_img(p.read_bytes()) if p.exists() else Codeplug()


def main(argv: list[str]) -> int:
    a = argv[1:]
    if a[:1] == ["vorlagen"]:
        for k, (t, _) in TEMPLATES.items():
            print(f"  {k:10s} {t}")
        return 0
    if len(a) == 2 and a[0] in ("info", "pruefen"):
        cp = _load(a[1])
        print(f"{cp.used()} belegte Kanäle, Firmware: {LAYOUTS[cp.layout]}")
        for b, n in sorted(cp.stats().items()):
            print(f"  {b}: {n}")
        if a[0] == "pruefen":
            for i, t in check_all(cp):
                print(f"  {i + 1:4d}  {t}")
        return 0
    if len(a) in (3, 4) and a[0] == "vorlage":
        cp = _load(a[1])
        slots = cp.place(template(a[2]), int(a[3]) - 1 if len(a) == 4 else 0)
        Path(a[1]).write_bytes(cp.to_img())
        print(f"{len(slots)} Kanäle auf Platz {slots[0] + 1}–{slots[-1] + 1}")
        return 0
    if len(a) in (3, 4, 5) and a[0] == "relais":
        cp = _load(a[1])
        home = position(a[2])
        radius = float(a[3]) if len(a) >= 4 else 50
        reps = filter_repeaters(fetch_osm(*home, radius), home, radius)
        slots = cp.place([r.to_channel() for r in reps], int(a[4]) - 1 if len(a) == 5 else 0)
        Path(a[1]).write_bytes(cp.to_img())
        print(f"{len(reps)} Relais im Umkreis von {radius:.0f} km, Plätze {slots[0] + 1 if slots else '-'}"
              f"–{slots[-1] + 1 if slots else '-'} (Daten © OpenStreetMap-Mitwirkende, ODbL)")
        return 0
    if len(a) == 3 and a[0] == "csv":
        Path(a[2]).write_text(_load(a[1]).to_csv(), encoding="utf-8")
        return 0
    if len(a) in (3, 4) and a[0] == "import":
        cp = _load(a[1])
        chans = [c for _, c in csv_to_channels(Path(a[2]).read_text(encoding="utf-8-sig"))]
        slots = cp.place(chans, int(a[3]) - 1 if len(a) == 4 else 0)
        Path(a[1]).write_bytes(cp.to_img())
        print(f"{len(slots)} Kanäle importiert")
        return 0
    print(__doc__)
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
