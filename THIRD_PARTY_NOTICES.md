# Fremde Bestandteile und Lizenzen

N8-K5Plus steht unter der GNU GPL v3 (siehe `LICENSE`). Es enthält bzw. nutzt:

| Bestandteil | Verwendung | Lizenz |
|---|---|---|
| [bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open) von sophiel-meow, Stand `e52b2360` | Grundlage der Firmware, Apps, `abi/`, `at32f421-pac/`, `sgp4mini/`, Werkzeuge in `tools/` | GPL v3 |
| [Baofeng-UV-5RM-5RH-RE](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE) von Amo Xu BD4VOW | Beschreibung des `.BF`-Formats, nachgebaut in `tools/n8_wrap.py`; Hardware-Daten im Handbuch | BSD-3-Clause |
| [embedded-graphics](https://github.com/embedded-graphics/embedded-graphics) | Grafik und Schriften (wird beim Bauen geladen) | MIT / Apache-2.0 |
| [cortex-m, cortex-m-rt, panic-halt](https://github.com/rust-embedded) | Laufzeit für Cortex-M (wird beim Bauen geladen) | MIT / Apache-2.0 |
| [png](https://github.com/image-rs/image-png) | PNG-Ausgabe des Simulators (wird beim Bauen geladen) | MIT / Apache-2.0 |
| [pyserial](https://github.com/pyserial/pyserial) | Schnittstelle in `tools/` und im N8-Flasher (im Flasher-Programm enthalten) | BSD-3-Clause |
| [bleak](https://github.com/hbldh/bleak) | Bluetooth LE für den TD-BL-1 (`tools/n8_ble.py`, im Flasher-Programm enthalten) | MIT |
| [certifi](https://github.com/certifi/python-certifi) | Stammzertifikate (Mozilla) für die GitHub-Abfrage, im Flasher-Programm enthalten | MPL-2.0 |
| [CHIRP](https://chirpmyradio.com) | Ablauf und Tabellen des Klon-Protokolls der Werks-Firmware (Treiber `baofeng_uv17Pro.py`) in `tools/n8_kanaele.py` nachgebildet; CHIRP-Dateiformat | GPL-2.0-or-later |
| [Pillow](https://python-pillow.org) | Logos und Flasher-Bilder erzeugen (`tools/make_logos.py`, `tools/flasher/make_art.py`) | MIT-CMU (HPND) |
| [Python](https://www.python.org) mit Tcl/Tk | Laufzeit des Flasher-Programms | PSF-Lizenz, Tcl/Tk: BSD-artig |
| [PyInstaller](https://pyinstaller.org) | packt den Flasher zu einem Programm | GPL v2 mit Ausnahme für gepackte Programme |
| Werks-Firmware NRF V0.13/V0.14 | **nicht enthalten** – der Flasher lädt sie bei Bedarf aus [Baofeng-UV-5RM-5RH-RE](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE) | Baofeng |
| N8-Logosatz, N8-Iconset, Farben | aus den N8schicht-Systemen (N8-Client, N8-Portal) | GPL v3 |
