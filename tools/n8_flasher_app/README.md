# N8-Flasher (Flutter)

Flasher und Kanal-Editor (N8-CPS) für das Baofeng K5Plus in einem Programm – für Windows und Linux.

- `lib/core/` – Protokolle ohne Oberfläche: KDH-Bootloader (`bootloader.dart`), N8-CPS (`cps_proto.dart`),
  Kanalsicherung mit Werks- und N8-Firmware (`kanaele.dart`), Codeplug (`codeplug.dart`), Relais
  (`repeater.dart`), Release und Apps (`firmware.dart`), USB (`serial_link.dart`) und Bluetooth-Adapter
  TD-BL-1 (`ble_link.dart`).
- `lib/ui/` – Oberfläche im N8-Design (Farben wie `src/ui/n8icons.rs`, Iconset und Banner aus
  `tools/flasher/make_art.py`).
- `test/` – Tests mit nachgebautem Bootloader und nachgebautem N8-Gerät; der Codeplug wird byte-genau gegen
  die Python-Werkzeuge (`tools/n8_cps.py`) geprüft (`test/fixtures`). `sh test/pty/run.sh` (Linux, root
  bzw. sudo) prüft den echten USB-Weg mit libserialport an Pseudo-Terminals.
- Protokoll: `~/.n8-k5plus-flasher/protokoll.log` – jeder Schritt und jeder Fehler mit Aufrufstapel.

```sh
flutter test                       # Tests
flutter build linux --release      # build/linux/x64/release/bundle/n8-flasher
flutter build windows --release    # build\windows\x64\runner\Release\N8-Flasher.exe
```

Linux braucht zum Bauen `clang cmake ninja-build pkg-config libgtk-3-dev`, zum Laufen GTK 3 und für
Bluetooth BlueZ; für das USB-Kabel muss der Benutzer in der Gruppe `dialout` sein.

Flashen ist endgültig. Senden ab Werk nur mit `FLOCK = CE HAM`.
