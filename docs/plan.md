# N8-K5Plus – Plan

## Ziel

Eine offene, gepflegte Firmware im N8-Design für das Baofeng K5Plus (UV-5RM, Platine YP07), mit
Handbuch, Anleitung, Bildschirmfotos und Releases wie bei allen N8schicht-Systemen.

## Schritte

| # | Schritt | Stand |
|---|---|---|
| 1 | Grundlage: offene Firmware bf-5rh-firmware-open übernehmen, Build für Firmware und Apps | ✅ 0.1.0 |
| 2 | N8-Design: Startschirm, Farben, Listen/Menü, eigenes Iconset, Logosatz, Startbild | ✅ 0.1.0 |
| 3 | Werkzeuge: `.BF`-Packer, Build-Skript, Simulator für Bildschirmfotos, PDFs, GitHub-Release | ✅ 0.1.0 |
| 4 | Test an echter Hardware (YP07): Flashen, Senden/Empfang, Apps, Leistung | ⏳ offen – braucht ein Gerät |
| 4a | NRF-Variante (5RH10W-V05, FD6818): Treiber mit Werten der Werks-Firmware V0.14 | ✅ 0.2.0 (experimentell) |
| 4c | N8-Flasher: neuestes Release flashen, Apps aufspielen, Rückweg zur Werks-Firmware (NRF) | ✅ 0.3.0 |
| 4d | Bluetooth-Adapter TIDRADIO TD-BL-1 im Flasher (experimentell) | ✅ 0.5.0 – am Gerät zu bestätigen |
| 4e | Flasher: Zertifikate unter Linux, Knopf *Erneut prüfen* | ✅ 0.5.1 |
| 4f | Kanalliste sichern/zurückspielen (Werks-Firmware und N8, CHIRP-Datei, CSV) | ✅ 0.6.0 – am Gerät zu bestätigen |
| 4f2 | Bluetooth: 20-Byte-Pakete, „Verbindung prüfen“, klare Meldung beim Flashen | ✅ 0.6.1 – am Gerät zu bestätigen |
| 4f3 | TD-BL-1: Datenkanal automatisch finden und merken | ✅ 0.6.2 |
| 4f4 | TD-BL-1: Baudrate per AT-Befehl auf 115200, doppelte Meldungen filtern | ✅ 0.6.3 – Sichern am Gerät bestätigt |
| 4f5 | Flashen: Bootloader-Ablehnung 0x03 (auch mit Kabel) – Fehler im Argument-Feld, Wiederholen | ✅ 0.6.5 – am NRF-Gerät per Kabel zu bestätigen |
| 4f6 | Bluetooth-Flashen: Bootloader beendet Rahmen nach ~10 ms Pause | ✅ 0.6.6 geklärt |
| 4f7 | Bluetooth-Flashtest (Testpakete mit unbekanntem Befehl, nichts geschrieben), schnelles Schreiben, Freigabe nur nach Test | ✅ 0.7.0 – am Gerät zu testen |
| 4g | Echter Doppelempfang (Halten 3 s, TDR-AB), Menü in Gruppen mit Symbolen/Nummern/Hilfezeile, feste Sendeleistung 13 Stufen, 0,5 W ab Werk | ✅ 0.8.0 – DW-Zeiten am Gerät zu prüfen |
| 4g1 | BT-Flashen stabilisieren: verlorene Bestätigung (0xE2 nach Zeitüberschreitung) = geschrieben, 10 Versuche, Neustart ab Paket 0 | ✅ 0.8.1 – Flashtest am Gerät bestanden |
| 4g2 | Rückmeldung Gerät: Menü-Hinweis ohne Apps + Apps direkt nach Flashen, Kurztasten FM/SEARCH, S-Meter geglättet und ohne Reste | ✅ 0.9.1 – am Gerät zu prüfen |
| 4g3 | RDS im FM-Radio (RDA5807M), Senden PMR446/Freenet mit FLOCK CE+PMR/FN (0,5 W, schmal, Kanalraster, 180 s) | ✅ 0.9.2 – am Gerät zu prüfen |
| 4g5 | Neues Aussehen (Listen, Chips, Warnkarte), Mikrofonverstärkung `MICGN`, HELLO entfernt, Firmware ohne core::fmt | ✅ 0.9.3 |
| 4g6 | N8schicht-CI durchgehend (Firmware und Apps), Neustart bei Programmfehlern, toter Code entfernt | ✅ 0.9.4 |
| 4g7 | Kachelmenü (4×2, Icons 24 px) für N8-Menü und Einstellungsgruppen | ✅ 0.9.5 |
| 4g8 | Kachelmenü-Fehler am Gerät behoben (Fenster der Einstellungs-App, Wechsel Liste↔Kacheln), Farben ans Display angepasst | ✅ 0.10.1 |
| 4g9 | SPECTRUM flüssig: Live-Kurve, Glättung, Teil-Neuzeichnen, Apps zeichnen öfter | ✅ 0.10.2 – am Gerät zu prüfen |
| 4g13 | Sicherung gegen hängenden Träger: PTT beim Senden in 100-ms-Fenstern ausgewertet, VOX/Rufton nur wenn aktiv | ✅ 0.14.3 – am Gerät zu prüfen |
| 4g12 | Hauptanzeige wie N8-GD-88 (analog), Rauschpegel in Graustufen und als S-Wert, Farben der Vorlage | ✅ 0.14.0 – am Gerät zu prüfen |
| 4g11 | S-Meter nur bei offener Sperre (Spitzenwert grau), SPECTRUM schneller (Retune, App-Takt, Wasserfall in Scheiben), Startbild entfernt | ✅ 0.13.1 – am Gerät zu prüfen |
| 4g10 | LAST mit Seite A/B und Pegel, Markierung im Pegelbalken verblasst über 60 s | ✅ 0.10.4 – am Gerät zu prüfen |
| 4g4 | APRS-Empfang: kein RX-Audio am ADC; FD6818-FSK-Modem (1200 Bd, Sync-Wort `FE FE FE FE` = Flags nach NRZI), AX.25 in der App | 🔬 0.13.0: Test-App APRS – am Gerät zu prüfen, ob Sync/CRC kommen |
| 4f8 | Idee: N8-eigener Updater (Firmware per CPS in den SPI-Flash laden, dann aus dem RAM umkopieren) – Bluetooth ohne Zeitgrenze | 💡 geplant, falls der Flashtest nicht reicht |
| 4g | Kanaleditor im Flasher: Vorlagen für Frequenzen/Bänder, Relaislisten laden, N8-Design | ✅ 0.9.0; Relais nach Locator von repeatermap.de ohne Token ✅ 0.13.3 |
| 4h | Flasher und Kanal-Editor in Dart/Flutter (Windows, Linux), schneller über USB und Bluetooth | ✅ 0.10.0 – Bluetooth-Tempo am Gerät zu bestätigen |
| 4b | NRF an echter Hardware prüfen (Testplan Handbuch 4.6), Rückweg zur Werks-Firmware bestätigen | ⏳ offen |
| 5 | Bereitschaftsanzeige im N8-Funkgerät-Look (Designs wie im N8-Client, soweit 2,9 KB Flash-Rest reichen) | ⏳ |
| 6 | Deutsche Menütexte (Einstellungen, Hinweise) | ⏳ |
| 7 | Kanalliste für die N8schicht (Relais, FRN-Gateways, Simplex) als Vorlage zum Aufspielen | 🔶 0.9.0: Kanal-Editor mit Frequenz-/Bandlisten und Relais aus OpenStreetMap; N8schicht-eigene Liste fehlt noch |
| 8 | CHIRP mit der N8-Firmware prüfen bzw. eigenes Programmier-Werkzeug im Browser (Web Serial) | 🔶 0.9.0: eigenes CPS im N8-Flasher (Werk + N8); Browser-Fassung offen |
| 9 | Ankündigung im N8-Portal bei jedem Release | ⏳ |

## Grenzen

- **Flash:** 60 KB für die Firmware, belegt sind ca. 58 KB. Größere Funktionen gehören in Apps (SPI-Flash).
- **Varianten:** YP07 (FD6818B) und experimentell NRF (FD6818, `--features nrf`); BK4819 und AT1846S sind nicht geplant.
- **Kein Zurück:** Keine Werks-Firmware für YP07 bekannt. Für NRF gibt es Werks-Abbilder V0.13/V0.14 (Rückweg unerprobt).

## Upstream

Änderungen aus [bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open) werden
regelmäßig übernommen. Eigene Änderungen bleiben klein und an wenigen Stellen (`src/ui/*`, `tools/*`),
damit das gut geht.
