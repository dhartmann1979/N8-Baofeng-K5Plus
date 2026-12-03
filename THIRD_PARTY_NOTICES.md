# Fremde Bestandteile und Lizenzen

N8-K5Plus steht unter der GNU GPL v3 (siehe `LICENSE`). Es enthält bzw. nutzt:

| Bestandteil | Verwendung | Lizenz |
|---|---|---|
| [bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open) von sophiel-meow, Stand `e52b2360` | Grundlage der Firmware, Apps, `abi/`, `at32f421-pac/`, `sgp4mini/`, Werkzeuge in `tools/` | GPL v3 |
| [Baofeng-UV-5RM-5RH-RE](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE) von Amo Xu BD4VOW | Beschreibung des `.BF`-Formats, nachgebaut in `tools/n8_wrap.py`; Hardware-Daten im Handbuch | BSD-3-Clause |
| [embedded-graphics](https://github.com/embedded-graphics/embedded-graphics) | Grafik und Schriften (wird beim Bauen geladen) | MIT / Apache-2.0 |
| [cortex-m, cortex-m-rt, panic-halt](https://github.com/rust-embedded) | Laufzeit für Cortex-M (wird beim Bauen geladen) | MIT / Apache-2.0 |
| [png](https://github.com/image-rs/image-png) | PNG-Ausgabe des Simulators (wird beim Bauen geladen) | MIT / Apache-2.0 |
| N8-Logosatz, N8-Iconset, Farben | aus den N8schicht-Systemen (N8-Client, N8-Portal) | GPL v3 |
