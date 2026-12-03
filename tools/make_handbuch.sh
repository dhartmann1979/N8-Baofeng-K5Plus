#!/bin/sh
# Handbuch und Anleitung als PDF bauen:
#   docs/handbuch/de/Handbuch.md  → docs/pdf/N8-K5Plus-Handbuch.pdf
#   docs/anleitung/de/README.md   → docs/pdf/N8-K5Plus-Anleitung.pdf
# Braucht pandoc und WeasyPrint. Aufruf: tools/make_handbuch.sh [Zielordner]
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$ROOT/docs/pdf}
mkdir -p "$OUT" "$ROOT/build"
if command -v weasyprint >/dev/null 2>&1; then WP=weasyprint; else WP="python3 -m weasyprint"; fi

pdf() {  # Quelle (relativ zu ROOT), Titel, Zieldatei
    dir=$(dirname "$ROOT/$1")
    (cd "$dir" && pandoc "$(basename "$1")" --from gfm+yaml_metadata_block --to html5 --standalone \
        --metadata title="$2" --css "$ROOT/docs/handbuch/handbuch.css" -o "$ROOT/build/doc.html")
    $WP --base-url "$dir/" "$ROOT/build/doc.html" "$OUT/$3"
    echo "$OUT/$3"
}

pdf docs/handbuch/de/Handbuch.md "N8-K5Plus – Handbuch" N8-K5Plus-Handbuch.pdf
pdf docs/anleitung/de/README.md "N8-K5Plus – Anleitung" N8-K5Plus-Anleitung.pdf
