#!/bin/sh
# Echter USB-Weg (libserialport, eigener Lese-Ablauf, Öffnen/Schließen) gegen nachgebaute Geräte.
# libserialport nimmt nur Anschlüsse mit Eintrag in /sys/class/tty: das Pseudo-Terminal wird deshalb über
# /dev/ttyS0 gelegt (mount --bind, braucht root bzw. sudo). Aufruf aus tools/n8_flasher_app: sh test/pty/run.sh
set -e
cd "$(dirname "$0")/../.."
SUDO=$([ "$(id -u)" = 0 ] || echo sudo)
T=$(mktemp -d)
cc -shared -fPIC -o "$T/shim.so" test/pty/ioctl_shim.c -ldl
python3 test/pty/fakes.py > "$T/ptys" &
FAKE=$!
sleep 2
read WERK N8 < "$T/ptys"
$SUDO mount --bind "$N8" /dev/ttyS0
$SUDO chmod a+rw /dev/ttyS0 "$N8" "$WERK" 2>/dev/null || true
LIB=$(dirname "$(find build/linux -name libserialport.so | head -1)")
set +e
N8_PTY_N8=/dev/ttyS0 N8_PTY_WERK= LD_PRELOAD="$T/shim.so" LD_LIBRARY_PATH="$LIB" flutter test test/serial_pty_test.dart
RC=$?
$SUDO umount /dev/ttyS0
kill $FAKE
exit $RC
