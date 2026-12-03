#!/usr/bin/env python3
"""N8-Flasher – N8-K5Plus aufs Baofeng K5Plus spielen, im N8-Design.

  python3 tools/flasher/n8_flasher.py          (Python 3.10+, pyserial, Pillow, Tk)

Kann:
  * die neueste N8-K5Plus-Firmware aus den GitHub-Releases holen und flashen – passend zur Platine
    (YP07 → N8-K5Plus-vX.BF, NRF → N8-K5Plus-NRF-vX.BF),
  * danach Apps und N8-Startbild aus demselben Release aufspielen,
  * für NRF-Platinen die Werks-Firmware V0.14 bzw. V0.13 zurückspielen (Rückweg),
  * eine eigene .BF-Datei flashen.

Schutz: Jede Datei wird vor dem Schreiben geprüft (Format, Größe, Startadresse, bei N8 die
eingebaute Platinen-Kennung, bei Werks-Firmware die SHA-256-Prüfsumme). Geflasht wird erst nach
drei Häkchen und einer Rückfrage. Flashen bleibt endgültig.
"""
from __future__ import annotations

import hashlib
import io
import json
import os
import queue
import re
import ssl
import struct
import sys
import threading
import time
import traceback
import urllib.request
import zipfile
from pathlib import Path

# --- Pfade: aus dem Quelltext oder als gepacktes Programm (PyInstaller) --------------------------
if getattr(sys, "frozen", False):
    RES = Path(getattr(sys, "_MEIPASS", Path(sys.executable).parent))
else:
    RES = Path(__file__).resolve().parent
    sys.path.insert(0, str(RES.parent))  # tools/ für flash.py, n8_wrap.py, cps_proto.py

import flash as bootloader  # noqa: E402  (tools/flash.py)
import n8_ble  # noqa: E402
import n8_kanaele as kanaele  # noqa: E402
import n8_wrap  # noqa: E402

try:
    from _version import VERSION  # vom Release-Build geschrieben
except ImportError:
    VERSION = "dev"

REPO = "dhartmann1979/N8-Baofeng-K5Plus"
API_LATEST = f"https://api.github.com/repos/{REPO}/releases/latest"
RELEASES_URL = f"https://github.com/{REPO}/releases"
HANDBUCH_URL = f"https://github.com/{REPO}/blob/main/docs/handbuch/de/Handbuch.md"
UA = "N8-K5Plus-Flasher"

# Werks-Firmware für NRF-Platinen (5RH10W-V05), gesammelt von Amo Xu BD4VOW.
# Wird nicht mitgeliefert, sondern bei Bedarf geladen und per SHA-256 geprüft.
STOCK_BASE = "https://raw.githubusercontent.com/amoxu/Baofeng-UV-5RM-5RH-RE/main/factory_firmware/NRF_FD6818/"
STOCK = {
    "V0.14": ("5RH_NRF_Fangti_V0.14_231124.BF", "376c93ee3ae1462a77c3a2c84ada3a780a6e9dee551f2f1aca4e15714b545664"),
    "V0.13": ("5RH_NRF_V0.13_231121.BF", "e9680597d870ebf71ff823c99f7080f10388b089a3be69a01a2adf2ffa920759"),
}

VARIANTS = {
    "YP07": {"anzeige": "5RHNRFB-YP07", "chip": "FD6818B", "asset": r"^N8-K5Plus-v[\d.]+\.BF$"},
    "NRF": {"anzeige": "5RHNRF (ohne YP07)", "chip": "FD6818", "asset": r"^N8-K5Plus-NRF-v[\d.]+\.BF$"},
}
ZIP_ASSET = r"^N8-K5Plus-v[\d.]+\.zip$"
APP_SLOTS = ["fm", "chanmgr", "satellite", "scanqt", "search", "settings", "spectrum"]
SLOT_COUNT = 8  # freie Plätze werden geleert (z. B. die alte HELLO-App)

CACHE = Path(os.environ.get("N8_FLASHER_CACHE", Path.home() / ".n8-k5plus-flasher"))

# N8-Farben (wie src/ui/n8icons.rs und der Logosatz)
C = {
    "bg": "#0b1020", "card": "#141c3a", "line": "#26325e", "text": "#ffffff", "dim": "#9fb0d8",
    "blue": "#0a84ff", "sky": "#5ac8fa", "purple": "#bf5af2", "yellow": "#ffd60a", "orange": "#ff9f0a",
    "green": "#30d158", "red": "#ff453a", "navy": "#0c1230",
}


# ------------------------------------------------------------------------------------------------
# Logik ohne Fenster (auch für Tests)
# ------------------------------------------------------------------------------------------------
class PruefFehler(Exception):
    """Die Datei passt nicht – es wird nichts geschrieben."""


# Zertifikate: Das gepackte Programm bringt sein eigenes OpenSSL mit, das die Zertifikate unter dem
# Pfad des Build-Rechners sucht – auf anderen Linux-Verteilungen gibt es den nicht
# („CERTIFICATE_VERIFY_FAILED“). Darum: mitgeliefertes certifi plus die üblichen System-Pfade.
CA_FILES = (
    "/etc/ssl/certs/ca-certificates.crt",                 # Debian, Ubuntu, Mint, Arch, Gentoo
    "/etc/pki/tls/certs/ca-bundle.crt",                   # Fedora, RHEL
    "/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem",  # Fedora, RHEL (neu)
    "/etc/ssl/ca-bundle.pem",                             # openSUSE
    "/etc/ssl/cert.pem",                                  # Alpine, macOS, Arch
)
CA_DIRS = ("/etc/ssl/certs", "/etc/pki/tls/certs")
_SSL_CTX = None


def ssl_context() -> ssl.SSLContext:
    """Prüft Zertifikate immer (nie abgeschaltet) – mit allen Quellen, die es auf dem Rechner gibt."""
    global _SSL_CTX
    if _SSL_CTX is None:
        ctx = ssl.create_default_context()
        sources = []
        try:
            import certifi

            ctx.load_verify_locations(cafile=certifi.where())
            sources.append("certifi")
        except Exception:  # noqa: BLE001
            pass
        for f in CA_FILES:
            if os.path.isfile(f):
                try:
                    ctx.load_verify_locations(cafile=f)
                    sources.append(f)
                except (OSError, ssl.SSLError):
                    pass
        for d in CA_DIRS:
            if os.path.isdir(d):
                try:
                    ctx.load_verify_locations(capath=d)
                except (OSError, ssl.SSLError):
                    pass
        ctx.n8_sources = sources  # type: ignore[attr-defined]
        _SSL_CTX = ctx
    return _SSL_CTX


def http_get(url: str, progress=None, accept: str = "application/octet-stream") -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": accept})
    with urllib.request.urlopen(req, timeout=30, context=ssl_context()) as r:
        total = int(r.headers.get("Content-Length") or 0)
        buf = bytearray()
        while True:
            chunk = r.read(16384)
            if not chunk:
                break
            buf += chunk
            if progress and total:
                progress(len(buf), total)
    return bytes(buf)


def latest_release() -> dict:
    data = json.loads(http_get(API_LATEST, accept="application/vnd.github+json"))
    assets = {a["name"]: a["browser_download_url"] for a in data.get("assets", [])}
    return {"tag": data["tag_name"], "url": data["html_url"], "assets": assets}


def pick_asset(rel: dict, pattern: str) -> tuple[str, str] | None:
    for name, url in rel["assets"].items():
        if re.match(pattern, name):
            return name, url
    return None


def variant_of(fw: bytes) -> str | None:
    m = re.search(rb"N8VARIANT:([A-Z0-9]+)", fw)
    return m.group(1).decode() if m else None


def check_image(bf: bytes, kind: str, variant: str, sha256: str | None = None) -> str:
    """Prüft ein .BF-Abbild. kind: 'n8' | 'werk' | 'datei'. Gibt eine Kurzbeschreibung zurück."""
    if sha256 is not None and hashlib.sha256(bf).hexdigest() != sha256:
        raise PruefFehler("Prüfsumme der Werks-Firmware stimmt nicht – Download beschädigt oder falsche Datei.")
    if len(bf) < 16 + 1024:
        raise PruefFehler("Datei ist zu klein für ein .BF-Abbild.")
    try:
        fw, data = n8_wrap.unwrap(bf)
    except Exception as e:  # noqa: BLE001
        raise PruefFehler(f"Kein gültiges .BF-Abbild ({e}).") from e
    parts, len_fw, len_data = struct.unpack(">BII7x", bf[:16])
    if len_fw < 1024:
        raise PruefFehler("Kein Firmware-Teil in der Datei.")
    if len(bf) < 16 + len_fw + len_data:
        raise PruefFehler("Datei ist kürzer als im Kopf angegeben.")
    if len_fw > bootloader.REGION1_MAX_BYTES:
        raise PruefFehler(f"Firmware ist {len_fw} Byte groß, erlaubt sind {bootloader.REGION1_MAX_BYTES}.")
    # Teil 2 landet im Systembereich ab 0x1FFFE400 (Konfiguration der Werks-Firmware). Nur die
    # geprüften Werks-Abbilder dürfen ihn schreiben, genau wie Baofengs eigenes Update.
    if len_data and kind != "werk":
        raise PruefFehler("Datei würde auch den Systembereich beschreiben – das macht der N8-Flasher nur bei Werks-Firmware.")
    if len_data > bootloader.REGION2_MAX_BYTES:
        raise PruefFehler("Teil 2 ist größer als der Systembereich (4 KB).")
    sp, reset = struct.unpack("<II", fw[:8])
    if sp >> 20 != 0x200 or not (0x08001000 <= reset < 0x08010000) or not reset & 1:
        raise PruefFehler("Startadresse passt nicht zum K5Plus (Anwendung ab 0x08001000).")
    found = variant_of(fw)
    if kind == "n8":
        if found is None:
            raise PruefFehler("Keine N8-Platinenkennung in der Datei.")
        if found != variant:
            raise PruefFehler(f"Datei ist für Platine {found}, gewählt ist {variant}.")
    elif kind == "werk":
        if variant != "NRF":
            raise PruefFehler("Werks-Firmware gibt es nur für NRF-Platinen.")
        if found is not None:
            raise PruefFehler("Das ist keine Werks-Firmware.")
    elif found is not None and found != variant:
        raise PruefFehler(f"Datei ist N8-Firmware für Platine {found}, gewählt ist {variant}.")
    what = f"N8-Firmware {found}" if found else ("Werks-Firmware" if kind == "werk" else "Fremd-Firmware")
    extra = f" + {len_data} Byte Konfiguration" if len_data else ""
    return f"{what}, {len_fw} Byte{extra}, Start 0x{reset & ~1:08X}"


def cached(name: str) -> Path:
    CACHE.mkdir(parents=True, exist_ok=True)
    return CACHE / name


def fetch(name: str, url: str, log, progress) -> bytes:
    path = cached(name)
    if path.exists() and path.stat().st_size > 0:
        log(f"Aus dem Zwischenspeicher: {path}")
        return path.read_bytes()
    log(f"Lade {name} …")
    data = http_get(url, progress)
    path.write_bytes(data)
    log(f"Gespeichert: {path} ({len(data)} Byte)")
    return data


def list_ports() -> list[tuple[str, str]]:
    from serial.tools import list_ports as lp

    out = []
    for p in sorted(lp.comports(), key=lambda p: p.device):
        desc = p.description if p.description and p.description != "n/a" else ""
        out.append((p.device, desc))
    return out


def install_apps(port: str, zip_bytes: bytes, log, progress) -> None:
    from cps_proto import CpsSession
    from push_boot_logo import load_and_fit, to_rgb565

    z = zipfile.ZipFile(io.BytesIO(zip_bytes))
    names = z.namelist()

    def member(suffix: str) -> bytes | None:
        for n in names:
            if n.endswith(suffix):
                return z.read(n)
        return None

    apps = []
    for slot, app in enumerate(APP_SLOTS):
        data = member(f"apps/{app}.app")
        if data:
            apps.append((slot, app, data))
    logo = member("n8-bootlogo.png")
    if not apps:
        raise PruefFehler("Im Release-Paket sind keine Apps.")
    log("Verbinde mit dem Funkgerät (normal eingeschaltet, nicht im Flash-Modus) …")
    with CpsSession(port, reboot=True) as cps:
        for slot, app, data in apps:
            log(f"App {app} → Platz {slot} ({len(data)} Byte)")
            cps.push_app(slot, data, on_progress=progress)
        for slot in range(len(APP_SLOTS), SLOT_COUNT):
            log(f"Platz {slot} leeren")
            cps.push_app(slot, b"")
        if logo:
            log("N8-Startbild")
            tmp = cached("n8-bootlogo.png")
            tmp.write_bytes(logo)
            cps.push_logo(to_rgb565(load_and_fit(str(tmp), "cover")), on_progress=progress)
    log("Fertig – das Gerät startet neu.")


# ------------------------------------------------------------------------------------------------
# Fenster
# ------------------------------------------------------------------------------------------------
def run_gui(screenshot: str | None = None, editor: bool = False, editor_shot: str | None = None) -> None:
    import tkinter as tk
    import webbrowser
    from tkinter import filedialog, messagebox, ttk

    root = tk.Tk()
    root.title(f"N8-Flasher {VERSION} – Baofeng K5Plus")
    root.configure(bg=C["bg"])
    root.minsize(760, 600)
    try:
        root.iconphoto(True, tk.PhotoImage(file=str(RES / "n8-flasher-256.png")))
    except tk.TclError:
        pass

    icons: dict[str, tk.PhotoImage] = {}

    def ico(name: str, px: int = 28) -> tk.PhotoImage | str:
        key = f"{name}-{px}"
        if key not in icons:
            try:
                icons[key] = tk.PhotoImage(file=str(RES / "icons" / f"{key}.png"))
            except tk.TclError:
                return ""
        return icons[key]

    st = ttk.Style(root)
    st.theme_use("clam")
    font = ("Segoe UI", 10) if sys.platform == "win32" else ("DejaVu Sans", 10)
    bold = (font[0], 10, "bold")
    st.configure(".", background=C["card"], foreground=C["text"], font=font, fieldbackground=C["navy"],
                 bordercolor=C["line"], lightcolor=C["card"], darkcolor=C["card"], troughcolor=C["navy"])
    st.configure("Bg.TFrame", background=C["bg"])
    st.configure("Card.TFrame", background=C["card"])
    st.configure("TLabel", background=C["card"], foreground=C["text"])
    st.configure("Dim.TLabel", foreground=C["dim"])
    st.configure("Warn.TLabel", foreground=C["yellow"])
    st.configure("H.TLabel", font=(font[0], 12, "bold"))
    st.configure("Status.TLabel", background=C["bg"], foreground=C["dim"])
    for w in ("TRadiobutton", "TCheckbutton"):
        st.configure(w, background=C["card"], foreground=C["text"], indicatorbackground=C["navy"],
                     indicatorforeground=C["yellow"], focuscolor=C["card"])
        st.map(w, background=[("active", C["card"])], foreground=[("disabled", "#56608a")],
               indicatorbackground=[("selected", C["blue"]), ("disabled", C["card"])])
    st.configure("TButton", background=C["line"], foreground=C["text"], padding=(10, 6), borderwidth=0)
    st.map("TButton", background=[("active", "#33407a"), ("disabled", "#1a2246")],
           foreground=[("disabled", "#56608a")])
    st.configure("Accent.TButton", background=C["blue"], font=bold, padding=(16, 8))
    st.map("Accent.TButton", background=[("active", C["sky"]), ("disabled", "#1a2246")])
    st.configure("TCombobox", fieldbackground=C["navy"], background=C["line"], foreground=C["text"],
                 arrowcolor=C["text"], selectbackground=C["blue"])
    st.map("TCombobox", fieldbackground=[("readonly", C["navy"])], foreground=[("readonly", C["text"])])
    root.option_add("*TCombobox*Listbox.background", C["navy"])
    root.option_add("*TCombobox*Listbox.foreground", C["text"])
    root.option_add("*TCombobox*Listbox.selectBackground", C["blue"])
    st.configure("N8.Horizontal.TProgressbar", background=C["blue"], troughcolor=C["navy"],
                 bordercolor=C["line"], lightcolor=C["sky"], darkcolor=C["blue"])

    outer = ttk.Frame(root, style="Bg.TFrame", padding=(16, 12))
    outer.pack(fill="both", expand=True)

    try:
        # Banner passend zur Bildschirmhöhe, damit alles auch auf Laptops Platz hat
        sh = root.winfo_screenheight()
        if sh < 850:
            raise tk.TclError("kleiner Bildschirm – nur Schriftzug")
        name = "banner.png" if sh >= 1000 else "banner-klein.png"
        banner = tk.PhotoImage(file=str(RES / name))
        tk.Label(outer, image=banner, bg=C["bg"], bd=0).pack(pady=(0, 8))
        icons["banner"] = banner
    except tk.TclError:
        tk.Label(outer, text="N8 Flasher", bg=C["bg"], fg=C["text"], font=(font[0], 22, "bold")).pack()

    def card(parent, icon: str, title: str, sub: str = ""):
        f = ttk.Frame(parent, style="Card.TFrame", padding=(12, 10))
        head = ttk.Frame(f, style="Card.TFrame")
        head.pack(fill="x")
        ttk.Label(head, image=ico(icon, 44)).pack(side="left", padx=(0, 10))
        tt = ttk.Frame(head, style="Card.TFrame")
        tt.pack(side="left", fill="x")
        ttk.Label(tt, text=title, style="H.TLabel").pack(anchor="w")
        if sub:
            ttk.Label(tt, text=sub, style="Dim.TLabel").pack(anchor="w")
        body = ttk.Frame(f, style="Card.TFrame", padding=(54, 6, 0, 0))
        body.pack(fill="x")
        return f, body

    cols = ttk.Frame(outer, style="Bg.TFrame")
    cols.pack(fill="x")
    cols.columnconfigure(0, weight=1, uniform="c")
    cols.columnconfigure(1, weight=1, uniform="c")

    # 1 · Gerät -------------------------------------------------------------------------------
    c1, b1 = card(cols, "anschluss", "1 · Gerät", "Kabel und Platine")
    c1.grid(row=0, column=0, sticky="nsew", padx=(0, 6), pady=(0, 10))
    port_var = tk.StringVar()
    row = ttk.Frame(b1, style="Card.TFrame")
    row.pack(fill="x")
    port_box = ttk.Combobox(row, textvariable=port_var, state="readonly", width=26)
    port_box.pack(side="left", fill="x", expand=True)
    ttk.Button(row, image=ico("neu"), command=lambda: refresh_ports()).pack(side="left", padx=(6, 0))
    ttk.Button(row, image=ico("bluetooth"), command=lambda: scan_ble()).pack(side="left", padx=(4, 0))
    variant_var = tk.StringVar(value="")
    ttk.Label(b1, text="Platine (Taste 8 beim Einschalten):", style="Dim.TLabel").pack(anchor="w", pady=(8, 2))
    for v, info in VARIANTS.items():
        ttk.Radiobutton(b1, text=f"{v} – Anzeige „{info['anzeige']}“", value=v, variable=variant_var,
                        command=lambda: update()).pack(anchor="w")

    def how_to_check():
        messagebox.showinfo(
            "Platine prüfen",
            "1. Funkgerät ausschalten.\n2. Taste 8 gedrückt halten und einschalten.\n"
            "3. Anzeige ablesen:\n   • 5RHNRFB-YP07 → YP07\n   • 5RHNRF (ohne YP07) → NRF\n"
            "   • alles andere → NICHT flashen\n4. Ausschalten, ohne eine andere Taste zu drücken.",
            parent=root)

    brow = ttk.Frame(b1, style="Card.TFrame")
    brow.pack(anchor="w", pady=(6, 0))
    ttk.Button(brow, text=" Wie prüfe ich das?", image=ico("info"), compound="left",
               command=how_to_check).pack(side="left")
    btn_bletest = ttk.Button(brow, text=" Verbindung prüfen", image=ico("anschluss"), compound="left",
                             command=lambda: test_link())
    btn_bletest.pack(side="left", padx=(6, 0))
    btn_btflash = ttk.Button(brow, text=" Flashtest", image=ico("bluetooth"), compound="left",
                             command=lambda: test_bt_flash())
    btn_btflash.pack(side="left", padx=(6, 0))

    # 2 · Was aufspielen ----------------------------------------------------------------------
    c2, b2 = card(cols, "release", "2 · Was aufspielen?", "Neueste Version aus GitHub")
    c2.grid(row=0, column=1, sticky="nsew", padx=(6, 0), pady=(0, 10))
    src_var = tk.StringVar(value="n8")
    rel_var = tk.StringVar(value="Release wird gesucht …")
    file_var = tk.StringVar(value="")
    r_n8 = ttk.Radiobutton(b2, text=" Neueste N8-Firmware", image=ico("flashen"), compound="left",
                           value="n8", variable=src_var, command=lambda: update())
    r_n8.pack(anchor="w")
    rel_row = ttk.Frame(b2, style="Card.TFrame")
    rel_row.pack(anchor="w", fill="x", padx=(34, 0))
    ttk.Label(rel_row, textvariable=rel_var, style="Dim.TLabel").pack(side="left")
    btn_recheck = ttk.Button(rel_row, text=" Erneut prüfen", image=ico("neu"), compound="left",
                             command=lambda: load_release())
    btn_recheck.pack(side="left", padx=(8, 0))
    r_werk = {}
    for ver in STOCK:
        r_werk[ver] = ttk.Radiobutton(b2, text=f" Werks-Firmware NRF {ver} (Rückweg)", image=ico("werk"),
                                      compound="left", value=f"werk:{ver}", variable=src_var,
                                      command=lambda: update())
        r_werk[ver].pack(anchor="w", pady=(4, 0))
    r_file = ttk.Radiobutton(b2, text=" Eigene .BF-Datei …", image=ico("datei"), compound="left",
                             value="datei", variable=src_var, command=lambda: choose_file())
    r_file.pack(anchor="w", pady=(4, 0))
    ttk.Label(b2, textvariable=file_var, style="Dim.TLabel").pack(anchor="w", padx=(34, 0))

    # 3 · Sicherheit --------------------------------------------------------------------------
    c3, b3 = card(outer, "achtung", "3 · Sicherheit", "Erst alle Punkte bestätigen")
    c3.pack(fill="x", pady=(0, 10))
    checks = [tk.BooleanVar() for _ in range(3)]
    texts = [
        "Ich habe mit Taste 8 geprüft: Die Anzeige passt zur gewählten Platine.",
        "Meine Kanäle sind gesichert (unten bei 4 · Kanalliste oder mit CHIRP).",
        "Ich weiß: Flashen ist endgültig. Senden nur mit Amateurfunk-Zulassung (FLOCK = CE HAM).",
    ]
    for var, text in zip(checks, texts):
        ttk.Checkbutton(b3, text=text, variable=var, command=lambda: update()).pack(anchor="w")
    hint_var = tk.StringVar()
    ttk.Label(b3, textvariable=hint_var, style="Warn.TLabel", wraplength=760).pack(anchor="w", pady=(6, 0))

    # 4 · Kanalliste ---------------------------------------------------------------------------
    c4, b4 = card(outer, "kanaele", "4 · Kanalliste",
                  "Sichern und zurückspielen – als CHIRP-Datei (.img), Gerät normal eingeschaltet")
    c4.pack(fill="x", pady=(0, 10))
    fw_var = tk.StringVar(value="werk")
    krow = ttk.Frame(b4, style="Card.TFrame")
    krow.pack(fill="x")
    ttk.Label(krow, text="Auf dem Gerät läuft:", style="Dim.TLabel").pack(side="left")
    ttk.Radiobutton(krow, text="Werks-Firmware", value="werk", variable=fw_var).pack(side="left", padx=(8, 0))
    ttk.Radiobutton(krow, text="N8-K5Plus", value="n8", variable=fw_var).pack(side="left", padx=(8, 0))
    btn_csv = ttk.Button(krow, text=" Tabelle (CSV)", image=ico("tabelle"), compound="left",
                         command=lambda: start_csv())
    btn_csv.pack(side="right")
    btn_restore = ttk.Button(krow, text=" Zurückspielen", image=ico("zurueck"), compound="left",
                             command=lambda: start_restore())
    btn_restore.pack(side="right", padx=(0, 8))
    btn_backup = ttk.Button(krow, text=" Sichern", image=ico("sichern"), compound="left",
                            command=lambda: start_backup())
    btn_backup.pack(side="right", padx=(0, 8))
    btn_editor = ttk.Button(krow, text=" Kanal-Editor …", image=ico("kanaele"), compound="left",
                            command=lambda: open_cps())
    btn_editor.pack(side="right", padx=(0, 8))

    # Knöpfe, Fortschritt, Protokoll ----------------------------------------------------------
    bar = ttk.Frame(outer, style="Bg.TFrame")
    bar.pack(fill="x")
    btn_flash = ttk.Button(bar, text=" Flashen", image=ico("flashen"), compound="left",
                           style="Accent.TButton", command=lambda: start_flash())
    btn_flash.pack(side="left")
    btn_apps = ttk.Button(bar, text=" Apps + Startbild aufspielen", image=ico("apps"), compound="left",
                          command=lambda: start_apps())
    btn_apps.pack(side="left", padx=(8, 0))
    ttk.Button(bar, text="Handbuch", command=lambda: webbrowser.open(HANDBUCH_URL)).pack(side="right")
    ttk.Button(bar, text="Releases", command=lambda: webbrowser.open(RELEASES_URL)).pack(side="right", padx=(0, 8))

    prog = ttk.Progressbar(outer, style="N8.Horizontal.TProgressbar", maximum=100)
    prog.pack(fill="x", pady=(10, 4))
    status_var = tk.StringVar(value="Bereit.")
    status_row = ttk.Frame(outer, style="Bg.TFrame")
    status_row.pack(fill="x")
    status_icon = ttk.Label(status_row, image=ico("info"), style="Status.TLabel")
    status_icon.pack(side="left")
    ttk.Label(status_row, textvariable=status_var, style="Status.TLabel").pack(side="left", padx=(6, 0))
    logbox = tk.Text(outer, height=5 if root.winfo_screenheight() >= 1000 else 3, bg=C["navy"], fg=C["dim"], insertbackground=C["text"], bd=0,
                     highlightthickness=1, highlightbackground=C["line"], font=("Consolas", 9)
                     if sys.platform == "win32" else ("DejaVu Sans Mono", 9), wrap="word")
    logbox.pack(fill="both", expand=True, pady=(6, 0))
    tk.Label(outer, text="N8-K5Plus · GPL v3 · Flashen auf eigene Verantwortung", bg=C["bg"], fg="#56608a",
             font=(font[0], 8)).pack(anchor="e", pady=(4, 0))

    # Zustand ---------------------------------------------------------------------------------
    state = {"release": None, "busy": False, "file": None}
    events: queue.Queue = queue.Queue()

    def log(msg: str) -> None:
        events.put(("log", msg))

    def progress(done: int, total: int) -> None:
        events.put(("prog", done * 100 // max(total, 1)))

    def pump() -> None:
        try:
            while True:
                kind, val = events.get_nowait()
                if kind == "log":
                    logbox.insert("end", val + "\n")
                    logbox.see("end")
                elif kind == "prog":
                    prog["value"] = val
                elif kind == "status":
                    text, icon = val
                    status_var.set(text)
                    status_icon.configure(image=ico(icon))
                elif kind == "call":
                    val()
        except queue.Empty:
            pass
        root.after(80, pump)

    def set_status(text: str, icon: str = "info") -> None:
        events.put(("status", (text, icon)))

    def update() -> None:
        v = variant_var.get()
        rel = state["release"]
        nrf = v == "NRF"
        for rb in r_werk.values():
            rb.state(["!disabled"] if nrf else ["disabled"])
        if not nrf and src_var.get().startswith("werk"):
            src_var.set("n8")
        if rel is None:
            pass
        elif v:
            a = pick_asset(rel, VARIANTS[v]["asset"])
            rel_var.set(f"{rel['tag']} · {a[0]}" if a else f"{rel['tag']} · keine Datei für {v}")
        else:
            rel_var.set(f"{rel['tag']} · erst Platine wählen")
        hint = ""
        if not v:
            hint = "Platine wählen."
        elif v == "YP07":
            hint = "Für YP07 ist keine Werks-Firmware bekannt – es gibt keinen Weg zurück."
        elif src_var.get() == "n8":
            hint = "NRF-Fassung ist experimentell. Erster Test nur mit LOW in eine Dummy-Load (Handbuch 4.6)."
        else:
            hint = "Rückweg zur Werks-Firmware ist noch nicht an einem Gerät erprobt (Handbuch 4.7)."
        is_bt = n8_ble.is_ble(port_var.get())
        ble_block = is_bt and state.get("bt_ok") != port_var.get() and os.environ.get("N8_BLE_FLASH") != "1"
        if ble_block:
            hint = ("Bluetooth: erst „Flashtest“ (Gerät im Flash-Modus, schreibt nichts). Der Bootloader verträgt "
                    "keine Funkpausen über 10 ms – nur wenn alle Testpakete heil ankommen, wird Flashen freigegeben.")
        elif is_bt:
            hint = ("Bluetooth-Flashtest bestanden. Trotzdem experimentell: USB-Kabel als Rückweg bereithalten. " + hint)
        btn_btflash.state(["!disabled"] if is_bt and not state["busy"] else ["disabled"])
        btn_bletest.state(["!disabled"] if port_var.get() and not state["busy"] else ["disabled"])
        hint_var.set(hint)
        ready = bool(port_var.get() and v and all(c.get() for c in checks)) and not state["busy"]
        if (src_var.get() == "datei" and not state["file"]) or ble_block:
            ready = False
        btn_flash.state(["!disabled"] if ready else ["disabled"])
        btn_apps.state(["!disabled"] if port_var.get() and rel and not state["busy"] else ["disabled"])
        for b in (btn_backup, btn_restore):
            b.state(["!disabled"] if port_var.get() and not state["busy"] else ["disabled"])
        btn_csv.state(["disabled"] if state["busy"] else ["!disabled"])

    def refresh_ports() -> None:
        try:
            ports = list_ports()
        except Exception as e:  # noqa: BLE001
            ports = []
            log(f"Anschlüsse nicht lesbar: {e}")
        ports = ports + state.get("ble", [])
        port_box["values"] = [f"{d}  {desc}".strip() for d, desc in ports]
        if ports and not port_var.get():
            port_box.current(0)
        if not ports:
            port_var.set("")
            set_status("Kein Anschluss gefunden – Kabel einstecken und ↻ drücken.", "achtung")
        update()

    port_box.bind("<<ComboboxSelected>>", lambda e: update())

    def scan_ble() -> None:
        set_status("Suche Bluetooth-Adapter (TIDRADIO TD-BL-1) …", "bluetooth")

        def work():
            found = n8_ble.scan()
            state["ble"] = [(f"ble:{a}", f"{n or 'ohne Namen'} (Bluetooth)") for a, n in found]
            log(f"Bluetooth: {len(found)} Geräte gefunden" + "".join(f"\n  ble:{a}  {n}" for a, n in found[:8]))
            tid = [a for a, n in found if any(h in n.upper() for h in n8_ble.NAME_HINTS)]

            def apply():
                refresh_ports()
                if tid:
                    port_var.set(f"ble:{tid[0]}  " + dict(found)[tid[0]] + " (Bluetooth)")
                    update()

            events.put(("call", apply))
            set_status("TIDRADIO-Adapter gefunden – jetzt „Bluetooth testen“." if tid
                       else "Kein TIDRADIO-Adapter gefunden. Adapter eingeschaltet und am Funkgerät?",
                       "ok" if tid else "achtung")

        worker(work)

    def test_link() -> None:
        port = port_name()
        if not messagebox.askokcancel(
                "Verbindung prüfen",
                "Gerät normal einschalten (nicht im Flash-Modus).\n\nDer Flasher meldet sich einmal wie CHIRP "
                "(Werks-Firmware) und einmal wie N8-K5Plus an und zeigt, wer antwortet. Es wird nichts gelesen "
                "oder geschrieben. Zeigt das Gerät danach „PC“ o. Ä., einfach aus- und wieder einschalten.",
                parent=root):
            return

        def work():
            if n8_ble.is_ble(port):
                set_status("Verbinde mit dem Adapter …", "bluetooth")
                log(n8_ble.info(port[len(n8_ble.PREFIX):]))
            set_status("Prüfe die Verbindung zum Funkgerät …", "anschluss")
            log(f"Verbindung prüfen über {port}:")
            who = kanaele.probe(port, log)
            if who:
                fw_var_set = {"werk": "werk", "n8": "n8"}[who]
                events.put(("call", lambda: fw_var.set(fw_var_set)))
                set_status(("Werks-Firmware" if who == "werk" else "N8-K5Plus") +
                           " antwortet – die Verbindung reicht Daten mit 115200 Baud durch" +
                           (", Datenkanal gemerkt." if n8_ble.is_ble(port) else "."), "ok")
            elif n8_ble.is_ble(port):
                set_status("Kein Datenkanal des Adapters liefert eine gültige Antwort – bitte mit Kabel arbeiten "
                           "und das Protokoll schicken.", "achtung")
            else:
                set_status("Keine gültige Antwort – Einzelheiten im Protokoll.", "achtung")

        worker(work)

    def test_bt_flash() -> None:
        port, full = port_name(), port_var.get()
        if not messagebox.askokcancel(
                "Bluetooth-Flashtest",
                "1. Funkgerät ausschalten, Adapter eingesteckt lassen.\n"
                "2. Beide Seitentasten halten und einschalten – das Display bleibt dunkel (Flash-Modus).\n\n"
                "Der Flasher schickt dann 8 Testpakete in voller Größe mit einem Befehl, den der Bootloader nicht "
                "kennt. Er prüft sie und verwirft sie – es wird NICHTS geschrieben. Danach Gerät aus- und "
                "wieder einschalten.", parent=root):
            return

        def work():
            set_status("Bluetooth-Flashtest läuft – es wird nichts geschrieben …", "bluetooth")
            log(f"Bluetooth-Flashtest über {port}:")
            good, total = bootloader.bt_flash_test(port, log)
            if good >= min(total, bootloader.BT_TEST_MIN_GOOD):
                state["bt_ok"] = full
                set_status(f"Flashtest bestanden ({good}/{total}). Flashen per Bluetooth ist freigegeben – "
                           "USB-Kabel trotzdem als Rückweg bereithalten.", "ok")
            else:
                state["bt_ok"] = None
                set_status(f"Flashtest nicht bestanden ({good}/{total} heil). Zum Flashen das USB-Kabel nehmen. "
                           "Gerät aus- und wieder einschalten.", "achtung")
            events.put(("call", update))

        worker(work)

    def port_name() -> str:
        return port_var.get().split()[0]

    def choose_file() -> None:
        path = filedialog.askopenfilename(parent=root, title=".BF-Datei wählen",
                                          filetypes=[("Baofeng-Firmware", "*.BF *.bf"), ("Alle Dateien", "*.*")])
        if path:
            state["file"] = Path(path)
            file_var.set(Path(path).name)
        elif not state["file"]:
            src_var.set("n8")
        update()

    def load_release() -> None:
        if state.get("checking"):
            return
        state["checking"] = True
        btn_recheck.state(["disabled"])
        rel_var.set("Release wird gesucht …")
        set_status("GitHub wird geprüft …", "release")

        def work():
            try:
                rel = latest_release()
                state["release"] = rel
                log(f"Neuestes Release: {rel['tag']} ({rel['url']})")
                if VERSION != "dev" and rel["tag"] != VERSION:
                    log(f"Hinweis: Es gibt einen neueren N8-Flasher ({rel['tag']}) unter Releases.")
                set_status(f"Neuestes Release {rel['tag']} gefunden.", "ok")
            except Exception as e:  # noqa: BLE001
                state["release"] = None
                rel_var.set("GitHub nicht erreichbar – eigene Datei geht trotzdem")
                log(f"GitHub-Prüfung fehlgeschlagen: {e}")
                if "CERTIFICATE_VERIFY_FAILED" in str(e):
                    log("Zertifikate geladen aus: " + (", ".join(ssl_context().n8_sources) or "nur Standard") +
                        " – Paket ca-certificates installiert? Sonst SSL_CERT_FILE setzen.")
                set_status(f"Release nicht geladen: {e}", "achtung")
            finally:
                state["checking"] = False
                events.put(("call", lambda: btn_recheck.state(["!disabled"])))
            events.put(("call", update))

        threading.Thread(target=work, daemon=True).start()

    def busy(on: bool) -> None:
        state["busy"] = on
        events.put(("call", update))

    def worker(fn) -> None:
        def run():
            busy(True)
            try:
                fn()
            except bootloader.serial.SerialException as e:
                log(f"Anschluss-Fehler: {e}")
                set_status("Anschluss nicht nutzbar – richtiger Anschluss? Kabel fest?", "achtung")
            except PruefFehler as e:
                log(f"Abgebrochen, nichts geschrieben: {e}")
                set_status(f"Nichts geschrieben: {e}", "achtung")
            except Exception as e:  # noqa: BLE001
                log("".join(traceback.format_exception_only(type(e), e)).strip())
                set_status(f"Fehler: {e}", "achtung")
            finally:
                busy(False)

        threading.Thread(target=run, daemon=True).start()

    def prepare() -> tuple[bytes, str, str]:
        """Holt und prüft die gewählte Datei. Gibt (bf, beschreibung, art) zurück."""
        v, src = variant_var.get(), src_var.get()
        if src == "n8":
            rel = state["release"] or latest_release()
            a = pick_asset(rel, VARIANTS[v]["asset"])
            if not a:
                raise PruefFehler(f"Release {rel['tag']} hat keine Datei für Platine {v}.")
            bf = fetch(a[0], a[1], log, progress)
            return bf, check_image(bf, "n8", v), f"{a[0]} ({rel['tag']})"
        if src.startswith("werk:"):
            name, sha = STOCK[src.split(":", 1)[1]]
            bf = fetch(name, STOCK_BASE + name, log, progress)
            try:
                desc = check_image(bf, "werk", v, sha)
            except PruefFehler:
                cached(name).unlink(missing_ok=True)
                raise
            return bf, desc, name
        path = state["file"]
        bf = Path(path).read_bytes()
        return bf, check_image(bf, "datei", v), Path(path).name

    def start_flash() -> None:
        port, v, src = port_name(), variant_var.get(), src_var.get()
        set_status("Datei wird geholt und geprüft …", "release")
        prog["value"] = 0

        def step1():
            bf, desc, label = prepare()
            log(f"Geprüft: {label} – {desc}")
            events.put(("call", lambda: confirm(bf, desc, label, port, v, src)))

        worker(step1)

    def confirm(bf: bytes, desc: str, label: str, port: str, v: str, src: str) -> None:
        werk = src.startswith("werk")
        text = (f"Platine: {v}\nDatei: {label}\n{desc}\nAnschluss: {port}\n\n"
                + ("Danach läuft wieder die Werks-Firmware. Kanäle anschließend mit CHIRP zurückspielen.\n\n"
                   if werk else "")
                + ("ACHTUNG: Übertragung per Bluetooth (TD-BL-1) – experimentell, ungeprüft. "
                   "Bei Abbruch mit Kabel neu flashen.\n\n" if n8_ble.is_ble(port) else "")
                + "Flashen ist endgültig. Jetzt schreiben?")
        if not messagebox.askyesno("Wirklich flashen?", text, icon="warning", parent=root):
            set_status("Abgebrochen – nichts geschrieben.", "info")
            return
        if not messagebox.askokcancel(
                "Flash-Modus",
                "1. Funkgerät ausschalten, Kabel eingesteckt lassen.\n"
                "2. Beide kleinen Seitentasten (unter der PTT) gedrückt halten.\n"
                "3. Einschalten – das Display bleibt dunkel.\n\n"
                "Dann OK drücken. Während des Schreibens Kabel und Gerät nicht berühren.", parent=root):
            set_status("Abgebrochen – nichts geschrieben.", "info")
            return
        tmp = cached("zu-flashen.BF")
        tmp.write_bytes(bf)

        def step2():
            set_status("Schreibe Firmware … nicht berühren!", "flashen")
            bootloader.flash(str(tmp), port, log=log, progress=progress)
            if werk:
                set_status("Werks-Firmware ist drauf. Kanäle unter 4 · Kanalliste zurückspielen.", "ok")
            else:
                set_status("Firmware ist drauf. Jetzt fehlen noch die Apps (Menü, Einstellungen, FM …).", "ok")
                # N8: ohne Apps zeigt das Menü nur EMPTY – gleich anbieten, sie aufzuspielen
                if ask_main("Apps aufspielen",
                            "Die Firmware ist drauf. Ohne Apps zeigt das N8-Menü nur EMPTY, und Einstellungen, "
                            "FM-Radio und Suchlauf fehlen.\n\nGerät jetzt normal einschalten (nicht im Flash-Modus), "
                            "Bereitschaftsanzeige abwarten, dann OK – die Apps und das Startbild werden aufgespielt."):
                    rel = state["release"] or latest_release()
                    a = pick_asset(rel, ZIP_ASSET)
                    if not a:
                        raise PruefFehler(f"Release {rel['tag']} hat kein Paket mit Apps.")
                    set_status("Apps werden aufgespielt …", "apps")
                    install_apps(port, fetch(a[0], a[1], log, progress), log, progress)
                    set_status("Firmware, Apps und Startbild sind drauf.", "ok")
                else:
                    set_status("Firmware ist drauf. Gerät normal starten, dann „Apps + Startbild aufspielen“.", "ok")

        worker(step2)

    def ask_main(title: str, text: str) -> bool:
        """Rückfrage aus dem Hintergrund-Ablauf im Fenster stellen und auf die Antwort warten."""
        answer = {}
        done = threading.Event()

        def ask():
            answer["ok"] = messagebox.askokcancel(title, text, parent=root)
            done.set()

        events.put(("call", ask))
        done.wait()
        return answer["ok"]

    def fw_text() -> str:
        return "Werks-Firmware" if fw_var.get() == "werk" else "N8-K5Plus"

    def start_backup() -> None:
        port, fw = port_name(), fw_var.get()
        stamp = time.strftime("%Y%m%d-%H%M")
        path = filedialog.asksaveasfilename(
            parent=root, title="Kanalliste sichern als …", defaultextension=".img",
            initialfile=f"K5Plus-Kanaele-{stamp}.img", initialdir=str(Path.home()),
            filetypes=[("CHIRP-Datei", "*.img"), ("Alle Dateien", "*")])
        if not path:
            return
        if not messagebox.askokcancel(
                "Kanalliste sichern",
                f"Gerät mit {fw_text()} normal einschalten (nicht im Flash-Modus), Kabel bzw. Adapter "
                "anschließen. Dann OK.\n\nDas Sichern liest nur – am Gerät wird nichts verändert.", parent=root):
            return
        prog["value"] = 0

        def work():
            set_status(f"Kanalliste wird gelesen ({fw_text()}) …", "sichern")
            img = kanaele.backup(port, fw, progress)
            Path(path).write_bytes(img)
            mem, _ = kanaele.parse_img(img)
            csv_path = Path(path).with_suffix(".csv")
            csv_path.write_text(kanaele.to_csv(mem), encoding="utf-8")
            log(f"Gesichert: {path} ({kanaele.used(mem)} belegte Kanäle), Tabelle: {csv_path.name}")
            for line in kanaele.summary(mem):
                log(line)
            set_status(f"Kanalliste gesichert: {kanaele.used(mem)} Kanäle in {Path(path).name}", "ok")

        worker(work)

    def start_restore() -> None:
        port, fw = port_name(), fw_var.get()
        path = filedialog.askopenfilename(
            parent=root, title="Sicherung zum Zurückspielen wählen", initialdir=str(Path.home()),
            filetypes=[("CHIRP-Datei", "*.img"), ("Alle Dateien", "*")])
        if not path:
            return
        try:
            mem, meta = kanaele.parse_img(Path(path).read_bytes())
        except (OSError, kanaele.KanalFehler) as e:
            messagebox.showerror("Kanalliste", str(e), parent=root)
            return
        n = kanaele.used(mem)
        herkunft = {"werk": "Werks-Firmware", "n8": "N8-K5Plus"}.get(meta.get("n8_quelle"), "CHIRP")
        if not messagebox.askyesno(
                "Kanalliste zurückspielen?",
                f"{Path(path).name}\n{n} belegte Kanäle (gesichert mit {herkunft})\n\n"
                f"Alle 1000 Speicherplätze im Gerät ({fw_text()}) werden durch die Sicherung ersetzt. "
                "Einstellungen des Geräts bleiben, wie sie sind.\n\n"
                "Gerät normal einschalten (nicht im Flash-Modus). Weiter?", icon="warning", parent=root):
            return
        prog["value"] = 0

        def between():
            if not ask_main("Gerät neu starten",
                            "Einstellungen sind gelesen.\n\nGerät jetzt aus- und wieder einschalten "
                            "(normal, nicht im Flash-Modus), dann OK – danach wird die Kanalliste geschrieben."):
                raise kanaele.KanalFehler("Abgebrochen – nichts geschrieben.")

        def work():
            set_status(f"Kanalliste wird zurückgespielt ({fw_text()}) …", "zurueck")
            kanaele.restore(port, fw, Path(path).read_bytes(), progress, log, between)
            set_status(f"Kanalliste ist zurück: {n} Kanäle.", "ok")

        worker(work)

    def start_csv() -> None:
        path = filedialog.askopenfilename(
            parent=root, title="CHIRP-Datei als Tabelle speichern", initialdir=str(Path.home()),
            filetypes=[("CHIRP-Datei", "*.img"), ("Alle Dateien", "*")])
        if not path:
            return
        try:
            mem, _ = kanaele.parse_img(Path(path).read_bytes())
            out = Path(path).with_suffix(".csv")
            out.write_text(kanaele.to_csv(mem), encoding="utf-8")
        except (OSError, kanaele.KanalFehler) as e:
            messagebox.showerror("Kanalliste", str(e), parent=root)
            return
        log(f"Tabelle geschrieben: {out} ({kanaele.used(mem)} Kanäle, CSV-Format von CHIRP)")
        set_status(f"Tabelle {out.name} geschrieben.", "tabelle")

    def open_cps(demo: bool = False, shot: str | None = None) -> None:
        import cps_editor

        cps_editor.open_editor(root, C, ico, font=font, get_port=lambda: (port_var.get().split() or [""])[0], fw_var=fw_var, ssl_ctx=ssl_context,
                               cache=CACHE, log=log, demo=demo, screenshot=shot)

    def start_apps() -> None:
        port = port_name()
        if not messagebox.askokcancel(
                "Apps + Startbild",
                "Nur mit N8-Firmware auf dem Gerät.\n\nGerät normal einschalten (nicht im Flash-Modus) und warten, "
                "bis die Bereitschaftsanzeige erscheint. Dann OK.", parent=root):
            return
        prog["value"] = 0

        def work():
            rel = state["release"] or latest_release()
            a = pick_asset(rel, ZIP_ASSET)
            if not a:
                raise PruefFehler(f"Release {rel['tag']} hat kein Paket mit Apps.")
            set_status("Apps werden aufgespielt …", "apps")
            install_apps(port, fetch(a[0], a[1], log, progress), log, progress)
            set_status("Apps und Startbild sind drauf.", "ok")

        worker(work)

    log(f"N8-Flasher {VERSION} · Zwischenspeicher: {CACHE}")
    refresh_ports()
    if not (screenshot and os.environ.get("N8_FLASHER_DEMO")):
        load_release()
    update()
    pump()

    if editor or editor_shot:
        root.after(300, lambda: open_cps(bool(editor_shot), editor_shot))

    if screenshot:
        def shot():
            from PIL import ImageGrab

            root.update()
            x, y = root.winfo_rootx(), root.winfo_rooty()
            w, h = root.winfo_width(), root.winfo_height()
            ImageGrab.grab(bbox=(x, y, x + w, y + h), xdisplay=os.environ.get("DISPLAY")).save(screenshot)
            root.destroy()

        demo = os.environ.get("N8_FLASHER_DEMO", "")
        if demo:
            variant_var.set("NRF")
            port_box["values"] = ["COM3  USB-SERIAL CH340"]
            port_var.set("COM3  USB-SERIAL CH340")
            for c in checks:
                c.set(True)
            state["release"] = {"tag": demo, "url": "", "assets": {f"N8-K5Plus-NRF-{demo}.BF": "",
                                                                   f"N8-K5Plus-{demo}.zip": ""}}
            status_var.set(f"Neuestes Release {demo} gefunden.")
            status_icon.configure(image=ico("ok"))
            logbox.delete("1.0", "end")
            logbox.insert("end", f"N8-Flasher {demo}\nNeuestes Release: {demo}\n")
            update()
        root.after(1500, shot)
    root.mainloop()


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="N8-Flasher für das Baofeng K5Plus")
    ap.add_argument("--screenshot", help=argparse.SUPPRESS)
    ap.add_argument("--screenshot-editor", help=argparse.SUPPRESS)
    ap.add_argument("--editor", action="store_true", help="gleich den Kanal-Editor öffnen")
    ap.add_argument("--pruefen", metavar="DATEI.BF", help="nur eine .BF-Datei prüfen (ohne Fenster)")
    ap.add_argument("--platine", choices=list(VARIANTS), default="YP07")
    args = ap.parse_args()
    if args.pruefen:
        bf = Path(args.pruefen).read_bytes()
        try:
            print(check_image(bf, "datei", args.platine))
        except PruefFehler as e:
            print(f"passt nicht: {e}")
            return 1
        return 0
    run_gui(args.screenshot, args.editor, args.screenshot_editor)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
