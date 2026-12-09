# Änderungen

## 0.14.4 – 2026-12-09

APRS-Test überarbeitet nach Daniels erstem Versuch („es kommt noch nichts, Pegel zu langsam“).

- **Pegel jede Runde neu:** in dBm mit Balken, nur diese Zeile wird neu gezeichnet – keine Verzögerung mehr.
- **Modem frei einstellbar** statt fünf fester Voreinstellungen: RX-Art 0–7 (`1`), Bandbreite (`7`), Sync-Länge
  4/2 Byte (`8`), dazu wie bisher Verstärkung (`2`), Polarität (`3`) und Präambeltyp (`4`).
- **Auto-Suche (`9`):** probiert alle 64 Kombinationen aus RX-Art, Bandbreite und Polarität je 20 s durch und zeigt
  die Kombination mit den meisten Sync-Treffern. Einfach liegen lassen, während APRS-Pakete kommen.
- **Diagnose `Sq`:** zählt, wie oft die Rauschsperre öffnet – über denselben Meldeweg des Funkchips wie das Modem.
  Bleibt `Sq` bei 0, kommen die Meldungen gar nicht an.
- **NF-Messung schneller** (doppelt so oft, kürzere Messung).
- Nur die App ändert sich. Im N8-Flasher **Apps aufspielen** reicht. Flashen ist endgültig.
## 0.14.3 – 2026-12-09

Fehlerbehebung nach Daniels Test von 0.14.1: Der Träger blieb beim Senden weiter stehen, die rote Sendezeit lief weiter.

- **Neue PTT-Auswertung beim Senden:** Die Firmware sah die PTT nach dem Loslassen weiter als gedrückt. Der Sende-
  und PTT-Code ist derselbe wie in 0.12, deshalb ist die wahrscheinlichste Ursache, dass die PTT-Leitung (geteilt mit
  dem Empfangsdraht der Programmierbuchse) beim Senden durch HF kurz nach Masse gezogen wird. Dann kommen nie vier
  ruhige Abfragen in Folge zustande, und auch die Sicherung aus 0.14.1 brauchte 50 ungestörte Abfragen. Jetzt zählt
  die Firmware in Fenstern von 50 Abfragen (≈ 100 ms): Ist die PTT in weniger als der Hälfte gedrückt, endet das Senden.
  Eine wirklich gedrückte PTT liest sich durchgehend als gedrückt.
- **VOX und Ruftontaste** halten das Senden nur noch, solange sie wirklich aktiv sind (VOX eingeschaltet bzw. Ton läuft).
  Ein hängengebliebener Merker kann das Senden nicht mehr festhalten.
- Handbuch Kapitel 6: Abschnitt zur Sicherung und Tipp `TOT` als zweite Grenze.
- Firmware 61 288 Byte (YP07) / 61 120 Byte (NRF), Grenze 61 440.

**Bitte am Gerät prüfen:** mehrmals kurz und lang senden, mit kleiner und großer Leistung. Am Gerät noch ungetestet.
Apps müssen nicht neu aufgespielt werden. Flashen ist endgültig.

## 0.14.2 – 2026-12-08

Fehlerbehebung nach Daniels Meldung: Kanalliste lässt sich nicht sauber durchschalten, Kanal 1 nicht erreichbar.

- **Keine übersprungenen Kanäle mehr:** Die Tasten zählten schon nach zwei gleichen Abfragen (≈ 2–4 ms). Prellen
  beim Loslassen ergab so ab und zu einen zweiten Druck – ▲/▼ sprangen zwei Kanäle weiter, in der Kanalliste
  landete man oben statt auf Kanal 1 bei *+ NEW*. Jetzt muss eine Taste **20 ms ruhig** anstehen (gilt für alle Tasten).
- **Langer Druck auf ▲/▼** (1 bis 1,5 s) schaltet jetzt einen Schritt, statt verloren zu gehen – auf der
  Hauptanzeige und in der Kanalverwaltung.
- **Kanäle zählen ab 1** wie im Kanal-Editor: Speicherplatz 0 heißt am Gerät jetzt *Kanal 1* (vorher `0`), die
  Eingabe `0 0 1` bzw. `1` **MENU** ruft ihn auf. Gilt für Hauptanzeige, Suchlauf und Kanalverwaltung.
- **Kanalverwaltung:** Jede Zeile zeigt vorn die **Kanalnummer** (`001 S20 ANRUF`), ohne Namen die Frequenz.
- Simulator: die echte Kanalverwaltung wird mit ▲/▼ durchgespielt und geprüft (bricht den Build ab, wenn ein
  Kanal fehlt), neue Bildschirmfotos `kanalliste.png` und `kanalliste-ende.png`.
- Firmware 61 248 Byte (YP07) / 61 080 Byte (NRF), Grenze 61 440.

**Bitte am Gerät prüfen:** ▲/▼ auf der Hauptanzeige und in *Kanaele* mehrmals durchschalten. Die App
**Kanaele (CHANMGR)** muss neu aufgespielt werden (N8-Flasher → *Apps aufspielen*). Flashen ist endgültig.

## 0.14.1 – 2026-12-06

Fehlerbehebung nach Daniels erstem Test von 0.14.0.

- **Hängender Träger beim Senden:** Zwei Absicherungen.
  - Die **Bandweiche** des Funkchips wird wieder in zwei Schritten geschaltet wie im Original. Die
    Ein-Schritt-Fassung aus 0.13.1 war am Gerät nicht erprobt und ist der einzige Eingriff in den Sende-/Empfangsweg seit 0.12.
  - Neue **PTT-Sicherung:** Sendet das Gerät noch, obwohl die PTT seit mindestens 100 ms losgelassen ist
    (und weder VOX, Ruftontaste noch eine App senden), beendet die Firmware das Senden selbst.
- **Rauschpegel nur bei Kanal A** (dem großen Kanal oben). Der zweite Kanal zeigt nur echte Signale, sonst `--`.
- Firmware 61 116 Byte (YP07) / 61 008 Byte (NRF), Grenze 61 440.

**Bitte am Gerät prüfen:** mehrmals kurz und lang senden, auch mit Doppelempfang. Apps müssen nicht neu
aufgespielt werden. Flashen ist endgültig.

## 0.14.0 – 2026-12-06

Hauptanzeige nach Daniels Vorlage: genau wie beim **N8-GD-88**, nur **analog** statt DMR.

- **Statuszeile:** Zustand (`RUHE`/`RX`/Sendezeit), Bandbreite und **Funkdienst** der Frequenz (`AFU` für
  2 m/70 cm, `PMR`, `FN`) statt `DMR AFU`, `DUAL` in Braun, Akku rechts. Die Leistung steht jetzt neben der Frequenz.
- **Großer Kanal:** Kennung, Kanalnummer in Blau und Name, rechts die Plakette **`RX`** (grün) bzw. **`TX`** (rot);
  Frequenz groß, **grün beim Empfang**, rot beim Senden, dahinter `MHz`, rechts die **Leistung** in Weiß.
- **Analogzeile** (beim GD-88 ID/TG): Ton als Klartext (`CTCSS 88.5`, `DCS 023N`, `Ton 67.0`), Ablage (`-7.6M`),
  `R` bei Umkehr, sonst `Simplex`; rechts der Pegel in dBm.
- **S-Meter-Feld** wie beim GD-88: Skala `1 3 5 7 9 +40`, grün bis S9, Bernstein darüber, rechts groß der S-Wert.
- **Rauschpegel:** Ohne Signal zeigt das S-Meter das Grundrauschen **in Graustufen** und **als S-Wert** (grau, mit
  `Rausch` darüber, geglättet). Gilt für den gehörten Kanal und beim Doppelempfang für beide Seiten.
- **Zweiter Kanal** zweizeilig: umrandete Kennung, Nummer, Name und Frequenz; darunter Ton/Ablage, Betriebsart und
  Leistung; eigenes S-Meter.
- **Signalzeile entfällt** (`Empfang auf A`/`Zuletzt B`); dafür ist mehr Platz für die Analogzeile. Der gehaltene
  Spitzenwert aus 0.13.1 ist dadurch ebenfalls weg.
- **Farben aus der Vorlage:** Hintergrund blasses Dunkelblau #172943, Himmelblau #5AC9FF, Grün #34C962,
  Bernstein #FFB100, Grau #9BA8BC. Menü und Apps bleiben schwarz.
- Firmware 61 036 Byte (YP07) / 60 924 Byte (NRF), Grenze 61 440.

**Wichtig:** Apps müssen nicht neu aufgespielt werden. Am Gerät bitte prüfen, ob das Dunkelblau ruhig wirkt.
Flashen ist endgültig.

## 0.13.3 – 2026-12-06

Kanal-Editor: Relais nach QTH-Locator direkt von **repeatermap.de** – ohne Zugangsschlüssel.

- **repeatermap.de ist jetzt die erste Quelle** auf der Seite *Relais*: Locator eintragen (z. B. `JO41OR`),
  *Suchen* – der Editor nutzt die öffentliche Suche von repeatermap.de (Umkreis dort fest **50 km**, sortiert nach
  Entfernung). Ein Token ist nicht mehr nötig, das Feld ist weg.
- **Nur, was das K5Plus kann:** analoge FM-Relais in **2 m und 70 cm**. DMR, C4FM, D-Star & Co. sowie 10 m, 6 m und
  23 cm bleiben draußen. Eingaben außerhalb von `CE HAM` werden wie bisher orange markiert.
- **Ablage und Subton werden übernommen:** Ablage aus Ein- und Ausgabefrequenz, **CTCSS** von der Detailseite des
  Relais (aus „Modus-Details“ oder „Bemerkungen“, z. B. „CTCSS 67Hz“). 1750-Hz-Tonruf zählt nicht als Subton.
  Fehlt dort ein Ton, bleibt das Feld leer – bitte vor dem Senden prüfen.
- Statt Locator gehen auch Breite, Länge; 4-stellige Locatoren nimmt der Editor in der Feldmitte.
- OpenStreetMap und CSV bleiben als Alternative. Gleiche Logik in `tools/n8_cps.py` (`fetch_repeatermap`).
- Bandzuordnung genauer: Relais außerhalb 144–148 und 420–450 MHz gelten nicht mehr als 2 m/70 cm.
- Firmware und Apps unverändert. Flashen ist und bleibt endgültig – Kanalliste vorher sichern.

## 0.13.2 – 2026-12-06

APRS-Test: Kommt der Ton doch am Prozessor an?

- **NF-Messung in der APRS-App (Taste `6`):** tastet **PA0** ab, den einzigen Ton-Eingang des Prozessors (Mikrofon
  für VOX, an dem auch der Lautsprecher-Ton ankommt), und zeigt Hub, ungefähre Frequenz, Abtastrate, Signal/Ruhe und
  die Kurve. Steigen beim Empfang eines APRS-Pakets Hub und Frequenz (etwa 1200–2200 Hz), ist ein echter
  AFSK-Decoder in Software möglich. Hintergrund: ANI und DTMF dekodiert der Funkchip selbst, das beweist also noch
  nichts – die Messung klärt es. Handbuch Kapitel 8.1.
- Nur die App ändert sich, Firmware und App-Schnittstelle bleiben gleich. Flashen ist endgültig.

## 0.13.1 – 2026-12-06

Fehlersuche und Feinschliff nach Daniels Rückmeldung: S-Meter, flüssigeres Spektrum, Startbild weg.

- **S-Meter je Kanal repariert:** Es zeigte dauernd das Grundrauschen des gerade gehörten Kanals und beim
  Doppelempfang auf der anderen Seite einen alten Wert. Jetzt misst es **nur, solange die Rauschsperre offen ist**
  (oder MONITOR). Danach bleibt der **Spitzenwert des Durchgangs grau** stehen, bis auf dieser Seite wieder ein Signal
  kommt – auch nach Menü oder App. `--` heißt: auf dieser Seite war noch kein Signal.
- **SPECTRUM deutlich flüssiger:**
  - Ein Messschritt braucht **halb so viele Zugriffe auf den Funkchip** (7 statt 14): Bandweiche nur über
    `rx_on`, Bandbreite nur bei Änderung, beide Bandweichen-Bits in einem Zugriff.
  - Die Firmware wartet in Apps nur noch die **Restzeit bis zum 2-ms-Takt** statt nach jeder Messung und jedem
    Bild zusätzlich 2 ms; der Analyzer misst je Aufruf bis 15 ms. Zusammen gut die Hälfte mehr Messpunkte pro Sekunde.
  - Der **Wasserfall** wird in Scheiben von 8 Zeilen gezeichnet – die Kurve stockt nicht mehr am Ende eines Durchlaufs.
- **Startbild ganz entfernt:** Firmware (CPS-Befehle zum Lesen/Schreiben des Bildes), N8-Flasher (Knopf heißt jetzt
  **Apps aufspielen**, Bildpaket `image` raus), `install_all.py --logo`, `push_boot_logo.py`, `make_bootlogo.py`,
  Release-Paket und Doku.
- **Aufgeräumt:** ungenutzter Code entfernt (alte S-Meter-Hilfen, Blinktakt, Umrechnung), Absturzprotokoll
  kompakter gezeichnet (Version, Fehlernummer, Platine und Chip-ID bleiben).
- **Simulator:** zeigt jetzt auch den Spektrum-Analyzer (Bildschirmfotos *spektrum*, *spektrum-mithoeren*);
  Handbuch Kapitel 8.2 neu.
- Firmware **61 048 Byte** (YP07) / **60 920 Byte** (NRF), Grenze 61 440 – rund 200 Byte mehr Luft als 0.13.0.

**Wichtig:** Nach dem Update im N8-Flasher **Apps aufspielen** (die App SPECTRUM ist neu). Am Gerät zu prüfen:
S-Meter bei Empfang und Doppelempfang, Spektrum-Tempo. Flashen ist endgültig.

## 0.13.0 – 2026-12-06

Neue Test-App **APRS** (nur Empfang) – erster Schritt zum APRS-Decoder.

- **APRS-App (Kachel 8):** hört auf **144,800 MHz** (Taste `0`: ISS 145,825 MHz) und versucht, APRS-Pakete mit dem
  eingebauten **FSK-Modem des Funkchips** zu lesen. Das NF-Signal liegt beim K5Plus nicht am Prozessor an, deshalb
  wartet das Modem auf die AX.25-Flags vor jedem Paket (Sync-Wort `FE FE FE FE`), nimmt 256 Rohbytes auf, und die App
  dekodiert NRZI, Stopfbits und die Prüfsumme (CRC) selbst. Pakete mit gültiger CRC erscheinen als
  `QUELLE>ZIEL` mit Text, die letzten sechs blättert man mit ▲/▼ durch.
- **Test-Anzeige:** Zähler für *Sync* (Modem hat Flags erkannt), *Daten* (Aufnahmen), *CRC* (gültige Pakete),
  *Abbruch*, dazu Empfangspegel und die ersten Rohbytes. Ob der Chip die APRS-Töne (1200/2200 Hz) überhaupt
  versteht, ist offen – deshalb lassen sich Modem-Art (`1`), Verstärkung (`2`), Polarität (`3`), Präambeltyp (`4`)
  und FM/NFM (`5`) umschalten; **MENU** setzt die Zähler zurück.
- **Senden kann die App nicht.** Bei einem Signal öffnet der Lautsprecher wie gewohnt, so hört man die Pakete.
- **Firmware:** neue App-Schnittstelle `rf_reg` (Register des Funkchips lesen/schreiben, +44 Byte); Firmware
  61 256 Byte (Grenze 61 440). Der AX.25-Dekoder hat einen PC-Test (`tools/aprs_test`, läuft in der CI), die
  Bildschirmfotos der App kommen aus dem Simulator.

**Wichtig:** Die App-Schnittstelle hat sich geändert – nach dem Update im N8-Flasher **Apps + Startbild
aufspielen**, sonst starten die Apps nicht. Flashen ist endgültig.

## 0.12.1 – 2026-12-06

Besser lesbar, mit klareren Icons – nach Daniels Rückmeldung zu 0.12.0.

- **Statuszeile wie beim N8-GD-88:** Wo dort `DMR` steht, stehen jetzt **Bandbreite** (`FM`/`NFM`/`AM`) und **Leistung**
  (`LOW`/`MID`/`HIGH` oder fest, z. B. `0.5W`) des aktiven Kanals, dazu `DUAL`, `VOX`, `PS` und das Schloss.
- **Lesbarer:** Frequenz in fetter Schrift, links bündig mit `MHz` und Ablage (`-7.6M`, `+600k`); darunter eine
  **Chipzeile** wie beim GD-88 (Ton, Umkehr, Bandbreite, Leistung in Farbe); größere Schrift beim schlanken Kanal.
- **Icons klarer:** Die Kachel-Symbole werden geglättet vergrößert (EPX) statt treppig; **Satellit** und
  **Ton-Suche** (jetzt eine Note) sind neu gezeichnet.
- **System-Details** in *Einstellungen* → *System & Info*: `43 AKKU` (Spannung in Volt), `44 VER` (echte
  Firmware-Version), `45 PLATINE` (Platine und Funkchip), `46 CHIPID`. Die Volt-Anzeige ist dafür aus der
  Statuszeile gewandert. Die Info-Punkte sind reine Anzeige. Nummern jetzt 01–47 (`RESET` 47).
- Absturzprotokoll schlichter gezeichnet (spart Platz). Firmware 61 212 Byte (Grenze 61 440).

**Wichtig:** Nach dem Update im N8-Flasher **Apps + Startbild aufspielen** (die Einstellungs-App ist neu). Flashen
ist endgültig.

## 0.12.0 – 2026-12-06

Bereitschaftsanzeige und Menü wie beim Schwesterprojekt **N8-GD-88**.

### Firmware: Bereitschaft

- **VFO A groß, VFO B schlank:** Die aktive Seite steht groß oben (Kennung, `VFO`/Kanalnummer, Kanalname,
  Frequenz in großer Schrift), die andere schmal darunter mit Name und Frequenz. **A/B** tauscht die Seiten.
- **Bandbreite statt Betriebsart:** Neben der Frequenz steht `FM` (breit) oder `NFM` (schmal), im Flugfunk `AM`;
  darunter die **Leistung des aktiven Kanals** (`LOW`/`MID`/`HIGH` oder fest, z. B. `0.5W`).
- **Ein S-Meter je Kanal** mit Skala `1 3 5 7 9 +20` wie am Original-Meter: S-Stufe `S0` … `S9`, `S9+12` und der
  Pegel in dBm (IARU: S9 = −93 dBm, 6 dB je Stufe). Beim Doppelempfang behält jede Seite ihren letzten Messwert,
  beim Senden zeigt das Meter mit `M` den Mikrofonpegel.
- **Signalzeile** in Klartext: `Empfang auf A -81dBm`, `Zuletzt B -28dBm` (verblasst über 60 s),
  `Senden auf A`, `Noch kein Signal`. **Tastenzeile** `MENU Menue` / `A/B Wechsel`.
- Hinweiskarten auf Deutsch: **SENDEN GESPERRT**, **KEINE KANAELE**.
- **Kein Startbildschirm mehr:** Das Gerät ist nach dem Einschalten sofort bereit (die Startmelodie bleibt).
  Das schafft Platz für die neue Anzeige. `BOOTSCR` und `CHDISP` entfallen, die Einstellungen sind jetzt
  01–45 nummeriert (z. B. `FLOCK` 38, `MICGN` 27).

### Firmware: Menü wie beim N8-GD-88

- **Kacheln mit Nummer, Symbol und Namen** (UKW-Radio, Kanaele, Satellit, Ton-Suche, Suchlauf, Einstellen,
  Spektrum); die gewählte Kachel ist ganz N8-Blau. Fußzeile `1-8 oeffnen  EXIT zurueck`.
- **Ziffer 1–8 öffnet direkt** – im N8-Menü und in den Einstellungsgruppen.

### Stabilität

- Kanalnamen mit Umlauten oder anderen Mehrbyte-Zeichen (z. B. aus dem Kanal-Editor) konnten beim Kürzen
  mitten in einem Zeichen geschnitten werden und das Gerät neu starten lassen. Texte werden jetzt immer an
  Zeichengrenzen gekürzt.
- Firmware 61 072 Byte (Grenze 61 440).

**Wichtig:** Nach dem Update im N8-Flasher **Apps + Startbild aufspielen** – die Einstellungs-App ist neu.
Flashen ist endgültig; YP07 hat keine Werks-Firmware zum Zurückspielen.

## 0.11.0 – 2026-12-06

Design und Stabilität wie beim Schwesterprojekt **N8-GD-88**.

### Firmware: Aussehen wie das N8-GD-88

- **Statuszeile in N8-Blau** mit schwarzer Schrift. Links steht der Zustand als Plakette: `RUHE`, `RX` grün beim
  Empfang, beim Senden die Sendezeit rot. Danach `DWR`, `PS`, `VOX` und das Schloss, rechts Akku.
- **Kopfzeilen mit N8-Marke:** Mondsichel und „N8“ links in jedem Menü und jeder Liste, der Titel mittig
  (das Menü heißt jetzt `MENUE`).
- **Auswahl in N8-Blau mit schwarzer Schrift** – in Listen eine volle Zeile, im Kachelmenü die ganze Kachel mit
  schwarzem Symbol. Bisher war die Auswahl ein Verlauf Blau → Lila mit weißer Schrift.

### Firmware: Absturzprotokoll

- Ein Fehler (HardFault, Panik, Fehler in einer App) startet das Gerät wie bisher sofort neu, hält aber vorher
  Fehlerart und Adresse in einem Speicherbereich fest, den der Neustart nicht löscht. Beim nächsten Start
  erscheint 8 s lang **NEUSTART NACH FEHLER** mit Fehlerart, Adresse, Version und `FEHLER NR. n` (seit dem
  Einschalten). Bisher war ein solcher Neustart nicht von einem normalen zu unterscheiden.
- Beim normalen Einschalten und nach dem Schreiben mit dem Flasher erscheint nichts. Ein beschädigter Eintrag
  (Prüfsumme) wird verworfen, falsche Werte werden nie angezeigt.
- **Symbole zu jedem Release:** `N8-K5Plus-<version>-symbols.zip` enthält die Programme beider Platinen mit
  Symbolen und `crash_decode.py`, das die Adresse Funktion und Quelltextzeile zuordnet.
- Ein Hardware-Watchdog wie beim N8-GD-88 ist bewusst nicht eingebaut: Er liefe nach einem Neustart im
  Bootloader weiter und würde das Flashen abbrechen.

### N8-Flasher: Aufbau wie das N8-GD-88-CPS

- **Kopfleiste** mit N8-Logo, Programmname, Version und dem gewählten Anschluss (USB oder Bluetooth).
- **Navigation links** statt Reitern: *Gerät* (Firmware flashen, Kanal-Editor) und *System* (Protokoll,
  Über & Impressum). Alle Seiten bleiben geladen, ein laufender Vorgang läuft beim Seitenwechsel weiter.
- **Neue Seite „Protokoll“:** zeigt die Protokolldatei im Programm, *Nur Fehler* filtert Fehler mit Aufrufstapel,
  ⧉ kopiert alles für eine Rückmeldung. Der Knopf *Protokoll* unten im Flasher öffnet diese Seite.
- **Neue Seite „Über & Impressum“** mit Version, Links, Sicherheitshinweis, Lizenzen und Impressum.
- **Farben des N8-GD-88:** Nachtblau-Schwarz, N8-Blau `#5AC8FA` als Akzent mit schwarzer Schrift auf Knöpfen
  und Auswahl.
- **Ablauftest der Oberfläche** (wie die Ablauftests beim N8-GD-88): öffnet jede Seite und prüft, dass sie
  ohne Fehler zeichnet. Er fand gleich einen Fehler: Im Kanal-Editor war die Auswahlfarbe der Vorlagenliste
  verdeckt. Behoben.

### Hinweise

- Firmware 61 184 von 61 440 Byte. Wie nach jedem Update die **Apps neu aufspielen** (Flasher: *Apps + Startbild
  aufspielen*). Die Apps zeichnen ihre Listen mit der Firmware und zeigen das neue Aussehen damit gleich mit.
- Am Gerät noch nicht geprüft. Flashen ist endgültig. Senden ab Werk nur mit `FLOCK = CE HAM`.

## 0.10.5 – 2026-12-04

- **N8-Flasher nimmt immer die höchste Version:** Er fragt nicht mehr GitHubs „Latest“ ab (das ist nur das
  zuletzt fertig gewordene Release und war kurz 0.10.3 statt 0.10.4), sondern sucht unter den Releases die
  höchste Versionsnummer, ohne Vorabversionen.
- Enthält alles aus 0.10.3 (Flasher stürzt beim USB-Anschluss nicht mehr ab, Protokolldatei
  `protokoll.log`) und 0.10.4 (Firmware: LAST mit Seite A/B). Firmware unverändert zu 0.10.4.
- Flashen ist endgültig. Senden ab Werk nur mit `FLOCK = CE HAM`.

## 0.10.4 – 2026-12-04

- **Letztes Signal mit Seite:** Die Fußzeile zeigt nach dem Empfang immer die Seite und den Pegel des
  letzten Signals, z. B. `LAST B -28dBm` (bisher stand `A`/`B` nur bei Zweikanal-Überwachung).
- **Markierung verblasst:** Das markierte Segment im Pegelbalken verblasst über 60 Sekunden langsam
  bis zur Farbe der leeren Segmente – man sieht, wie lange das Signal her ist.

## 0.10.3 – 2026-12-04

- **N8-Flasher stürzt nicht mehr ab:** In 0.10.0 schloss sich das Programm bei Abläufen über das USB-Kabel
  (z. B. *Vom Gerät lesen* im Kanal-Editor, Sichern, Zurückspielen), weil beim Schließen des Anschlusses
  ein Speicherbereich doppelt freigegeben wurde. Behoben; außerdem hält der Lese-Ablauf jetzt sicher an,
  bevor der Anschluss geschlossen wird, und mehrfaches Schließen ist harmlos.
- **Fehler beenden das Programm nicht mehr:** Unerwartete Fehler erscheinen als Meldung unten im Fenster,
  der Ablauf bricht ab, das Programm läuft weiter.
- **Protokolldatei:** Jeder Schritt und jeder Fehler (mit Aufrufstapel) steht sofort in
  `~/.n8-k5plus-flasher/protokoll.log` (Windows: `%USERPROFILE%\.n8-k5plus-flasher`). Knopf *Protokoll*
  öffnet den Ordner. Wurde das Programm unerwartet beendet, zeigt es beim nächsten Start die letzten
  Schritte – bitte die Datei bei Rückmeldungen anhängen.
- Geprüft mit der echten Schnittstellen-Bibliothek an nachgebauten Geräten (Öffnen/Schließen, Lesen,
  Schreiben, Flashen, Apps); der Test läuft jetzt bei jedem Build mit.
- Firmware unverändert zu 0.10.2. Flashen ist endgültig. Senden ab Werk nur mit `FLOCK = CE HAM`.

## 0.10.2 – 2026-12-04

- **SPECTRUM butterweich:** Die Kurve läuft jetzt während der Messung mit statt nur einmal je Durchlauf
  zu springen; sie steigt schnell und fällt sanft (geglättet). Gezeichnet werden nur noch die Spalten und
  Bereiche, die sich ändern, und Apps dürfen dreimal so oft zeichnen. Die Messung läuft in kurzen
  Häppchen (12 ms statt 50 ms), damit zwischendurch oft ein neues Bild kommt. Der Wasserfall rückt
  weiter je Durchlauf.
- Die App SPECTRUM bitte neu aufspielen (*Apps + Startbild aufspielen*).

## 0.10.1 – 2026-12-03

- **Kachelmenü repariert (am Gerät):** In den Einstellungen vermischten sich Kacheln und alte Liste, und
  die achte Gruppe (SYSTEM) fehlte. Die Einstellungs-App übergibt jetzt alle acht Gruppen, und beim
  Wechsel zwischen Liste und Kacheln wird der Bildschirm komplett neu gezeichnet.
- **Farben fürs echte Display:** Hintergrund wieder schwarz (sehr dunkles Blau wirkte am Gerät hellblau),
  Kopfzeilen nachtblau, die Auswahl-Pille dunkler, damit sie nicht weiß überstrahlt.
- Die Einstellungs-App bitte neu aufspielen (*Apps + Startbild aufspielen*); die anderen Apps passen weiter.

## 0.10.0 – 2026-12-03

- **N8-Flasher und Kanal-Editor neu in Dart/Flutter:** ein Programm für Windows und Linux mit dem
  N8-Iconset und dem Flasher-Banner, Flasher und Kanal-Editor als zwei Reiter in einem Fenster. Alle
  Abläufe und Prüfungen sind übernommen: Platinenkennung, SHA-256 der Werks-Dateien, Wiederholungen,
  verlorene Bestätigungen, drei Übertragungsanläufe, Bluetooth-Flashtest vor dem Flashen per TD-BL-1.
- **Schneller flashen:** Die feste Pause nach jedem Paket entfällt; erst wenn das Gerät ein Paket
  wiederholen lässt, schaltet der Flasher auf die sichere Pause um. Antworten werden sofort gelesen statt
  in 30-ms-Schritten. Über USB dauern 58 KB im Modell 5,7 s statt 6,9 s.
- **Schneller über Bluetooth:** Die Verbindung bleibt zwischen zwei Abläufen offen (Flashtest → Flashen,
  Lesen → Schreiben). Der Flasher probiert größere BLE-Pakete (bis 240 Byte statt 20) und merkt sich je
  Adapter, was geht; alle Teile eines Rahmens gehen in einem Zug hinaus.
- **Kanalliste schneller lesen:** Bei N8-K5Plus fragt der Flasher mehrere Blöcke gleichzeitig ab (USB 4,
  Bluetooth 2) und schreibt beim Zurückspielen nur geänderte Blöcke – Schreiben bleibt streng der Reihe nach.
- **Kanal-Editor:** gleiche Funktionen wie bisher (Frequenz- und Bandlisten, Raster, analoge Relais aus
  OpenStreetMap, repeatermap.de und CSV, Prüfen, Mehrfach-Bearbeitung, Rückgängig); Dateien bleiben
  CHIRP-kompatibel und Byte für Byte gleich.
- Downloads jetzt `N8-K5Plus-Flasher-<version>-Windows.zip` (auspacken, `N8-Flasher.exe`) und
  `…-Linux.tar.gz` (`N8-Flasher/n8-flasher`). Die Python-Fenster sind entfallen; die Werkzeuge für die
  Kommandozeile (`tools/flash.py`, `tools/n8_cps.py` …) bleiben.
- Flashen ist endgültig. Senden ab Werk nur mit `FLOCK = CE HAM`. Firmware unverändert zu 0.9.5.

## 0.9.5 – 2026-12-03

- **Kachelmenü im N8-Design:** Das N8-Menü und die Gruppen der Einstellungen erscheinen als 4×2-Raster
  großer Kacheln mit dem N8-Iconset (doppelte Größe), darunter groß der Name; die Auswahl leuchtet im
  CI-Verlauf Blau → Lila. Die Einstellungen innerhalb einer Gruppe bleiben eine Liste.
- Apps aus 0.9.3/0.9.4 passen weiter.

## 0.9.4 – 2026-12-03

- **N8schicht-CI durchgehend:** Nachthimmel als Hintergrund, nachtblaue Kopf- und Fußzeilen, Auswahl,
  Rahmen und Trennlinien im Verlauf der N8-Pille (Blau → Lila), Wortmarke „N8“ mit gelbem „8“ auf dem
  Startbildschirm. Die Apps erscheinen ebenfalls im CI (Schwarz wird Nachthimmel, Grau CI-Nebentext).
- **Stabiler:** Bei einem Programmfehler startet das Gerät sofort neu, statt stehen zu bleiben – vorher
  konnte ein Hänger im Sendebetrieb den Sender eingeschaltet lassen.
- Aufgeräumt: ungenutzter Code entfernt. Die Apps aus 0.9.3 passen weiter, kein Neuaufspielen nötig.

## 0.9.3 – 2026-12-03

- **Neues Aussehen:** Listen (Menü, Einstellungen) mit abgerundetem Auswahlbalken, feinen Trennlinien,
  himmelblauen Werten und Rollbalken; Bereitschaftsanzeige mit farbigen Chips (Leistung grün/gelb/rot,
  feste Leistung blau); *TX PROHIBITED* als rote Karte.
- **Mikrofonverstärkung** `MICGN` (Einstellung 28 in AUDIO): `WERK` oder −7 … +7. Die Nummern danach
  rücken um eins weiter (`FLOCK` ist jetzt 39).
- **HELLO-App entfernt.** Der Flasher spielt sieben Apps auf und löscht freie Plätze; nach dem Update die
  Apps im Flasher neu aufspielen (*Apps + Startbild aufspielen*).
- Firmware ohne `core::fmt`: rund 3 KB kleiner, Platz für weitere Funktionen.

## 0.9.2 – 2026-12-03

- **RDS im FM-Radio:** Der verbaute UKW-Chip ist ein RDA5807M (laut Platinenfoto „5807M“) und kann RDS. Die FM-App
  zeigt den **Sendernamen** groß in Blau und den **Radiotext** als Laufschrift; `RDS` unten rechts, sobald der
  Empfänger synchron ist. Jedes Stück muss zweimal gleich ankommen, bevor es erscheint (der Chip meldet für die
  Blöcke C/D keine Fehlerstufe). Umlaute werden als a/o/u angezeigt.
- **Senden auf PMR446 und Freenet** mit neuem `FLOCK = CE+PMR/FN` (ab Werk bleibt `CE HAM`): nur genau auf den
  Kanalfrequenzen und simplex, automatisch schmal, höchstens 0,5 W (aus der Kalibrierung geschätzt) und höchstens
  180 s am Stück. Die Allgemeinzuteilungen verlangen eine fest angebrachte Antenne – das K5Plus ist dafür nicht
  zugelassen, Nutzung auf eigene Verantwortung.
- **Kanal-Editor: PMR446 und Freenet als Simplex-Kanäle** (schmal, Leistung *Niedrig*) statt *Nur Empfang* –
  passend zum neuen `FLOCK = CE+PMR/FN`. *Prüfen* meldet, wenn Senden dort diese Einstellung braucht, und warnt bei
  Sendefrequenzen neben dem Kanalraster oder mit Ablage (auch mit `CE+PMR/FN` gesperrt). Die Allgemeinzuteilung
  verlangt eine fest angebrachte Antenne.
- **APRS-Empfang noch nicht:** Soweit bekannt (Firmware nutzt nur Mikrofon und Akku am ADC) führt das Empfangs-Audio
  nicht zu einem Analogeingang des
  Prozessors, eine Software-Dekodierung von AFSK 1200 ist so nicht möglich. Der FD6818 hat zwar ein eigenes
  1200-Baud-FSK-Modem, das ist aber auf feste Rahmen mit Sync-Wort ausgelegt, nicht auf AX.25; und im Firmware-
  Speicher sind nur noch ~0,2 KB frei. Bleibt als Forschungspunkt im Plan.
- Neue App-Schnittstelle (RDS): **Apps aus diesem Release aufspielen** – ältere Apps zeigen sonst `EMPTY`.
  Der Flasher bietet das nach dem Flashen an.
- Firmware 61 204 Byte (YP07) bzw. 61 084 Byte (NRF), Grenze 61 440. Flashen ist endgültig.

## 0.9.1 – 2026-12-03

Rückmeldung vom Gerät: **Empfang sehr gut**, aber Menü leer, Kurztasten ohne Funktion, S-Meter mit Resten.

- **Menü zeigt nur `EMPTY`:** Es waren nach dem Flashen noch keine Apps aufgespielt. Das Menü sagt das jetzt unten
  (*Apps im Flasher aufspielen*), und der N8-Flasher fragt **direkt nach dem Flashen**, ob er die Apps und das
  Startbild gleich aufspielen soll.
- **Kurztasten:** Seitentaste 1 (ab Werk `FM RADIO`) tat nichts – FM-Radio und SEARCH sind Apps, die Tastenfunktion
  fehlte. Jetzt starten `FM RADIO` und `SEARCH` die jeweilige App; fehlt sie, öffnet sich das Menü mit Hinweis.
  Beide sind auch unter *TASTEN* wählbar.
- **S-Meter ruhiger:** steigt sofort, fällt sanft ab; nach einem DW-Seitenwechsel startet es neu statt zu mitteln.
- **S-Meter ohne Reste:** wird regelmäßig ganz neu gezeichnet (ohne Flackern), auch die Lücken zwischen den Balken.
- Enthält den Kanal-Editor aus 0.9.0. Firmware 60 752 Byte (YP07) bzw. 60 632 Byte (NRF), Grenze 61 440.
  Flashen ist endgültig.

## 0.9.0 – 2026-12-03

Neu: **Kanal-Editor (N8-CPS)** im N8-Flasher – Kanalliste bearbeiten wie mit einer Programmiersoftware, mit
Frequenzlisten, Bandlisten und analogen Relaislisten.

- **Kanaltabelle** mit allen 1000 Plätzen: Name, RX/TX, Ablage (Simplex, ±, getrennt, *Nur Empfang*), Subton
  senden/empfangen (50 CTCSS, 105 DCS normal und invertiert), Leistung, Breite, Suchlauf, Sperre bei belegt,
  PTT-ID, Verschlüsselung (Werk) und ein Kommentar in der Datei. Suchen, Verschieben, Kopieren/Einfügen,
  Sortieren, Lücken schließen, Doppelte finden, **mehrere Kanäle auf einmal ändern**, Rückgängig/Wieder.
- **Frequenzlisten:** Anruf & Satelliten, 2 m Simplex V16–V46, 70 cm Simplex U272–U288, 2 m Relaisraster
  RV48–RV63, 70 cm Relaisraster RU692–RU754 (−7,6 MHz), PMR446, Freenet, LPD 433, Seefunk, Flugfunk
  (alles außerhalb des Amateurfunks als *Nur Empfang*).
- **Bandlisten:** Bänder mit Sendefreigabe, Bandplan 2 m/70 cm (IARU Region 1, vereinfacht) und
  **Raster-Erzeuger** (von/bis, Schritt 2,5–100 kHz und 8,33 kHz, Ablage, Nur Empfang, Schmal).
- **Relais (analog FM):** Suche rund um den eigenen QTH-Locator oder Breite/Länge im Umkreis, sortiert nach
  Entfernung – aus **OpenStreetMap** (frei), **repeatermap.de** (mit Zugangsschlüssel) oder einer
  **CSV-Tabelle**. Digitale Relais werden ausgelassen; Name als Rufzeichen, Rufzeichen + Ort oder Ort.
- **Prüfen:** Frequenzen außerhalb des Geräts, Senden außerhalb von `FLOCK = CE HAM`, ungewöhnliches Raster,
  doppelte Kanäle.
- **Vom Gerät lesen / Aufs Gerät schreiben** direkt im Editor (Kabel oder TD-BL-1), Werks-Firmware und N8.
- **Leistung Werk ↔ N8 umgerechnet:** Die Werks-Firmware kodiert 1 = Niedrig, 2 = Mittel, N8 umgekehrt. Der
  Editor rechnet beim Wechsel der Firmware um, und *Zurückspielen* (4 · Kanalliste) tut das jetzt auch –
  bisher wurden dabei Niedrig und Mittel vertauscht.
- Ohne Fenster: `tools/n8_cps.py` (Vorlagen, Relais, Prüfen, CSV-Import/-Export).
- Firmware unverändert gegenüber 0.8.1. Flashen ist endgültig.

## 0.8.1 – 2026-12-03

**Flashen per Bluetooth stabiler.** Der Flashtest war am TD-BL-1 erfolgreich; jetzt fängt der Flasher auch Störungen
mitten im Schreiben ab.

- **Verlorene Bestätigung erkannt:** Der KDH-Bootloader zählt die Schreibadresse nur nach erfolgreichem Schreiben um
  1 KB weiter und antwortet bei falscher Paketnummer `0xE2`. Bisher brach der Flasher ab, wenn nach einer verlorenen
  Antwort dasselbe Paket noch einmal mit `0xE2` abgelehnt wurde – jetzt weiß er: schon geschrieben, weiter.
- **Zerschnittene Pakete:** per Bluetooth bis zu 10 Versuche je Paket, vor jedem Versuch 0,3 s warten und Antworten
  auf Bruchstücke verwerfen.
- **Neustart statt Abbruch:** Geht ein Paket gar nicht durch, meldet sich der Flasher neu am Bootloader an und
  schreibt die Firmware noch einmal ab Paket 0 (bis zu 3 Durchgänge). Klappt auch das nicht, sagt er klar, dass der
  Bootloader unverändert ist und das Kabel hilft.
- Flashtest: 7 von 8 heilen Testpaketen reichen (ein Ausreißer wird beim Schreiben durch Wiederholen abgefangen).
- Statistik im Protokoll: Wiederholungen, verlorene Bestätigungen, Neustarts.
- Tests: Bootloader-Nachbau zählt jetzt die Schreibadresse wie das Original, mit verlorenen Bestätigungen und
  hängender Verbindung.
- Firmware unverändert gegenüber 0.8.0. Flashen ist endgültig – USB-Kabel als Rückweg bereithalten.

## 0.8.0 – 2026-12-03

Firmware fertiggestellt: **echter Doppelempfang**, **neues Einstellungsmenü** und **Sendeleistung in 13 Stufen**.

- **Doppelempfang (DW):** ohne Signal Wechsel zwischen A und B alle 0,2 s; bei Signal bleibt das Gerät auf der
  Seite und hält noch 3 s nach dem Ende (auch nach eigenem Senden), beim Bedienen 0,5 s.
  Neu `TDR-AB`: Senden auf der **aktiven Seite** (Standard), immer **A** oder immer **B**.
- **Sendeleistung `PWR-W`:** feste Leistung in 13 Stufen von 0,25 W bis 8 W oder wie bisher je Kanal (L/M/H).
  **Ab Werk 0,5 W.** Die Watt-Werte sind aus der Kalibrierung dieses Geräts geschätzt (Low = 2 W, Mid = 5 W,
  High = 8 W, dazwischen gerechnet) – nicht gemessen. Die Anzeige zeigt die feste Leistung, z. B. `0.5W`.
- **Einstellungsmenü in Gruppen** mit N8-Symbolen: FUNK, TON & SUCHLAUF, DOPPELEMPFANG, AUDIO, ANZEIGE, TASTEN,
  KENNUNG (ANI), SYSTEM. Jede Einstellung hat eine feste Nummer (01–46), unten erklärt eine **deutsche
  Hilfezeile**, was sie tut.
- Die Einstellungen-App hat jetzt 4 Teile (neu: `tone`), jeder bleibt unter 8 KB Arbeitsspeicher.
- Flashen ist endgültig. Erste Sendeversuche bitte mit 0,5 W in eine Dummy-Last.

## 0.7.0 – 2026-12-03

Neu: **Bluetooth-Flashtest** – prüft gefahrlos, ob Flashen über den TD-BL-1 gehen kann, und gibt es nur dann frei.

- **Warum ein Test:** Der KDH-Bootloader beendet ein Datenpaket, sobald etwa 10 ms kein Byte ankommt (siehe 0.6.6).
  Ob eine Bluetooth-Verbindung die 1032 Byte ohne solche Pause durchbringt, hängt von PC, Bluetooth-Chip und
  Verbindungsintervall ab.
- **Knopf „Flashtest“** (bei Bluetooth-Anschluss, Gerät im Flash-Modus): meldet sich am Bootloader an und schickt
  8 Pakete in voller Größe mit einem Befehl, den der Bootloader nicht kennt. Heil angekommen → Antwort `0xE5`,
  zerschnitten → `0xE1`. **Geschrieben wird dabei nie etwas.**
- Erst wenn alle 8 Testpakete heil ankommen, gibt der Flasher *Flashen* per Bluetooth frei. `flash.py` macht
  denselben Test vor dem ersten Schreiben selbst und bricht sonst ab – das Gerät bleibt unverändert.
- **Schneller schreiben:** beim Flashen per Bluetooth ohne Bestätigung und alle Stücke eines Pakets in einem Zug –
  mehrere 20-Byte-Pakete je Verbindungsintervall, kürzere Pausen.
- Linux-Tipp im Handbuch: kürzeres Bluetooth-Verbindungsintervall in `/etc/bluetooth/main.conf`.
- Trotzdem experimentell: **USB-Kabel als Rückweg bereithalten.** Flashen ist endgültig.

## 0.6.6 – 2026-12-03

**Flashen per Bluetooth: Ursache geklärt – es geht grundsätzlich nicht, nur per Kabel.**

- Am Gerät (TD-BL-1, 0.6.5) lehnt der Bootloader das erste Datenpaket mit `0x03/0xE1` ab. Der zerlegte
  KDH-Bootloader zeigt warum: Er beendet einen Rahmen, sobald **etwa 10 ms kein Byte** ankommt. Ein Datenrahmen ist
  1032 Byte lang; über Bluetooth kommt er in 20-Byte-Stücken mit 15–50 ms Funkpausen an, wird zerschnitten, die
  Prüfsumme stimmt nicht → `0xE1`. Anmeldung und Paketzahl passen in ein Stück und gehen deshalb durch.
- Das Gerät bleibt dabei unverändert (nichts geschrieben, Bootloader nie angefasst).
- Flasher und `flash.py` erklären das jetzt in der Meldung. **Flashen nur mit USB-Kabel**; Kanalliste, Apps und
  *Verbindung prüfen* gehen weiter per Bluetooth. Flashen ist endgültig.

## 0.6.5 – 2026-12-03

Flashen: **Ablehnungen des Bootloaders richtig auswerten und wiederholen.**

- **Korrektur zu 0.6.4:** Dieselbe Ablehnung des ersten Datenpakets (`denied: cmd=0x03`) kam auch **mit Kabel** –
  Bluetooth war also nicht die Ursache. Das Gerät blieb jedes Mal unverändert und startete normal.
- **Ursache in `flash.py`:** Der KDH-Bootloader meldet Fehler je nach Gerät im Befehls- *oder* im Argument-Feld der
  Antwort (z. B. `0x03/0xE2` = Paket nicht angenommen, bitte wiederholen). `flash.py` las nur das Befehlsfeld und
  brach beim ersten Datenpaket sofort ab, statt es wie vorgesehen erneut zu senden.
- Jetzt wie bei bewährten KDH-Flashern: Fehlercode aus beiden Feldern, **bis zu fünf Wiederholungen** mit kurzer
  Pause bei `0xE1`/`0xE2`/`0xE5` und unerwarteten Antworten, sofortiger Abbruch nur bei `0xE3` (Adresse) und `0xE4`
  (Schreibfehler), 20 ms Pause nach jedem Paket. Die Meldung nennt die vollständige Antwort und den Versuch.
- Flashen per Bluetooth bleibt gesperrt, bis es mit Kabel bestätigt ist. Flashen ist endgültig.

## 0.6.4 – 2026-12-03

Sicherheit: **Flashen per Bluetooth gesperrt** – zum Flashen nur noch das USB-Kabel.

- **Befund am Gerät (TD-BL-1, 0.6.3):** Kanalliste sichern per Bluetooth klappt (95 Kanäle). Beim Flashen gehen
  Anmeldung und Paketzahl durch, das **erste 1-KB-Datenpaket lehnt der Bootloader aber ab** (Antwort `0x03`). Über
  Bluetooth kommt es in 52 Stücken zu 20 Byte mit Pausen an – zu langsam für den Bootloader. Geschrieben wurde
  nichts; das Gerät startete danach normal mit der bisherigen Firmware. Der Bootloader wird nie angefasst.
- Der N8-Flasher lässt *Flashen* bei einem Bluetooth-Anschluss jetzt gar nicht erst zu und sagt warum; `flash.py`
  verweigert es ebenso. Kanalliste, Apps und *Verbindung prüfen* gehen weiter per Bluetooth.
- Fehlermeldungen des Bootloaders zeigen jetzt die vollständige Antwort (z. B. `0x03/0xE1`).
- Für spätere Versuche (nur mit Kabel als Rückweg): `N8_BLE_FLASH=1` hebt die Sperre auf, `N8_BLE_NORESP=1`
  schreibt ohne Bestätigung (schneller).

## 0.6.3 – 2026-12-03

Bluetooth (TIDRADIO TD-BL-1): **Ursache gefunden und behoben** – Sichern, Zurückspielen und Apps gehen jetzt
auch kabellos.

- **Befund am Gerät:** Der TD-BL-1 stand auf **9600 Baud**, das Funkgerät spricht 115200. Darum kam auf jedes
  Paket nur `E8` zurück. `FF02/FF01` ist doch der **Datenkanal**; `FF22/FF21` ist der **Befehlskanal** des
  Adapters (AT-Befehle). Odmaster stellt die Baudrate mit `AT+BAUD=7` und `AT+RST` ein.
- **Der Flasher prüft und stellt die Baudrate jetzt selbst:** Vor jeder Bluetooth-Sitzung fragt er `AT+BAUD?`
  und stellt bei Bedarf auf 115200 um (Adapter-Neustart, neu verbinden, nachprüfen). Das ändert nur den
  Adapter, nicht das Funkgerät.
- **Doppelte Bluetooth-Meldungen** (Linux/BlueZ) werden erkannt und herausgefiltert.
- *Verbindung prüfen* zeigt Adapter-Name und Baudrate im Protokoll; kein Durchprobieren der Kanäle mehr nötig.
- Neu für die Kommandozeile: `python tools/n8_ble.py at <Adresse> AT+BAUD?`.
- Hinweis: **Odmaster vorher trennen**, sonst ist der Adapter unsichtbar. Flashen per Bluetooth ist weiter
  unbestätigt – zum Flashen bleibt das **Kabel** die sichere Wahl. Flashen ist endgültig.

## 0.6.2 – 2026-12-03

Bluetooth (TIDRADIO TD-BL-1): richtigen Datenkanal finden.

- **Befund aus dem ersten Test am Gerät:** Der TD-BL-1 hat im Dienst `FF00` zwei Merkmal-Paare. Über das bisher
  gewählte Paar `FF02/FF01` kam auf jedes gesendete Paket nur ein Byte `E8` zurück – egal ob Werks-Firmware,
  N8-Anmeldung oder Bootloader. Das sieht nach dem Befehlskanal des Adapters aus, nicht nach den Funkgerät-Daten.
  Geschrieben wurde dabei nichts; das Gerät blieb unverändert.
- **„Verbindung prüfen“ probiert jetzt jeden möglichen Datenkanal** (zuerst `FF02/FF01`, dann `FF22/FF21` und die
  übrigen Paare) und **merkt sich** den, über den das Funkgerät antwortet. Kanalliste, Apps und Flashen nutzen ihn
  danach automatisch.
- Verbindungsaufbau wiederholt sich, wenn BlueZ kurz nach einer Trennung „In Progress“ meldet.
- Klarere Meldung beim Flashen per Bluetooth: erst *Verbindung prüfen*, zum Flashen bleibt das **Kabel** die sichere
  Wahl.

## 0.6.1 – 2026-12-03

Bluetooth (TIDRADIO TD-BL-1) im **N8-Flasher** robuster und besser zu prüfen.

- **Pakete zu 20 Byte:** Viele BLE-UART-Bausteine nehmen nur 20 Byte je Schreibvorgang an, auch wenn die
  MTU größer ist. Der Flasher schreibt jetzt immer in 20-Byte-Paketen (änderbar mit `N8_BLE_CHUNK`).
- **Neuer Knopf „Verbindung prüfen“** (ersetzt *Bluetooth testen*, geht auch mit Kabel): zeigt Dienste und
  Datenkanal des Adapters und meldet sich im Normalbetrieb einmal wie CHIRP (Werks-Firmware) und einmal wie
  N8-K5Plus an – ohne etwas zu lesen oder zu schreiben. So zeigt sich, ob der Adapter mit 115200 Baud
  durchreicht; die erkannte Firmware wird bei *4 · Kanalliste* gleich gewählt.
- **Klare Meldung beim Flashen per Bluetooth:** Antwortet der Bootloader nicht, steht im Protokoll, dass nichts
  geschrieben wurde, ob gar nichts oder nur unlesbare Bytes zurückkamen (Hinweis auf falsche Baudrate) und
  welcher Datenkanal benutzt wurde.
- Zum Flashen bleibt das **Kabel** die sichere Wahl.

## 0.6.0 – 2026-12-03

Neu im **N8-Flasher:** **Kanalliste sichern und zurückspielen** – mit Werks-Firmware und mit N8-K5Plus.

- **Karte „4 · Kanalliste“:** wählen, was auf dem Gerät läuft, dann **Sichern**, **Zurückspielen** oder
  **Tabelle (CSV)**. Gesichert wird eine **CHIRP-Datei** (`.img`, Modell *Baofeng K5-Plus*), daneben eine Tabelle
  im CSV-Format von CHIRP. Mit CHIRP gespeicherte K5-Plus-Dateien lassen sich ebenso zurückspielen.
- **Eine Sicherung für beide Firmwares:** Ein Kanal ist in Werks-Firmware und N8-K5Plus gleich aufgebaut. Vor dem
  Flashen mit der Werks-Firmware sichern, danach auf N8-K5Plus zurückspielen – auf dem Rückweg umgekehrt.
- **Nur die Kanäle werden ersetzt:** Bei der Werks-Firmware liest der Flasher erst die Einstellungen und schreibt
  sie unverändert mit (wie CHIRP); bei N8 schreibt er nur Speicherplätze, die sich unterscheiden.
- **`tools/n8_kanaele.py`:** dasselbe auf der Kommandozeile (`sichern`, `zurueck`, `csv`).
- **Test ohne Gerät:** nachgebaute Werks-Firmware (Klon-Protokoll mit Verschleierung) und nachgebaute
  N8-Schnittstelle; Sichern, Zurückspielen und der Weg Werk → N8 werden Byte für Byte verglichen.
- Neue Icons *Kanalliste*, *Sichern*, *Zurückspielen*, *Tabelle*; Banner passt sich der Bildschirmhöhe an.
- **Noch nicht an einem echten K5Plus geprüft** – vor dem ersten Zurückspielen zusätzlich mit CHIRP sichern.

## 0.5.1 – 2026-12-03

Fehlerbehebung im **N8-Flasher**.

- **„Release nicht geladen: CERTIFICATE_VERIFY_FAILED“ unter Linux behoben:** Das gepackte Programm suchte die
  Zertifikate nur unter dem Pfad des Build-Rechners. Jetzt liefert es eigene Stammzertifikate (`certifi`) mit und
  nutzt zusätzlich die üblichen Zertifikatsordner der Linux-Verteilungen (Debian/Ubuntu, Fedora, openSUSE, Arch,
  Alpine). Die Prüfung der Zertifikate bleibt immer an.
- **Neu: Knopf „Erneut prüfen“** neben der Release-Anzeige fragt GitHub noch einmal nach dem neuesten Release –
  z. B. wenn beim Start noch kein Netz da war. Fehler stehen jetzt auch im Protokoll.

## 0.5.0 – 2026-12-03

Neu: **TIDRADIO TD-BL-1** – programmieren ohne Kabel per Bluetooth LE (experimentell).

- **N8-Flasher:** Bluetooth-Symbol sucht Adapter in der Nähe; TIDRADIO-Adapter werden als Anschluss `ble:<Adresse>`
  angeboten und gleich ausgewählt. **Bluetooth testen** verbindet sich, zeigt Dienste und Datenkanal und sendet nichts.
  Flashen und *Apps + Startbild* laufen dann über den Adapter; vor dem Flashen per Bluetooth gibt es einen
  zusätzlichen Hinweis.
- **`tools/n8_ble.py`:** BLE-Adapter als serielle Schnittstelle (wie pyserial) für `flash.py` und `cps_proto.py`;
  bekannte Belegungen (HM-10 `FFE0/FFE1`, Nordic UART u. a.) oder automatische Wahl; Pakete passend zur MTU.
  Auch auf der Kommandozeile: `n8_ble.py scan|info`, `flash.py Datei.BF ble:<Adresse>`.
- **Test ohne Gerät:** Die CI flasht jetzt zusätzlich über einen nachgebauten BLE-Adapter (20-Byte-Pakete) und
  vergleicht jedes Byte.
- **Ungeprüft an echter Hardware:** UUIDs und Baudrate des TD-BL-1 sind nicht veröffentlicht. Ob der Adapter die
  115200 Baud des Bootloaders überträgt, ist offen – zum Flashen bleibt das Kabel die sichere Wahl.
- Neues Icon *Bluetooth* im Flasher-Iconset.

## 0.4.0 – 2026-12-03

- **Einschaltbildschirm im Stil des N8-Funkdisplays:** Kopfzeile mit *N8*, eigenem Text und grüner Bereit-Lampe;
  darunter ein Display mit den Feldern **MODELL** (`K5PLUS`), **AKKU** (Spannung in Volt mit Akku-Symbol, Farbe
  nach Ladung) und **VERSION** (Firmware-Version); unten der zweite eigene Text sowie Platine und Funkchip.
- Bildschirmfotos, Handbuch und Anleitung aktualisiert.

## 0.3.0 – 2026-12-03

Neu: der **N8-Flasher** – Firmware aufspielen ohne Kommandozeile, im N8-Design.

- **Immer die neueste Firmware:** Der Flasher fragt GitHub nach dem neuesten Release und nimmt die Datei passend
  zur gewählten Platine (YP07 oder NRF). Danach spielt er Apps und N8-Startbild aus demselben Release auf.
- **Rückweg zur Werks-Firmware** für NRF-Platinen: V0.14 oder V0.13 aus der Sammlung von Amo Xu BD4VOW, geladen bei
  Bedarf und per SHA-256 geprüft; der Systembereich wird dabei wie beim Original-Update mitgeschrieben.
- **Schutz:** drei Bestätigungen, Rückfrage mit Zusammenfassung, Anleitung zum Flash-Modus; jede Datei wird vorher
  geprüft (Format, Größe, Startadresse, Platinenkennung). Passt etwas nicht, wird nichts geschrieben.
- **Platinenkennung in der Firmware:** Die Abbilder tragen jetzt `N8VARIANT:YP07` bzw. `N8VARIANT:NRF`; der Flasher
  lehnt eine N8-Datei für die falsche Platine ab.
- **N8-Design:** eigenes Banner und App-Icon (`assets/brand/flasher-logo.svg`, `flasher.svg`) und ein Iconset mit
  11 Symbolen (`tools/flasher/icons`), erzeugt mit `tools/flasher/make_art.py`.
- **Programme im Release:** `N8-K5Plus-Flasher-<version>-Windows.exe` und `…-Linux` (PyInstaller); der Quelltext liegt
  im Zip unter `tools/flasher/`.
- **Test ohne Gerät:** `tools/flasher/test_flasher.py` schickt die Abbilder an einen nachgebauten Bootloader und
  vergleicht jedes Byte; läuft in der CI bei jedem Build.
- `tools/flash.py` gibt Meldungen und Fortschritt an den Flasher weiter; die Sicherheitsfrage nennt beide Platinen.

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
