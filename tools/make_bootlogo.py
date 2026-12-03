#!/usr/bin/env python3
"""N8-Startbild für das K5Plus erzeugen (160×128, wie das Display).

Aufruf: python3 tools/make_bootlogo.py [ziel.png]
Braucht Pillow und cairosvg. Das Ergebnis spielt man mit
`python3 tools/push_boot_logo.py <port> assets/brand/n8-bootlogo.png` auf.
"""
import io
import sys
from pathlib import Path

import cairosvg
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
W, H = 160, 128


def font(size, bold=True):
    for name in (
        "DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf",
        "LiberationSans-Bold.ttf" if bold else "LiberationSans-Regular.ttf",
    ):
        for base in ("/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/truetype/liberation"):
            p = Path(base) / name
            if p.exists():
                return ImageFont.truetype(str(p), size)
    return ImageFont.load_default()


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "assets/brand/n8-bootlogo.png"
    # Hintergrund: Nachthimmel wie im N8schicht-Logo
    img = Image.new("RGB", (W, H))
    top, bottom = (20, 32, 74), (37, 16, 85)
    for y in range(H):
        t = y / (H - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        ImageDraw.Draw(img).line([(0, y), (W, y)], fill=c)

    sym_png = cairosvg.svg2png(url=str(ROOT / "assets/brand/k5plus-symbol.svg"), output_width=64)
    sym = Image.open(io.BytesIO(sym_png)).convert("RGBA")
    img.paste(sym, ((W - sym.width) // 2, 4), sym)

    d = ImageDraw.Draw(img)
    for text, f, y, col in (
        ("N8-K5PLUS", font(20), 76, (255, 255, 255)),
        ("Die N8schicht", font(12, bold=False), 101, (255, 214, 10)),
    ):
        w = d.textlength(text, font=f)
        d.text(((W - w) / 2, y), text, font=f, fill=col)
    d.rectangle([0, H - 3, W, H], fill=(10, 132, 255))
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out)
    print(out)
    # Vorschau für Handbuch und README (3-fach, wie die Simulator-Bilder)
    shot = ROOT / "docs/screenshots/startbild.png"
    img.resize((W * 3, H * 3), Image.NEAREST).save(shot)
    print(shot)


if __name__ == "__main__":
    main()
