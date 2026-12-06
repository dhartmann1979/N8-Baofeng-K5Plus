#!/usr/bin/env python3
"""Adresse aus dem N8-Absturzprotokoll einer Stelle in der Firmware zuordnen.

Nach einem Neustart durch einen Fehler zeigt das Gerät „NEUSTART NACH FEHLER“ mit Fehlerart und
Adresse. Mit den Symbolen derselben Version (Release-Datei N8-K5Plus-<version>-symbols.zip oder
build/out/symbols nach tools/build.sh) nennt dieses Skript Funktion und Quelltextzeile:

    python3 tools/crash_decode.py 08004C2A                      # YP07, Symbole aus build/out/symbols
    python3 tools/crash_decode.py 08004C2A --platine NRF
    python3 tools/crash_decode.py 08004C2A --elf N8-K5Plus.elf

Braucht llvm-addr2line (rustup component add llvm-tools) oder arm-none-eabi-addr2line.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys


def find_addr2line():
    for name in ("llvm-addr2line", "arm-none-eabi-addr2line", "addr2line"):
        if shutil.which(name):
            return name
    try:
        sysroot = subprocess.check_output(["rustc", "--print", "sysroot"], text=True).strip()
        hits = glob.glob(os.path.join(sysroot, "lib", "rustlib", "*", "bin", "llvm-addr2line"))
        if hits:
            return hits[0]
    except (OSError, subprocess.CalledProcessError):
        pass
    return None


def default_elf(board):
    name = "N8-K5Plus-NRF.elf" if board == "NRF" else "N8-K5Plus.elf"
    here = os.path.dirname(os.path.abspath(__file__))
    for d in (here, os.path.join(here, "..", "build", "out", "symbols")):
        p = os.path.join(d, name)
        if os.path.exists(p):
            return p
    return name


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("adresse", help="Adresse vom Gerät, z. B. 08004C2A")
    ap.add_argument("--platine", choices=("YP07", "NRF"), default="YP07")
    ap.add_argument("--elf", help="Symboldatei (Standard: passend zur Platine)")
    a = ap.parse_args()

    try:
        addr = int(a.adresse.replace("0x", "").replace("0X", ""), 16)
    except ValueError:
        sys.exit(f"keine Adresse: {a.adresse}")
    if not 0x0800_1000 <= addr < 0x0801_0000:
        print(f"Hinweis: 0x{addr:08X} liegt nicht im Programmbereich (0x08001000–0x0800FFFF).")
    elf = a.elf or default_elf(a.platine)
    if not os.path.exists(elf):
        sys.exit(f"Symboldatei fehlt: {elf} (Release-Datei N8-K5Plus-<version>-symbols.zip derselben Version)")
    tool = find_addr2line()
    if not tool:
        sys.exit("llvm-addr2line fehlt: rustup component add llvm-tools")
    # Thumb-Adressen: der Fehler liegt an der Adresse selbst, eine Rücksprungadresse zeigt hinter den Aufruf
    out = subprocess.run([tool, "-e", elf, "-f", "-C", "-i", f"0x{addr:x}"], capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit(out.stderr.strip() or "addr2line fehlgeschlagen")
    lines = [l for l in out.stdout.splitlines() if l.strip()]
    print(f"0x{addr:08X} in {os.path.basename(elf)}:")
    for fn, loc in zip(lines[0::2], lines[1::2]):
        print(f"  {fn}\n      {loc}")


if __name__ == "__main__":
    main()
