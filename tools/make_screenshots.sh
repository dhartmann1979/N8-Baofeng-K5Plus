#!/bin/sh
# Bildschirmfotos aus dem PC-Simulator (sim/) erzeugen – es zeichnet der echte
# Oberflächen-Code der Firmware. Aufruf: tools/make_screenshots.sh [Zielordner] [Faktor]
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$(mkdir -p "${1:-$ROOT/docs/screenshots}" && cd "${1:-$ROOT/docs/screenshots}" && pwd)
HOST=$(rustc -vV | sed -n 's/^host: //p')
cd "$ROOT/sim" && cargo run -q --release --target "$HOST" -- "$OUT" "${2:-3}"
