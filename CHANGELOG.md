# Änderungen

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
