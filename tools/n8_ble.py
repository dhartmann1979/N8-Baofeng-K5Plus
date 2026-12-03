#!/usr/bin/env python3
"""Bluetooth-LE-Programmieradapter (z. B. TIDRADIO TD-BL-1) wie eine serielle Schnittstelle nutzen.

Der Adapter steckt im K-Stecker des Funkgeräts und reicht die serielle Leitung per Bluetooth LE
weiter. Dieses Modul baut daraus ein Objekt mit derselben Schnittstelle wie `serial.Serial`
(read, write, reset_input_buffer, close, timeout, dtr, rts), damit `tools/flash.py` und
`tools/cps_proto.py` unverändert darüber laufen. Anschlussname: `ble:<Adresse>`.

  python3 tools/n8_ble.py scan              Adapter in der Nähe suchen
  python3 tools/n8_ble.py info <Adresse>    Dienste/Merkmale anzeigen und den Datenkanal wählen
  python3 tools/n8_ble.py at <Adresse> AT+BAUD?   AT-Befehl an einen TIDRADIO-Adapter schicken

TIDRADIO TD-BL-1 (am Gerät gemessen): Dienst FF00, Daten FF02 (schreiben) → FF01 (melden),
AT-Befehle an den Adapter selbst über FF22 → FF21. Der Adapter merkt sich seine UART-Baudrate
(ab Werk oft 9600). Vor jeder Sitzung wird sie mit AT+BAUD? geprüft und bei Bedarf wie in
Odmaster mit AT+BAUD=7 und AT+RST auf 115200 gestellt. Für andere Adapter werden bekannte
Belegungen seriell-über-BLE versucht, sonst ein Dienst mit Schreib- und Melde-Merkmal gewählt.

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


# TIDRADIO TD-BL-1 (Modul EHOLDER BT425): Daten über FF02→FF01, AT-Befehle an den Adapter über FF22→FF21.
# Der Adapter stellt seine UART-Baudrate selbst; Odmaster setzt sie mit AT+BAUD=n und AT+RST.
AT_WRITE = "0000ff22-0000-1000-8000-00805f9b34fb"
AT_NOTIFY = "0000ff21-0000-1000-8000-00805f9b34fb"
AT_BAUD_CODES = {9600: 2, 38400: 5, 57600: 6, 115200: 7}


def _has_char(services, uuid: str) -> bool:
    return any(c.uuid.lower() == uuid for s in services for c in s.characteristics)


class BleSerial:
    """Verhält sich für flash.py und cps_proto.py wie serial.Serial."""

    def __init__(self, port_name: str, baudrate: int = 115200, timeout: float | None = 0.03,
                 channel: tuple[str, str] | None = None, **_ignored):
        self._bleak = _bleak()
        self.address = port_name[len(PREFIX):]
        self.baudrate = baudrate
        self.timeout = timeout
        self.dtr = True
        self.rts = True
        self._buf = bytearray()
        self._cond = threading.Condition()
        self._at = []
        self._dedup = os.environ.get("N8_BLE_DEDUP") == "1"
        self._last = None
        self.adapter = ""
        self._lp = _Loop()
        self._client = None
        try:
            self._connect()
            if _has_char(self._client.services, AT_WRITE) and _has_char(self._client.services, AT_NOTIFY):
                self._setup_tidradio()
            chosen = channel or (None if self.adapter else saved_channel(self.address))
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
            # N8_BLE_NORESP=1: ohne Bestätigung schreiben (schneller, mehrere Pakete je Verbindungsintervall)
            self._with_response = "write" in props and os.environ.get("N8_BLE_NORESP") != "1"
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

    # --- Verbindung --------------------------------------------------------------------------------
    def _connect(self) -> None:
        last = None
        for attempt in range(5):  # BlueZ meldet kurz nach einer Trennung oft „In Progress“
            self._client = self._bleak.BleakClient(self.address)
            try:
                self._lp.run(self._client.connect(), 30)
                return
            except Exception as e:  # noqa: BLE001
                last = e
                time.sleep(2.0)
        raise RuntimeError(f"Keine Verbindung zum Adapter {self.address} – eingeschaltet? Odmaster getrennt? ({last})")

    # --- TIDRADIO: AT-Kanal ------------------------------------------------------------------------
    def _on_at(self, _sender, data: bytearray) -> None:
        with self._cond:
            self._at.append(bytes(data))
            self._cond.notify_all()

    def at(self, command: str, wait: float = 2.0) -> str:
        """Schickt einen AT-Befehl an den Adapter (nicht ans Funkgerät) und liefert die Antwort als Text."""
        with self._cond:
            self._at.clear()
        self._lp.run(self._client.write_gatt_char(AT_WRITE, (command + "\r\n").encode(), response=True), 10)
        deadline = time.monotonic() + wait
        with self._cond:
            while time.monotonic() < deadline:
                text = b"".join(self._at).decode("latin-1")
                if "OK" in text or "ERROR" in text or (text.startswith("+") and text.endswith("\n")):
                    break  # manche Abfragen (AT+BAUD?) enden ohne „OK“
                self._cond.wait(0.05)
            time.sleep(0.15)  # doppelte Meldungen abwarten
            packets = list(self._at)
        # BlueZ liefert Meldungen dieses Adapters manchmal doppelt → erkennen und künftig verwerfen
        if len(packets) >= 2 and len(packets) % 2 == 0 and packets[0::2] == packets[1::2]:
            self._dedup = True
            packets = packets[0::2]
        return b"".join(packets).decode("latin-1").strip()

    def _adapter_baud(self) -> int | None:
        import re

        m = re.search(r"BAUD:\s*(\d+)", self.at("AT+BAUD?"))
        return int(m.group(1)) if m else None

    def _setup_tidradio(self) -> None:
        self._lp.run(self._client.start_notify(AT_NOTIFY, self._on_at), 15)
        name = self.at("AT+NAME?")
        have = self._adapter_baud()
        note = ""
        if have != self.baudrate and self.baudrate in AT_BAUD_CODES:
            # wie Odmaster: Baudrate umstellen, Adapter neu starten, neu verbinden
            self.at(f"AT+BAUD={AT_BAUD_CODES[self.baudrate]}")
            try:
                self.at("AT+RST", wait=1.0)
            except Exception:  # noqa: BLE001  (Adapter trennt beim Neustart)
                pass
            try:
                self._lp.run(self._client.disconnect(), 10)
            except Exception:  # noqa: BLE001
                pass
            time.sleep(3.0)
            self._connect()
            self._lp.run(self._client.start_notify(AT_NOTIFY, self._on_at), 15)
            new = self._adapter_baud()
            if new != self.baudrate:
                raise RuntimeError(f"Adapter-Baudrate ließ sich nicht auf {self.baudrate} stellen (meldet {new}).")
            note = f", umgestellt von {have}"
            have = new
        label = name.replace("+NAME:", "").replace("OK", "").strip() or "TIDRADIO"
        self.adapter = f"{label}, Adapter-Baudrate {have}{note}" + (", doppelte Meldungen gefiltert" if self._dedup else "")

    def describe(self) -> str:
        mode = "mit Bestätigung" if self._with_response else "ohne Bestätigung"
        extra = f"; {self.adapter}" if self.adapter else ""
        return (f"Bluetooth {self.address}: {self.channel}; MTU {self.mtu}, Pakete {self._chunk} Byte, "
                f"schreiben {mode}{extra}")

    def stats(self) -> str:
        first = self.rx_first.hex(" ") if self.rx_first else "–"
        return f"gesendet {self.tx_total} Byte, empfangen {self.rx_total} Byte (erste: {first})"

    def _on_data(self, _sender, data: bytearray) -> None:
        data = bytes(data)
        with self._cond:
            if self._dedup:
                if self._last is not None and data == self._last:
                    self._last = None  # zweite Hälfte eines doppelt gelieferten Pakets
                    return
                self._last = data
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

    def set_fast(self, fast: bool) -> None:
        """fast=True: ohne Bestätigung schreiben – mehrere Pakete je Verbindungsintervall, kürzere Pausen."""
        props = set()
        for s in self._client.services:
            for c in s.characteristics:
                if c.uuid.lower() == self._wr:
                    props = set(c.properties)
        self._with_response = ("write" in props) and not (fast and "write-without-response" in props)

    async def _write_all(self, data: bytes) -> None:
        # alle Stücke in einem Zug aus dem Bluetooth-Ablauf heraus, ohne Umweg über den Aufrufer-Faden
        for i in range(0, len(data), self._chunk):
            await self._client.write_gatt_char(self._wr, data[i:i + self._chunk], response=self._with_response)

    def write(self, data: bytes) -> int:
        self._lp.run(self._write_all(bytes(data)), 30)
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
    if len(sys.argv) >= 4 and sys.argv[1] == "at":
        port = BleSerial(PREFIX + sys.argv[2].removeprefix(PREFIX), baudrate=0)
        try:
            print(port.at(" ".join(sys.argv[3:])))
        finally:
            port.close()
        return 0
    print(__doc__)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
