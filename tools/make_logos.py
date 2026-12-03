#!/usr/bin/env python3
"""N8-Logosatz für das N8-K5Plus erzeugen – im Stil des N8schicht-Logosatzes
(Nachthimmel, Mond, „N8“, Funkwellen, Pille mit Systemname).

  python3 tools/make_logos.py
Schreibt nach assets/brand/:
  k5plus-logo.svg   Banner 1200×360 (README, Releases, Portal)
  k5plus.svg        App-Icon 512×512
  k5plus-mini.svg   Mini-Abzeichen 128×128 (Favicon, Listen)
  k5plus-symbol.svg nur das Gerät
und – wenn cairosvg installiert ist – PNGs dazu:
  n8-k5plus-banner.png (1200×360), n8-k5plus-512.png, n8-k5plus-256.png, n8-k5plus-128.png
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/brand"
FONT = "'SF Pro Display','Inter','Segoe UI','Helvetica Neue',Arial,sans-serif"
TITLE, TAGLINE, PILL = "N8 K5Plus", "Firmware fürs Baofeng K5Plus", "K5PLUS"

DEFS = """    <linearGradient id="sky" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#14204a"/><stop offset="0.55" stop-color="#0c1230"/><stop offset="1" stop-color="#251055"/></linearGradient>
    <radialGradient id="glow" cx="0.3" cy="0.28" r="0.6"><stop offset="0" stop-color="#ffd60a" stop-opacity="0.16"/><stop offset="1" stop-color="#ffd60a" stop-opacity="0"/></radialGradient>
    <linearGradient id="moon" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff3b0"/><stop offset="0.5" stop-color="#ffd60a"/><stop offset="1" stop-color="#ff9f0a"/></linearGradient>
    <linearGradient id="wave" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#5ac8fa"/><stop offset="1" stop-color="#0a84ff"/></linearGradient>
    <linearGradient id="txt" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#c9dcff"/></linearGradient>
    <linearGradient id="pill" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#0a84ff"/><stop offset="1" stop-color="#bf5af2"/></linearGradient>
    <linearGradient id="scr" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#0a84ff"/><stop offset="1" stop-color="#bf5af2"/></linearGradient>"""

# Das Gerät: Handfunkgerät mit Stummelantenne, Drehknopf, Farbdisplay,
# PTT-Taste an der Seite und Tastenfeld – Mittelpunkt (0,0), Höhe ca. 165.
RADIO = """<rect x="8" y="-88" width="16" height="50" rx="8" fill="#2b3566" stroke="#9fb7e8" stroke-width="4"/>
      <rect x="-28" y="-56" width="16" height="14" rx="4" fill="#9fb7e8"/>
      <rect x="-44" y="-16" width="8" height="34" rx="4" fill="#bf5af2"/>
      <rect x="-38" y="-44" width="76" height="120" rx="14" fill="#1f2a5a" stroke="#c9dcff" stroke-width="5"/>
      <rect x="-27" y="-32" width="54" height="36" rx="5" fill="url(#scr)"/>
      <rect x="-21" y="-25" width="24" height="6" rx="3" fill="#ffffff" opacity="0.9"/>
      <rect x="-21" y="-14" width="38" height="7" rx="3.5" fill="#ffd60a"/>
      <g fill="#5a6b96"><circle cx="-14" cy="18" r="5"/><circle cx="0" cy="18" r="5"/><circle cx="14" cy="18" r="5"/><circle cx="-14" cy="32" r="5"/><circle cx="0" cy="32" r="5"/><circle cx="14" cy="32" r="5"/><circle cx="-14" cy="46" r="5"/><circle cx="0" cy="46" r="5"/><circle cx="14" cy="46" r="5"/></g>
      <rect x="-20" y="58" width="40" height="8" rx="4" fill="#ff9f0a"/>"""

WAVES = """<g fill="none" stroke="url(#wave)" stroke-width="11" stroke-linecap="round"><path d="M-30 -30 A42 42 0 0 0 -30 30"/><path d="M30 -30 A42 42 0 0 1 30 30"/>
      <path d="M-52 -52 A74 74 0 0 0 -52 52" opacity="0.65"/><path d="M52 -52 A74 74 0 0 1 52 52" opacity="0.65"/></g>
    <circle r="12" fill="#5ac8fa"/><path d="M0 10 L-18 70 M0 10 L18 70 M-11 44 L11 44" stroke="#9fb7e8" stroke-width="7" stroke-linecap="round" fill="none"/>"""


def svg(view, label, kind, body, extra_defs=""):
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view}" role="img" aria-label="{label}">
  <!-- N8schicht logo set: k5plus{kind} (tools/make_logos.py) -->
  <defs>
{DEFS}
{extra_defs}  </defs>
{body}
</svg>
"""


def wide():
    body = f"""  <rect width="1200" height="360" rx="72" fill="url(#sky)"/>
  <g clip-path="url(#badge)"><circle cx="160" cy="120" r="300" fill="url(#glow)"/>
    <g fill="#ffffff"><circle cx="520" cy="60" r="3" opacity="0.9"/><circle cx="760" cy="40" r="2.2" opacity="0.7"/><circle cx="1020" cy="70" r="2.6" opacity="0.8"/>
      <circle cx="1150" cy="300" r="2" opacity="0.6"/><circle cx="640" cy="320" r="1.8" opacity="0.5"/><path d="M940 30 l4 11 11 4 -11 4 -4 11 -4 -11 -11 -4 11 -4z" opacity="0.95"/></g>
    <path d="M0 330 Q600 290 1200 330 L1200 360 L0 360z" fill="#070a1c" opacity="0.55"/></g>
  <g transform="translate(14 8) scale(0.62)"><path d="M136.8 68.2 A78 78 0 1 0 210.3 183.6 A70 70 0 0 1 136.8 68.2Z" fill="url(#moon)"/></g>
  <text x="214" y="270" text-anchor="middle" font-family="{FONT}" font-weight="900" font-size="170" letter-spacing="-8" fill="url(#txt)">N<tspan fill="url(#moon)">8</tspan></text>
  <g transform="translate(404 190) scale(0.95)">{RADIO}</g>
  <line x1="480" y1="70" x2="480" y2="290" stroke="#c9dcff" stroke-opacity="0.25" stroke-width="3"/>
  <text x="520" y="176" font-family="{FONT}" font-weight="900" font-size="78" letter-spacing="-1" fill="url(#txt)" textLength="440" lengthAdjust="spacingAndGlyphs">{TITLE}</text>
  <text x="522" y="232" font-family="{FONT}" font-weight="600" font-size="34" fill="#c9dcff" opacity="0.85">{TAGLINE}</text>
  <g transform="translate(-256 0)"><rect x="895" y="262" width="290" height="48" rx="24" fill="url(#pill)" opacity="0.95"/><text x="1040" y="295" text-anchor="middle" font-family="{FONT}" font-weight="800" font-size="27" letter-spacing="5" fill="#ffffff">{PILL}</text></g>
  <g transform="translate(1128 74) scale(0.5)">{WAVES}</g>"""
    defs = """    <clipPath id="badge"><rect x="0" y="0" width="1200" height="360" rx="72"/></clipPath>
"""
    return svg("0 0 1200 360", TITLE, ", wide", body, defs)


def square():
    body = f"""  <rect x="16" y="16" width="480" height="480" rx="112" fill="url(#sky)"/>
  <g clip-path="url(#badge)"><circle cx="150" cy="150" r="260" fill="url(#glow)"/><g fill="#ffffff"><circle cx="300" cy="78" r="3.2" opacity="0.9"/><circle cx="300" cy="200" r="2.4" opacity="0.7"/><circle cx="60" cy="262" r="2.2" opacity="0.6"/>
      <circle cx="250" cy="150" r="1.8" opacity="0.6"/><circle cx="462" cy="292" r="2" opacity="0.5"/><path d="M262 54 l5 13 13 5 -13 5 -5 13 -5 -13 -13 -5 13 -5z" opacity="0.95"/></g>
    <path d="M16 452 Q256 412 496 452 L496 496 L16 496z" fill="#070a1c" opacity="0.6"/></g>
  <path d="M136.8 68.2 A78 78 0 1 0 210.3 183.6 A70 70 0 0 1 136.8 68.2Z" fill="url(#moon)"/>
  <g transform="translate(404 150)">{WAVES}</g>
  <text x="190" y="372" text-anchor="middle" font-family="{FONT}" font-weight="900" font-size="190" letter-spacing="-8" fill="url(#txt)">N<tspan fill="url(#moon)">8</tspan></text>
  <g transform="translate(394 312) scale(0.95)">{RADIO}</g>
  <rect x="111" y="406" width="290" height="48" rx="24" fill="url(#pill)" opacity="0.95"/><text x="256" y="439" text-anchor="middle" font-family="{FONT}" font-weight="800" font-size="27" letter-spacing="5" fill="#ffffff">{PILL}</text>"""
    defs = """    <clipPath id="badge"><rect x="16" y="16" width="480" height="480" rx="112"/></clipPath>
"""
    return svg("0 0 512 512", TITLE, "", body, defs)


def mini():
    body = f"""  <rect width="128" height="128" rx="30" fill="url(#sky)"/>
  <g clip-path="url(#b)"><rect y="114" width="128" height="14" fill="url(#pill)"/></g>
  <path d="M24 14 a14 14 0 1 0 12 22 a11 11 0 1 1 -12 -22z" fill="url(#moon)"/>
  <g transform="translate(68 60) scale(0.6)">{RADIO}</g>"""
    return svg("0 0 128 128", TITLE, ", mini badge", body, '    <clipPath id="b"><rect width="128" height="128" rx="30"/></clipPath>\n')


def symbol():
    return svg("-80 -95 160 175", TITLE, ", symbol only", f"  {RADIO}")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    files = {
        "k5plus-logo.svg": wide(),
        "k5plus.svg": square(),
        "k5plus-mini.svg": mini(),
        "k5plus-symbol.svg": symbol(),
    }
    for name, text in files.items():
        (OUT / name).write_text(text, encoding="utf-8")
        print(OUT / name)
    try:
        import cairosvg
    except ImportError:
        print("cairosvg fehlt – PNGs übersprungen")
        return
    for src, dst, w in (
        ("k5plus-logo.svg", "n8-k5plus-banner.png", 1200),
        ("k5plus.svg", "n8-k5plus-512.png", 512),
        ("k5plus.svg", "n8-k5plus-256.png", 256),
        ("k5plus-mini.svg", "n8-k5plus-128.png", 128),
    ):
        cairosvg.svg2png(url=str(OUT / src), write_to=str(OUT / dst), output_width=w)
        print(OUT / dst)


if __name__ == "__main__":
    main()
