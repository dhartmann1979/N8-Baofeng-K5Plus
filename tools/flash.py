#!/usr/bin/env python3
import argparse
import struct
import sys
import time
from pathlib import Path

import serial

HEADER = 0xAA
FOOTER = 0xEF

CMD_HANDSHAKE = 0x01
CMD_UPDATE = 0x03
CMD_UPDATE_DATA_PACKAGES = 0x04
CMD_UPDATE_DATA_PACKAGES2 = 0x05
CMD_UPDATE_END = 0x45

ACK = 0x06

CHUNK_SIZE = 1024
REGION1_MAX_BYTES = 0xF000  # 60KB application area, bootloader-enforced
REGION2_MAX_BYTES = 0x1000  # 4KB system-bootloader scratch area
FRAME_TIMEOUT_S = 2.0
MAX_RETRIES = 5
READ_SLICE_TIMEOUT_S = 0.03

ERROR_NAMES = {  # KDH-Bootloader (vgl. FlintWave kdh-flasher)
    0xE1: "Handshake code error",
    0xE2: "Data verification error (retryable)",
    0xE3: "Incorrect address error",
    0xE4: "Flash write error",
    0xE5: "Command error",
}
FATAL_ERRORS = (0xE3, 0xE4)
PACKAGE_PAUSE_S = 0.02  # kurze Pause nach jedem Datenpaket (Flash-Schreibzeit)
RETRY_PAUSE_S = 0.1
BLE_RETRY_PAUSE_S = 0.3  # Bluetooth: Antworten auf Bruchstücke abwarten, dann verwerfen
BLE_DATA_RETRIES = 10
TRANSFER_ATTEMPTS = 3  # ganze Übertragung ab Anmeldung neu, wenn ein Paket nicht durchgeht
STATS = {"wiederholt": 0, "bestaetigung_verloren": 0, "neustarts": 0}


def _error_name(code: int) -> str:
    return ERROR_NAMES.get(code, f"Unknown error code 0x{code:02X}")


def _crc16_xmodem(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) if (crc & 0x8000) else (crc << 1)
        crc &= 0xFFFF
    return crc


def _pack(cmd: int, cmd_args: int, data: bytes) -> bytes:
    body = bytes([cmd, cmd_args, (len(data) >> 8) & 0xFF, len(data) & 0xFF]) + data
    crc = _crc16_xmodem(body)
    return bytes([HEADER]) + body + bytes([(crc >> 8) & 0xFF, crc & 0xFF, FOOTER])


def _read_exact_deadline(port: serial.Serial, n: int, deadline: float) -> bytes | None:
    buf = bytearray()
    while len(buf) < n:
        if time.monotonic() > deadline:
            return None
        chunk = port.read(n - len(buf))
        if chunk:
            buf.extend(chunk)
    return bytes(buf)


def _read_frame(port: serial.Serial, timeout_s: float):
    """Returns ("frame", cmd, cmd_args) | ("timeout", saw_bytes) | ("malformed", msg)."""
    deadline = time.monotonic() + timeout_s
    saw_bytes = False

    while True:
        b = _read_exact_deadline(port, 1, deadline)
        if b is None:
            return ("timeout", saw_bytes)
        saw_bytes = True
        if b[0] == HEADER:
            break

    header_body = _read_exact_deadline(port, 4, deadline)
    if header_body is None:
        return ("timeout", True)
    cmd, cmd_args, len_hi, len_lo = header_body
    data_len = (len_hi << 8) | len_lo

    data = b""
    if data_len:
        data = _read_exact_deadline(port, data_len, deadline)
        if data is None:
            return ("timeout", True)

    crc_bytes = _read_exact_deadline(port, 2, deadline)
    if crc_bytes is None:
        return ("timeout", True)
    footer = _read_exact_deadline(port, 1, deadline)
    if footer is None:
        return ("timeout", True)
    if footer[0] != FOOTER:
        print(f"    [INFO] frame footer was 0x{footer[0]:02X}")

    body = bytes([cmd, cmd_args, len_hi, len_lo]) + data
    expected_crc = _crc16_xmodem(body)
    got_crc = (crc_bytes[0] << 8) | crc_bytes[1]
    if expected_crc != got_crc:
        return (
            "malformed",
            f"CRC mismatch: expected {expected_crc:04X}, got {got_crc:04X}",
        )

    return ("frame", cmd, cmd_args)


def _send_command(
    port: serial.Serial,
    cmd: int,
    cmd_args: int,
    data: bytes,
    retries: int,
    tolerate_no_response: bool,
    log=None,
) -> tuple[int, int]:
    frame_bytes = _pack(cmd, cmd_args, data)
    last_error = "(no attempts made)"
    saw_any_bytes = False
    unclear = False  # ein früherer Versuch blieb ohne eindeutige Antwort (Zeitüberschreitung, Bruchstück, 0xE1)
    pause = BLE_RETRY_PAUSE_S if hasattr(port, "describe") else RETRY_PAUSE_S

    for _attempt in range(retries):
        if _attempt:
            STATS["wiederholt"] += 1
            time.sleep(pause)
        port.reset_input_buffer()
        try:
            port.write(frame_bytes)
        except serial.SerialException as e:
            last_error = f"write failed: {e}"
            continue

        outcome = _read_frame(port, FRAME_TIMEOUT_S)
        kind = outcome[0]
        if kind == "frame":
            _, resp_cmd, resp_cmd_args = outcome
            saw_any_bytes = True
            if resp_cmd_args == ACK and resp_cmd not in ERROR_NAMES:
                return resp_cmd, resp_cmd_args
            # Fehlercode steht je nach Bootloader im Befehls- ODER im Argument-Feld
            # (z. B. Antwort 0x03/0xE2 = Paket 0x03 nicht angenommen, Prüfung fehlgeschlagen).
            code = resp_cmd if resp_cmd in ERROR_NAMES else resp_cmd_args
            detail = (f"{_error_name(code)} (Antwort 0x{resp_cmd:02X}/0x{resp_cmd_args:02X}, "
                      f"Versuch {_attempt + 1}/{retries})")
            if code in FATAL_ERRORS:
                raise RuntimeError(f"denied: cmd=0x{cmd:02X}: {detail}")
            if cmd == CMD_UPDATE and code == 0xE2 and unclear:
                # Der Bootloader zählt die Schreibadresse nur nach erfolgreichem Schreiben um 1 KB weiter und meldet
                # 0xE2, wenn die Paketnummer nicht dazu passt. Nach einer verlorenen Antwort heißt 0xE2 also:
                # dieses Paket ist schon geschrieben.
                STATS["bestaetigung_verloren"] += 1
                if log:
                    log(f"  Paket {cmd_args}: Bestätigung war verloren, Paket ist schon geschrieben")
                return resp_cmd, ACK
            unclear = code == 0xE1
            last_error = detail  # E1/E2/E5 oder unerwartet: Paket erneut senden
            continue
        elif kind == "timeout":
            _, saw_bytes = outcome
            if saw_bytes:
                saw_any_bytes = True
            last_error = "timed out waiting for response"
            unclear = True
        else:  # "malformed"
            _, msg = outcome
            saw_any_bytes = True
            last_error = msg
            unclear = True

    if tolerate_no_response and not saw_any_bytes:
        print("    (no ACK)")
        return cmd, ACK

    raise RuntimeError(f"cmd=0x{cmd:02X} failed after {retries} retries: {last_error}")


def _parse_bf(path: str) -> tuple[bytes, bytes]:
    """Returns (region1_bytes, region2_bytes); region2 is b"" if absent."""
    raw = Path(path).read_bytes()
    if len(raw) < 16:
        raise RuntimeError(f"{path}: too small to be a .BF file ({len(raw)} bytes)")
    cnt_parts, len_fw, len_data = struct.unpack_from(">BLL", raw, 0)
    if cnt_parts not in (1, 2):
        raise RuntimeError(
            f"{path}: unexpected region count {cnt_parts} in header (expected 1 or 2)"
        )
    region1 = raw[16 : 16 + len_fw]
    if len(region1) != len_fw:
        raise RuntimeError(
            f"{path}: header claims region1={len_fw}B but file only has {len(region1)}B"
        )
    region2 = b""
    if cnt_parts == 2:
        region2 = raw[16 + len_fw : 16 + len_fw + len_data]
        if len(region2) != len_data:
            raise RuntimeError(
                f"{path}: header claims region2={len_data}B but file only has {len(region2)}B"
            )
    return region1, region2


def _send_region(port: serial.Serial, label: str, payload: bytes, log=print, progress=None) -> None:
    total_packages = -(-len(payload) // CHUNK_SIZE) if payload else 0
    log(f"{label}: {len(payload)} bytes, {total_packages} packages")
    last_printed_pct = -1
    for seq in range(total_packages):
        start = seq * CHUNK_SIZE
        end = min(start + CHUNK_SIZE, len(payload))
        chunk = payload[start:end]
        if len(chunk) < CHUNK_SIZE:
            chunk = chunk + bytes(CHUNK_SIZE - len(chunk))

        retries = BLE_DATA_RETRIES if hasattr(port, "describe") else MAX_RETRIES
        _send_command(port, CMD_UPDATE, seq & 0xFF, chunk, retries, False, log)
        time.sleep(PACKAGE_PAUSE_S)

        pct = (seq + 1) * 100 // total_packages
        if progress is not None:
            progress(seq + 1, total_packages)
        elif pct != last_printed_pct:
            print(f"\r    {pct}% ({seq + 1}/{total_packages})", end="", flush=True)
            last_printed_pct = pct
    if total_packages and progress is None:
        print()


CMD_PROBE = 0x7F  # gibt es im Bootloader nicht → heil angekommen = Antwort 0xE5, zerschnitten = 0xE1
BT_TEST_FRAMES = 8
BT_TEST_MIN_GOOD = 7  # ein zerschnittenes Testpaket ist kein Problem: jedes Datenpaket hat 10 Versuche


def bt_link_test(port, log=print, frames: int = BT_TEST_FRAMES) -> tuple[int, int]:
    """Schickt `frames` Rahmen in voller Datenpaket-Größe (1032 Byte) mit einem unbekannten Befehl.

    Der KDH-Bootloader prüft erst die Prüfsumme (falsch → 0xE1), dann den Befehl (unbekannt → 0xE5, ohne
    Zustandsänderung). So zeigt sich gefahrlos, ob ganze Pakete ohne Lücke > 10 ms ankommen."""
    good = 0
    for n in range(frames):
        port.reset_input_buffer()
        payload = bytes((n * 37 + i) & 0xFF for i in range(CHUNK_SIZE))
        t0 = time.monotonic()
        port.write(_pack(CMD_PROBE, n & 0xFF, payload))
        sent = time.monotonic() - t0
        outcome = _read_frame(port, FRAME_TIMEOUT_S)
        if outcome[0] == "frame" and outcome[1] == CMD_PROBE and outcome[2] == 0xE5:
            good += 1
            verdict = "heil angekommen"
        elif outcome[0] == "frame":
            verdict = f"zerschnitten (Antwort 0x{outcome[1]:02X}/0x{outcome[2]:02X})"
        else:
            verdict = "keine gültige Antwort"
        log(f"  Testpaket {n + 1}/{frames}: {verdict}, gesendet in {sent * 1000:.0f} ms")
        time.sleep(0.3)  # Antworten auf Bruchstücke abwarten und verwerfen
    port.reset_input_buffer()
    return good, frames


def bt_flash_test(port_name: str, log=print, baud: int = 115200) -> tuple[int, int]:
    """Bluetooth-Flashtest im Flash-Modus: Anmeldung, dann Testpakete. Schreibt nie etwas."""
    import n8_ble

    port = n8_ble.BleSerial(port_name, baudrate=baud, timeout=READ_SLICE_TIMEOUT_S)
    try:
        log(port.describe())
        _send_command(port, CMD_HANDSHAKE, 0, b"BOOTLOADER", MAX_RETRIES, False)
        log("Bootloader meldet sich. Testpakete ohne Bestätigung (schnell):")
        port.set_fast(True)
        result = bt_link_test(port, log)
        log(f"Ergebnis: {result[0]} von {result[1]} heil. {port.stats()}")
        return result
    finally:
        port.close()


def flash(bf_path: str, port_name: str, baud: int = 115200, log=print, progress=None) -> None:
    """N8: log/progress erlauben den Einsatz im N8-Flasher (Fenster statt Konsole)."""
    region1, region2 = _parse_bf(bf_path)
    for k in STATS:
        STATS[k] = 0

    if len(region1) > REGION1_MAX_BYTES:
        raise RuntimeError(
            f"region1 is {len(region1)} bytes, exceeds the 60KB application area "
            f"({REGION1_MAX_BYTES} bytes) -- bootloader will reject this with 0xE2"
        )
    if len(region2) > REGION2_MAX_BYTES:
        raise RuntimeError(
            f"region2 is {len(region2)} bytes, exceeds the 4KB system-bootloader area "
            f"({REGION2_MAX_BYTES} bytes) -- bootloader will reject this with 0xE2"
        )
    region1_packages = -(-len(region1) // CHUNK_SIZE)
    region2_packages = -(-len(region2) // CHUNK_SIZE) if region2 else 0
    if region1_packages > 255 or region2_packages > 255:
        raise RuntimeError(
            "more than 255 packages in one region -- package count is a single byte on the wire"
        )

    if port_name.lower().startswith("ble:"):  # N8: Bluetooth-Adapter (tools/n8_ble.py)
        import n8_ble  # KDH-Bootloader: Rahmenende nach ~10 ms ohne Byte → vor dem Schreiben Funktest

        port = n8_ble.BleSerial(port_name, baudrate=baud, timeout=READ_SLICE_TIMEOUT_S)
    else:
        port = serial.Serial(
            port_name,
            baudrate=baud,
            bytesize=serial.EIGHTBITS,
            parity=serial.PARITY_NONE,
            stopbits=serial.STOPBITS_ONE,
            timeout=READ_SLICE_TIMEOUT_S,
        )
    port.dtr = True
    port.rts = True
    ble = hasattr(port, "describe")
    if ble:
        log(port.describe())

    try:
        log("handshake...")
        try:
            _send_command(port, CMD_HANDSHAKE, 0, b"BOOTLOADER", MAX_RETRIES, False)
        except RuntimeError as e:
            if not ble:
                raise
            got = port.rx_total
            raise RuntimeError(
                "Bootloader antwortet nicht über Bluetooth – es wurde nichts geschrieben, das Gerät ist "
                f"unverändert. ({port.stats()}) "
                + ("Es kamen Bytes zurück, aber kein gültiger Rahmen – vermutlich ist das der Befehlskanal des "
                   "Adapters statt des Datenkanals, oder die Baudrate passt nicht. Erst „Verbindung prüfen“ drücken "
                   "(Gerät normal an): Der Flasher probiert alle Kanäle und merkt sich den richtigen. "
                   if got else
                   "Es kam gar nichts zurück: Gerät wirklich im Flash-Modus (Display dunkel)? Sonst reicht der "
                   "Adapter den Bootloader nicht durch. ")
                + "Zum Flashen ist das Kabel der sichere Weg. "
                f"[{e}]"
            ) from e

        if ble:
            # Vor dem ersten Schreiben: ganze 1-KB-Rahmen mit einem ungültigen Befehl schicken. Kommen sie heil an,
            # antwortet der Bootloader 0xE5 (Befehl unbekannt) – geschrieben wird dabei nie etwas.
            port.set_fast(True)
            good, total = bt_link_test(port, log)
            if good < min(total, BT_TEST_MIN_GOOD):
                raise RuntimeError(
                    f"Bluetooth-Funktest nicht bestanden: {good} von {total} Testpaketen kamen heil an. Es wurde "
                    "nichts geschrieben, das Gerät ist unverändert. Der Bootloader beendet ein Paket nach ~10 ms "
                    "ohne Byte; über diese Bluetooth-Verbindung entstehen längere Pausen. Zum Flashen das "
                    "USB-Kabel nehmen (oder Handbuch 4.9: kürzeres Verbindungsintervall).")
        for transfer in range(TRANSFER_ATTEMPTS):
            try:
                if transfer:
                    # Der Bootloader nimmt die Anmeldung in jedem Zustand an und beginnt mit dem Paketzähler
                    # wieder bei 0 – ein abgebrochener Durchgang wird so einfach komplett neu geschrieben.
                    STATS["neustarts"] += 1
                    log(f"Übertragung neu ab Paket 0 (Durchgang {transfer + 1}/{TRANSFER_ATTEMPTS})...")
                    time.sleep(1.0)
                    port.reset_input_buffer()
                    _send_command(port, CMD_HANDSHAKE, 0, b"BOOTLOADER", MAX_RETRIES, False)
                log(
                    f"region1 (application, 0x08001000+): declared packages: {region1_packages}"
                )
                _send_command(
                    port,
                    CMD_UPDATE_DATA_PACKAGES,
                    0,
                    bytes([region1_packages & 0xFF]),
                    MAX_RETRIES,
                    False,
                )
                _send_region(port, "sending region1", region1, log, progress)

                if region2_packages:
                    log(
                        f"region2 (system bootloader, 0x1FFFE400+): declared packages: {region2_packages}"
                    )
                    _send_command(
                        port,
                        CMD_UPDATE_DATA_PACKAGES2,
                        0,
                        bytes([region2_packages & 0xFF]),
                        MAX_RETRIES,
                        False,
                    )
                    _send_region(port, "sending region2", region2, log, progress)
                else:
                    log(
                        "region2: empty, skipping CMD_UPDATE_DATA_PACKAGES2 (unverified against real hardware)"
                    )

                break
            except RuntimeError as e:
                if str(e).startswith("denied"):
                    raise
                if transfer == TRANSFER_ATTEMPTS - 1:
                    if ble:
                        raise RuntimeError(
                            f"Flashen per Bluetooth nach {TRANSFER_ATTEMPTS} Durchgängen abgebrochen. Die Firmware "
                            "ist unvollständig, der Bootloader aber unverändert: Gerät aus, wieder im Flash-Modus "
                            "einschalten und per USB-Kabel flashen (oder nochmal per Bluetooth). "
                            f"[{e}]") from e
                    raise
                log(f"Paket ging nicht durch ({e}).")

        log("finished...")
        _send_command(port, CMD_UPDATE_END, 0, b"", 2, True)
        log(f"Statistik: {STATS['wiederholt']} Wiederholungen, {STATS['bestaetigung_verloren']} verlorene "
            f"Bestätigungen, {STATS['neustarts']} Neustarts")
        log("succeed!")
    finally:
        port.close()


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "bf",
        help="wrapped+encrypted .BF firmware image (see uv5rm-wrap-tool / bao_fw_tool.py)",
    )
    parser.add_argument("port", help="serial port, e.g. /dev/ttyUSB0 or COM3")
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument(
        "--ja",
        action="store_true",
        help="N8: Sicherheitsabfrage überspringen (YP07 geprüft, Risiken gelesen)",
    )
    args = parser.parse_args()

    # N8: Flashen ist endgültig und die Datei muss zur Platine passen – vorher bestätigen lassen.
    if not args.ja:
        print(
            "N8-K5Plus: Flashen ist endgültig (für YP07 ist keine Werks-Firmware bekannt).\n"
            "Taste 8 beim Einschalten: '5RHNRFB-YP07' -> N8-K5Plus.BF, '5RHNRF' -> N8-K5Plus-NRF.BF.\n"
            "Senden nur mit Amateurfunk-Zulassung (FLOCK = CE HAM)."
        )
        try:
            answer = input("Gerät geprüft und Risiken verstanden? Zum Fortfahren 'ja' eingeben: ")
        except EOFError:
            answer = ""
        if answer.strip().lower() != "ja":
            print("Abgebrochen, nichts geschrieben.")
            return 1

    try:
        flash(args.bf, args.port, args.baud)
    except Exception as e:
        print(f"\n[ERR] failed: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
