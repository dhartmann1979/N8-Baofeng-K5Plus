---
title: "N8-K5Plus"
subtitle: "Handbuch – offene Firmware im N8-Design für das Baofeng K5Plus"
lang: de
version: "0.14.4"
---

<p align="center"><img src="../../../assets/brand/n8-k5plus-banner.png" width="520" alt="N8 K5Plus"></p>

# N8-K5Plus – Handbuch

Version 0.14.4 · für das Baofeng K5Plus bzw. UV-5RM mit Platine **YP07** – und **experimentell** für Platine **NRF** (5RH10W-V05)

Dieses Handbuch beschreibt alles vom Prüfen des Geräts bis zum ersten Durchgang. Wer nur schnell
loslegen will, findet die Kurzfassung in der [Anleitung](../../anleitung/de/README.md). Als PDF liegt
das Handbuch im Ordner [`docs/pdf`](../../pdf/N8-K5Plus-Handbuch.pdf) und bei jedem
[Release](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/releases).

**Inhalt**

1. [Was ist N8-K5Plus?](#1-was-ist-n8-k5plus)
2. [Das Gerät](#2-das-gerät)
3. [Rechtliches und Risiken](#3-rechtliches-und-risiken)
4. [Firmware aufspielen](#4-firmware-aufspielen)
5. [Die Oberfläche](#5-die-oberfläche)
6. [Tasten](#6-tasten)
7. [Funken](#7-funken)
8. [Das N8-Menü und die Apps](#8-das-n8-menü-und-die-apps)
9. [Einstellungen](#9-einstellungen)
10. [Wenn etwas nicht stimmt](#10-wenn-etwas-nicht-stimmt)
11. [Technik](#11-technik)
12. [Begriffe](#12-begriffe)

---

## 1. Was ist N8-K5Plus?

**N8-K5Plus** ist eine offene Firmware für das Handfunkgerät **Baofeng K5Plus**. Sie ersetzt die
Werks-Firmware und bringt das **N8-Design** der N8schicht-Systeme auf das kleine Farbdisplay:
seit 0.9.4 durchgehend im **N8schicht-CI** wie im N8-Portal und im Logosatz – dunkler Hintergrund
(am Gerät schwarz, weil dunkle Blautöne auf dem Display hellblau wirken), nachtblaue Kopf- und Fußzeilen, die **N8-Pille im Verlauf Blau → Lila**
für Rahmen und Trennlinien, die Wortmarke **N8** mit gelbem „8“, Himmelblau für Werte. Seit 0.11.0 ist die
Bedienung an das Schwesterprojekt **N8-GD-88** angeglichen: Statuszeile in N8-Blau mit Zustand (`RUHE`/`RX`/Sendezeit),
Kopfzeilen mit der N8-Marke (Mondsichel und „N8“), Auswahl in N8-Blau mit schwarzer Schrift und ein
Absturzprotokoll (10.1). Seit 0.12.0 folgen auch **Bereitschaftsanzeige und Menü dem N8-GD-88**: VFO A groß,
VFO B schlank, je Kanal ein S-Meter mit S0–S9+dB und dBm, Bandbreite (FM/NFM) und Leistung neben der Frequenz,
ein Kachelmenü mit Nummern, Namen und Zifferntasten. Einen Startbildschirm gibt es nicht mehr – das Gerät ist
nach dem Einschalten sofort betriebsbereit. Auch alle Apps (FM, SEARCH, SCANQT, SPECTRUM …)
erscheinen in diesen Farben.

Grundlage ist die freie Firmware
[bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open), die von Grund auf neu in
Rust geschrieben ist. Sie läuft auf dem eingebauten Prozessor und lädt zusätzliche **Apps** aus dem
Speicher des Funkgeräts – zum Beispiel UKW-Radio, Spektrumanzeige oder Satelliten-Vorhersage.

<p align="center">
  <img src="../../screenshots/bereit-kanal.png" width="240" alt="Bereitschaft: VFO A groß, VFO B schlank">
  <img src="../../screenshots/menue.png" width="240" alt="N8-Menü wie beim N8-GD-88">
</p>

**Was man braucht**

- ein **Baofeng K5Plus** (oder UV-5RM) mit Platine **YP07** – siehe Kapitel 2,
- ein **Programmierkabel** mit Kenwood-Stecker (K-Stecker, 2-polig) und USB-Seriell-Wandler
  (CH340, CP2102, PL2303 oder FTDI),
- einen PC mit **Python 3** und den Paketen `pyserial` und `pillow`,
- die Dateien aus dem [Release](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/releases)
  (`N8-K5Plus-<version>.zip`).

**Was es kann**

| | |
|---|---|
| Funkbetrieb | FM und NFM auf 2 m und 70 cm, AM-Empfang im Flugfunk, zwei Seiten A/B, VFO und 999 Kanäle mit Namen |
| Töne | CTCSS und DCS getrennt für Senden und Empfang, Ton-Suche als App |
| Relais | Ablage (+/−), Umkehr (Reverse), 1750-Hz-Ruf (RTONE) |
| Sicherheit | Senden ab Werk nur in den Amateurfunkbändern (CE HAM), Sendesperre, Tastensperre, Sendezeitbegrenzung |
| Anzeige | VFO A groß, VFO B schlank, je Kanal S-Meter (S0–S9+dB, dBm), FM/NFM und Leistung, Mikrofonpegel und Sendezeit, Akku-Symbol (Volt in den System-Details), Kanalnamen |
| Apps | UKW-Radio, Kanalverwaltung, Satelliten, Ton-Suche, Frequenzsuche, Einstellungen, Spektrum |

---

## 2. Das Gerät

Das K5Plus wird unter vielen Namen verkauft: **K5Plus**, **UV-5RM**, **UV-5RM Plus**, **AR-5RM**,
**UV-16M**. Alle tragen die FCC-ID `2AJGM-5RM`. Von außen sehen sie gleich aus – innen kann aber eine
andere Platine mit einem anderen Funkchip stecken. **Deshalb muss die Variante vor dem Flashen geprüft
werden.**

### 2.1 Variante prüfen

1. Funkgerät **ausschalten**.
2. Taste **8** drücken und halten.
3. Mit dem Lautstärkeknopf **einschalten**, Taste 8 weiter halten.
4. Den Text auf dem Display notieren, dann wieder ausschalten, ohne eine andere Taste zu drücken.

| Anzeige | Funkchip | Was tun |
|---|---|---|
| **`5RHNRFB-YP07`** (z. B. mit `Ver: V0.13`) | FD6818B | ✅ passt – Datei **`N8-K5Plus.BF`**, weiter mit Kapitel 4 |
| **`5RHNRF`** ohne `YP07` (z. B. `Ver: V0.14`, Platine 5RH10W-V05) | FD6818 | ⚠️ **experimentell** – Datei **`N8-K5Plus-NRF.BF`**, vorher Kapitel 4.6 und 4.7 lesen |
| `…BK`, `…FK` | BK4819 | ❌ **nicht flashen** |
| `…L`, Version v0.06/v0.07 | AT1846S | ❌ **nicht flashen** |

Zusätzlicher Hinweis: Unter dem Akku klebt oft ein runder Prüfaufkleber. Steht dort `BK`, ist es die
BK4819-Variante.

### 2.2 Technische Daten

| | |
|---|---|
| Prozessor | Artery **AT32F421C8T7** (Aufdruck `SYN2A-000`), Cortex-M4, 120 MHz, 64 KB Flash, 16 KB RAM |
| Aufteilung Flash | 4 KB Bootloader (bleibt unverändert) + **60 KB Firmware** ab `0x08001000` |
| Funkchip | Fudan **FD6818B** (Kennung `0x4829`) auf YP07, **FD6818** auf NRF (26-MHz-Quarz), sonst BK4819/AT1846S |
| UKW-Radio | RDA5807 |
| Speicher | 2 MB SPI-Flash (Kanäle, Einstellungen, Apps) |
| Display | 1,77" Farbdisplay, **160×128**, ST7735 |
| Sendeleistung | HIGH ca. 8 W, MID ca. 5 W, LOW ca. 1 W (Herstellerangabe) |
| Akku | 2500 mAh, Laden per USB-C |
| Programmierstecker | Kenwood-K-Stecker, 115200 Baud |

### 2.3 Frequenzbereiche

| Bereich | Empfang | Senden mit N8-K5Plus (Standard `CE HAM`) |
|---|---|---|
| Flugfunk 108–136 MHz | ✅ AM | ❌ |
| 2 m | ✅ | ✅ **144–146 MHz** |
| 1,25 m 220–260 MHz | ✅ | ❌ (in Deutschland kein Amateurfunkband) |
| 70 cm | ✅ | ✅ **430–440 MHz** |
| UKW-Rundfunk 87,5–108 MHz | ✅ über die App *FM* | – |

---

## 3. Rechtliches und Risiken

> **Bitte vollständig lesen.** Mit dem Aufspielen übernimmt man selbst die Verantwortung für Gerät und Betrieb.

### 3.1 Senden

- **Senden ist nur mit gültiger Amateurfunk-Zulassung** (in Deutschland: Zulassung zur Teilnahme am
  Amateurfunkdienst mit zugeteiltem Rufzeichen) und **nur auf den dafür freigegebenen Frequenzen**
  erlaubt.
- N8-K5Plus lässt ab Werk Senden nur in **144–146 MHz** und **430–440 MHz** zu (Einstellung `FLOCK = CE HAM`).
  Andere Bandgrenzen (`FCC HAM`, `UNLOCK` …) sind für andere Länder gedacht und in Deutschland **nicht** zu benutzen.
- **PMR446, Freenet, Betriebsfunk, BOS, Flugfunk:** Senden ist mit diesem Gerät **nicht erlaubt**.
  PMR446 ist nur mit dafür zugelassenen Geräten mit fester Antenne erlaubt – das K5Plus ist keines.
- Sendeleistung und Nebenaussendungen werden von der Firmware nicht neu vermessen. Wer sicher gehen will,
  prüft das Gerät nach dem Flashen am Messplatz oder mit einem Leistungsmesser.

### 3.2 Empfang

- Empfang des Amateurfunks und des UKW-Rundfunks ist unproblematisch.
- Bei **Funkdiensten, die nicht für die Allgemeinheit bestimmt sind** (z. B. Flugfunk, Betriebsfunk),
  gilt in Deutschland das **Abhörverbot** (§ 5 TDDDG): Inhalte, die nicht für einen bestimmt sind, dürfen
  nicht abgehört bzw. nicht weitergegeben werden. Die Firmware kann diese Bereiche empfangen –
  ob und wie man das nutzt, liegt in der eigenen Verantwortung.

### 3.3 Risiken beim Flashen

| Risiko | Was es bedeutet |
|---|---|
| **Kein Weg zurück (YP07)** | Für Platine YP07 ist keine Werks-Firmware zum Zurückspielen bekannt. Wer flasht, bleibt bei offener Firmware. |
| **NRF: experimentell** | Die NRF-Fassung nutzt die Funkchip-Werte der Werks-Firmware V0.14, ist aber **noch nie auf einem Gerät gelaufen**. Senden, Leistung und Empfang können falsch sein. Für NRF gibt es Werks-Abbilder (V0.13/V0.14), mit denen der Rückweg *wahrscheinlich* klappt (Kapitel 4.7) – erprobt ist er nicht. Flashen bleibt deshalb **endgültig**, bis jemand es bestätigt. |
| **Falsche Variante** | Die falsche Datei (YP07 ↔ NRF) oder eine BK-/L-Platine: Die Firmware startet ggf., aber Senden/Empfang funktionieren nicht. Die NRF-Fassung sendet nicht, wenn sie den YP07-Chip (`0x4829`) erkennt. |
| **Abbruch während des Flashens** | Kabel oder Strom weg mitten im Schreiben → Gerät startet nicht. Der Bootloader selbst wird nicht überschrieben; ein neuer Versuch im Flash-Modus ist meist möglich, aber nicht garantiert. |
| **CHIRP** | CHIRP spricht mit N8-K5Plus **nicht** direkt. Die Kanalliste sichert und spielt der N8-Flasher zurück (Kapitel 4.10) – als CHIRP-Datei, die CHIRP öffnen und bearbeiten kann. |
| **Ungeprüfte N8-Fassung** | Die Grundlage ist an YP07-Geräten erprobt; die N8-Fassung 0.8.0 noch **nicht an echter Hardware**. Rückmeldungen bitte als [Issue](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/issues). |
| **Gewährleistung** | Mit fremder Firmware erlischt in der Regel die Gewährleistung des Händlers. |

---

## 4. Firmware aufspielen

> **Am einfachsten geht es mit dem [N8-Flasher](#48-der-n8-flasher)** (Kapitel 4.8): ein Fenster, das die
> neueste Firmware passend zur Platine holt, prüft und aufspielt. Die Schritte unten zeigen denselben
> Ablauf mit den Kommandozeilen-Werkzeugen.

### 4.1 Vorbereiten

1. Variante prüfen (Kapitel 2.1). **Nur bei `YP07` oder `NRF` weitermachen** und die passende Datei wählen.
2. **Kanäle sichern:** Im N8-Flasher unter *4 · Kanalliste* → **Sichern** (Kapitel 4.10) oder mit
   [CHIRP](https://chirpmyradio.com) (Modell *Baofeng K5-Plus*). Beides ergibt eine `.img`-Datei.
3. Python-Pakete installieren:
   ```
   pip install pyserial pillow
   ```
4. Das Release-Paket `N8-K5Plus-<version>.zip` entpacken. Darin liegen `N8-K5Plus.BF` (YP07),
   `N8-K5Plus-NRF.BF` (NRF), der Ordner `apps/` und der Ordner `tools/`.
5. Kabel anschließen und den Anschluss herausfinden: Windows → Geräte-Manager → *Anschlüsse (COM & LPT)*,
   z. B. `COM3`; Linux → `/dev/ttyUSB0`.

### 4.2 Flash-Modus

1. Funkgerät **ausschalten**, Kabel einstecken.
2. **Beide kleinen Seitentasten** (unter der PTT-Taste) gedrückt halten.
3. Einschalten. **Das Display bleibt dunkel** – das ist der Flash-Modus.

### 4.3 Firmware schreiben

```
python tools/flash.py N8-K5Plus.BF COM3          # Platine YP07
python tools/flash.py N8-K5Plus-NRF.BF COM3      # Platine NRF (experimentell)
```

Vorher fragt `flash.py` nach, ob die Platine geprüft ist – mit `ja` bestätigen.
Ablauf auf dem Bildschirm: `handshake...`, `region1 …`, Fortschritt in Prozent, `finished...`,
`succeed!`. **Während des Schreibens weder Kabel noch Gerät berühren.** Es dauert unter einer Minute.

Danach startet das Gerät **direkt in der Bereitschaftsanzeige** (seit 0.12.0 ohne Startbildschirm).

<p align="center"><img src="../../screenshots/bereit-vfo.png" width="300" alt="Bereitschaft nach dem Flashen"></p>

### 4.4 Apps aufspielen

Gerät normal einschalten (nicht im Flash-Modus) und warten, bis die Bereitschaftsanzeige erscheint. Dann:

```
python tools/install_all.py COM3
```

Das schreibt alle Apps in den Speicher des Funkgeräts. Am Ende wird alles zurückgelesen und verglichen.
Ein **Startbild gibt es seit 0.13.1 nicht mehr** – weder in der Firmware noch im Flasher; das spart Platz.

### 4.5 Nach dem Flashen prüfen

- *N8 MENU* → *SETTINGS* → *SYSTEM* → **`FLOCK` (38) muss `CE HAM` zeigen.**
- *SYSTEM* → `VER` zeigt `K5PLUS` / `N8-K5PLUS`. `CHIPID` ist auf YP07 `0x4829`, auf NRF ein anderer Wert
  (bitte notieren und melden).
- Kurz auf einer freien Frequenz mit **LOW** in eine Dummy-Load oder auf ein bekanntes Relais senden und
  den Empfang prüfen.

### 4.6 NRF: erster Test Schritt für Schritt

Die NRF-Fassung ist neu. Bitte in dieser Reihenfolge prüfen und **beim ersten Fehler aufhören**:

1. **Werks-Firmware sichern:** Die passende Werks-Datei (siehe 4.7) herunterladen und aufheben,
   bevor geflasht wird. Kanäle vorher mit CHIRP sichern.
2. **Startet das Gerät?** Die Bereitschaftsanzeige mit Frequenz erscheint sofort.
3. **`CHIPID` notieren** (*N8 MENU* → *SETTINGS* → *SYSTEM*). Steht dort `0x4829`, ist es doch eine
   YP07-Platine → `N8-K5Plus.BF` aufspielen.
4. **Empfang 2 m und 70 cm:** ein bekanntes Relais oder eine Bake hören, S-Meter beobachten.
   Danach UKW-Radio (App *FM*) und Flugfunk (AM).
5. **Erst Sendesperre testen:** `TXINH = ON` setzen, PTT drücken → *SENDEN GESPERRT*. Wieder `OFF`.
6. **Senden nur mit LOW in eine Dummy-Load** (am besten mit Leistungsmesser), erst 145,500 MHz, dann
   433,500 MHz, je nur wenige Sekunden. Zu erwarten: rund 1 W. Ein zweites Gerät hört mit:
   Ton klar, Hub normal?
7. Erst wenn LOW stimmt: MID und HIGH kurz prüfen, dann ein Durchgang über ein Relais.
8. Ergebnis (auch „geht nicht“) bitte als [Issue](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/issues)
   mit `CHIPID` und Beobachtungen melden.

### 4.7 NRF: zurück zur Werks-Firmware

Der Bootloader bleibt beim Flashen unverändert. Er nimmt jede `.BF`-Datei an – also auch die
Werks-Firmware. Für NRF-Platinen hat [Amo Xu BD4VOW](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE)
die Werks-Abbilder gesammelt (Ordner `factory_firmware/NRF_FD6818`):

| Datei | passt für |
|---|---|
| `5RH_NRF_Fangti_V0.14_231124.BF` | Geräte, die ab Werk `V0.14` zeigten |
| `5RH_NRF_V0.13_231121.BF` | Geräte, die ab Werk `V0.13` zeigten |

Zurückspielen genauso wie in 4.2/4.3:

```
python tools/flash.py 5RH_NRF_Fangti_V0.14_231124.BF COM3
```

Danach die Kanäle mit dem N8-Flasher (Kapitel 4.10, *Werks-Firmware*) oder mit CHIRP wieder einspielen. **Wichtig:** Dieser Rückweg ist bisher **nicht** an einem
Gerät mit N8-Firmware ausprobiert. Die Werks-Dateien liegen aus Lizenzgründen nicht in diesem Projekt.

### 4.8 Der N8-Flasher

Der **N8-Flasher** erledigt Kapitel 4.2 bis 4.4 und den Rückweg aus 4.7 in einem Fenster, ohne
Kommandozeile. Er liegt bei jedem [Release](https://github.com/dhartmann1979/N8-Baofeng-K5Plus/releases):
`N8-K5Plus-Flasher-<version>-Windows.zip` bzw. `…-Linux.tar.gz`. Auspacken und `N8-Flasher.exe`
(Windows) bzw. `N8-Flasher/n8-flasher` (Linux) starten. Seit 0.10.0 ist er in Dart/Flutter geschrieben.
Seit 0.11.0 ist er aufgebaut wie das CPS des Schwesterprojekts **N8-GD-88**: oben eine Kopfleiste mit dem
N8-Logo und dem gewählten Anschluss, links die Navigation mit **Gerät** (*Firmware flashen*, *Kanal-Editor*)
und **System** (*Protokoll*, *Über & Impressum*). Ein laufender Vorgang läuft beim Seitenwechsel weiter.

<p align="center"><img src="../../screenshots/flasher.png" width="560" alt="N8-Flasher"></p>

1. **Gerät:** Anschluss wählen (↻ sucht neu) und die Platine angeben – so, wie Taste 8 beim Einschalten
   sie anzeigt (*Wie prüfe ich das?* erklärt es).
2. **Was aufspielen?**
   - *Neueste N8-Firmware*: Der Flasher fragt GitHub nach dem Release mit der höchsten Versionsnummer und nimmt die Datei für die
     gewählte Platine (`N8-K5Plus-…BF` für YP07, `N8-K5Plus-NRF-…BF` für NRF). Klappt das nicht (z. B. kein
     Netz beim Start), fragt **Erneut prüfen** GitHub noch einmal.
   - *Werks-Firmware NRF V0.14 / V0.13*: der Rückweg aus Kapitel 4.7, nur bei NRF wählbar.
   - *Eigene .BF-Datei*: z. B. ein selbst gebautes Abbild.
3. **Sicherheit:** drei Häkchen setzen. Erst dann wird *Flashen* frei.
4. **Flashen:** Der Flasher lädt die Datei, prüft sie, zeigt eine Zusammenfassung und fragt nach.
   Danach erklärt er den Flash-Modus (Seitentasten halten, einschalten). Erst mit *OK* wird geschrieben.
5. **Apps aufspielen:** nach dem Flashen der N8-Firmware das Gerät normal einschalten und
   diesen Knopf drücken. Die Apps kommen aus dem Paket desselben Releases.

**Was der Flasher vor dem Schreiben prüft** – passt etwas nicht, wird nichts geschrieben:

| Prüfung | Wozu |
|---|---|
| `.BF`-Kopf, Größe höchstens 60 KB, Startadresse ab `0x08001000` | Es ist wirklich ein K5Plus-Abbild. |
| N8-Platinenkennung im Abbild (`YP07` oder `NRF`) | Die N8-Datei passt zur gewählten Platine. |
| SHA-256-Prüfsumme der Werks-Dateien | Der Download ist vollständig und unverändert. |
| Systembereich (Teil 2 der Datei) | wird nur bei den geprüften Werks-Dateien mitgeschrieben – wie beim Original-Update. |

Statt des Kabels kann der Flasher auch den Bluetooth-Adapter **TIDRADIO TD-BL-1** nutzen (Kapitel 4.9).

Die Dateien merkt sich der Flasher im Ordner `.n8-k5plus-flasher` im Benutzerordner. Dort schreibt er auch
die **Protokolldatei** `protokoll.log` mit jedem Schritt und jedem Fehler. Seit 0.11.0 zeigt die Seite
**System › Protokoll** sie direkt im Programm: *Nur Fehler* blendet alles außer Fehlern mit Aufrufstapel aus,
⧉ kopiert den Inhalt für eine Rückmeldung, der Ordner-Knopf öffnet den Ordner.

<p align="center"><img src="../../screenshots/flasher-protokoll.png" width="560" alt="N8-Flasher, Seite Protokoll"></p>

Unerwartete Fehler erscheinen als Meldung unten im Fenster, das Programm läuft weiter. Hat es sich doch einmal
unerwartet geschlossen, zeigt es beim nächsten Start die letzten Schritte – die Datei bitte an eine
Rückmeldung (Issue) anhängen.
Windows warnt beim ersten Start („Der Computer wurde durch Windows geschützt“), weil das Programm nicht
signiert ist: *Weitere Informationen* → *Trotzdem ausführen*. Unter Linux braucht der Benutzer Zugriff auf
die Schnittstelle (Gruppe `dialout`), für Bluetooth BlueZ. Selbst bauen: Flutter installieren, dann in
`tools/n8_flasher_app` `flutter build windows` bzw. `flutter build linux`.

**Tempo:** Der Flasher wartet nach einem Paket nicht mehr fest, sondern liest die Antwort sofort. Lässt das
Gerät ein Paket wiederholen, schaltet er für den Rest auf eine sichere Pause (20 ms) um. Über Bluetooth
bleibt die Verbindung zwischen Flashtest und Flashen offen, und er nutzt größere BLE-Pakete, wenn der
Adapter sie verträgt (gemerkt je Adapter). Im Protokoll steht am Ende eine Statistik mit Wiederholungen,
verlorenen Bestätigungen, Neustarts und KB/s.

> **⚠️ Auch mit dem Flasher gilt:** Flashen ist endgültig. Die Prüfungen schützen vor falschen Dateien,
> nicht vor einer falsch angegebenen Platine.

### 4.9 Ohne Kabel: TIDRADIO TD-BL-1 (Bluetooth, experimentell)

Der **TIDRADIO TD-BL-1** (auch *BL-1*) steckt statt des Kabels im K-Stecker und funkt die serielle Leitung per
**Bluetooth LE** zum PC. Der N8-Flasher kann ihn als Anschluss nutzen:

1. Adapter laden, einschalten und ins Funkgerät stecken. Am PC muss Bluetooth an sein
   (Windows 10/11 eingebaut, Linux mit BlueZ). **Nicht** vorher in Windows koppeln – der Flasher verbindet selbst.
2. Im Flasher bei *1 · Gerät* auf das **Bluetooth-Symbol** drücken. Gefundene Adapter erscheinen in der
   Anschlussliste als `ble:<Adresse> … (Bluetooth)`; ein TIDRADIO-Adapter wird gleich ausgewählt.
3. **Odmaster (TIDRADIO-Webseite) im Browser trennen** oder die Seite schließen. Solange eine andere Software
   verbunden ist, ist der Adapter für den Flasher unsichtbar.
4. Funkgerät **normal** einschalten (nicht im Flash-Modus) und **Verbindung prüfen** drücken. Der Flasher
   - fragt den Adapter über seinen Befehlskanal (`FF22/FF21`) nach Name und **Baudrate**. Der TD-BL-1 merkt sich
     seine Baudrate; ab Werk oder nach Odmaster steht sie oft auf **9600**. Dann stellt der Flasher sie wie Odmaster
     mit `AT+BAUD=7` und `AT+RST` auf **115200**, verbindet neu und prüft das Ergebnis. Das ändert nur den Adapter,
     nicht das Funkgerät, und lässt sich in Odmaster jederzeit zurückstellen;
   - meldet sich dann über den Datenkanal (`FF02/FF01`) einmal wie CHIRP (Werks-Firmware) und einmal wie
     N8-K5Plus am Funkgerät an. Es wird **nichts gelesen oder geschrieben**.
   - Liefert Bluetooth jede Meldung doppelt (kommt unter Linux/BlueZ vor), erkennt der Flasher das an den
     Antworten des Adapters und filtert die Doppel.
   Ergebnis im Protokoll:
   - *„Werks-Firmware antwortet“* bzw. *„N8-K5Plus antwortet“*: alles bereit, Kanalliste und Apps gehen.
   - *„Adapter-Baudrate ließ sich nicht … stellen“*: Adapter aus- und einschalten, erneut prüfen.
   - *Keine Antwort*: Funkgerät normal an? Adapter fest im K-Stecker?
   Zeigt das Gerät danach „PC“ o. Ä., einfach aus- und wieder einschalten.
5. Danach wie gewohnt *Kanalliste* oder *Apps aufspielen* (Gerät normal an). Die Baudrate wird vor
   jeder Sitzung geprüft. **Flashen geht nur mit dem USB-Kabel** – bei einem Bluetooth-Anschluss bleibt der Knopf
   *Flashen* gesperrt.

Andere BLE-Adapter: Der Flasher probiert die üblichen Belegungen für „seriell über BLE“ und merkt sich den
Datenkanal, über den das Funkgerät antwortet.

Ohne Fenster geht es auch: `python tools/n8_ble.py scan`, `python tools/n8_ble.py info <Adresse>`,
`python tools/n8_ble.py at <Adresse> AT+BAUD?` und `python tools/flash.py N8-K5Plus.BF ble:<Adresse>`.

#### Flashen per Bluetooth: erst der Flashtest

Der KDH-Bootloader beendet ein Datenpaket, sobald etwa **10 ms kein Byte** ankommt. Ein Datenpaket ist 1032 Byte
lang und kommt über Bluetooth in Stücken zu 20 Byte an. Liegen dazwischen Funkpausen über 10 ms, wird es
zerschnitten und mit `0x03/0xE1` abgelehnt (am TD-BL-1 so gemessen). Ob es klappt, hängt von PC, Bluetooth-Chip und
Verbindungsintervall ab. Darum gibt es den **Flashtest**:

1. Bluetooth-Anschluss wählen, Funkgerät **im Flash-Modus** einschalten (beide Seitentasten, Display dunkel).
2. **Flashtest** drücken. Der Flasher meldet sich am Bootloader an und schickt 8 Pakete in voller Größe mit einem
   Befehl, den der Bootloader nicht kennt: heil angekommen → `0xE5`, zerschnitten → `0xE1`.
   **Es wird nichts geschrieben.**
3. Mindestens 7 von 8 heil → *Flashen* per Bluetooth ist freigegeben. Sonst bleibt es gesperrt: Gerät aus- und
   einschalten, zum Flashen das **USB-Kabel** nehmen.

Beim Flashen wiederholt der Flasher den Test vor dem ersten Schreiben und bricht sonst ab.

**Was der Flasher beim Schreiben per Bluetooth abfängt** (seit 0.8.1):

- **Zerschnittenes Paket** (`0xE1`): kurz warten, Reste verwerfen, dasselbe Paket bis zu 10-mal neu senden.
- **Verlorene Bestätigung:** Der Bootloader zählt die Schreibadresse nur nach erfolgreichem Schreiben weiter und
  lehnt ein Paket mit falscher Nummer mit `0xE2` ab. Kommt nach einer verlorenen Antwort `0xE2`, ist das Paket also
  schon geschrieben – der Flasher macht mit dem nächsten weiter, statt abzubrechen.
- **Hängende Verbindung:** Geht ein Paket gar nicht durch, meldet sich der Flasher neu an und schreibt die ganze
  Firmware noch einmal ab Paket 0 (bis zu 3 Durchgänge).
- Am Ende steht im Protokoll, wie viele Wiederholungen, verlorene Bestätigungen und Neustarts es gab.

**Linux: kürzeres Verbindungsintervall.** BlueZ nutzt oft 30–50 ms. Kürzer geht in `/etc/bluetooth/main.conf`:

```
[LE]
MinConnectionInterval=6
MaxConnectionInterval=9
```

(Einheiten zu 1,25 ms, also 7,5–11,25 ms), dann `sudo systemctl restart bluetooth` und den Flashtest wiederholen.

> **⚠️ Experimentell.** Auch nach bestandenem Test kann eine Verbindung mitten im Flashen abreißen. Der
> Bootloader wird nie angefasst; das Gerät lässt sich dann im Flash-Modus mit dem **USB-Kabel** neu flashen, startet
> bis dahin aber nicht normal. Kabel also bereithalten. **Flashen ist endgültig.**

### 4.10 Kanalliste sichern und zurückspielen

Der N8-Flasher liest die **Kanalliste** (1000 Speicherplätze) vom Gerät und spielt sie wieder auf – mit der
**Werks-Firmware** genauso wie mit **N8-K5Plus**. Gespeichert wird eine **CHIRP-Datei** (`.img`, Modell
*Baofeng K5-Plus*). CHIRP öffnet sie direkt; umgekehrt kann der Flasher auch eine mit CHIRP gespeicherte
K5-Plus-Datei zurückspielen. Weil ein Kanal in beiden Firmwares gleich aufgebaut ist, passt eine Sicherung zu
beiden: vor dem Flashen mit der Werks-Firmware sichern, danach auf N8-K5Plus zurückspielen – und auf dem
Rückweg umgekehrt. Nur die Leistungsstufe ist verschieden kodiert (Werks-Firmware: 1 = Niedrig, 2 = Mittel; N8: umgekehrt) –
das rechnet der Flasher seit 0.9.0 beim Zurückspielen selbst um.

<p align="center"><img src="../../screenshots/flasher.png" width="520" alt="N8-Flasher mit Kanalliste"></p>

1. Gerät **normal** einschalten (nicht im Flash-Modus) und Kabel bzw. Adapter anschließen.
2. Bei *4 · Kanalliste* wählen, was auf dem Gerät läuft: **Werks-Firmware** oder **N8-K5Plus**.
3. **Sichern:** Dateinamen wählen (Vorschlag `K5Plus-Kanaele-<Datum>.img`). Der Flasher liest nur – am Gerät
   ändert sich nichts. Daneben legt er eine Tabelle `….csv` ab (CSV-Format von CHIRP) und zeigt die ersten
   Kanäle im Protokoll.
4. **Zurückspielen:** Sicherung wählen. Der Flasher nennt die Zahl der belegten Kanäle und fragt nach.
   - *Werks-Firmware:* Er liest erst die Einstellungen vom Gerät, bittet dann, das Gerät **aus- und wieder
     einzuschalten**, und schreibt die Kanalliste zusammen mit den unveränderten Einstellungen zurück –
     so wie CHIRP.
   - *N8-K5Plus:* Er schreibt nur die Speicherplätze, die sich unterscheiden. Das Gerät startet danach neu.
5. **Tabelle (CSV):** macht aus einer beliebigen `.img`-Sicherung eine Tabelle zum Ansehen, Drucken oder zum
   Import in CHIRP.

| Was | Gesichert | Zurückgespielt |
|---|---|---|
| Kanäle 1–1000 (Frequenz, Ablage, CTCSS/DCS, Leistung, Breite, Name, Suchlauf) | ✅ | ✅ |
| VFO und DTMF-Kennungen | ✅ | – (bleiben im Gerät) |
| Einstellungen des Geräts | ✅ Werks-Firmware / – N8 | – (bleiben, wie sie sind) |

Ohne Fenster: `python tools/n8_kanaele.py sichern COM3 werk Kanaele.img`,
`… zurueck COM3 n8 Kanaele.img` und `… csv Kanaele.img Kanaele.csv`.

> **Hinweis.** Das Protokoll der Werks-Firmware ist das von CHIRP für den K5-Plus; der Ablauf ist daraus
> übernommen. Beides ist im Test mit nachgebauten Geräten Byte für Byte geprüft, aber **noch nicht an einem
> echten K5Plus**. Darum vor dem ersten Zurückspielen eine Sicherung mit CHIRP aufheben. Bluetooth (TD-BL-1)
> geht hier wie überall; die Baudrate des Adapters stellt der Flasher dabei selbst (Kapitel 4.9).

### 4.11 Der Kanal-Editor (N8-CPS)

Seit 0.9.0 hat der N8-Flasher einen eigenen **Kanal-Editor** – ein CPS (Programmiersoftware) für die
Kanalliste. Er ist die Seite *Gerät › Kanal-Editor* in der Navigation links, auch über **Kanal-Editor …** bei *4 · Kanalliste*
(oder direkt mit `N8-Flasher --editor`). Er bearbeitet dieselbe CHIRP-Datei (`.img`) wie das Sichern und Zurückspielen,
für **Werks-Firmware** und **N8-K5Plus**.

<p align="center"><img src="../../screenshots/editor.png" width="640" alt="Kanal-Editor mit Frequenzlisten"></p>

<p align="center"><img src="../../screenshots/editor-relais.png" width="640" alt="Kanal-Editor mit Relaisliste"></p>

**Oben:** *Neu*, *Öffnen* (`.img` oder CSV-Tabelle), *Speichern*, *CSV* (Export im CHIRP-Format, Import aus
Tabellen, Speichern unter), **Vom Gerät lesen**, **Aufs Gerät schreiben**, *Zurück*/*Wieder* (bis zu 60
Schritte). Rechts daneben die **Firmware**, für die geschrieben wird – sie bestimmt nur, wie die
Leistungsstufe kodiert wird; beim Wechsel bleibt die Liste gleich.

**Links – die Kanaltabelle:** alle belegten Plätze (auf Wunsch auch die leeren) mit Name, RX- und
TX-Frequenz, Ablage, Subton senden/empfangen, Leistung (H/M/L), Breite (W/N, AM bei Flugfunk), Suchlauf, Band
und Hinweis. Blau = *Nur Empfang*, Orange = Hinweis (siehe *Prüfen*). Das Suchfeld filtert nach Name,
Frequenz, Band und Kommentar.

- *Neu* springt auf den nächsten freien Platz, *Löschen* (Entf), *▲ ▼* verschieben, *Kopieren*/*Einfügen*
  (Strg+C/V, in freie Plätze ab der Auswahl), *Sortieren …* nach Frequenz, Name oder Subton (bei Auswahl
  mehrerer Plätze nur diese), *Lücken schließen*, *Doppelte* markiert gleiche Kanäle.
- **Bearbeiten:** einen Kanal wählen, Felder ändern, **Übernehmen**. Ablage *Simplex*, *+ Ablage*,
  *− Ablage*, *Getrennt* (eigene TX-Frequenz) oder **Nur Empfang** (Senden aus). Subtöne: alle 50 CTCSS-Töne
  sowie 105 DCS-Codes normal (`D023N`) und invertiert (`D023I`). Dazu Breite, Suchlauf, Sperre bei belegtem
  Kanal, PTT-ID, bei der Werks-Firmware die Verschlüsselung, und ein **Kommentar**, der nur in der Datei
  steht. Sind **mehrere Kanäle** gewählt, ändert *Übernehmen* nur die ausgefüllten Felder – so bekommen z. B.
  20 Kanäle auf einmal Leistung *Niedrig*.
- Namen haben höchstens 12 Zeichen; Umlaute werden umschrieben (ä → ae).

**Rechts – vier Seiten:**

| Seite | Was sie kann |
|---|---|
| **Frequenzlisten** | Fertige Listen zum Einfügen: Anruf & Satelliten (145,500 / 433,500, APRS, ISS), 2 m Simplex V16–V46, 70 cm Simplex U272–U288, 2 m Relaisraster RV48–RV63 (−600 kHz), 70 cm Relaisraster RU692–RU754 (−7,6 MHz), PMR446 (16), Freenet (6), LPD 433 (69), Seefunk, Flugfunk. PMR446 und Freenet sind Simplex-Kanäle (schmal, Leistung *Niedrig*): Senden dort nur mit `FLOCK = CE+PMR/FN` (ab Firmware 0.9.2) – genau auf den Kanalfrequenzen, simplex, schmal, höchstens 0,5 W und 180 s am Stück; die Allgemeinzuteilung verlangt eine fest angebrachte Antenne. LPD, See- und Flugfunk sind *Nur Empfang*. |
| **Bandlisten** | Alle Bänder mit Bereich und ob gesendet werden darf, dazu der Bandplan (IARU Region 1, vereinfacht) für 2 m und 70 cm. **Raster erzeugen:** von/bis, Schritt (2,5 bis 100 kHz, auch 8,33 kHz für Flugfunk), Namensvorsatz, Ablage, Nur Empfang, Schmal – ergibt bis zu 1000 Kanäle. |
| **Relais** | Analoge FM-Relais für 2 m und 70 cm **rund um den eigenen Standort** (QTH-Locator wie `JO31OK` oder Breite, Länge) im gewählten Umkreis, sortiert nach Entfernung. Quellen: **repeatermap.de** (seit 0.13.3 Standard, ohne Anmeldung: öffentliche Suche nach dem 6-stelligen Locator, Umkreis dort fest 50 km; Ablage aus Ein-/Ausgabe, **CTCSS von der Detailseite** des Relais), **OpenStreetMap** (frei, ohne Anmeldung, Umkreis frei wählbar) oder eine **Tabelle (CSV)**, z. B. eine Relaisliste aus dem Netz. Übernommen werden nur analoge FM-Relais in **2 m und 70 cm** – digitale Relais (DMR, D-Star, C4FM …) und andere Bänder (10 m, 6 m, 23 cm) werden ausgelassen. Steht kein Subton auf der Detailseite, bleibt er leer: vor dem Senden prüfen. Name des Kanals: Rufzeichen, Rufzeichen + Ort oder Ort; Subton senden, auf Wunsch auch beim Empfang. Im Kommentar stehen Ort, Locator und Entfernung. Die Liste lässt sich als CSV speichern. |
| **Prüfen** | Findet Frequenzen außerhalb des Geräts, Senden außerhalb der Amateurfunkbänder (mit `FLOCK = CE HAM` gesperrt), PMR/Freenet-Kanäle, die `FLOCK = CE+PMR/FN` brauchen, und Sendefrequenzen neben dem PMR-/Freenet-Raster oder mit Ablage, Frequenzen neben dem üblichen Raster, zu lange Namen und doppelte Kanäle. Doppelklick springt zum Kanal. |

<p align="center"><img src="../../screenshots/editor-baender.png" width="640" alt="Kanal-Editor mit Bandliste und Bandplan"></p>

**Ans Gerät:** *Vom Gerät lesen* und *Aufs Gerät schreiben* nutzen den Anschluss aus *1 · Gerät* und laufen wie
Sichern und Zurückspielen (4.10): Gerät **normal** einschalten; bei der Werks-Firmware fragt der Editor
zwischendurch nach einem Neustart. Bei N8-K5Plus liest der Editor mehrere Blöcke gleichzeitig und schreibt
nur die geänderten; bei der Werks-Firmware werden alle 1000 Plätze geschrieben. Einstellungen bleiben. Vorher die
alte Liste sichern.

Ohne Fenster: `python tools/n8_cps.py vorlagen`, `… vorlage Liste.img pmr446`, `… relais Liste.img JO31OK 40`,
`… pruefen Liste.img`, `… csv Liste.img Liste.csv`, `… import Liste.img Tabelle.csv`.

> **Wichtig.** Senden nur mit Amateurfunk-Zulassung und nur, wo es erlaubt ist – ab Werk lässt N8-K5Plus
> nur 144–146 und 430–440 MHz zu (`FLOCK = CE HAM`). Relaisdaten aus OpenStreetMap und anderen Quellen
> können veraltet sein: Frequenz, Ablage und Subton vor dem ersten Durchgang prüfen. Daten OpenStreetMap:
> © OpenStreetMap-Mitwirkende, Lizenz ODbL.

---

## 5. Die Oberfläche

### 5.1 Einschalten

Seit 0.12.0 gibt es **keinen Startbildschirm** mehr: Nach dem Einschalten erscheint sofort die
Bereitschaftsanzeige (die Startmelodie spielt weiter, wenn `BOOTSND` an ist). Das spart Speicher für die neue
Anzeige und macht das Gerät schneller betriebsbereit. Nur nach einem Neustart durch einen Fehler zeigt das Gerät
kurz das Absturzprotokoll (Kapitel 10.1).

### 5.2 Bereitschaftsanzeige

<p align="center">
  <img src="../../screenshots/bereit-kanal.png" width="320" alt="Bereitschaftsanzeige: VFO A groß, VFO B schlank">
</p>

Seit 0.12.0 ist die Anzeige aufgebaut wie beim **N8-GD-88**, seit 0.14.0 genau wie dessen Hauptanzeige – nur
analog statt DMR, in den Farben des GD-88 auf blassem Dunkelblau. Die **aktive Seite** (zum Senden gewählt) steht
**groß** oben, die andere **schlank** darunter. **A/B** tauscht die beiden.

| Bereich | Bedeutung |
|---|---|
| Statuszeile | in Himmelblau. Links der Zustand: `RUHE`, `RX` grün beim Empfang, beim Senden die Sendezeit rot. Danach – wo beim GD-88 `DMR AFU` steht – die **Bandbreite** (`FM`, `NFM`, im Flugfunk `AM`) und der **Funkdienst** der Frequenz (`AFU` Amateurfunk 2 m/70 cm, `PMR`, `FN` Freenet), dann `DUAL` (braun) bei Zweikanal-Überwachung, `VOX`, `PS` Stromsparen und das Schloss bei Tastensperre; rechts das Akkusymbol. Die Spannung in Volt steht in den System-Details (Kapitel 9.8) |
| **großer Kanal** (oben) | Kennung `A`/`B` (blau, grün bei Empfang, rot beim Senden), Kanalnummer oder `VFO` in Blau und der **Kanalname**; rechts die Plakette `RX` (grün) bzw. `TX` (rot). Darunter die **Frequenz groß und fett** (grün bei Empfang, rot beim Senden), dahinter `MHz` und rechts die **Leistung** (`LOW`/`MID`/`HIGH` oder fest, z. B. `0.5W`) |
| Analogzeile | wo beim GD-88 ID und Sprechgruppe stehen: **Ton** (`CTCSS 88.5`, `DCS 023N`, `Ton 67.0` = nur beim Senden), **Ablage** (`-7.6M`, `+600k`) und `R` bei Umkehr – ohne Ablage und Ton `Simplex`. Rechts der Pegel in **dBm** |
| **S-Meter-Feld** | Skala `1 3 5 7 9 +40`, 13 Segmente (grün bis S9, bernstein darüber), rechts groß die S-Stufe (`S9+12` = 12 dB über S9). **Mit Signal** (Rauschsperre offen oder MONITOR) farbig. **Ohne Signal** zeigt es den **Rauschpegel**: Segmente in Graustufen, der S-Wert grau mit `Rausch` darüber (z. B. `S4`) – so sieht man, wie ruhig die Frequenz ist. Beim Senden zeigt `M` rot den Mikrofonpegel und rechts `TX` |
| **schlanker Kanal** (unten) | zwei Zeilen wie beim GD-88: Kennung (umrandet), Nummer, Name und Frequenz; darunter Ton/Ablage, rechts Betriebsart und Leistung. Darunter das **eigene S-Meter** mit S-Stufe und dBm: farbig bei Signal, sonst `--` – den Rauschpegel zeigt seit 0.14.1 nur Kanal A |
| Tastenzeile | `MENU Menue` und `A/B Wechsel` wie beim N8-GD-88. Im DTMF-Wählmodus stehen die Ziffern in der Analogzeile |

Die S-Stufen folgen der IARU-Skala für VHF/UHF: **S9 = −93 dBm**, **6 dB je S-Stufe**, darunter bis
**S0 (≤ −141 dBm)**; darüber zählt die Anzeige dB über S9. Menü und Apps bleiben schwarz.

### 5.3 Empfangen und Senden

<p align="center">
  <img src="../../screenshots/empfang.png" width="240" alt="Empfang">
  <img src="../../screenshots/senden.png" width="240" alt="Senden">
</p>

Beim **Empfang** erscheint `RX` in Grün, die Kennung des Kanals wird grün, und sein S-Meter zeigt S-Stufe
und dBm (`S9+12` heißt 12 dB über S9). Beim **Senden** werden Kennung und Frequenz rot, oben links läuft die
Sendezeit, und das S-Meter zeigt mit `M` den Mikrofonpegel – rote Balken bis etwa zur Mitte sind ideal.
Das S-Meter steigt sofort und fällt sanft ab (geglättet), damit es nicht springt.

<p align="center"><img src="../../screenshots/rauschpegel.png" width="320" alt="Rauschpegel in Graustufen"></p>

**Ohne Signal** zeigt das S-Meter von Kanal A (oben) seit 0.14.0 den **Rauschpegel**: grau abgestufte Segmente und den S-Wert grau
mit dem Hinweis `Rausch` (hier `S4` bei −122 dBm). Er wird geglättet, damit er nicht flackert. Steigt das Rauschen
deutlich, liegt meist eine Störung in der Nähe. Die frühere Signalzeile (`Zuletzt B …`) gibt es nicht mehr.

### 5.4 Zweikanal-Überwachung und Flugfunk

<p align="center">
  <img src="../../screenshots/zweikanal.png" width="240" alt="Zweikanal-Überwachung">
  <img src="../../screenshots/flugfunk-am.png" width="240" alt="Flugfunk in AM">
</p>

Mit **DWR** (Doppelempfang) hört das Gerät abwechselnd auf beiden Seiten; **jede Seite hat ihr eigenes
S-Meter**, die Seite mit Signal bekommt eine grüne Kennung (Kapitel 7.5). Statt `LOW`/`MID`/`HIGH` steht
die feste Sendeleistung, z. B. `0.5W`, wenn sie eingestellt ist (Kapitel 9.1). Im Flugfunkbereich schaltet die Betriebsart
auf **AM** (Chip `AM`).

### 5.5 Sendesperre und Tastensperre

<p align="center"><img src="../../screenshots/sendesperre.png" width="320" alt="Sendesperre"></p>

Ist das Senden gesperrt (`TXINH = ON` oder Frequenz außerhalb von `FLOCK`), erscheint beim Druck auf
PTT eine rote Karte **SENDEN GESPERRT**. Das gelbe Schloss oben links zeigt die Tastensperre.

---

## 6. Tasten

| Taste | kurz | lang |
|---|---|---|
| **PTT** | senden, solange gedrückt | – |
| **0–9** | Frequenz (VFO) bzw. Kanalnummer eingeben – nach der letzten Ziffer wird übernommen | – |
| **▲ / ▼** | Frequenz um einen Schritt bzw. nächster Kanal | nach 1 s ein Schritt, ab 1,5 s schnell durchlaufen |
| **MENU** | **N8-Menü** öffnen; bei begonnener Kanaleingabe übernehmen | – |
| **EXIT** | Eingabe löschen; im Menü zurück | im DTMF-Wählmodus: beenden |
| **V/M** | zwischen VFO und Kanalbetrieb wechseln | – |
| **A/B** | aktive Seite wechseln | – |
| **\*** | DTMF-Wählmodus (Ziffern werden gesammelt) | **Tastensperre** ein/aus |
| **#** | – | **Suchlauf** starten |
| **Seitentaste 1 / 2, BAND/SCAN** | frei belegbar (Kapitel 9.6), Standard: Seitentaste 1 = FM-Radio, Seitentaste 2 = Taschenlampe, SCAN = Suchlauf | frei belegbar |

Bei gesperrten Tasten gehen nur noch die Seitentasten und das lange Drücken von **\***.

**Sicherung gegen hängenden Träger (seit 0.14.3):** Beim Senden liest die Firmware die PTT-Leitung in jeder
Schleife und wertet sie in Fenstern von etwa 100 ms aus. Eine gedrückte PTT ist dabei durchgehend gedrückt. Ist
sie in weniger als der Hälfte der Abfragen gedrückt, endet das Senden – auch wenn Störungen beim Senden die
Leitung kurz nach Masse ziehen und das normale Loslassen deshalb nicht erkannt wird. VOX und Ruftontaste halten
das Senden nur, solange sie wirklich aktiv sind. Zusätzlich empfiehlt sich `TOT` (Einstellung 03), z. B. 60 s,
als zweite Grenze. Bleibt die rote Sendezeit trotzdem stehen, bitte melden.

---

## 7. Funken

### 7.1 Frequenz einstellen (VFO)

Mit **V/M** in den VFO-Betrieb (Zeile 1 zeigt `VFO`). Frequenz über die Ziffern eingeben,
z. B. `1 4 5 5 0 0` für 145,500 MHz – nach der letzten Stelle wird übernommen. Mit **▲/▼** in
Schritten (`STEP`) weiterdrehen.

### 7.2 Kanäle

Mit **V/M** in den Kanalbetrieb. Kanalnummer dreistellig eingeben (`0 0 1` = Kanal 1) oder kurz mit
**MENU** übernehmen (`1` **MENU** = Kanal 1), oder mit **▲/▼** wählen – leere Plätze werden übersprungen,
nach dem letzten belegten Kanal geht es wieder bei dem ersten weiter.
Kanäle anlegen, umbenennen und löschen geht in der App **CHANMGR** (Kapitel 8.3). Angezeigt werden immer
Kanalname und Frequenz.

**Seit 0.14.2 zählen die Kanäle überall ab 1** – am Gerät, in der Kanalverwaltung und im Kanal-Editor des
N8-Flashers ist *Kanal 1* derselbe Speicherplatz (vorher zeigte das Gerät ihn als `0`). Und ▲/▼ springen
nicht mehr gelegentlich zwei Kanäle weiter (Tastenprellen, siehe 8.3).

### 7.3 Relais

Für ein 70-cm-Relais (z. B. Ausgabe 439,075 MHz, Eingabe 431,475 MHz, Ton 67,0 Hz):

1. Frequenz 439,075 einstellen.
2. *SETTINGS* → *FUNK*: `SHIFT` = `-`, `OFFSET` = `7.6000`; *TON & SUCHLAUF*: `T-CTC` = `67.0`.
3. Zum Öffnen eines Relais mit 1750 Hz eine Seitentaste auf `TX TONE` legen (Kapitel 9.6); Tonhöhe in `RTONE`.

### 7.4 Suchlauf

**#** lang drücken startet den Suchlauf über Kanäle bzw. VFO. Was bei einem Signal passiert, stellt
`SCANMD` ein: `TIME` (kurz halten, weiter), `CARR` (halten, solange Signal), `STOP` (anhalten).

### 7.5 Doppelempfang (DW)

Mit `TDR` = `ON` (*SETTINGS* → *DOPPELEMPFANG*) hört das Gerät beide Seiten ab – wie bei einem
richtigen Funkgerät:

- **Ohne Signal** wechselt es alle **0,2 s** zwischen A und B, damit kein Gesprächsanfang verloren geht.
- **Kommt ein Signal**, bleibt es auf dieser Seite und **hält noch 3 s nach dem Ende** – so ist auch
  die Antwort zu hören. Nach eigenem Senden hält es ebenfalls 3 s.
- **Senden:** `TDR-AB` legt fest, wohin die PTT sendet: `AKTIVE SEITE` (Standard) sendet in diesen
  3 s auf der Seite, auf der gerade gesprochen wurde, sonst auf der Hauptseite (blauer Streifen);
  `A` bzw. `B` sendet immer auf dieser Seite.
- Beim Bedienen der Tasten bleibt es kurz (0,5 s) auf der aktuellen Seite.

> **Hinweis:** Die Zeiten (0,2 s Wechsel, 3 s Halten) sind am Gerät noch nicht ausgiebig erprobt. Falls die
> Rauschsperre zu träge öffnet und Gesprächsanfänge fehlen, bitte melden.

---

## 8. Das N8-Menü und die Apps

**MENU** öffnet das N8-Menü. Seit 0.12.0 ist es aufgebaut wie beim **N8-GD-88**: acht Kacheln in zwei
Reihen, jede mit **Nummer** oben links, dem Symbol aus dem N8-Iconset und dem **Namen darunter** (UKW-Radio,
Kanaele, Satellit, Ton-Suche, Suchlauf, Einstellen, Spektrum, APRS). Die gewählte Kachel ist ganz N8-Blau mit
schwarzer Schrift. Unten steht `1-8 oeffnen  EXIT zurueck`:

- **Ziffer 1–8** öffnet die Kachel direkt,
- **▲/▼** wählt von Kachel zu Kachel, **MENU** startet,
- **EXIT** führt zurück zur Bereitschaft.

Die Kopfzeile aller Menüs und Listen trägt links die N8-Marke (Mondsichel und „N8“), die gewählte Zeile einer
Liste ist N8-Blau mit schwarzer Schrift. Nicht verfügbare Apps erscheinen grau.

<p align="center">
  <img src="../../screenshots/menue.png" width="240" alt="N8-Menü">
  <img src="../../screenshots/menue-einstellungen.png" width="240" alt="N8-Menü, Einstellungen ausgewählt">
</p>

| Icon | App | Was sie macht |
|---|---|---|
| 📻 gelb | **FM** (1, *UKW-Radio*) | UKW-Radio 87,5–108 MHz mit Senderliste und **RDS** (Sendername groß in Blau, Radiotext als Laufschrift, `RDS` unten rechts, sobald der Empfänger synchron ist) |
| ☰ hellblau | **CHANMGR** (2, *Kanaele*) | Kanäle anlegen, bearbeiten, benennen, löschen |
| 🛰 lila | **SATELLITE** (3, *Satellit*) | Überflüge von Amateurfunk-Satelliten vorhersagen und verfolgen (eigener Standort in `LAT`/`LON`) |
| ∿ grün | **SCANQT** (4, *Ton-Suche*) | CTCSS-/DCS-Ton eines empfangenen Signals finden und übernehmen |
| 🔍 hellblau | **SEARCH** (5, *Suchlauf*) | Frequenz eines Senders in der Nähe finden |
| ⚙ orange | **SETTINGS** (6, *Einstellen*) | alle Einstellungen (Kapitel 9) |
| ▮ blau | **SPECTRUM** (7, *Spektrum*) | Spektrumanzeige über einen Frequenzbereich mit Wasserfall. Seit 0.10.2 **flüssig**: Die Kurve läuft während der Messung mit, steigt schnell und fällt sanft, und es werden nur die Spalten neu gezeichnet, die sich ändern. **Seit 0.13.1 noch flüssiger** (Kapitel 8.2) |
| ▢ (Standard-Symbol) | **APRS** (8, seit 0.13.0, *Test*) | APRS-Pakete auf 144,800 MHz lesen, nur Empfang – siehe 8.1 |

Eine Kachel nur mit Nummer ist ein freier Platz. Fehlt eine App, wurde `install_all.py` nicht ausgeführt
(Kapitel 4.4). **Steht überall `EMPTY`** (dann als Liste statt Kacheln), sind nach dem Flashen noch keine Apps drauf – dann steht unten
*Apps im Flasher aufspielen*: Gerät normal einschalten und im N8-Flasher **Apps aufspielen** drücken
(seit 0.9.1 fragt der Flasher direkt nach dem Flashen danach). Ohne Apps fehlen auch *SETTINGS*, FM-Radio und
SEARCH.

<p align="center"><img src="../../screenshots/menue-ohne-apps.png" width="240" alt="N8-Menü ohne Apps"></p>

### 8.1 APRS-Test (seit 0.13.0)

Die App **APRS** (Kachel 8) ist ein **Versuch**: Sie soll zeigen, ob der Funkchip APRS-Pakete überhaupt lesen kann.
Senden kann sie nicht.

**Warum ein Versuch?** Beim K5Plus liegt das empfangene NF-Signal nicht am Prozessor, die Töne können also nicht
in Software dekodiert werden wie bei anderen Geräten. Der Funkchip (FD6818) hat aber ein eingebautes **FSK-Modem**
für 1200 Baud. Es wartet auf ein festes Bitmuster und liefert danach die Bits. Vor jedem APRS-Paket stehen viele
AX.25-Flags (`0x7E`); nach der NRZI-Kodierung auf dem Funk sind das immer „7 gleiche Bits, 1 anderes“ – also
`FE FE FE FE` als Muster. Danach nimmt die App 256 Rohbytes (1,7 s) auf und macht den Rest selbst: NRZI
zurückrechnen, Stopfbits entfernen, Flags suchen, Prüfsumme (CRC-16) prüfen, Rufzeichen und Text anzeigen.
Offen ist, ob das Modem die APRS-Töne 1200/2200 Hz versteht – es ist für 1200/1800 bzw. 1200/2400 Hz gebaut.

<p align="center">
  <img src="../../screenshots/aprs-warten.png" width="240" alt="APRS-Test wartet, Rohbytes kommen an">
  <img src="../../screenshots/aprs-paket.png" width="240" alt="APRS-Test mit dekodiertem Paket">
</p>

| Zeile | Bedeutung |
|---|---|
| Titel | `APRS-Test 144.800 FM` – Frequenz und Bandbreite |
| blau | Modem: RX-Art `Rx0–Rx7`, Bandbreite `Bw0/1/3/4`, Verstärkung `V0–V3`, Präambeltyp `P0–P3`, Polarität `FE`/`01`, Sync-Länge `Sync4`/`Sync2` |
| `Sync` | so oft hat das Modem die Flags erkannt – **das erste Zeichen, dass Bits ankommen** |
| `Dat` | Aufnahmen aus dem Modem |
| `CRC` | Pakete mit gültiger Prüfsumme (grün, sobald eins da ist) |
| `Sq` | so oft hat die Rauschsperre geöffnet (seit 0.14.4). Zählt `Sq` bei jedem Signal hoch, kommen die Meldungen des Funkchips an; bleibt es bei 0, liegt das Problem vor dem Modem |
| Pegel | Empfangspegel in dBm mit Balken, seit 0.14.4 in jeder Runde neu (grün ab −110 dBm) |
| `Roh` | die ersten Rohbytes der letzten Aufnahme (orange) |
| unten | das gewählte Paket: `1/2 QUELLE>ZIEL`, darunter der Text; ohne Paket der Stand der Auto-Suche |

| Taste | Wirkung |
|---|---|
| `1` | RX-Art 0–7 (Start: 5 wie das MDC der Firmware) |
| `7` | RX-Bandbreite 0, 1, 3, 4 |
| `8` | Sync-Länge 4 oder 2 Byte |
| `9` | **Auto-Suche** ein/aus: probiert alle 64 Kombinationen aus RX-Art, Bandbreite und Polarität je 20 s durch und merkt sich, wo `Sync` kommt (`Beste: …`) |
| `2` | Verstärkung V0–V3 |
| `3` | Polarität des Sync-Worts (`FE` oder `01`) |
| `4` | Präambeltyp P0–P3 |
| `5` | FM (breit) / NFM (schmal) |
| `6` | **NF-Messung** an PA0 ein/aus (seit 0.13.2, siehe unten) |
| `0` | Frequenz: 144,800 MHz (APRS) / 145,825 MHz (ISS) |
| ▲/▼ | durch die letzten vier Pakete blättern |
| **MENU** | Zähler zurücksetzen |
| **EXIT** | zurück ins Menü |

**NF-Messung (seit 0.13.2, Taste `6`):** Ob das Empfangs-Audio doch irgendwo am Prozessor ankommt, prüft diese
Ansicht. Sie tastet den einzigen Ton-Eingang des Prozessors ab – **PA0**, das Mikrofon für VOX – und zeigt
kleinsten und größten Wert, den **Hub**, die ungefähre **Frequenz**, die Abtastrate und ob gerade ein Signal da ist,
darunter die Kurve. Die Firmware schaltet für ihre VOX-Messung den Lautsprecher ab, weil sein Ton dort ankommt; die
App misst bei offenem Lautsprecher.

<p align="center"><img src="../../screenshots/aprs-nf.png" width="240" alt="NF-Messung an PA0"></p>

So prüfen: bei Ruhe den Hub merken, dann ein APRS-Paket (oder einen Ton von einem zweiten Funkgerät) empfangen.
Steigt der Hub deutlich (grün ab 60) und steht dabei etwa **1200–2200 Hz** da, kommt der Ton am Prozessor an –
dann ist ein echter APRS-Decoder in Software möglich. Bleibt alles ruhig, geht es nur über das Modem.

**So testen:** Gerät in Reichweite eines APRS-Digipeaters oder i-Gates (in Deutschland meist alle paar Minuten ein
Paket auf 144,800 MHz), App starten und warten. Bei einem Paket hört man das typische Schnarren aus dem Lautsprecher.

1. Zuerst auf **`Sq`** achten: Es muss bei jedem Paket hochzählen. Dann die **Auto-Suche** (`9`) starten und das
   Gerät eine gute halbe Stunde liegen lassen (eine Runde dauert 21 Minuten). Steht danach `Beste: …` da, diese Werte
   mit `1`, `7` und `3` fest einstellen und mit `2` die Verstärkung suchen, bei der **`CRC`** steigt.
2. Bleibt `Sync` bei 0, obwohl man Pakete hört: `3` (Polarität) und `4` (Präambeltyp) durchprobieren, je ein paar
   Pakete lang.
3. Bitte die Kombination notieren, bei der `Sync` oder `CRC` steigt (oder ein Foto der Anzeige schicken) – daraus
   entsteht der richtige APRS-Decoder.

---


### 8.2 Spektrum (SPECTRUM)

<p align="center">
  <img src="../../screenshots/spektrum.png" width="240" alt="Spektrum mit Wasserfall">
  <img src="../../screenshots/spektrum-mithoeren.png" width="240" alt="Spektrum beim Mithören">
</p>

Oben die Frequenzen am Rand des Fensters, darunter die **Kurve** (grün, darunter Verlauf) mit gelber
Spitzenhalte-Linie, rot gestrichelt die **Auslöseschwelle** und gelb die Markierung des stärksten Signals.
Darunter der **Wasserfall** (neueste Zeile oben, blau = Rauschen, gelb/rot = stark). Unten `P` mit Frequenz
und Pegel des Spitzenwerts, beim Mithören `RX` in Grün; die zweite Zeile zeigt Schritt (`ST`), Messpunkte
(`B`), Verweildauer (`D` in ms), Schwelle (`T`), Obergrenze (`C`) und Verstärkung (`G`).

**Seit 0.13.1 läuft das Spektrum deutlich flüssiger:**

- Ein Messschritt braucht **halb so viele Zugriffe auf den Funkchip** (Bandweiche nur bei Wechsel, Bandbreite
  nur bei Änderung, beide Bandweichen-Bits in einem Zugriff).
- Die Firmware wartet in Apps **nur noch die Restzeit** bis zum nächsten 2-ms-Takt, statt nach jeder
  Messung und jedem Bild zusätzlich 2 ms zu warten – der Analyzer misst damit gut die Hälfte mehr pro Sekunde.
- Der **Wasserfall** wird in Scheiben von 8 Zeilen gezeichnet statt in einem Stück – die Kurve stockt nicht
  mehr, wenn ein Durchlauf fertig ist.

### 8.3 Kanalverwaltung (CHANMGR, seit 0.14.2 mit Nummern)

Die App **CHANMGR** (Kachel 2) zeigt alle belegten Kanäle als Liste: vorn die **Kanalnummer ab 1** (wie im
Kanal-Editor), dahinter der Name – hat ein Kanal keinen Namen, steht dort die Frequenz. Leere Plätze fehlen
in der Liste, deshalb können Nummern springen (z. B. `003`, `005`). Ganz unten steht **+ NEW** für einen neuen Kanal.

<p align="center">
  <img src="../../screenshots/kanalliste.png" width="240" alt="Kanalliste: Anfang mit Kanal 1">
  <img src="../../screenshots/kanalliste-ende.png" width="240" alt="Kanalliste: Ende mit + NEW">
</p>

| Taste | Wirkung |
|---|---|
| **▲ / ▼** | einen Eintrag weiter – kurz, lang (1 s) und im Dauerlauf (ab 1,5 s). Über **+ NEW** hinaus geht es oben weiter |
| **MENU** | Kanal öffnen (Frequenz, Ablage, Töne, Leistung, Name …, unten *SAVE*/*DELETE*) bzw. auf **+ NEW** neuen Kanal anlegen |
| **EXIT** | zurück ins Menü |

**Was 0.14.2 repariert:** Die Tasten wurden nur zweimal hintereinander (etwa alle 2 ms) abgefragt. Prellte eine
Taste beim Loslassen etwas länger, zählte das als zweiter Druck – ▲/▼ sprangen dann ab und zu **zwei Kanäle**
weiter, und oben in der Liste landete man statt auf Kanal 1 gleich bei **+ NEW** am Ende. Jetzt muss eine Taste
**20 ms ruhig** anstehen, bevor sie zählt. Außerdem ging ein Druck von 1 bis 1,5 s ganz verloren; jetzt
schaltet auch er einen Schritt. Der Simulator spielt die Liste bei jedem Build mit ▲/▼ durch und bricht ab,
wenn ein Kanal fehlt oder Kanal 1 nicht erreichbar ist.

## 9. Einstellungen

*N8 MENU* → **SETTINGS**. Die Einstellungen sind in **acht Gruppen mit N8-Symbolen** geteilt – die Gruppen
erscheinen ebenfalls als Kachelmenü mit Nummern und Namen (seit 0.12.0 wie beim N8-GD-88, **Ziffer 1–8**
öffnet eine Gruppe direkt), die Einstellungen darin als Liste; jede
Einstellung hat eine **feste Nummer** (01–47), und die **Hilfezeile** unten erklärt auf Deutsch, was der
gewählte Punkt tut. In einer Liste mit **▲/▼** wählen, mit **MENU** ändern (`^ Wert v` erscheint),
mit **▲/▼** den Wert wählen, **MENU** speichert, **EXIT** bricht ab bzw. geht zurück.
Die Auswahl ist seit 0.11.0 eine N8-blaue Zeile mit schwarzer Schrift (wie beim N8-GD-88), Werte stehen in Himmelblau, feine Linien trennen die Zeilen,
und rechts zeigt ein schmaler Rollbalken, wo man in längeren Listen gerade ist (seit 0.9.3).

<p align="center">
  <img src="../../screenshots/einstellungen.png" width="240" alt="Einstellungen: Gruppen">
  <img src="../../screenshots/einstellungen-radio.png" width="240" alt="Einstellungen FUNK">
</p>

| Nr. | Gruppe | Inhalt |
|---|---|---|
| 01–11 | **FUNK** | Rauschsperre, Raster, Sendezeit, Leistung, Ablage |
| 12–16 | **TON & SUCHLAUF** | CTCSS/DCS, Suchlauf, Feinabstimmung |
| 17–18 | **DOPPELEMPFANG** | DW ein/aus, Sendeseite |
| 19–27 | **AUDIO** | Tastentöne, VOX, Rufton, Roger, Mikrofon |
| 28–29 | **ANZEIGE** | Licht, Tastensperre |
| 30–35 | **TASTEN** | Seitentasten belegen |
| 36–37 | **KENNUNG (ANI)** | Kennung beim Senden |
| 38–47 | **SYSTEM & INFO** | Sendebereich, Standort, Akku-Abgleich, Startmelodie, **System-Details** (Akku, Version, Platine, Funkchip), Reset |

### 9.1 FUNK

| Nr. | Punkt | Bedeutung |
|---|---|---|
| 01 | `SQL` | Rauschsperre 0–9 |
| 02 | `STEP` | Abstimmschritt (z. B. 12.5K) |
| 03 | `TOT` | maximale Sendezeit |
| 04 | `SAVE` | Stromsparen |
| 05 | `BCL` | nicht senden, wenn der Kanal belegt ist |
| 06 | `TXINH` | **Senden ganz sperren** |
| 07 | `W/N` | Bandbreite breit/schmal |
| 08 | `PWR` | Kanal-Leistung LOW/MID/HIGH (gilt nur bei `PWR-W` = `KANAL L/M/H`) |
| 09 | `PWR-W` | **Feste Sendeleistung** in 13 Stufen: `0.25W`, `0.5W`, `0.75W`, `1W`, `1.5W`, `2W`, `2.5W`, `3W`, `4W`, `5W`, `6W`, `7W`, `8W` – oder `KANAL L/M/H`. **Standard: `0.5W`** |
| 10, 11 | `SHIFT`, `OFFSET` | Ablagerichtung und -betrag für Relais |

> **Wie genau ist `PWR-W`?** Die Leistung regelt der Funkchip über einen Sollwert (APC), den jedes
> Gerät ab Werk für LOW, MID und HIGH je Band kalibriert hat. N8-K5Plus rechnet die Watt-Stufen aus
> **dieser Kalibrierung deines Geräts** um: zwischen 2 W (LOW), 5 W (MID) und 8 W (HIGH) linear,
> unter 2 W nach der Leistungskurve (Leistung ∝ Sollwert²). Die Werte sind daher **Schätzwerte** – für
> genaue Angaben mit einem Leistungsmesser an einer Dummy-Load nachmessen. Mehr als HIGH geht nie. Fehlt
> die Kalibrierung für ein Band, gilt die Kanal-Leistung.

### 9.2 TON & SUCHLAUF

| Nr. | Punkt | Bedeutung |
|---|---|---|
| 12, 13 | `R-CTC`, `T-CTC` | Ton (CTCSS/DCS) für Empfang bzw. Senden |
| 14 | `SCRM` | Sprachverschleierung – im Amateurfunk **nicht erlaubt**, auf `OFF` lassen |
| 15 | `SCANMD` | Verhalten beim Suchlauf (`TIME`, `CARR`, `STOP`) |
| 16 | `RIT` | Empfänger-Feinverstimmung |

`CHDISP` (Kanalanzeige) entfällt seit 0.12.0: Die Bereitschaftsanzeige zeigt immer Kanalname **und** Frequenz.

### 9.3 DOPPELEMPFANG

<p align="center"><img src="../../screenshots/einstellungen-dw.png" width="240" alt="Einstellungen DOPPELEMPFANG"></p>

| Nr. | Punkt | Bedeutung |
|---|---|---|
| 17 | `TDR` | Doppelempfang ein/aus (Kapitel 7.5) |
| 18 | `TDR-AB` | Sendeseite: `AKTIVE SEITE` (wo zuletzt gesprochen wurde), `A` oder `B` |

### 9.4 AUDIO

<p align="center"><img src="../../screenshots/einstellungen-audio.png" width="240" alt="Einstellungen AUDIO mit MICGN"></p>

| Punkt | Bedeutung |
|---|---|
| `BEEP` | Tastentöne |
| `VOX`, `VOXLV`, `VOXDLY` | Sprachsteuerung, Empfindlichkeit, Abfallverzögerung |
| `RTONE` | Tonruf-Frequenz (1000/1450/1750/2100 Hz) |
| `STE` | Unterdrückung des Rauschens am Ende eines Durchgangs |
| `RPTRL` | Verzögerung für das Relais-Ende (Rauschschwanz) in 100-ms-Schritten, 0–1 s |
| `ROGER` | Quittungston am Ende: `OFF`, `ROGER`, `MDC1200` |
| `MICGN` (27) | **Mikrofonverstärkung** beim Senden (seit 0.9.3): `WERK` nimmt den Kalibrierwert des Geräts, `-7` … `+7` macht das Mikrofon in Stufen leiser bzw. lauter. Zu laut übersteuert und verbreitert das Signal – lieber mit einer Gegenstation prüfen |

### 9.5 ANZEIGE

| Punkt | Bedeutung |
|---|---|
| `ABR` | Leuchtdauer der Hintergrundbeleuchtung |
| `AUTOLK` | automatische Tastensperre nach 5/10/15 s |

### 9.6 TASTEN

<p align="center"><img src="../../screenshots/einstellungen-tasten.png" width="240" alt="Einstellungen TASTEN"></p>

`S1-SH`, `S1-LG`, `S2-SH`, `S2-LG`, `BND-SH`, `BND-LG` legen fest, was Seitentaste 1, Seitentaste 2
und die BAND/SCAN-Taste bei kurzem (`SH`) bzw. langem (`LG`) Drücken tun:

`NONE`, `WIDE/NAR`, `MONITOR` (Rauschsperre öffnen), `MODE` (FM/AM), `TX TONE` (Tonruf senden),
`FM RADIO` (startet die App FM), `SCAN`, `POWER` (Leistung umschalten), `LIGHT` (Taschenlampe),
`SEARCH` (startet die App SEARCH), `REVERSE` (Ablage umkehren). Ist die App nicht aufgespielt, öffnet die Taste
das N8-Menü mit Hinweis.

### 9.7 KENNUNG (ANI)

`ANI-TX` sendet beim Drücken der PTT eine Kennung, `CALL` legt sie fest.

### 9.8 SYSTEM & INFO (System-Details)

<p align="center"><img src="../../screenshots/einstellungen-system.png" width="240" alt="Einstellungen SYSTEM"></p>

| Punkt | Bedeutung |
|---|---|
| `FLOCK` | **Sendebereich.** Für Deutschland **`CE HAM`** (144–146 und 430–440 MHz). `ALL LOCK` sperrt alles. **`CE+PMR/FN`** (seit 0.9.2) erlaubt zusätzlich PMR446 und Freenet, siehe unten. Andere Werte sind für andere Länder |
| `LAT`, `LON` | eigener Standort für die Satelliten-App |
| `BATCAL` | Akkuanzeige abgleichen |
| `BOOTSND` | Startmelodie |
| `AKKU` (43) | **Akkuspannung jetzt** in Volt (mit dem Abgleich aus `BATCAL`) – seit 0.12.1 hier statt in der Statuszeile |
| `VER` (44) | **Firmware-Version**, z. B. `v0.13.1` |
| `PLATINE` (45) | Platine und Funkchip: `YP07 FD6818B` oder `NRF FD6818` |
| `CHIPID` (46) | Kennung des Funkchips (`0x4829` = FD6818B) |
| `RESET` | Einstellungen zurücksetzen |

> **`FLOCK = CE+PMR/FN` – Senden auf PMR446 und Freenet.** Zusätzlich zu CE HAM darf das Gerät dann auf den
> 16 PMR446-Kanälen (446,00625–446,19375 MHz, Raster 12,5 kHz) und den 6 Freenet-Kanälen (149,025 / 149,0375 /
> 149,050 / 149,0875 / 149,100 / 149,1125 MHz) senden – mit den Werten der Allgemeinzuteilung, die die
> Firmware selbst erzwingt:
>
> - **nur genau auf den Kanalfrequenzen** und **simplex** (Sende- = Empfangsfrequenz), sonst *SENDEN GESPERRT*;
> - **automatisch schmal** (12,5 kHz, FM);
> - **höchstens 0,5 W** – unabhängig von `PWR`/`PWR-W`, berechnet aus der Kalibrierung des Geräts (geschätzt,
>   nicht gemessen; ohne Kalibrierwerte wird dort nicht gesendet);
> - **höchstens 180 s am Stück**, auch wenn `TOT` aus oder länger ist.
>
> **Rechtlicher Hinweis:** Die Allgemeinzuteilungen für PMR446 und Freenet verlangen Geräte mit **fest
> angebrachter Antenne**. Das K5Plus hat eine abschraubbare Antenne und ist dafür nicht zugelassen. Wer
> `CE+PMR/FN` einstellt, tut das auf eigene Verantwortung. Ab Werk bleibt `FLOCK = CE HAM`.

---

## 10. Wenn etwas nicht stimmt

| Problem | Lösung |
|---|---|
| `flash.py` meldet Zeitüberschreitung beim `handshake` | Flash-Modus wirklich aktiv? Gerät aus, beide Seitentasten halten, einschalten – Display muss dunkel bleiben. Richtiger COM-Anschluss? Kabel fest eingesteckt (K-Stecker sitzt oft stramm)? |
| `install_all.py` findet das Gerät nicht | Gerät **normal** einschalten (nicht im Flash-Modus) und warten, bis die Bereitschaft erscheint. Ggf. aus- und einschalten. |
| Display bleibt nach dem Flashen schwarz | Flashen im Flash-Modus wiederholen. Hilft das nicht: Issue mit der Ausgabe von `flash.py` anlegen. |
| Kein Empfang/kein Senden, Anzeige läuft | Vermutlich die falsche Datei. `CHIPID` prüfen: `0x4829` → `N8-K5Plus.BF`; anderer Wert auf einer `5RHNRF`-Platine → `N8-K5Plus-NRF.BF`. Hilft beides nicht: Werks-Firmware zurück (4.7, nur NRF) und Issue anlegen. |
| Flasher: „Release nicht geladen“ / „GitHub nicht erreichbar“ | Netz prüfen, dann **Erneut prüfen**. Bei `CERTIFICATE_VERIFY_FAILED`: Flasher ab 0.5.1 nehmen (bringt eigene Zertifikate mit); unter Linux sonst Paket `ca-certificates` installieren. Eine eigene `.BF`-Datei lässt sich immer flashen. |
| Kanalliste: „Keine Antwort von der Werks-Firmware“ | Gerät normal eingeschaltet (nicht im Flash-Modus)? Unter *4 · Kanalliste* die richtige Firmware gewählt? Läuft N8-K5Plus, dort *N8-K5Plus* wählen. |
| TD-BL-1: Sichern/Zurückspielen bekommt nur `e8` oder Unsinn | Baudrate des Adapters falsch (ab Werk 9600). Ab Flasher 0.6.3 stellt *Verbindung prüfen* sie selbst auf 115200. Vorher Odmaster trennen. |
| TD-BL-1 wird nicht gefunden | Odmaster im Browser trennen bzw. schließen, Adapter aus- und einschalten, erneut suchen. |
| Flashen: „denied: cmd=0x03 … Antwort 0x03/0xE…“ | Der Bootloader hat ein Paket abgelehnt; es wurde nichts übernommen. Ab 0.6.5 wiederholt der Flasher das Paket selbst. Kommt die Meldung trotzdem, Protokoll als Issue schicken (die Antwort `0x03/0x..` nennt den Grund). Gerät normal einschalten – es läuft mit der bisherigen Firmware. |
| Flashen per Bluetooth: „Funktest nicht bestanden“ / `0x03/0xE1` | Funkpausen über 10 ms zerschneiden die Datenpakete; es wurde nichts geschrieben. Gerät aus- und einschalten. Unter Linux kürzeres Verbindungsintervall (4.9) und Flashtest wiederholen, sonst das USB-Kabel nehmen. |
| Flashen per Bluetooth: „Bootloader antwortet nicht über Bluetooth“ | Es wurde nichts geschrieben, das Gerät ist unverändert. Flash-Modus prüfen (Display dunkel). Mit *Verbindung prüfen* im Normalbetrieb testen, ob der Adapter durchreicht. Zum Flashen das Kabel nehmen. |
| Kanal-Editor: „OpenStreetMap nicht erreichbar“ | Netz prüfen; der Editor fragt zwei Overpass-Server nacheinander. Bei großem Umkreis dauert die Antwort bis zu einer Minute – Umkreis verkleinern. |
| Kanal-Editor: repeatermap.de findet nichts | Locator prüfen (6 Stellen wie `JO41OR`; Breite, Länge geht auch). Die Suche reicht nur 50 km weit – für mehr OpenStreetMap oder eine CSV-Tabelle nehmen. Ohne Internet meldet der Editor „nicht erreichbar“. |
| N8-Flasher 0.10.0 schließt sich beim Lesen/Sichern/Zurückspielen über USB | Fehler in 0.10.0 – Flasher ab 0.10.3 nehmen. Zeigt ein neuerer Flasher so etwas, das Protokoll (*System › Protokoll*, ⧉ kopieren) an ein Issue anhängen. |
| Beim Einschalten steht **NEUSTART NACH FEHLER** | Das Gerät ist zuvor durch einen Fehler neu gestartet (Absturzprotokoll, 10.1). Bild abfotografieren und mit Version und Platine als Issue melden. Nach 8 s geht es normal weiter. |
| **SENDEN GESPERRT** | Frequenz außerhalb von `FLOCK` oder `TXINH = ON`. |
| Menü zeigt `EMPTY` (unten *Apps im Flasher aufspielen*) | Apps fehlen → Gerät normal einschalten, im N8-Flasher *Apps aufspielen* (oder `install_all.py`). |
| `LDERR` im Menü | App passt nicht zur Firmware-Version → Apps aus demselben Release aufspielen. |

### 10.1 Absturzprotokoll

Seit 0.11.0 hält die Firmware nach dem Vorbild des N8-GD-88 fest, wenn sie durch einen Fehler neu startet.
Ein Fehler hat das Gerät schon immer sofort neu gestartet (damit es nicht mitten im Senden stehen bleibt) – jetzt
legt es vorher einen Eintrag in einem Speicherbereich ab, den der Neustart nicht löscht. Beim nächsten Start
erscheint dann einmal für 8 Sekunden:

<p align="center"><img src="../../screenshots/absturz.png" width="300" alt="NEUSTART NACH FEHLER"></p>

| Feld | Bedeutung |
|---|---|
| **FEHLER** | `HARDFAULT` (Prozessor-Ausnahme), `PANIK` (Prüfung in der Firmware schlug fehl) oder `APP` (Fehler in einer App) |
| **ADRESSE** / **ZEILE** | bei HARDFAULT die Programmadresse, an der es passierte; bei APP die Zeile in der App |
| **VERSION** | Firmware-Version – die Adresse passt nur zu genau dieser Version |
| unten | `FEHLER NR. n`: Fehler seit dem Einschalten (Ausschalten setzt den Zähler zurück), rechts Platine und Chip |

Beim normalen Einschalten oder nach dem Schreiben mit dem Flasher erscheint nichts. Wer die Adresse selbst
zuordnen will: Jedes Release enthält `N8-K5Plus-<version>-symbols.zip`; darin ordnet
`python3 crash_decode.py 08004C2A` (mit `--platine NRF` für NRF) die Adresse Funktion und Quelltextzeile zu.

Ein Hardware-Watchdog wie beim N8-GD-88 ist bewusst **nicht** eingebaut: Er lässt sich nach dem Start nicht mehr
abschalten und liefe nach einem Neustart im Bootloader weiter – das Flashen würde dann alle paar Sekunden
abbrechen.

---

## 11. Technik

- **Firmware:** Rust (`no_std`), Ziel `thumbv7em-none-eabi`, ca. 59,8 KB von 60 KB. Bauen mit `tools/build.sh`.
- **Zwei Varianten aus einem Quelltext:** `N8-K5Plus.BF` (YP07, FD6818B) und `N8-K5Plus-NRF.BF`
  (`cargo build --features nrf`). Platine, Tasten, Display und Bandumschaltung sind gleich; die NRF-Fassung
  setzt im Funkchip-Treiber (`src/drivers/fd6818b.rs`) die Werte der Werks-Firmware V0.14: Start-Register,
  AGC, Hub, Mikrofon, Lautstärke und PA-Verstärkung nach Leistungsstufe. Die Apps sind für beide gleich.
- **Update-Format `.BF`:** 16 Byte Kopf, dann die Firmware in 1-KB-Paketen; die mittleren Pakete sind
  mit den Schlüsseln `KDHT`/`RBGI` per XOR verschleiert. `tools/n8_wrap.py` packt und entpackt.
- **Bootloader:** Der KDH-Bootloader (4 KB) bleibt unangetastet; er nimmt das `.BF` über das Kabel an
  (`tools/flash.py`, 115200 Baud).
- **Bluetooth:** `tools/n8_ble.py` macht aus einem BLE-Adapter (TD-BL-1) einen Anschluss `ble:<Adresse>` mit
  derselben Schnittstelle wie pyserial; `flash.py` und `cps_proto.py` nutzen ihn unverändert (Bibliothek `bleak`).
  TD-BL-1 (Modul EHOLDER BT425): Dienst `FF00`, Daten `FF02`→`FF01`, AT-Befehle an den Adapter `FF22`→`FF21`
  (`AT+NAME?`, `AT+BAUD?`, `AT+BAUD=n` mit 2 = 9600 … 7 = 115200, `AT+RST`), Pakete zu 20 Byte (MTU 23).
  Den Telink-OTA-Dienst des Adapters fasst der Flasher nie an.
- **Kanalliste:** `tools/n8_kanaele.py` liest und schreibt die 1000 Kanäle (je 32 Byte ab `0x0000`). Werks-Firmware:
  Klon-Protokoll wie CHIRP (`PROGRAMBFNORMALU`, Blöcke zu 64 Byte, Bereiche `0x0000`/`0x9000`/`0xA000`/`0xD000`).
  N8-K5Plus: Programmier-Schnittstelle (`cps_proto.py`, Befehle `R`/`W`). Datei: CHIRP-Bild (`.img`, 0x8380 Byte
  plus Metadaten `BFK5Plus`).
- **Kanal-Editor (N8-CPS):** Logik in `tools/n8_cps.py` (Kanal kodieren und dekodieren, unbekannte Bits bleiben
  erhalten; Vorlagen, Bandplan, Raster, Relais aus Overpass/OpenStreetMap, repeatermap.de (HTML-Suche `search.php?q=<Locator>` und Subton aus `detail.php?callsign=…`) und CSV; Prüfung),
  Fenster im N8-Flasher (`tools/n8_flasher_app/lib/ui/editor_page.dart`, Logik nach Dart übertragen in
  `lib/core/codeplug.dart`, Byte für Byte gleich). Leistung im Byte 14: Werk 0/1/2 = Hoch/Niedrig/Mittel,
  N8 0/1/2 = Hoch/Mittel/Niedrig. Kommentare stehen in den Metadaten der `.img` (`n8_kommentare`), CHIRP
  übergeht sie.
- **N8-Flasher:** `tools/n8_flasher_app` (Dart/Flutter, `flutter_libserialport`, `universal_ble`). Bootloader,
  Programmier-Schnittstelle, Klon-Protokoll und TD-BL-1 sind aus `tools/flash.py`, `cps_proto.py`,
  `n8_kanaele.py` und `n8_ble.py` übertragen. Tests ohne Gerät: `flutter test` (nachgebauter Bootloader mit
  verlorenen Bestätigungen, kaputten Paketen und toter Leitung; Codeplug gegen `n8_cps.py`) und weiter
  `tools/flasher/test_flasher.py` für die Python-Werkzeuge. Bilder und Iconset: `tools/flasher/make_art.py`.
- **Apps:** liegen im SPI-Flash ab `0x14C000` (9 Plätze à 32 KB) und werden zur Laufzeit in einen 8-KB-Bereich
  im RAM geladen. Gebaut mit `tools/mkapp.py`, aufgespielt mit `tools/install_all.py`.
- **N8-Design:** Farben und Iconset in `src/ui/n8icons.rs` (12×12 Pixel, 24 Byte je Icon),
  Absturzprotokoll in `src/ui/boot.rs`, Bereitschaft in `src/ui/standby.rs`, Listen in `src/ui/list.rs`.
- **Simulator:** `sim/` bindet die Zeichen-Module der Firmware unverändert ein und speichert die Bildschirme als PNG
  (`tools/make_screenshots.sh`). Alle Bilder in diesem Handbuch stammen daraus.

---

## 12. Begriffe

| Begriff | Bedeutung |
|---|---|
| **VFO** | freie Frequenzeingabe |
| **CTCSS / DCS** | Unterton bzw. Digitalcode, öffnet Relais oder filtert Empfang |
| **Ablage / Shift** | Abstand zwischen Sende- und Empfangsfrequenz am Relais |
| **DWR / TDR** | Doppelempfang: beide Seiten abwechselnd abhören |
| **VOX** | Senden per Sprache statt PTT |
| **S-Meter** | Anzeige der Empfangsstärke (S1–S9, darüber in dB) |
| **YP07** | Platinenvariante mit FD6818B-Funkchip – Hauptziel von N8-K5Plus |
| **NRF** | Platinenvariante 5RH10W-V05 mit FD6818-Funkchip – experimentell unterstützt |
| **.BF** | verschleiertes Update-Abbild für den Baofeng-Bootloader |
