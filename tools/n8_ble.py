#!/usr/bin/env python3
"""Bluetooth-LE-Programmieradapter (z. B. TIDRADIO TD-BL-1) wie eine serielle Schnittstelle nutzen.

Der Adapter steckt im K-Stecker des Funkgeräts und reicht die serielle Leitung per Bluetooth LE
weiter. Dieses Modul baut daraus ein Objekt mit derselben Schnittstelle wie `serial.Serial`
(read, write, reset_input_buffer, close, timeout, dtr, rts), damit `tools/flash.py` und
`tools/cps_proto.py` unverändert darüber laufen. Anschlussname: `ble:<Adresse>`.

  python3 tools/n8_ble.py scan              Adapter in der Nähe suchen
  python3 tools/n8_ble.py info <Adresse>    Dienste/Merkmale anzeigen und den Datenkanal wählen

Welche Merkmale (UUIDs) der TD-BL-1 nutzt, ist nicht veröffentlicht. Bekannte Belegungen
seriell-über-BLE werden zuerst versucht, sonst wird automatisch ein Dienst mit einem
schreibbaren und einem meldenden Merkmal gewählt. Die Baudrate auf der Funkgeräte-Seite
legt der Adapter selbst fest – ob er die 115200 Baud des Bootloaders kann, ist ungeprüft.

Braucht `bleak` (pip install bleak).
"""
from __future__ import annotations

import asyncio
import json
import os
import sys
import threading
import time

PREFIX = "ble:"

# Bekannte Belegungen „serielle Schnittstelle über BLE“: (Dienst, Schreiben, Melden)
KNOWN = [
    ("0000ffe0-0000-1000-8000-00805f9b34fb", "0000ffe1-0000-1000-8000-00805f9b34fb", "0000ffe1-0000-1000-8000-00805f9b34fb"),  # HM-10/CC254x
    ("0000ffe0-0000-1000-8000-00805f9b34fb", "0000ffe2-0000-1000-8000-00805f9b34fb", "0000ffe1-0000-1000-8000-00805f9b34fb"),
    ("6e400001-b5a3-f393-e0a9-e50e24dcca9e", "6e400002-b5a3-f393-e0a9-e50e24dcca9e", "6e400003-b5a3-f393-e0a9-e50e24dcca9e"),  # Nordic UART
    ("0000fff0-0000-1000-8000-00805f9b34fb", "0000fff2-0000-1000-8000-00805f9b34fb", "0000fff1-0000-1000-8000-00805f9b34fb"),
    ("0000ff00-0000-1000-8000-00805f9b34fb", "0000ff02-0000-1000-8000-00805f9b34fb", "0000ff01-0000-1000-8000-00805f9b34fb"),
    ("49535343-fe7d-4ae5-8fa9-9fafd205e455", "49535343-8841-43f4-a8d4-ecbe34729bb3", "49535343-1e4d-4bd9-ba61-23c647249616"),  # Microchip
]
# Standard-Dienste, die nie der Datenkanal sind (Generic Access/Attribute, Geräteinfo, Akku …)
SKIP_SERVICES = {"00001800", "00001801", "0000180a", "0000180f"}
NAME_HINTS = ("TIDRADIO", "TD-BL", "BL-1", "KIT")


def is_ble(port_name: str) -> bool:
    return port_name.lower().startswith(PREFIX)


def _bleak():
    try:
        import bleak  # noqa: F401
    except ImportError as e:  # pragma: no cover
        raise RuntimeError("Für Bluetooth fehlt das Paket 'bleak' (pip install bleak).") from e
    return bleak


class _Loop:
    """Ein asyncio-Ablauf im Hintergrund, damit der Rest synchron bleiben kann."""

    def __init__(self):
        self.loop = asyncio.new_event_loop()
        self.thread = threading.Thread(target=self.loop.run_forever, daemon=True)
        self.thread.start()

    def run(self, coro, timeout: float | None = 30):
        return asyncio.run_coroutine_threadsafe(coro, self.loop).result(timeout)

    def stop(self):
        self.loop.call_soon_threadsafe(self.loop.stop)


def scan(timeout: float = 6.0) -> list[tuple[str, str]]:
    """Gibt [(Adresse, Name)] zurück, TIDRADIO-Adapter zuerst."""
    bleak = _bleak()
    lp = _Loop()
    try:
        found = lp.run(bleak.BleakScanner.discover(timeout=timeout), timeout + 10)
    finally:
        lp.stop()
    out = [(d.address, d.name or "") for d in found]
    out.sort(key=lambda d: (not any(h in d[1].upper() for h in NAME_HINTS), d[1] == "", d[1]))
    return out


def choose_channel(services) -> tuple[str, str, str, str]:
    """Wählt (Dienst, Schreib-Merkmal, Melde-Merkmal, Begründung) aus den GATT-Diensten."""
    chars = {}
    for s in services:
        for c in s.characteristics:
            chars.setdefault(c.uuid.lower(), (s.uuid.lower(), set(c.properties)))
    for svc, wr, nt in KNOWN:
        if wr in chars and nt in chars and chars[wr][0] == svc and chars[nt][0] == svc:
            if "notify" in chars[nt][1] or "indicate" in chars[nt][1]:
                return svc, wr, nt, "bekannte Belegung"
    for s in services:
        if s.uuid.lower()[:8] in SKIP_SERVICES:
            continue
        wr = [c for c in s.characteristics if {"write", "write-without-response"} & set(c.properties)]
        nt = [c for c in s.characteristics if {"notify", "indicate"} & set(c.properties)]
        if wr and nt:
            return s.uuid.lower(), wr[0].uuid.lower(), nt[0].uuid.lower(), "automatisch gewählt"
    raise RuntimeError("Kein serieller Datenkanal gefunden (kein Dienst mit Schreib- und Melde-Merkmal).")


def _store() -> "os.PathLike":
    from pathlib import Path

    base = Path(os.environ.get("N8_FLASHER_CACHE") or Path.home() / ".n8-k5plus-flasher")
    return base / "bluetooth.json"


def saved_channel(address: str) -> tuple[str, str] | None:
    """Datenkanal, den „Verbindung prüfen“ für diesen Adapter als funktionierend gemerkt hat."""
    try:
        data = json.loads(_store().read_text(encoding="utf-8"))
        wr, nt = data[address.upper()]
        return wr, nt
    except (OSError, ValueError, KeyError, TypeError):
        return None


def save_channel(address: str, wr: str, nt: str) -> None:
    path = _store()
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        data = {}
    data[address.upper()] = [wr, nt]
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=1), encoding="utf-8")


def candidates(services) -> list[tuple[str, str, str]]:
    """Alle möglichen (Dienst, Schreiben, Melden)-Paare – erst die bekannte Wahl, dann die übrigen.

    Manche Adapter (z. B. TIDRADIO, Dienst FF00) haben zwei Paare: eines für Daten, eines für Befehle an
    den Adapter selbst. Welches die Daten durchreicht, zeigt erst ein Versuch."""
    out = []
    try:
        svc, wr, nt, _ = choose_channel(services)
        out.append((svc, wr, nt))
    except RuntimeError:
        pass
    pairs = []
    for s in services:
        if s.uuid.lower()[:8] in SKIP_SERVICES:
            continue
        wrs = [c.uuid.lower() for c in s.characteristics if {"write", "write-without-response"} & set(c.properties)]
        nts = [c.uuid.lower() for c in s.characteristics if {"notify", "indicate"} & set(c.properties)]
        for w in wrs:
            for n in nts:
                # passende Paare zuerst (ff02/ff01, ff22/ff21: gleiche Stelle vor der letzten Ziffer)
                pairs.append((w[:7] != n[:7], s.uuid.lower(), w, n))
    for _, svc, w, n in sorted(pairs):
        if (svc, w, n) not in out:
            out.append((svc, w, n))
    return out


class BleSerial:
    """Verhält sich für flash.py und cps_proto.py wie serial.Serial."""

    def __init__(self, port_name: str, baudrate: int = 115200, timeout: float | None = 0.03,
                 channel: tuple[str, str] | None = None, **_ignored):
        bleak = _bleak()
        self.address = port_name[len(PREFIX):]
        self.baudrate = baudrate  # legt der Adapter fest; nur zur Auskunft
        self.timeout = timeout
        self.dtr = True
        self.rts = True
        self._buf = bytearray()
        self._cond = threading.Condition()
        self._lp = _Loop()
        self._client = bleak.BleakClient(self.address)
        try:
            for attempt in range(3):  # BlueZ meldet kurz nach einer Trennung oft „In Progress“
                try:
                    self._lp.run(self._client.connect(), 30)
                    break
                except Exception:  # noqa: BLE001
                    if attempt == 2:
                        raise
                    time.sleep(2.0)
            chosen = channel or saved_channel(self.address)
            if chosen:
                self._wr, self._nt = chosen
                svc = next((s.uuid.lower() for s in self._client.services
                            for c in s.characteristics if c.uuid.lower() == self._wr), "?")
                why = "geprüft" if not channel else "Versuch"
            else:
                svc, self._wr, self._nt, why = choose_channel(self._client.services)
            props = set()
            for s in self._client.services:
                for c in s.characteristics:
                    if c.uuid.lower() == self._wr:
                        props = set(c.properties)
            self._with_response = "write" in props
            self.channel = f"Dienst {svc}, Schreiben {self._wr}, Melden {self._nt} ({why})"
            self._lp.run(self._client.start_notify(self._nt, self._on_data), 15)
        except Exception:
            self.close()
            raise
        self.mtu = getattr(self._client, "mtu_size", 23) or 23
        # Viele BLE-UART-Bausteine nehmen nur 20 Byte je Schreibvorgang an, auch wenn die MTU größer ist.
        # Darum vorsichtig 20 Byte (mit N8_BLE_CHUNK änderbar, z. B. 180 für schnelle Adapter).
        try:
            self._chunk = max(20, min(int(os.environ.get("N8_BLE_CHUNK", "20")), self.mtu - 3, 244))
        except ValueError:
            self._chunk = 20
        self.rx_total = 0
        self.tx_total = 0
        self.rx_first = bytearray()

    def describe(self) -> str:
        mode = "mit Bestätigung" if self._with_response else "ohne Bestätigung"
        return f"Bluetooth {self.address}: {self.channel}; MTU {self.mtu}, Pakete {self._chunk} Byte, schreiben {mode}"

    def stats(self) -> str:
        first = self.rx_first.hex(" ") if self.rx_first else "–"
        return f"gesendet {self.tx_total} Byte, empfangen {self.rx_total} Byte (erste: {first})"

    def _on_data(self, _sender, data: bytearray) -> None:
        with self._cond:
            self._buf += data
            self.rx_total += len(data)
            if len(self.rx_first) < 32:
                self.rx_first += bytes(data[:32 - len(self.rx_first)])
            self._cond.notify_all()

    def read(self, n: int = 1) -> bytes:
        deadline = None if self.timeout is None else time.monotonic() + self.timeout
        with self._cond:
            while not self._buf:
                rest = None if deadline is None else deadline - time.monotonic()
                if rest is not None and rest <= 0:
                    return b""
                self._cond.wait(rest)
            out = bytes(self._buf[:n])
            del self._buf[:n]
            return out

    def write(self, data: bytes) -> int:
        for i in range(0, len(data), self._chunk):
            self._lp.run(self._client.write_gatt_char(self._wr, data[i:i + self._chunk],
                                                      response=self._with_response), 10)
        self.tx_total += len(data)
        return len(data)

    def reset_input_buffer(self) -> None:
        with self._cond:
            self._buf.clear()

    def flush(self) -> None:
        pass

    @property
    def in_waiting(self) -> int:
        with self._cond:
            return len(self._buf)

    def close(self) -> None:
        try:
            if self._client.is_connected:
                self._lp.run(self._client.disconnect(), 10)
        except Exception:  # noqa: BLE001
            pass
        self._lp.stop()


def open_port(port_name: str, baudrate: int = 115200, timeout: float | None = 0.03, **kw):
    """serial.Serial oder BleSerial – je nach Anschlussname."""
    if is_ble(port_name):
        return BleSerial(port_name, baudrate=baudrate, timeout=timeout)
    import serial

    return serial.Serial(port_name, baudrate=baudrate, timeout=timeout, **kw)


def info(address: str) -> str:
    """Listet alle Dienste und Merkmale und den gewählten Datenkanal (ohne etwas zu senden)."""
    bleak = _bleak()
    lp = _Loop()
    client = bleak.BleakClient(address)
    lines = []
    try:
        lp.run(client.connect(), 30)
        for s in client.services:
            lines.append(f"Dienst {s.uuid}")
            for c in s.characteristics:
                lines.append(f"  Merkmal {c.uuid}  [{', '.join(c.properties)}]")
        try:
            svc, wr, nt, why = choose_channel(client.services)
            lines.append(f"Datenkanal: {svc} – schreiben {wr}, melden {nt} ({why})")
        except RuntimeError as e:
            lines.append(str(e))
        lines.append(f"MTU: {getattr(client, 'mtu_size', '?')}")
    finally:
        try:
            lp.run(client.disconnect(), 10)
        except Exception:  # noqa: BLE001
            pass
        lp.stop()
    return "\n".join(lines)


def main() -> int:
    if len(sys.argv) >= 2 and sys.argv[1] == "scan":
        for addr, name in scan():
            print(f"{PREFIX}{addr}  {name}")
        return 0
    if len(sys.argv) >= 3 and sys.argv[1] == "info":
        print(info(sys.argv[2].removeprefix(PREFIX)))
        return 0
    print(__doc__)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
