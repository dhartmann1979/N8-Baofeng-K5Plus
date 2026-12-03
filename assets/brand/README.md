# N8-K5Plus – Logosatz und Startbild

Im Stil des N8schicht-Logosatzes (Nachthimmel, Mond, „N8“, Funkwellen, Pille). Erzeugt mit
`python3 tools/make_logos.py` und `python3 tools/make_bootlogo.py`.

| Datei | Größe | Verwendung |
|---|---|---|
| `k5plus-logo.svg`, `n8-k5plus-banner.png` | 1200×360 | Banner: README, Releases, Portal |
| `k5plus.svg`, `n8-k5plus-512.png`, `n8-k5plus-256.png` | 512 / 256 | App-Icon |
| `k5plus-mini.svg`, `n8-k5plus-128.png` | 128 | Mini-Abzeichen, Favicon |
| `k5plus-symbol.svg` | – | nur das Gerät |
| `n8-bootlogo.png` | 160×128 | Startbild fürs Display (`install_all.py --logo`) |
| `flasher-logo.svg`, `n8-flasher-banner.png` | 1200×360 | Banner des N8-Flashers |
| `flasher.svg`, `n8-flasher-512.png` | 512 | App-Icon des N8-Flashers (auch `tools/n8_flasher_app/windows/runner/resources/app_icon.ico`) |

Das **Iconset des N8-Flashers** (48×48) liegt als SVG in `tools/flasher/icons`, als PNG (96 Pixel) in `tools/n8_flasher_app/assets/icons`,
erzeugt mit `python3 tools/flasher/make_art.py`.

Eintrag für `set.json` des N8schicht-Logosatzes:

```json
{ "id": "k5plus", "title": "N8 K5Plus", "tagline": "Firmware fürs Baofeng K5Plus", "pill": "K5PLUS" }
```

Farben: Blau `#0A84FF`, Himmelblau `#5AC8FA`, Lila `#BF5AF2`, Gelb `#FFD60A`, Orange `#FF9F0A`, Grün `#30D158`,
Nachtblau `#14204A` → `#251055`.

Das **Iconset der Firmware** (12×12 Pixel fürs Display) steht in `src/ui/n8icons.rs`.
