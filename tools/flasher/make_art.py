#!/usr/bin/env python3
"""Bilder für den N8-Flasher im N8-Design erzeugen.

  python3 tools/flasher/make_art.py      (braucht cairosvg und Pillow)

Schreibt:
  assets/brand/flasher-logo.svg, assets/brand/flasher.svg       Banner 1200×360 und App-Icon 512×512
  assets/brand/n8-flasher-banner.png, assets/brand/n8-flasher-512.png
  tools/flasher/icons/*.svg                                      Iconset als SVG (Quelle)
  tools/n8_flasher_app/assets/banner.png, n8-flasher-256.png     Banner und Fenster-Icon der App
  tools/n8_flasher_app/assets/icons/*.png                        Iconset der App (96 Pixel)
  tools/n8_flasher_app/windows/runner/resources/app_icon.ico     Programm-Icon für Windows
"""
import io
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import make_logos as L  # noqa: E402

BRAND = ROOT / "assets/brand"
APP = HERE.parent / "n8_flasher_app/assets"  # N8-Flasher in Flutter

# Blitz statt Funkwellen: Mittelpunkt (0,0), Höhe ca. 150
BOLT = """<path d="M14 -76 L-40 8 L-6 8 L-18 76 L40 -12 L6 -12 Z" fill="url(#moon)" stroke="#fff3b0" stroke-width="4" stroke-linejoin="round"/>"""

# Iconset: 48×48, Kachel im Nachthimmel, Zeichen in N8-Farben
ICON_DEFS = """<linearGradient id="sky" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1b2a5e"/><stop offset="1" stop-color="#2a1260"/></linearGradient>
<linearGradient id="moon" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff3b0"/><stop offset="0.5" stop-color="#ffd60a"/><stop offset="1" stop-color="#ff9f0a"/></linearGradient>
<linearGradient id="blue" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5ac8fa"/><stop offset="1" stop-color="#0a84ff"/></linearGradient>
<linearGradient id="pill" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#0a84ff"/><stop offset="1" stop-color="#bf5af2"/></linearGradient>"""
S = 'fill="none" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"'
ICONS = {
    # Kabel / Anschluss
    "anschluss": f'<path d="M14 30 v-8 h20 v8 a4 4 0 0 1 -4 4 h-12 a4 4 0 0 1 -4 -4z" fill="url(#blue)"/><path d="M19 22 v-8 M29 22 v-8" stroke="#c9dcff" {S}/><path d="M24 34 v6" stroke="#5ac8fa" {S}/>',
    # Platine / Funkchip
    "platine": f'<rect x="14" y="14" width="20" height="20" rx="3" fill="url(#pill)"/><rect x="19" y="19" width="10" height="10" rx="1.5" fill="#0c1230"/><path d="M18 9 v5 M24 9 v5 M30 9 v5 M18 34 v5 M24 34 v5 M30 34 v5 M9 18 h5 M9 24 h5 M9 30 h5 M34 18 h5 M34 24 h5 M34 30 h5" stroke="#c9dcff" stroke-width="2.6" stroke-linecap="round"/>',
    # neuestes Release herunterladen
    "release": f'<path d="M15 31 a7 7 0 0 1 1 -14 a9 9 0 0 1 17 -1 a6.5 6.5 0 0 1 0 13" stroke="#c9dcff" {S}/><path d="M24 22 v16 M18 32 l6 6 6 -6" stroke="url(#moon)" {S}/>',
    # Flashen (Blitz)
    "flashen": '<path d="M27 6 L12 27 H22 L19 42 L36 20 H26 Z" fill="url(#moon)" stroke="#fff3b0" stroke-width="1.6" stroke-linejoin="round"/>',
    # Rückweg Werks-Firmware
    "werk": f'<path d="M14 24 a10 10 0 1 0 3 -7" stroke="url(#blue)" {S}/><path d="M12 11 v7 h7" stroke="url(#blue)" {S}/><path d="M24 19 v6 l4 3" stroke="#ffd60a" {S}/>',
    # Apps aufspielen
    "apps": '<rect x="11" y="11" width="11" height="11" rx="3" fill="#0a84ff"/><rect x="26" y="11" width="11" height="11" rx="3" fill="#bf5af2"/><rect x="11" y="26" width="11" height="11" rx="3" fill="#30d158"/><rect x="26" y="26" width="11" height="11" rx="3" fill="#ffd60a"/>',
    # eigene Datei
    "datei": f'<path d="M11 15 a3 3 0 0 1 3 -3 h7 l4 4 h9 a3 3 0 0 1 3 3 v14 a3 3 0 0 1 -3 3 h-20 a3 3 0 0 1 -3 -3z" fill="url(#blue)"/><path d="M11 21 h26" stroke="#0c1230" stroke-width="2"/>',
    # aktualisieren
    "neu": f'<path d="M34 20 a11 11 0 1 0 1 8" stroke="#c9dcff" {S}/><path d="M35 11 v9 h-9" stroke="#5ac8fa" {S}/>',
    # alles gut
    "ok": f'<circle cx="24" cy="24" r="13" fill="#30d158"/><path d="M18 24.5 l4.5 4.5 l8 -9" stroke="#ffffff" {S}/>',
    # Achtung
    "achtung": f'<path d="M24 9 L40 37 H8 Z" fill="url(#moon)" stroke="#ff9f0a" stroke-width="2" stroke-linejoin="round"/><path d="M24 19 v9" stroke="#0c1230" {S}/><circle cx="24" cy="32.5" r="2.2" fill="#0c1230"/>',
    # Bluetooth-Adapter (TIDRADIO TD-BL-1)
    "bluetooth": f'<circle cx="24" cy="24" r="15" fill="#0a84ff"/><path d="M18 18 L30 29 L24 35 V13 L30 19 L18 30" stroke="#ffffff" {S}/>',
    # Kanalliste (Liste mit Frequenz-Punkten)
    "kanaele": f'<rect x="11" y="10" width="26" height="28" rx="4" fill="url(#pill)"/><circle cx="17" cy="18" r="2" fill="#ffd60a"/><circle cx="17" cy="24" r="2" fill="#30d158"/><circle cx="17" cy="30" r="2" fill="#5ac8fa"/><path d="M22 18 h10 M22 24 h10 M22 30 h7" stroke="#ffffff" stroke-width="2.6" stroke-linecap="round"/>',
    # Kanäle sichern (vom Gerät in die Datei)
    "sichern": f'<rect x="12" y="27" width="24" height="10" rx="3" fill="url(#blue)"/><circle cx="31" cy="32" r="1.8" fill="#0c1230"/><path d="M24 9 v14 M18 17 l6 6 6 -6" stroke="url(#moon)" {S}/>',
    # Kanäle zurückspielen (aus der Datei aufs Gerät)
    "zurueck": f'<rect x="12" y="27" width="24" height="10" rx="3" fill="url(#pill)"/><circle cx="31" cy="32" r="1.8" fill="#0c1230"/><path d="M24 23 v-14 M18 15 l6 -6 6 6" stroke="#30d158" {S}/>',
    # Tabelle (CSV)
    "tabelle": '<rect x="10" y="12" width="28" height="24" rx="3" fill="#c9dcff"/><rect x="10" y="12" width="28" height="7" rx="3" fill="#0a84ff"/><path d="M10 25.5 h28 M10 31 h28 M19.5 19 v17 M29 19 v17" stroke="#2a1260" stroke-width="1.8"/>',
    # Hilfe / Info
    "info": f'<circle cx="24" cy="24" r="13" fill="url(#pill)"/><path d="M24 22 v9" stroke="#ffffff" {S}/><circle cx="24" cy="16.5" r="2.3" fill="#ffffff"/>',
}


def icon_svg(name: str, glyph: str) -> str:
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" role="img" aria-label="{name}">
  <!-- N8-Flasher Iconset (tools/flasher/make_art.py) -->
  <defs>{ICON_DEFS}</defs>
  <rect x="1" y="1" width="46" height="46" rx="12" fill="url(#sky)"/>
  {glyph}
</svg>
"""


def main() -> None:
    import cairosvg
    from PIL import Image

    # Banner und Icon über den K5Plus-Logosatz, mit Blitz statt Funkwellen
    L.TITLE, L.TAGLINE, L.PILL, L.WAVES = "N8 Flasher", "Firmware aufs Baofeng K5Plus", "FLASHER", BOLT
    (BRAND / "flasher-logo.svg").write_text(L.wide(), encoding="utf-8")
    (BRAND / "flasher.svg").write_text(L.square(), encoding="utf-8")
    cairosvg.svg2png(url=str(BRAND / "flasher-logo.svg"), write_to=str(BRAND / "n8-flasher-banner.png"), output_width=1200)
    cairosvg.svg2png(url=str(BRAND / "flasher.svg"), write_to=str(BRAND / "n8-flasher-512.png"), output_width=512)
    big = Image.open(io.BytesIO(cairosvg.svg2png(url=str(BRAND / "flasher.svg"), output_width=256)))
    APP.joinpath("icons").mkdir(parents=True, exist_ok=True)
    cairosvg.svg2png(url=str(BRAND / "flasher-logo.svg"), write_to=str(APP / "banner.png"), output_width=1200)
    big.save(APP / "n8-flasher-256.png")
    big.save(APP.parent / "windows/runner/resources/app_icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

    out = HERE / "icons"
    out.mkdir(exist_ok=True)
    for name, glyph in ICONS.items():
        text = icon_svg(name, glyph)
        (out / f"{name}.svg").write_text(text, encoding="utf-8")
        # N8-Flasher (Flutter): ein scharfes Bild je Icon, Flutter skaliert
        cairosvg.svg2png(bytestring=text.encode(), write_to=str(APP / "icons" / f"{name}.png"), output_width=96)
    # Übersicht fürs Handbuch
    names = list(ICONS)
    sheet = Image.new("RGBA", (len(names) * 72 + 16, 88), (11, 16, 32, 255))
    for i, name in enumerate(names):
        img = Image.open(io.BytesIO(cairosvg.svg2png(url=str(out / f"{name}.svg"), output_width=64)))
        sheet.paste(img, (16 + i * 72, 12), img)
    sheet.save(ROOT / "docs/screenshots/flasher-iconset.png")
    print("ok:", ", ".join(names))


if __name__ == "__main__":
    main()
