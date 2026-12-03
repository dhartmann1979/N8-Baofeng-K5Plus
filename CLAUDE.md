# Regeln für dieses Repository (N8-K5Plus)

- **Keine Pull Requests.** Änderungen direkt auf `main` committen und pushen.
- **Immer gleich releasen:** Version in `CHANGELOG.md` (deutsch, `## x.y.z – JJJJ-MM-TT`) und im Handbuch
  hochzählen, dann Tag `vX.Y.Z` pushen – der Workflow `.github/workflows/build.yml` baut und erstellt das Release.
- Doku wie in allen N8-Repos: README mit Banner, Handbuch und Anleitung (deutsch, auch PDF), Plan,
  Bildschirmfotos aus dem Simulator (`tools/make_screenshots.sh`), Impressum, Lizenzen.
- N8-Design: Farben und Iconset in `src/ui/n8icons.rs`, Logosatz in `assets/brand` (`tools/make_logos.py`).
- N8-Flasher mit Kanal-Editor in `tools/n8_flasher_app/` (Dart/Flutter, `flutter test`); Bilder:
  `tools/flasher/make_art.py`, Test der Python-Werkzeuge: `tools/flasher/test_flasher.py`; die Release-Dateinamen
  `N8-K5Plus-vX.BF`, `N8-K5Plus-NRF-vX.BF`, `N8-K5Plus-vX.zip` nicht ändern – der Flasher sucht danach.
- **Jedes Release komplett:** Anleitung, Handbuch (auch PDF) und Bildschirmfotos im Repo nachziehen und im
  N8-Portal eine Release-News (`release_announce`, System `n8schicht`, Produkt „N8 K5Plus“, Banner = Galerie 111)
  mit Changelog, Bildern und Downloads (Flasher, Zip, PDFs als Link) veröffentlichen.
- Firmware darf 61 440 Byte nicht überschreiten (`tools/build.sh` meldet die Größe, CI prüft sie).
- Platinen: YP07 (`N8-K5Plus.BF`) und experimentell NRF/5RH10W-V05 (`--features nrf`, `N8-K5Plus-NRF.BF`); keine weiteren.
  Senden ab Werk nur `FLOCK = CE HAM`. Flashen ist endgültig – in der Doku immer darauf hinweisen.
  Nie etwas auf Daniels Gerät flashen ohne seine ausdrückliche Zustimmung.
