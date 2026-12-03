#!/bin/sh
# Bildschirmfotos aus dem PC-Simulator (sim/) erzeugen – es zeichnet der echte
# Oberflächen-Code der Firmware. Aufruf: tools/make_screenshots.sh [Zielordner] [Faktor]
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$(mkdir -p "${1:-$ROOT/docs/screenshots}" && cd "${1:-$ROOT/docs/screenshots}" && pwd)
HOST=$(rustc -vV | sed -n 's/^host: //p')
cd "$ROOT/sim" && cargo run -q --release --target "$HOST" -- "$OUT" "${2:-3}"

# N8-Flasher (optional): braucht Tk, pyserial, Pillow und xvfb-run
cd "$ROOT"
if python3 -c "import tkinter, serial, PIL" 2>/dev/null && command -v xvfb-run >/dev/null 2>&1; then
  N8_FLASHER_DEMO=${N8_VERSION:-v0.8.1} N8_FLASHER_CACHE=$(mktemp -d) \
    xvfb-run -a -s "-screen 0 1280x1100x24" python3 tools/flasher/n8_flasher.py --screenshot "$OUT/flasher.png" && echo "$OUT/flasher.png"
fi
