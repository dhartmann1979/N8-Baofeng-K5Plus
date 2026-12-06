#!/bin/sh
# N8-K5Plus komplett bauen: Firmware (.bin + .BF), alle Apps, Startbild.
#   tools/build.sh [Version]      z. B. tools/build.sh v0.2.0
# Ergebnis in build/out/. Braucht Rust (stable, Ziel thumbv7em-none-eabi),
# llvm-objcopy (rustup component add llvm-tools) und Python 3.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
VER=${1:-${N8_VERSION:-}}
OUT=build/out
mkdir -p "$OUT"

if command -v rust-objcopy >/dev/null 2>&1; then OBJCOPY=rust-objcopy
elif command -v llvm-objcopy >/dev/null 2>&1; then OBJCOPY=llvm-objcopy
else OBJCOPY=$(find "$(rustc --print sysroot)" -name llvm-objcopy -type f | head -1); fi
[ -n "$OBJCOPY" ] || { echo "llvm-objcopy fehlt: rustup component add llvm-tools"; exit 1; }

echo "== Firmware ${VER:-(Git-Stand)}"
N8_VERSION="$VER" cargo build --release
"$OBJCOPY" -O binary target/thumbv7em-none-eabi/release/n8-k5plus-fw "$OUT/N8-K5Plus.bin"
python3 tools/n8_wrap.py wrap "$OUT/N8-K5Plus.bin" "$OUT/N8-K5Plus.BF"

echo "== Firmware NRF (Platine 5RH10W-V05, Anzeige 5RHNRF)"
N8_VERSION="$VER" cargo build --release --features nrf --target-dir target/nrf
"$OBJCOPY" -O binary target/nrf/thumbv7em-none-eabi/release/n8-k5plus-fw "$OUT/N8-K5Plus-NRF.bin"
python3 tools/n8_wrap.py wrap "$OUT/N8-K5Plus-NRF.bin" "$OUT/N8-K5Plus-NRF.BF"

# Symbole (ELF mit Debug-Infos) für das Absturzprotokoll: tools/crash_decode.py ADRESSE
mkdir -p "$OUT/symbols"
cp target/thumbv7em-none-eabi/release/n8-k5plus-fw "$OUT/symbols/N8-K5Plus.elf"
cp target/nrf/thumbv7em-none-eabi/release/n8-k5plus-fw "$OUT/symbols/N8-K5Plus-NRF.elf"

echo "== Apps"
PATH="$(dirname "$OBJCOPY"):$PATH"; export PATH
for a in fm chanmgr scanqt search spectrum aprs; do python3 tools/mkapp.py "apps/$a"; done
python3 tools/mkapp.py apps/satellite/list apps/satellite/predict apps/satellite/track
python3 tools/mkapp.py apps/settings/menu apps/settings/radio apps/settings/system apps/settings/tone
mkdir -p "$OUT/apps"
cp apps/*.app "$OUT/apps/"
cp assets/brand/n8-bootlogo.png "$OUT/"
ls -l "$OUT" "$OUT/apps"
