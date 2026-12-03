#!/usr/bin/env python3
"""Firmware-Abbild (.bin) in das Baofeng-Update-Format (.BF) packen – und zurück.

Das .BF-Format des K5Plus/UV-5RM-Bootloaders (KDH):
  16 Byte Kopf: Anzahl Teile (1|2), Länge Teil 1 (BE32), Länge Teil 2 (BE32), 7 Byte frei
  Teil 1: Firmware in 1-KB-Paketen. Pakete 2 … n-3 sind mit XOR verschlüsselt:
          Paket i mit i % 3 == 1 → Schlüssel "KDHT", i % 3 == 2 → "RBGI".
          Bytes 0x00, 0xFF, Schlüsselbyte und invertiertes Schlüsselbyte bleiben unverändert.
  Teil 2: optionale Daten für den Systembereich, unverschlüsselt.
Nachgebaut nach der Beschreibung von uv5rm-wrap-tool (Amo Xu BD4VOW, BSD-3-Clause,
https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE).

  python3 tools/n8_wrap.py wrap   firmware.bin  N8-K5Plus.BF  [--data teil2.bin]
  python3 tools/n8_wrap.py unwrap N8-K5Plus.BF  firmware.bin
"""
import argparse
import struct
import sys
from pathlib import Path

PKG = 1024
KEYS = {1: b"KDHT", 2: b"RBGI"}
REGION1_MAX = 0xF000  # 60 KB Anwendungsbereich ab 0x08001000


def _xor(block: bytes, key: bytes) -> bytes:
    out = bytearray(block)
    for i, b in enumerate(out):
        k = key[i % 4]
        if b not in (0x00, 0xFF, k, k ^ 0xFF):
            out[i] = b ^ k
    return bytes(out)


def crypt(data: bytes) -> bytes:
    """Ver- und Entschlüsseln sind dieselbe Operation."""
    n = -(-len(data) // PKG)
    out = bytearray()
    for i in range(n):
        block = data[i * PKG : (i + 1) * PKG]
        if 2 <= i < n - 2 and i % 3 in KEYS:
            block = _xor(block, KEYS[i % 3])
        out += block
    return bytes(out)


def wrap(fw: bytes, data: bytes = b"") -> bytes:
    if len(fw) > REGION1_MAX:
        raise ValueError(f"Firmware ist {len(fw)} Byte groß, erlaubt sind {REGION1_MAX}")
    head = struct.pack(">BII7x", 2 if data else 1, len(fw), len(data))
    return head + crypt(fw) + data


def unwrap(bf: bytes) -> tuple[bytes, bytes]:
    parts, len_fw, len_data = struct.unpack(">BII7x", bf[:16])
    if parts not in (1, 2):
        raise ValueError(f"Kein .BF-Abbild (Teile = {parts})")
    fw = crypt(bf[16 : 16 + len_fw])
    data = bf[16 + len_fw : 16 + len_fw + len_data] if parts == 2 else b""
    return fw, data


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("modus", choices=["wrap", "unwrap"])
    ap.add_argument("eingabe", type=Path)
    ap.add_argument("ausgabe", type=Path)
    ap.add_argument("--data", type=Path, help="optionaler Teil 2 (nur wrap)")
    a = ap.parse_args()
    raw = a.eingabe.read_bytes()
    if a.modus == "wrap":
        out = wrap(raw, a.data.read_bytes() if a.data else b"")
        if unwrap(out)[0] != raw:
            print("[ERR] Gegenprobe fehlgeschlagen", file=sys.stderr)
            return 1
        a.ausgabe.write_bytes(out)
        print(f"{a.ausgabe}: {len(raw)} Byte Firmware -> {len(out)} Byte .BF (Gegenprobe ok)")
    else:
        fw, data = unwrap(raw)
        a.ausgabe.write_bytes(fw)
        print(f"{a.ausgabe}: {len(fw)} Byte Firmware")
        if data:
            a.ausgabe.with_suffix(".data").write_bytes(data)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
