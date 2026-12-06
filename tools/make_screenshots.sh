#!/bin/sh
# Bildschirmfotos aus dem PC-Simulator (sim/) erzeugen – es zeichnet der echte
# Oberflächen-Code der Firmware. Aufruf: tools/make_screenshots.sh [Zielordner] [Faktor]
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$(mkdir -p "${1:-$ROOT/docs/screenshots}" && cd "${1:-$ROOT/docs/screenshots}" && pwd)
HOST=$(rustc -vV | sed -n 's/^host: //p')
cd "$ROOT/sim" && cargo run -q --release --target "$HOST" -- "$OUT" "${2:-3}"

# N8-Flasher mit Kanal-Editor (optional): braucht Flutter und xvfb-run
cd "$ROOT/tools/n8_flasher_app"
if command -v flutter >/dev/null 2>&1 && command -v xvfb-run >/dev/null 2>&1; then
  flutter build linux --release --dart-define=N8_VERSION=${N8_VERSION:-dev} >/dev/null
  APP=build/linux/x64/release/bundle/n8-flasher
  shot() { # Datei Bildschirm [Seite]
    N8_SCREENSHOT="$OUT/$1" N8_SCREEN=$2 N8_CPS_SEITE=${3:-0} N8_FLASHER_DEMO=${N8_VERSION:-v0.10.4} \
      N8_FLASHER_CACHE=$(mktemp -d) xvfb-run -a -s "-screen 0 1600x1100x24" "$APP" >/dev/null 2>&1 && echo "$OUT/$1"
  }
  shot flasher.png flasher
  shot editor.png editor 0
  shot editor-baender.png editor 1
  shot editor-relais.png editor 2
  shot flasher-protokoll.png protokoll
  shot flasher-ueber.png ueber
fi
