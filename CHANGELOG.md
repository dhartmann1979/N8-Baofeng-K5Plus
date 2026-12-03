# Änderungen

## 0.2.0 – 2026-12-03

Experimentelle Unterstützung für Platine **NRF** (5RH10W-V05, Anzeige `5RHNRF`, Funkchip FD6818).

- **Neue Datei `N8-K5Plus-NRF.BF`** (Bau mit `cargo build --features nrf`), 58 368 Byte. YP07 bleibt `N8-K5Plus.BF`.
- **FD6818-Werte aus der Werks-Firmware NRF V0.14** übernommen und mit dem FD6818-Treiber der K61-Firmware abgeglichen:
  Start-Register (`0x10`–`0x13`, `0x7B`, `0x19`, `0x2A`, `0x1F`, `0x3E`, `0x77`, `0x4F`, `0x26`), AGC-Tabellen für FM und AM,
  Hub `0x04E0`, Mikrofon `0xE952`, Lautstärke, Ein/Aus-Werte und PA-Verstärkung nach Leistungsstufe
  (LOW `0xD7`, MID/HIGH `0xFF`). Pins, Tasten, Display und Bandumschaltung sind wie bei YP07.
- **Schutz:** Die NRF-Fassung sendet nicht, wenn sie den YP07-Chip (`0x4829`) erkennt.
- **Build und Release:** `tools/build.sh` baut beide Varianten; CI prüft beide auf 61 440 Byte; das Release enthält
  `N8-K5Plus-NRF-<version>.BF` und beide Dateien im Zip.
- **Doku:** Variantentabelle, Testplan für den ersten NRF-Start (Handbuch 4.6) und Rückweg zur Werks-Firmware
  V0.13/V0.14 (Handbuch 4.7). Noch nicht an echter Hardware geprüft.

## 0.1.0 – 2026-12-03

Erste Fassung der N8-Firmware für das Baofeng K5Plus (UV-5RM, Platine YP07).

- **Grundlage:** offene Firmware [bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open)
  (Stand `e52b2360`, GPL v3) mit allen 8 Apps (HELLO, FM, CHANMGR, SATELLITE, SCANQT, SEARCH, SETTINGS, SPECTRUM).
- **N8-Design:** Startschirm *K5PLUS · N8* in N8schicht-Blau (#0A84FF) und -Gelb (#FFD60A), Standardtext
  *DIE N8SCHICHT* / *73 - N8-K5PLUS*; Listen und Menüs mit nachtblauer Titelzeile, blauer Linie und blauer Auswahl;
  Akzentfarbe der Bereitschaftsanzeige in N8schicht-Blau; `VER` zeigt `K5PLUS` / `N8-K5PLUS`.
- **Eigenes N8-Iconset** (12×12, `src/ui/n8icons.rs`): Icons für alle Apps im Menü (*N8 MENU*), bei Auswahl weiß auf Blau.
- **Logosatz** im Stil der N8schicht-Logos (`assets/brand`): Banner 1200×360, App-Icon 512, Mini-Abzeichen 128,
  Symbol – als SVG und PNG; N8-Startbild 160×128 fürs Display.
- **Version** im Startschirm: Release-Builds tragen die Version (`N8_VERSION`) ein, sonst den Git-Stand.
- **Werkzeuge:** `tools/build.sh` (Firmware, `.BF`, Apps), `tools/n8_wrap.py` (`.BF` packen/entpacken, ohne C-Compiler),
  `tools/make_logos.py`, `tools/make_bootlogo.py`, `tools/make_screenshots.sh`, `tools/make_handbuch.sh`;
  `tools/mkapp.py` nimmt auch `llvm-objcopy`/`llvm-nm`, wenn `cargo-binutils` fehlt.
- **Simulator** (`sim/`): zeichnet Startschirm, Bereitschaft, Empfang, Senden, Zweikanal, Flugfunk, Sendesperre,
  Menü und Einstellungen mit dem echten Oberflächen-Code als PNG.
- **Doku:** Handbuch (12 Kapitel, auch PDF), Anleitung (auch PDF), Plan, Impressum, Lizenzen.
- **GitHub:** Build bei jedem Push (Firmware, Apps, Bilder, PDFs); Release mit allen Dateien bei einem Tag `v*`.
- Noch nicht an echter Hardware geprüft.
