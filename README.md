<p align="center">
  <img src="assets/brand/n8-k5plus-banner.png" width="720" alt="N8 K5Plus – Firmware fürs Baofeng K5Plus">
</p>

<h1 align="center">N8-K5Plus</h1>
<p align="center"><b>Offene Firmware im N8-Design für das Baofeng K5Plus (UV-5RM-Familie).</b><br>
Ein Projekt von <a href="https://github.com/dhartmann1979/n8schicht">Die N8schicht</a>.</p>

<p align="center">
  <a href="docs/handbuch/de/Handbuch.md">📖 Handbuch</a> ·
  <a href="docs/anleitung/de/README.md">📘 Anleitung</a> ·
  <a href="docs/plan.md">🗺️ Plan</a> ·
  <a href="CHANGELOG.md">📝 Änderungen</a> ·
  <a href="IMPRESSUM.md">⚖️ Impressum</a>
</p>

<p align="center">
  <img src="docs/screenshots/bereit-kanal.png" width="240" alt="Bereitschaft: VFO A groß, VFO B schlank">
  <img src="docs/screenshots/zweikanal.png" width="240" alt="Doppelempfang mit S-Meter je Kanal">
  <img src="docs/screenshots/menue.png" width="240" alt="N8-Menü wie beim N8-GD-88">
</p>

> **⚠️ Erst lesen, dann flashen.** Die Firmware läuft auf der Platinenvariante **`YP07`**
> (Funkchip FD6818B, Datei `N8-K5Plus.BF`) und **experimentell** auf **`NRF`** (Platine 5RH10W-V05,
> Funkchip FD6818, Datei `N8-K5Plus-NRF.BF`). Welche Platine dein Gerät hat, zeigt es beim Einschalten
> mit gedrückter Taste **8** ([Anleitung](docs/anleitung/de/README.md#1-passt-mein-gerät)).
> **Flashen ist endgültig:** Für YP07 ist keine Werks-Firmware bekannt; für NRF gibt es Werks-Abbilder,
> der Rückweg ist aber nicht erprobt. Die N8-Fassung ist noch nicht an echter Hardware geprüft;
> Rückmeldungen bitte als Issue.

> **Stand 0.14.4:** APRS-Test mit Pegel in Echtzeit, frei einstellbarem Modem, **Auto-Suche** und Diagnose `Sq`. Seit 0.14.3: Sicherung gegen hängenden Träger überarbeitet (PTT wird beim Senden in 100-ms-Fenstern ausgewertet, Störungen auf der PTT-Leitung halten den Sender nicht mehr fest). Seit 0.14.2: Kanalliste repariert: ▲/▼ überspringen keine Kanäle mehr (Tasten entprellt), Kanäle zählen ab 1 wie im Kanal-Editor, Kanalverwaltung zeigt Nummern. Seit 0.14.1: Sicherung gegen hängenden Träger beim Senden, Rauschpegel nur bei Kanal A. Seit 0.14.0: Hauptanzeige **genau wie beim N8-GD-88, nur analog**: Statuszeile `RX NFM AFU DUAL`, großer Kanal mit RX/TX-Plakette, Frequenz und Leistung, **Analogzeile** (CTCSS/DCS, Ablage, dBm), S-Meter-Feld mit großem S-Wert, zweiter Kanal zweizeilig; **Rauschpegel als Graustufen und S-Wert** im S-Meter, Farben der GD-88-Vorlage auf blassem Dunkelblau, die Signalzeile entfällt. Seit 0.13.3: Kanal-Editor holt **Relais nach QTH-Locator direkt von repeatermap.de** – ohne Zugangsschlüssel, nur FM in 2 m/70 cm, mit Ablage und CTCSS. Seit 0.13.2: APRS-App mit **NF-Messung** (Taste 6): prüft, ob der Empfangston am Prozessor ankommt. Seit 0.13.1: **S-Meter je Kanal** zeigt nur noch echte Signale (bei offener Rauschsperre) und hält danach den Spitzenwert grau, statt dauernd das Grundrauschen zu zeigen; **SPECTRUM deutlich flüssiger** (halb so viele Chipzugriffe je Messschritt, kein Leerlauf im App-Takt, Wasserfall in Scheiben); **Startbild ganz entfernt** (Firmware, Flasher, Werkzeuge) – Platz für Neues. Seit 0.13.0: Neue Test-App **APRS** (nur Empfang, 144,800 MHz): liest APRS-Pakete über das FSK-Modem des Funkchips und zeigt, ob Bits ankommen (Zähler, Rohbytes, gültige Pakete). Seit 0.12.1: Statuszeile wie beim N8-GD-88 mit **FM/NFM und Leistung** des aktiven Kanals, fette Frequenz und Chipzeile, klarere Icons, **System-Details** (Akku in Volt, Version, Platine) unter *Einstellungen › System & Info*. Seit 0.12.0: Bereitschaft und Menü wie beim **N8-GD-88**: **VFO A groß, VFO B schlank**, je Kanal ein **S-Meter** mit S0–S9+dB und dBm, **FM/NFM** und **Leistung** neben der Frequenz; **Kachelmenü** mit Nummern und Namen, **Ziffer 1–8** öffnet direkt (auch in den Einstellungen); kein Startbildschirm mehr (sofort betriebsbereit); Namen mit Umlauten können keinen Absturz mehr auslösen. Seit 0.11.0: Design und Stabilität wie beim Schwesterprojekt **N8-GD-88**: Statuszeile in N8-Blau mit Zustand (`RUHE`/`RX`/Sendezeit), Kopfzeilen mit N8-Marke, Auswahl in N8-Blau; **Absturzprotokoll** (*NEUSTART NACH FEHLER* mit Fehlerart und Adresse, Symbole im Release); N8-Flasher mit Kopfleiste, Navigation links, Seiten *Protokoll* und *Über & Impressum*. Seit 0.10.4: Fußzeile zeigt das **letzte Signal mit Seite** (`LAST B -28dBm`), die Markierung im Pegelbalken verblasst über 60 s. Seit 0.10.3: N8-Flasher stürzt beim USB-Schließen nicht mehr ab. Seit 0.10.2: **SPECTRUM butterweich** (Kurve läuft live mit, geglättet, nur Änderungen werden gezeichnet). Seit 0.10.1: Kachelmenü am Gerät repariert, Farben ans echte Display angepasst (Einstellungs-App neu aufspielen). Seit 0.10.0: N8-Flasher und Kanal-Editor in Dart/Flutter, schneller über USB und Bluetooth. Seit 0.9.5: **Kachelmenü** im N8-Design (N8-Menü und Einstellungsgruppen als großes Icon-Raster). Seit 0.9.4: Durchgehend im **N8schicht-CI** (Nachthimmel, N8-Pille Blau → Lila, Wortmarke N8), auch in allen Apps; stabiler (Neustart statt Hänger bei Programmfehlern), aufgeräumt. Seit 0.9.3: **Neues Aussehen** (Listen mit Auswahlbalken, Trennlinien und Rollbalken, farbige Chips in der Bereitschaftsanzeige), **Mikrofonverstärkung** `MICGN`, HELLO-App entfernt (Apps nach dem Update neu aufspielen). Seit 0.9.2: **RDS** im FM-Radio (Sendername, Radiotext), Senden auf **PMR446/Freenet** mit `FLOCK = CE+PMR/FN` (0,5 W, schmal, nur Kanäle, 180 s; feste Antenne vorgeschrieben – auf eigene Verantwortung). Seit 0.9.1: Menü sagt, wenn Apps fehlen (Flasher spielt sie direkt nach dem Flashen auf), Kurztasten FM-Radio/SEARCH gehen, S-Meter ruhiger und ohne Reste. Seit 0.9.0: Neuer **Kanal-Editor (N8-CPS)** im Flasher: Kanaltabelle mit allen Feldern, Frequenzlisten (Anruf, Simplex, Relaisraster, PMR, Freenet …), Bandlisten mit Bandplan und Raster, **analoge Relais rund um den eigenen Locator** aus OpenStreetMap, repeatermap.de oder CSV. Seit 0.8.1: Flashen per Bluetooth stabiler. Seit 0.8.0: Echter **Doppelempfang** (hält 3 s nach dem Signal, `TDR-AB`), **Einstellungsmenü in Gruppen** mit N8-Symbolen, Nummern und deutscher Hilfezeile, **Sendeleistung in 13 Stufen** (0,25–8 W, geschätzt), ab Werk **0,5 W**. Seit 0.7.0: **Bluetooth-Flashtest**: prüft gefahrlos, ob der TD-BL-1 ganze Datenpakete ohne Funkpause durchbringt, und gibt Flashen per Bluetooth nur dann frei. Seit 0.6.3 geht der TD-BL-1 für Kanalliste und Apps. Seit 0.6.5 wiederholt der Flasher abgelehnte Pakete. Seit 0.6.0: der N8-Flasher **sichert die Kanalliste und spielt sie zurück** – mit Werks-Firmware und N8-K5Plus, als CHIRP-Datei. Seit 0.5.1 lädt der Flasher das Release jetzt auch unter Linux-Verteilungen ohne Zertifikatsfehler und hat den Knopf *Erneut prüfen*. Seit 0.5.0 spricht der N8-Flasher experimentell auch den Bluetooth-Adapter **TIDRADIO TD-BL-1**. Seit 0.4.0: neuer Einschaltbildschirm im Stil des N8-Funkdisplays (Modell, Akku-Volt, Version). Seit 0.3.0 gibt es den **N8-Flasher** für Windows und Linux. Seit 0.2.0 gibt es die NRF-Variante (`N8-K5Plus-NRF.BF`, experimentell). Dazu N8-Design (Startbild, Farben, Menü mit eigenem Iconset, Logosatz), Build mit
> fertigem `.BF`-Abbild, alle 8 Apps, PC-Simulator für Bildschirmfotos, Handbuch und Anleitung
> auch als PDF. Fertige Dateien gibt es unter [Releases](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/releases).

## Was es kann

| | |
|---|---|
| 📻 **Funkbetrieb** | 2 m und 70 cm (FM/NFM), Flugfunk-Empfang (AM), zwei Seiten A/B mit Zweikanal-Überwachung, VFO und 999 Kanäle mit Namen, CTCSS/DCS, Ablage für Relais, Sendeleistung LOW/MID/HIGH |
| 🛡️ **Sendesperre ab Werk** | Senden nur in den Amateurfunkbändern **144–146 MHz** und **430–440 MHz** (Einstellung `FLOCK = CE HAM`). Zusätzlich lässt sich das Senden ganz abschalten (`TXINH`) |
| 🎨 **N8-Design** | Bereitschaft und Kachelmenü wie beim N8-GD-88, Listen und Menüs mit blauer Auswahl, nachtblaue Titelzeile, eigenes Iconset |
| 🧩 **Apps mit N8-Icons** | UKW-Radio, Kanalverwaltung, Satelliten, Ton-Suche, Frequenzsuche, Einstellungen, Spektrum – jede App mit eigenem Icon |
| 📊 **Anzeige** | S-Meter mit dBm, Mikrofonpegel und Sendezeit beim Senden, Akkuspannung, Tastensperre |
| 🖥️ **Simulator** | Die Bildschirme der Firmware laufen auch auf dem PC und liefern die Bilder für Handbuch und Releases |

<p align="center">
  <img src="docs/screenshots/empfang.png" width="240" alt="Empfang mit S-Meter">
  <img src="docs/screenshots/senden.png" width="240" alt="Senden mit Mikrofonpegel">
  <img src="docs/screenshots/einstellungen-radio.png" width="240" alt="Einstellungen">
</p>

## N8-Flasher

<p align="center"><img src="assets/brand/n8-flasher-banner.png" width="480" alt="N8 Flasher"></p>

Ein Fenster statt Kommandozeile: Der **N8-Flasher** holt immer das **neueste Release** von GitHub, nimmt die
Datei für die gewählte Platine (YP07 oder NRF), prüft sie und flasht sie. Danach spielt er die Apps
auf. NRF-Geräte bringt er auf Wunsch zur **Werks-Firmware V0.14/V0.13** zurück (Download mit
SHA-256-Prüfung). Vor dem Schreiben verlangt er drei Bestätigungen und eine Rückfrage. Statt Kabel geht
experimentell auch der Bluetooth-Adapter **TIDRADIO TD-BL-1**.

<p align="center"><img src="docs/screenshots/flasher.png" width="520" alt="N8-Flasher"></p>

**Kanal-Editor (N8-CPS):** Auf der Seite *Kanal-Editor* (Navigation links) bearbeitet der Flasher die Kanalliste wie ein CPS – für
Werks-Firmware und N8-K5Plus, als CHIRP-Datei. Fertige Frequenzlisten, Bandplan mit Raster-Erzeuger, analoge
FM-Relais im Umkreis des eigenen QTH-Locators (repeatermap.de nach Locator mit Ablage und Subton, OpenStreetMap, CSV),
Mehrfach-Bearbeitung, Rückgängig, Prüfung und CSV-Austausch ([Handbuch 4.11](docs/handbuch/de/Handbuch.md#411-der-kanal-editor-n8-cps)).

<p align="center"><img src="docs/screenshots/editor-relais.png" width="640" alt="Kanal-Editor mit Relaisliste"></p>

Seit 0.10.0 ist der Flasher in Dart/Flutter geschrieben und **schneller**: keine feste Pause mehr nach jedem
Paket, Bluetooth-Verbindung bleibt offen, größere BLE-Pakete, Kanalliste wird parallel gelesen.

Download: `N8-K5Plus-Flasher-<version>-Windows.zip` bzw. `…-Linux.tar.gz` unter
[Releases](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/releases). Selbst bauen: siehe
[tools/n8_flasher_app](tools/n8_flasher_app/README.md). Mehr im
[Handbuch, Kapitel 4.8](docs/handbuch/de/Handbuch.md#48-der-n8-flasher).

## Das Gerät

Das **Baofeng K5Plus** ist technisch ein **UV-5RM** (gleiche FCC-ID `2AJGM-5RM`, in CHIRP ein Ableger
des 5RM-Treibers). Innen arbeiten ein **Artery AT32F421** (Cortex-M4, 64 KB Flash), ein Funkchip
**FD6818B**, **FD6818** bzw. **BK4819**, 2 MB SPI-Flash und ein Farbdisplay **160×128**.

| Variante (Taste 8 beim Einschalten) | Funkchip | N8-K5Plus |
|---|---|---|
| **`5RHNRFB-YP07`** | FD6818B | ✅ Ziel dieser Firmware – `N8-K5Plus.BF` |
| **`5RHNRF`** (Platine 5RH10W-V05) | FD6818 | ⚠️ experimentell – `N8-K5Plus-NRF.BF` ([Testplan](docs/handbuch/de/Handbuch.md#46-nrf-erster-test-schritt-für-schritt)) |
| `…BK` / `…FK` | BK4819 | ❌ nicht unterstützt |
| `…L` / v0.06/v0.07 | AT1846S | ❌ nicht unterstützt |

## Selbst bauen

```bash
rustup target add thumbv7em-none-eabi && rustup component add llvm-tools
pip install pyserial pillow
tools/build.sh v0.10.4          # Firmware YP07 + NRF (.bin + .BF) und alle Apps nach build/out/
tools/make_screenshots.sh      # Bildschirmfotos aus dem Simulator nach docs/screenshots/
tools/make_handbuch.sh         # Handbuch und Anleitung als PDF (pandoc + WeasyPrint)
```

Aufspielen (nach der Prüfung in der [Anleitung](docs/anleitung/de/README.md)):

```bash
python3 tools/flash.py build/out/N8-K5Plus.BF COM3                       # Firmware YP07
python3 tools/flash.py build/out/N8-K5Plus-NRF.BF COM3                   # Firmware NRF (experimentell)
python3 tools/install_all.py COM3    # Apps
```

GitHub baut bei jedem Push Firmware, Apps, Bilder und PDFs (Reiter *Actions* → *Build* → *Artifacts*);
ein Versions-Tag `v*` erstellt ein Release.

## Aufbau

```
src/                Firmware (Rust, no_std, AT32F421)
  ui/               Oberfläche: boot.rs (Start), standby.rs (Bereitschaft), list.rs (Listen),
                    launcher.rs (Menü), n8icons.rs (N8-Iconset)
  drivers/          FD6818B-/FD6818-Funkchip (NRF per Feature `nrf`), ST7735-Display, RDA5807-UKW, SPI-Flash
  app/, device/     Bedienlogik, Kanäle, Suchlauf, Senden
  cps/              Programmier-Schnittstelle über das Kabel (Kanäle, Apps)
apps/               Apps, die aus dem SPI-Flash geladen werden
abi/                Schnittstelle zwischen Firmware und Apps
sim/                PC-Simulator: zeichnet die echten Bildschirme als PNG
tools/              build.sh, flash.py, install_all.py, n8_wrap.py, make_*.{sh,py}
  flasher/          N8-Flasher (Fenster, Iconset, Banner, Test mit nachgebautem Bootloader)
assets/brand/       N8-Logosatz (Banner, Icon, Mini, Symbol)
docs/               Handbuch, Anleitung, Plan, Bildschirmfotos, PDFs
```

## Herkunft und Lizenz

N8-K5Plus baut auf der offenen Firmware
[bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open) von sophiel-meow auf
(Stand `e52b2360`, siehe [docs/UPSTREAM-README.md](docs/UPSTREAM-README.md)) und auf der
Hardware-Forschung von [Amo Xu BD4VOW](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE).
Wie das Original steht N8-K5Plus unter der **GNU GPL v3** (siehe [LICENSE](LICENSE)).
Fremde Bestandteile: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Senden ist nur mit gültiger Amateurfunk-Zulassung und nur auf den dafür freigegebenen Frequenzen erlaubt.
Mehr dazu im [Handbuch, Kapitel 3](docs/handbuch/de/Handbuch.md#3-rechtliches-und-risiken).
