<p align="center"><img src="../../../assets/brand/n8-k5plus-banner.png" width="480" alt="N8 K5Plus"></p>

# N8-K5Plus – Anleitung

Die Kurzfassung: in 6 Schritten von der Werks-Firmware zur N8-Firmware.
Alle Einzelheiten stehen im [Handbuch](../../handbuch/de/Handbuch.md).

> **⚠️ Flashen ist endgültig.** Für Platine YP07 ist keine Werks-Firmware zum Zurückspielen bekannt.
> Die NRF-Fassung ist **experimentell** und noch nie auf einem Gerät gelaufen. Senden nur mit Amateurfunk-Zulassung und nur auf 144–146 MHz und 430–440 MHz.

## 1. Passt mein Gerät?

1. Funkgerät ausschalten.
2. Taste **8** gedrückt halten und einschalten.
3. Was steht auf dem Display?
   - **`5RHNRFB-YP07`** → Datei **`N8-K5Plus.BF`**
   - **`5RHNRF`** ohne `YP07` → Datei **`N8-K5Plus-NRF.BF`** (experimentell – erst
     [Testplan und Rückweg](../../handbuch/de/Handbuch.md#46-nrf-erster-test-schritt-für-schritt) lesen
     und die Werks-Firmware herunterladen)
   - **alles andere: nicht flashen.**
4. Ausschalten, ohne eine andere Taste zu drücken.

## 2. Was man braucht

- Programmierkabel mit K-Stecker (USB-Seriell, z. B. CH340)
- PC mit Python 3: `pip install pyserial pillow`
- `N8-K5Plus-<version>.zip` aus den [Releases](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/releases), entpackt
- den COM-Anschluss des Kabels (Windows: Geräte-Manager, z. B. `COM3`; Linux: `/dev/ttyUSB0`)

## 3. Kanäle sichern

Mit [CHIRP](https://chirpmyradio.com) (Modell *Baofeng K5 Plus*) die Kanäle lesen und als `.img` speichern.

## 4. Firmware aufspielen

**Ohne Kommandozeile:** `N8-K5Plus-Flasher-<version>-Windows.zip` (bzw. `…-Linux.tar.gz`) aus den Releases auspacken, `N8-Flasher` starten, Anschluss und
Platine wählen, drei Häkchen setzen, *Flashen* – der Flasher holt die neueste passende Firmware selbst und
kann NRF-Geräte auch zur Werks-Firmware zurückbringen ([Handbuch 4.8](../../handbuch/de/Handbuch.md#48-der-n8-flasher)).
Statt Kabel geht experimentell auch der Bluetooth-Adapter **TIDRADIO TD-BL-1** (Bluetooth-Symbol im Flasher,
[Handbuch 4.9](../../handbuch/de/Handbuch.md#49-ohne-kabel-tidradio-td-bl-1-bluetooth-experimentell)): vorher
Odmaster trennen, dann *Verbindung prüfen* – der Flasher stellt die Baudrate des Adapters selbst auf 115200.
Zum **Flashen** am besten das USB-Kabel. Per Bluetooth erst den **Flashtest** machen (Flash-Modus, schreibt nichts) – nur wenn er besteht, gibt der Flasher Flashen frei. Flashen ist endgültig.
**Kanäle sichern:** im Flasher unter *4 · Kanalliste* → **Sichern** – vor dem Flashen mit *Werks-Firmware*, danach
mit *N8-K5Plus* wieder **Zurückspielen** ([Handbuch 4.10](../../handbuch/de/Handbuch.md#410-kanalliste-sichern-und-zurückspielen)).
Die Datei ist eine CHIRP-Datei (`.img`).
**Kanäle bearbeiten:** *Kanal-Editor …* öffnet das N8-CPS – Kanaltabelle mit Subtönen, Ablage, Leistung,
fertigen Frequenzlisten (Anruf, Simplex, Relaisraster, PMR, Freenet …), Bandplan und Raster sowie analogen
**Relais rund um den eigenen Locator** von repeatermap.de (ohne Anmeldung, mit Ablage und Subton) oder aus OpenStreetMap ([Handbuch 4.11](../../handbuch/de/Handbuch.md#411-der-kanal-editor-n8-cps)).
Sonst so:

1. Gerät aus, Kabel rein.
2. **Beide kleinen Seitentasten** halten und einschalten – das Display bleibt dunkel.
3. Im entpackten Ordner:
   ```
   python tools/flash.py N8-K5Plus.BF COM3        # YP07
   python tools/flash.py N8-K5Plus-NRF.BF COM3    # NRF
   ```
4. Die Sicherheitsfrage mit `ja` beantworten und warten bis `succeed!`. Kabel und Gerät dabei nicht berühren.

Danach startet das Gerät direkt in der Bereitschaft (ohne Startbildschirm): **VFO A groß**, **VFO B schlank**,
je Kanal ein S-Meter (S0–S9+dB, dBm) – farbig bei Signal, ohne Signal der Rauschpegel in Graustufen mit S-Wert. Seit 0.14.0 sieht die Anzeige aus wie die Hauptanzeige des N8-GD-88 (analog). Oben in der Statuszeile stehen `FM`/`NFM` und der Funkdienst (`AFU`, `PMR`, `FN`), die Leistung rechts neben der Frequenz;
die Akkuspannung in Volt zeigt *Einstellungen* → *System & Info* → `43 AKKU`.

<p align="center"><img src="../../screenshots/bereit-kanal.png" width="300" alt="N8-Bereitschaft"></p>

## 5. Apps

**Wichtig:** Ohne diesen Schritt zeigt das N8-Menü nur `EMPTY` (Einstellungen, FM-Radio usw. fehlen). Der
N8-Flasher fragt direkt nach dem Flashen danach. **Nach jedem Firmware-Update** die Apps neu aufspielen (seit 0.9.3 ohne HELLO; freie Plätze werden geleert). Von Hand: Gerät normal einschalten, Bereitschaft abwarten, dann:

```
python tools/install_all.py COM3
```

Das N8-Menü ist wie beim N8-GD-88 aufgebaut: nummerierte Kacheln, **Ziffer 1–8** öffnet direkt. Kachel 8 ist seit
0.13.0 der **APRS-Test** (nur Empfang auf 144,800 MHz, Handbuch Kapitel 8.1). Ein Startbild gibt es seit 0.13.1 nicht mehr.

<p align="center"><img src="../../screenshots/menue.png" width="300" alt="N8-Menü mit Apps"></p>

## 6. Prüfen

- **MENU** → *SETTINGS* → *SYSTEM* → `FLOCK` = **`CE HAM`**
- `CHIPID` = `0x4829` bei YP07; bei NRF ein anderer Wert (bitte notieren)
- Sendeleistung: ab Werk fest **0,5 W** (Anzeige `0.5W`). Ändern unter *SETTINGS* → *FUNK* → `09 PWR-W`
  (0,25–8 W, geschätzte Werte, oder `KANAL L/M/H`)
- kurzer Test mit 0,5 W auf einem bekannten Relais oder in eine Dummy-Load
- Zwei Frequenzen hören: *SETTINGS* → *DOPPELEMPFANG* → `TDR` = `ON`
- Mikrofon zu leise oder zu laut: *SETTINGS* → *AUDIO* → `27 MICGN` (`WERK` oder −7 … +7)

<p align="center"><img src="../../screenshots/einstellungen.png" width="300" alt="Einstellungen in Gruppen"></p>

## Die wichtigsten Tasten

| Taste | kurz | lang |
|---|---|---|
| MENU | N8-Menü | – |
| 1–8 (im Menü) | Kachel direkt öffnen | – |
| V/M | VFO ↔ Kanal | – |
| A/B | Seite wechseln | – |
| ▲ / ▼ | Schritt / Kanal (Kanäle zählen ab 1 wie im Kanal-Editor) | nach 1 s ein Schritt, ab 1,5 s schnell |
| \* | DTMF-Wahl | Tastensperre |
| # | – | Suchlauf |
| EXIT | Eingabe löschen / zurück | – |

<p align="center">
  <img src="../../screenshots/empfang.png" width="240" alt="Empfang">
  <img src="../../screenshots/senden.png" width="240" alt="Senden">
</p>

## Wenn etwas schiefgeht

- **Sender geht nach dem Loslassen der PTT nicht aus** (rote Sendezeit läuft weiter): Seit 0.14.3 wertet die
  Firmware die PTT beim Senden in 100-ms-Fenstern aus und beendet das Senden auch bei Störungen auf der Leitung.
  Als zweite Grenze `TOT` (Einstellung 03) z. B. auf 60 s stellen. Bleibt es trotzdem hängen: ausschalten und melden.
- Zeigt das Gerät beim Einschalten **NEUSTART NACH FEHLER**, ist es zuvor durch einen Fehler neu gestartet.
  Bild abfotografieren (Fehlerart, Adresse, Version) und als Issue melden – nach 8 s geht es normal weiter
  ([Handbuch 10.1](../../handbuch/de/Handbuch.md#101-absturzprotokoll)).
- Im N8-Flasher zeigt **System › Protokoll** jeden Schritt und jeden Fehler; ⧉ kopiert alles für eine Rückmeldung.

<p align="center"><img src="../../screenshots/absturz.png" width="300" alt="Absturzprotokoll"></p>

Probleme? → [Handbuch, Kapitel 10](../../handbuch/de/Handbuch.md#10-wenn-etwas-nicht-stimmt) oder ein
[Issue](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/issues) anlegen.
