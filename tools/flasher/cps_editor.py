"""N8-CPS – Kanallisten-Editor im N8-Flasher (Fenster). Die Logik steckt in tools/n8_cps.py.

Öffnet ein eigenes Fenster mit der Kanaltabelle (1000 Plätze), einem Bearbeitungsfeld und vier Seiten:
Frequenzlisten (Vorlagen), Bandlisten (Bandplan und Raster), Relais (analog FM aus OpenStreetMap,
repeatermap.de oder einer Tabelle) und Prüfen. Lesen und Schreiben am Gerät nutzt die Kanalsicherung
(n8_kanaele.py) – für Werks-Firmware und N8-K5Plus.
"""
from __future__ import annotations

import json
import queue
import threading
import time
import traceback
from pathlib import Path

import n8_cps as P
import n8_kanaele as kanaele

TONE_SHOW = ["aus"] + P.TONES[1:]
BOOL = ("ja", "nein")
STEPS_KHZ = ("2.5", "5", "6.25", "8.333", "10", "12.5", "20", "25", "50", "100")
NAME_STYLES = {"Rufzeichen": "call", "Rufzeichen + Ort": "call+ort", "Ort": "ort"}


def _tone_show(t: str) -> str:
    return t or "aus"


def _tone_take(t: str) -> str:
    return "" if t.strip().lower() in ("aus", "") else P.norm_tone(t)


def open_editor(root, C: dict, ico, *, font=("DejaVu Sans", 10), get_port=None, fw_var=None, ssl_ctx=None,
                cache: Path | None = None, log=None, demo: bool = False, screenshot: str | None = None):
    import tkinter as tk
    from tkinter import filedialog, messagebox, ttk

    win = tk.Toplevel(root)
    win.title("N8-CPS – Kanalliste Baofeng K5Plus")
    win.configure(bg=C["bg"])
    win.geometry("1440x880")
    win.minsize(1080, 680)

    st = ttk.Style(win)
    mono = ("Consolas", 10) if font[0] == "Segoe UI" else ("DejaVu Sans Mono", 9)
    st.configure("CPS.Treeview", background=C["navy"], fieldbackground=C["navy"], foreground=C["text"],
                 rowheight=22, borderwidth=0)
    st.map("CPS.Treeview", background=[("selected", C["blue"])], foreground=[("selected", "#ffffff")])
    st.configure("CPS.Treeview.Heading", background=C["line"], foreground=C["text"], relief="flat",
                 font=(font[0], 9, "bold"))
    st.map("CPS.Treeview.Heading", background=[("active", "#33407a")])
    st.configure("TNotebook", background=C["bg"], borderwidth=0)
    st.configure("TNotebook.Tab", background=C["line"], foreground=C["dim"], padding=(12, 6))
    st.map("TNotebook.Tab", background=[("selected", C["card"])], foreground=[("selected", C["text"])])
    st.configure("TEntry", fieldbackground=C["navy"], foreground=C["text"], insertcolor=C["text"])
    st.configure("TSpinbox", fieldbackground=C["navy"], foreground=C["text"], arrowcolor=C["text"],
                 background=C["line"])
    st.configure("Small.TButton", padding=(6, 3))
    st.configure("Tool.TButton", padding=(8, 4))
    st.configure("ToolAccent.TButton", padding=(10, 4), background=C["blue"], font=(font[0], font[1], "bold"))
    st.map("ToolAccent.TButton", background=[("active", C["sky"]), ("disabled", "#1a2246")])
    st.configure("TPanedwindow", background=C["bg"])

    cfg_path = (cache or Path.home() / ".n8-k5plus-flasher") / "cps.json"
    try:
        cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        cfg = {}

    def save_cfg() -> None:
        try:
            cfg_path.parent.mkdir(parents=True, exist_ok=True)
            cfg_path.write_text(json.dumps(cfg, indent=1), encoding="utf-8")
        except OSError:
            pass

    state = {"cp": P.Codeplug(layout=fw_var.get() if fw_var else "n8"), "path": None, "dirty": False,
             "undo": [], "redo": [], "clip": [], "reps": [], "busy": False}
    events: queue.Queue = queue.Queue()

    # ===== Werkzeugleiste ======================================================================
    top = ttk.Frame(win, style="Bg.TFrame", padding=(12, 10, 12, 4))
    top.pack(fill="x")

    def tbtn(parent, text, icon, cmd, **kw):
        kw.setdefault("style", "Tool.TButton")
        b = ttk.Button(parent, text=f" {text}" if icon else text, image=ico(icon) if icon else "", compound="left",
                       command=cmd, **kw)
        b.pack(side="left", padx=(0, 6))
        return b

    tbtn(top, "Neu", "neu", lambda: new_file())
    tbtn(top, "Öffnen", "datei", lambda: open_file())
    tbtn(top, "Speichern", "sichern", lambda: save_file())
    tbtn(top, "CSV", "tabelle", lambda: csv_menu())
    ttk.Separator(top, orient="vertical").pack(side="left", fill="y", padx=6)
    b_read = tbtn(top, "Vom Gerät lesen", "anschluss", lambda: read_device())
    b_write = tbtn(top, "Aufs Gerät schreiben", "zurueck", lambda: write_device(), style="ToolAccent.TButton")
    ttk.Separator(top, orient="vertical").pack(side="left", fill="y", padx=6)
    tbtn(top, "↶ Zurück", "", lambda: undo())
    tbtn(top, "↷ Wieder", "", lambda: redo())
    layout_var = tk.StringVar(value=state["cp"].layout)
    info_row = ttk.Frame(win, style="Bg.TFrame", padding=(14, 0, 12, 0))
    info_row.pack(fill="x")
    lf = ttk.Frame(info_row, style="Bg.TFrame")
    lf.pack(side="right")
    tk.Label(lf, text="Firmware:", bg=C["bg"], fg=C["dim"], font=font).pack(side="left", padx=(0, 4))
    for k, t in P.LAYOUTS.items():
        tk.Radiobutton(lf, text=t, value=k, variable=layout_var, command=lambda: change_layout(),
                       bg=C["bg"], fg=C["text"], selectcolor=C["navy"], activebackground=C["bg"],
                       activeforeground=C["text"], highlightthickness=0, font=font).pack(side="left")
    file_var = tk.StringVar(value="Neue Kanalliste")
    tk.Label(info_row, textvariable=file_var, bg=C["bg"], fg=C["dim"], font=(font[0], 9), anchor="w").pack(
        side="left")

    pane = ttk.Panedwindow(win, orient="horizontal")
    pane.pack(fill="both", expand=True, padx=12, pady=(4, 0))

    # ===== Tabelle =============================================================================
    left = ttk.Frame(pane, style="Card.TFrame", padding=8)
    pane.add(left, weight=3)
    srow = ttk.Frame(left, style="Card.TFrame")
    srow.pack(fill="x", pady=(0, 6))
    ttk.Label(srow, image=ico("kanaele")).pack(side="left")
    ttk.Label(srow, text="Kanäle", style="H.TLabel").pack(side="left", padx=(6, 12))
    ttk.Label(srow, text="Suchen:", style="Dim.TLabel").pack(side="left")
    find_var = tk.StringVar()
    find = ttk.Entry(srow, textvariable=find_var, width=18)
    find.pack(side="left", padx=(4, 10))
    empty_var = tk.BooleanVar(value=False)
    ttk.Checkbutton(srow, text="Leere Plätze zeigen", variable=empty_var, command=lambda: refresh()).pack(side="left")
    count_var = tk.StringVar()
    ttk.Label(srow, textvariable=count_var, style="Dim.TLabel").pack(side="right")

    cols = [("nr", "Nr", 46, "e"), ("name", "Name", 110, "w"), ("rx", "RX MHz", 90, "e"),
            ("dup", "Ablage", 100, "w"), ("tx", "TX MHz", 90, "e"), ("ttx", "Ton TX", 64, "w"),
            ("trx", "Ton RX", 64, "w"), ("pw", "Leist.", 50, "w"), ("bw", "Breite", 52, "w"),
            ("scan", "Scan", 40, "w"), ("band", "Band", 115, "w"), ("hint", "Hinweis", 160, "w")]
    tf = ttk.Frame(left, style="Card.TFrame")
    tf.pack(fill="both", expand=True)
    tree = ttk.Treeview(tf, columns=[c[0] for c in cols], show="headings", style="CPS.Treeview",
                        selectmode="extended")
    for key, text, w, anchor in cols:
        tree.heading(key, text=text, command=lambda k=key: sort_by(k))
        tree.column(key, width=w, anchor=anchor, stretch=key in ("hint", "name"))
    vs = ttk.Scrollbar(tf, orient="vertical", command=tree.yview)
    tree.configure(yscrollcommand=vs.set)
    tree.pack(side="left", fill="both", expand=True)
    vs.pack(side="right", fill="y")
    tree.tag_configure("warn", foreground=C["orange"])
    tree.tag_configure("rx", foreground=C["sky"])
    tree.tag_configure("empty", foreground="#56608a")
    tree.tag_configure("odd", background="#101836")

    ops = ttk.Frame(left, style="Card.TFrame")
    ops.pack(fill="x", pady=(6, 0))
    for text, cmd in (("Neu", lambda: new_channel()), ("Löschen", lambda: delete_sel()),
                      ("▲", lambda: move(-1)), ("▼", lambda: move(1)), ("Kopieren", lambda: copy_sel()),
                      ("Einfügen", lambda: paste()), ("Sortieren …", lambda: sort_menu()),
                      ("Lücken schließen", lambda: compact()), ("Doppelte", lambda: select_dupes())):
        ttk.Button(ops, text=text, style="Small.TButton", width=-len(text), command=cmd).pack(side="left",
                                                                                           padx=(0, 4))

    # ----- Bearbeiten --------------------------------------------------------------------------
    ed = ttk.Frame(left, style="Card.TFrame", padding=(0, 10, 0, 0))
    ed.pack(fill="x")
    ed_title = tk.StringVar(value="Kanal bearbeiten")
    ttk.Label(ed, textvariable=ed_title, style="H.TLabel").grid(row=0, column=0, columnspan=8, sticky="w",
                                                                pady=(0, 4))
    fv = {k: tk.StringVar() for k in ("name", "rx", "dup", "off", "ttx", "trx", "pw", "bw", "scan", "bcl",
                                      "ptt", "scr", "comment")}
    off_label = tk.StringVar(value="Ablage MHz")

    def field(r, c, label, key, kind="entry", values=(), width=12, textvar=None):
        ttk.Label(ed, text=label, textvariable=textvar, style="Dim.TLabel").grid(row=r, column=c, sticky="w",
                                                                                padx=(0, 4), pady=2)
        if kind == "entry":
            w = ttk.Entry(ed, textvariable=fv[key], width=width)
        else:
            w = ttk.Combobox(ed, textvariable=fv[key], values=list(values), width=width - 2,
                             state="readonly" if kind == "list" else "normal")
        w.grid(row=r, column=c + 1, sticky="we", padx=(0, 12), pady=2)
        return w

    field(1, 0, "Name", "name", width=14)
    field(1, 2, "RX MHz", "rx")
    dup_box = field(1, 4, "Ablage", "dup", "list", [""] + list(P.DUPLEX_TEXT.values()), 14)
    field(1, 6, "", "off", textvar=off_label)
    field(2, 0, "Ton TX", "ttx", "combo", [""] + TONE_SHOW, 14)
    field(2, 2, "Ton RX", "trx", "combo", [""] + TONE_SHOW)
    field(2, 4, "Leistung", "pw", "list", [""] + [P.POWER_TEXT[p] for p in P.POWER], 14)
    field(2, 6, "Breite", "bw", "list", ["", "Breit 25 kHz", "Schmal 12,5 kHz"])
    field(3, 0, "Suchlauf", "scan", "list", ("",) + BOOL, 14)
    field(3, 2, "Sperre belegt", "bcl", "list", ("",) + BOOL)
    field(3, 4, "PTT-ID", "ptt", "list", ("",) + P.PTTID, 14)
    scr_box = field(3, 6, "Verschlüsselung", "scr", "list", ("",) + P.SCRAMBLE)
    ttk.Label(ed, text="Kommentar", style="Dim.TLabel").grid(row=4, column=0, sticky="w")
    ttk.Entry(ed, textvariable=fv["comment"]).grid(row=4, column=1, columnspan=5, sticky="we", padx=(0, 12),
                                                   pady=2)
    eb = ttk.Frame(ed, style="Card.TFrame")
    eb.grid(row=4, column=6, columnspan=2, sticky="e")
    ttk.Button(eb, text=" Übernehmen", image=ico("ok"), compound="left", style="ToolAccent.TButton",
               command=lambda: apply_form()).pack(side="left")
    hint_var = tk.StringVar()
    ttk.Label(ed, textvariable=hint_var, style="Warn.TLabel", wraplength=760).grid(row=5, column=0, columnspan=8,
                                                                                  sticky="w", pady=(4, 0))
    for c in (1, 3, 5, 7):
        ed.columnconfigure(c, weight=1)

    def dup_changed(*_):
        off_label.set("TX MHz" if fv["dup"].get() == P.DUPLEX_TEXT["split"] else "Ablage MHz")

    fv["dup"].trace_add("write", dup_changed)

    # ===== Seiten rechts =======================================================================
    nb = ttk.Notebook(pane)
    pane.add(nb, weight=2)

    def page(title):
        f = ttk.Frame(nb, style="Card.TFrame", padding=10)
        nb.add(f, text=title)
        return f

    def small_tree(parent, columns, height=10, select="extended"):
        fr = ttk.Frame(parent, style="Card.TFrame")
        t = ttk.Treeview(fr, columns=[c[0] for c in columns], show="headings", style="CPS.Treeview",
                         height=height, selectmode=select)
        for key, text, w, anchor in columns:
            t.heading(key, text=text)
            t.column(key, width=w, anchor=anchor, stretch=True)
        sb = ttk.Scrollbar(fr, orient="vertical", command=t.yview)
        t.configure(yscrollcommand=sb.set)
        t.pack(side="left", fill="both", expand=True)
        sb.pack(side="right", fill="y")
        return fr, t

    def slot_row(parent, var, over_var=None):
        r = ttk.Frame(parent, style="Card.TFrame")
        ttk.Label(r, text="ab Platz", style="Dim.TLabel").pack(side="left")
        ttk.Spinbox(r, from_=1, to=P.CHANNELS, textvariable=var, width=6).pack(side="left", padx=(4, 8))
        if over_var is not None:
            ttk.Checkbutton(r, text="überschreiben", variable=over_var).pack(side="left")
        return r

    # ----- Frequenzlisten ----------------------------------------------------------------------
    p1 = page("Frequenzlisten")
    ttk.Label(p1, text="Vorlagen – feste Frequenzlisten zum Einfügen", style="Dim.TLabel").pack(anchor="w")
    tf1, ttree = small_tree(p1, [("t", "Liste", 330, "w"), ("n", "Kanäle", 60, "e")], 9, "browse")
    tf1.pack(fill="x", pady=(4, 6))
    for k, (text, fn) in P.TEMPLATES.items():
        ttree.insert("", "end", iid=k, values=(text, len(fn())))
    tf1b, tprev = small_tree(p1, [("name", "Name", 110, "w"), ("rx", "RX MHz", 90, "e"), ("dup", "Ablage", 110, "w"),
                                  ("ton", "Ton", 60, "w")], 9)
    tf1b.pack(fill="both", expand=True)
    t_slot, t_over = tk.StringVar(value="1"), tk.BooleanVar(value=False)
    r1 = slot_row(p1, t_slot, t_over)
    r1.pack(fill="x", pady=(6, 0))
    ttk.Button(r1, text=" Einfügen", image=ico("kanaele"), compound="left", style="ToolAccent.TButton",
               command=lambda: insert_template()).pack(side="right")
    ttk.Label(p1, text="PMR446 und Freenet sind Simplex-Kanäle (schmal, Niedrig) – Senden dort nur mit "
                       "FLOCK = CE+PMR/FN ab Firmware 0.9.2 und fest angebrachter Antenne. LPD, See- und Flugfunk "
                       "sind „Nur Empfang“.", style="Dim.TLabel", wraplength=440).pack(anchor="w", pady=(6, 0))

    def show_template(*_):
        sel = ttree.selection()
        tprev.delete(*tprev.get_children())
        if not sel:
            return
        for c in P.template(sel[0]):
            tprev.insert("", "end", values=(c.name, P.mhz(c.rx, 4), dup_text(c), c.tone_tx or ""))

    ttree.bind("<<TreeviewSelect>>", show_template)

    # ----- Bandlisten --------------------------------------------------------------------------
    p2 = page("Bandlisten")
    tf2, btree = small_tree(p2, [("b", "Band", 150, "w"), ("r", "Bereich MHz", 150, "w"), ("tx", "Senden", 70, "w")],
                            7, "browse")
    tf2.pack(fill="x", pady=(0, 6))
    for b in P.BANDLIST:
        btree.insert("", "end", iid=b.key, values=(b.name, f"{b.start / 1e6:.4f} – {b.end / 1e6:.4f}",
                                                  "ja" if b.tx else "nur RX"))
    ttk.Label(p2, text="Bandplan (IARU Region 1, vereinfacht)", style="Dim.TLabel").pack(anchor="w")
    tf2b, segtree = small_tree(p2, [("f", "MHz", 150, "w"), ("u", "Nutzung", 260, "w")], 8, "browse")
    tf2b.pack(fill="both", expand=True, pady=(2, 6))
    band_hint = tk.StringVar()
    ttk.Label(p2, textvariable=band_hint, style="Warn.TLabel", wraplength=440).pack(anchor="w")
    rg = ttk.Frame(p2, style="Card.TFrame")
    rg.pack(fill="x", pady=(6, 0))
    ttk.Label(rg, text="Raster erzeugen", style="H.TLabel").grid(row=0, column=0, columnspan=6, sticky="w")
    rv = {k: tk.StringVar() for k in ("von", "bis", "step", "prefix", "dup", "off", "slot")}
    rv["step"].set("12.5")
    rv["dup"].set("keine")
    rv["off"].set("0.6")
    rv["slot"].set("1")
    rx_only, r_narrow = tk.BooleanVar(), tk.BooleanVar()
    for i, (lab, key, w) in enumerate((("von MHz", "von", 10), ("bis MHz", "bis", 10), ("Schritt kHz", "step", 7))):
        ttk.Label(rg, text=lab, style="Dim.TLabel").grid(row=1, column=i * 2, sticky="w")
        if key == "step":
            ttk.Combobox(rg, textvariable=rv[key], values=STEPS_KHZ, width=w).grid(row=1, column=i * 2 + 1,
                                                                                    sticky="w", padx=(2, 8))
        else:
            ttk.Entry(rg, textvariable=rv[key], width=w).grid(row=1, column=i * 2 + 1, sticky="w", padx=(2, 8))
    ttk.Label(rg, text="Name", style="Dim.TLabel").grid(row=2, column=0, sticky="w")
    ttk.Entry(rg, textvariable=rv["prefix"], width=10).grid(row=2, column=1, sticky="w", padx=(2, 8))
    ttk.Label(rg, text="Ablage", style="Dim.TLabel").grid(row=2, column=2, sticky="w")
    ttk.Combobox(rg, textvariable=rv["dup"], values=("keine", "+", "−"), state="readonly", width=8).grid(
        row=2, column=3, sticky="w", padx=(2, 8))
    ttk.Label(rg, text="MHz", style="Dim.TLabel").grid(row=2, column=4, sticky="w")
    ttk.Entry(rg, textvariable=rv["off"], width=7).grid(row=2, column=5, sticky="w", padx=(2, 0))
    ttk.Checkbutton(rg, text="Nur Empfang", variable=rx_only).grid(row=3, column=0, columnspan=2, sticky="w")
    ttk.Checkbutton(rg, text="Schmal", variable=r_narrow).grid(row=3, column=2, columnspan=2, sticky="w")
    r2 = slot_row(rg, rv["slot"])
    r2.grid(row=4, column=0, columnspan=4, sticky="w", pady=(4, 0))
    ttk.Button(rg, text=" Erzeugen", image=ico("kanaele"), compound="left", style="ToolAccent.TButton",
               command=lambda: make_raster()).grid(row=4, column=4, columnspan=2, sticky="e", pady=(4, 0))

    def show_band(*_):
        sel = btree.selection()
        segtree.delete(*segtree.get_children())
        if not sel:
            return
        b = P.BANDS[sel[0]]
        for a, z, u in b.segments:
            segtree.insert("", "end", values=(f"{a:.4f}" if a == z else f"{a:.4f} – {z:.4f}", u))
        band_hint.set(b.hinweis or ("Senden erlaubt mit Amateurfunk-Zulassung (FLOCK = CE HAM)." if b.tx else ""))
        rv["von"].set(f"{b.start / 1e6:.5f}".rstrip("0").rstrip("."))
        rv["bis"].set(f"{b.end / 1e6:.5f}".rstrip("0").rstrip("."))
        rv["step"].set(f"{b.step / 1000:g}" if b.step != 8_333 else "8.333")
        rv["prefix"].set("")
        rx_only.set(not b.tx and b.key not in ("pmr", "freenet"))
        r_narrow.set(b.key in ("pmr", "freenet", "lpd"))

    btree.bind("<<TreeviewSelect>>", show_band)

    # ----- Relais ------------------------------------------------------------------------------
    p3 = page("Relais")
    q = ttk.Frame(p3, style="Card.TFrame")
    q.pack(fill="x")
    loc_var = tk.StringVar(value=cfg.get("standort", ""))
    rad_var = tk.StringVar(value=str(cfg.get("umkreis", 50)))
    src_var = tk.StringVar(value=cfg.get("quelle", "OpenStreetMap"))
    tok_var = tk.StringVar(value=cfg.get("token", ""))
    b2m, b70 = tk.BooleanVar(value=True), tk.BooleanVar(value=True)
    ttk.Label(q, text="Standort", style="Dim.TLabel").grid(row=0, column=0, sticky="w")
    ttk.Entry(q, textvariable=loc_var, width=16).grid(row=0, column=1, sticky="w", padx=(4, 8))
    ttk.Label(q, text="Umkreis km", style="Dim.TLabel").grid(row=0, column=2, sticky="w")
    ttk.Spinbox(q, from_=5, to=300, increment=5, textvariable=rad_var, width=5).grid(row=0, column=3, sticky="w",
                                                                                   padx=(4, 0))
    ttk.Label(q, text="Locator (JO31OK) oder Breite, Länge", style="Dim.TLabel").grid(row=1, column=1,
                                                                                      columnspan=3, sticky="w")
    ttk.Label(q, text="Quelle", style="Dim.TLabel").grid(row=2, column=0, sticky="w", pady=(6, 0))
    ttk.Combobox(q, textvariable=src_var, state="readonly", width=24,
                 values=("OpenStreetMap", "repeatermap.de", "Tabelle (CSV) …")).grid(
        row=2, column=1, columnspan=2, sticky="w", padx=(4, 8), pady=(6, 0))
    ttk.Checkbutton(q, text="2 m", variable=b2m).grid(row=2, column=3, sticky="w", pady=(6, 0))
    ttk.Checkbutton(q, text="70 cm", variable=b70).grid(row=2, column=4, sticky="w", pady=(6, 0))
    ttk.Label(q, text="Token", style="Dim.TLabel").grid(row=3, column=0, sticky="w", pady=(4, 0))
    ttk.Entry(q, textvariable=tok_var, width=26, show="•").grid(row=3, column=1, columnspan=2, sticky="w",
                                                                padx=(4, 8), pady=(4, 0))
    ttk.Button(q, text=" Suchen", image=ico("release"), compound="left", style="ToolAccent.TButton",
               command=lambda: search_repeaters()).grid(row=3, column=3, columnspan=2, sticky="e", pady=(4, 0))
    tf3, rtree = small_tree(p3, [("call", "Rufzeichen", 80, "w"), ("out", "Ausgabe", 76, "e"),
                                 ("sh", "Ablage", 60, "e"), ("ton", "CTCSS", 50, "w"), ("ort", "Ort", 110, "w"),
                                 ("km", "km", 40, "e")], 14)
    tf3.pack(fill="both", expand=True, pady=(8, 4))
    rep_info = tk.StringVar(value="Analoge FM-Relais (2 m / 70 cm). Auswahl mit Strg/Umschalt – ohne Auswahl "
                                  "werden alle übernommen.")
    ttk.Label(p3, textvariable=rep_info, style="Dim.TLabel", wraplength=440).pack(anchor="w")
    ro = ttk.Frame(p3, style="Card.TFrame")
    ro.pack(fill="x", pady=(6, 0))
    name_var = tk.StringVar(value="Rufzeichen")
    tsq_var = tk.BooleanVar(value=False)
    ttk.Label(ro, text="Name", style="Dim.TLabel").pack(side="left")
    ttk.Combobox(ro, textvariable=name_var, values=list(NAME_STYLES), state="readonly", width=16).pack(
        side="left", padx=(4, 8))
    ttk.Checkbutton(ro, text="Ton auch beim Empfang", variable=tsq_var).pack(side="left")
    r_slot = tk.StringVar(value="1")
    r3 = slot_row(p3, r_slot)
    r3.pack(fill="x", pady=(4, 0))
    ttk.Button(r3, text="Als CSV …", style="Small.TButton", command=lambda: save_reps()).pack(side="right")
    ttk.Button(r3, text=" Übernehmen", image=ico("kanaele"), compound="left", style="ToolAccent.TButton",
               command=lambda: take_repeaters()).pack(side="right", padx=(0, 6))
    ttk.Label(p3, text="Daten OpenStreetMap: © OpenStreetMap-Mitwirkende, ODbL. repeatermap.de braucht einen "
                       "Zugangsschlüssel vom Betreiber. Angaben vor dem Funken prüfen.",
              style="Dim.TLabel", wraplength=440).pack(anchor="w", pady=(6, 0))

    # ----- Prüfen ------------------------------------------------------------------------------
    p4 = page("Prüfen")
    pr = ttk.Frame(p4, style="Card.TFrame")
    pr.pack(fill="x")
    ttk.Button(pr, text=" Liste prüfen", image=ico("achtung"), compound="left", command=lambda: run_check()).pack(
        side="left")
    check_info = tk.StringVar(value="Sucht Frequenzen außerhalb des Geräts, Senden außerhalb der "
                                    "Amateurfunkbänder, doppelte Kanäle und zu lange Namen.")
    ttk.Label(p4, textvariable=check_info, style="Dim.TLabel", wraplength=440).pack(anchor="w", pady=(6, 6))
    tf4, ctree = small_tree(p4, [("nr", "Platz", 50, "e"), ("t", "Hinweis", 380, "w")], 22, "browse")
    tf4.pack(fill="both", expand=True)
    ttk.Label(p4, text="Doppelklick springt zum Kanal.", style="Dim.TLabel").pack(anchor="w", pady=(4, 0))

    # ===== Fußzeile ============================================================================
    foot = ttk.Frame(win, style="Bg.TFrame", padding=(12, 6, 12, 10))
    foot.pack(fill="x")
    prog = ttk.Progressbar(foot, style="N8.Horizontal.TProgressbar", maximum=100, length=220)
    prog.pack(side="right")
    status_var = tk.StringVar(value="Bereit. Vorlagen, Bandraster oder Relais rechts einfügen – oder vom Gerät lesen.")
    status_icon = ttk.Label(foot, image=ico("info"), style="Status.TLabel")
    status_icon.pack(side="left")
    ttk.Label(foot, textvariable=status_var, style="Status.TLabel").pack(side="left", padx=(6, 0))

    # ===== Logik ===============================================================================
    def status(text: str, icon: str = "info") -> None:
        status_var.set(text)
        status_icon.configure(image=ico(icon))
        if log:
            log(f"CPS: {text}")

    def dup_text(c: P.Channel) -> str:
        if c.duplex in ("+", "-"):
            return f"{'+' if c.duplex == '+' else '−'}{c.offset / 1e6:g} MHz"
        return P.DUPLEX_TEXT[c.duplex]

    def row_values(i: int, c: P.Channel | None, hints: list[str]):
        if not c:
            return (i + 1, "", "", "", "", "", "", "", "", "", "", "")
        return (i + 1, c.name, P.mhz(c.rx), dup_text(c), P.mhz(c.tx) if c.tx is not None else "—",
                c.tone_tx, c.tone_rx, c.power, "N" if c.narrow else ("AM" if c.mode == "AM" else "W"),
                "ja" if c.scan else "", P.band_of(c.rx), "; ".join(hints))

    def matches(c: P.Channel | None, needle: str) -> bool:
        if not needle:
            return True
        if not c:
            return False
        hay = f"{c.name} {P.mhz(c.rx)} {c.comment} {c.tone_tx} {P.band_of(c.rx)}".lower()
        return all(w in hay for w in needle.lower().split())

    def refresh(keep=None) -> None:
        cp = state["cp"]
        sel = keep if keep is not None else [int(x) for x in tree.selection()]
        tree.delete(*tree.get_children())
        needle = find_var.get().strip()
        show_empty = empty_var.get() and not needle
        n = 0
        for i, c in enumerate(cp.channels):
            if (c is None and not show_empty) or not matches(c, needle):
                continue
            hints = P.check(c) if c else []
            tags = ["empty"] if not c else (["warn"] if hints else (["rx"] if c.tx is None else []))
            if n % 2:
                tags.append("odd")
            tree.insert("", "end", iid=str(i), values=row_values(i, c, hints), tags=tags)
            n += 1
        sel = [str(i) for i in sel if tree.exists(str(i))]
        if sel:
            tree.selection_set(sel)
            tree.see(sel[0])
        stats = cp.stats()
        parts = [f"{v} × {k}" for k, v in sorted(stats.items(), key=lambda kv: -kv[1])[:4]]
        count_var.set(f"{cp.used()} von {P.CHANNELS} belegt" + (" · " + ", ".join(parts) if parts else ""))
        name = Path(state["path"]).name if state["path"] else "Neue Kanalliste"
        file_var.set(f"{name}{' (geändert)' if state['dirty'] else ''} · Firmware: {P.LAYOUTS[cp.layout]}")
        free = cp.free_slots()
        nxt = str(free[0] + 1) if free else "1"
        for v in (t_slot, rv["slot"], r_slot):
            try:
                if int(v.get()) - 1 not in free:
                    v.set(nxt)
            except ValueError:
                v.set(nxt)
        scr_box.configure(state="readonly" if cp.layout == "werk" else "disabled")

    def snapshot() -> None:
        cp = state["cp"]
        state["undo"].append([c.copy() if c else None for c in cp.channels])
        state["undo"] = state["undo"][-60:]
        state["redo"].clear()
        state["dirty"] = True

    def undo() -> None:
        if not state["undo"]:
            status("Nichts rückgängig zu machen.")
            return
        cp = state["cp"]
        state["redo"].append(cp.channels)
        cp.channels = state["undo"].pop()
        refresh()
        status("Rückgängig gemacht.")

    def redo() -> None:
        if not state["redo"]:
            return
        cp = state["cp"]
        state["undo"].append(cp.channels)
        cp.channels = state["redo"].pop()
        refresh()

    def selected() -> list[int]:
        return sorted(int(x) for x in tree.selection())

    def fill_form(*_):
        sel = selected()
        cp = state["cp"]
        for v in fv.values():
            v.set("")
        hint_var.set("")
        if not sel:
            ed_title.set("Kanal bearbeiten")
            return
        if len(sel) > 1:
            ed_title.set(f"{len(sel)} Kanäle bearbeiten – nur ausgefüllte Felder werden geändert")
            return
        i = sel[0]
        c = cp.channels[i]
        if not c:
            ed_title.set(f"Platz {i + 1} ist leer – Frequenz eintragen und übernehmen")
            fv["dup"].set(P.DUPLEX_TEXT[""])
            for k, v in (("pw", "Hoch"), ("bw", "Breit 25 kHz"), ("scan", "ja"), ("bcl", "nein"), ("ptt", "Aus"),
                         ("scr", "Aus"), ("ttx", "aus"), ("trx", "aus")):
                fv[k].set(v)
            return
        ed_title.set(f"Platz {i + 1} · {c.name or P.mhz(c.rx)}")
        fv["name"].set(c.name)
        fv["rx"].set(P.mhz(c.rx))
        fv["dup"].set(P.DUPLEX_TEXT[c.duplex])
        fv["off"].set(P.mhz(c.offset) if c.duplex in ("+", "-", "split") else "")
        fv["ttx"].set(_tone_show(c.tone_tx))
        fv["trx"].set(_tone_show(c.tone_rx))
        fv["pw"].set(P.POWER_TEXT[c.power])
        fv["bw"].set("Schmal 12,5 kHz" if c.narrow else "Breit 25 kHz")
        fv["scan"].set("ja" if c.scan else "nein")
        fv["bcl"].set("ja" if c.bcl else "nein")
        fv["ptt"].set(P.PTTID[c.pttid])
        fv["scr"].set(P.SCRAMBLE[c.scramble])
        fv["comment"].set(c.comment)
        hint_var.set("  ".join("⚠ " + h for h in P.check(c)))

    tree.bind("<<TreeviewSelect>>", fill_form)

    def apply_to(c: P.Channel, multi: bool) -> P.Channel:
        g = {k: v.get().strip() for k, v in fv.items()}

        def want(k):
            return bool(g[k]) or (not multi and k in ("name", "comment", "off"))

        if want("name"):
            c.name = P.clean_name(g["name"])
        if g["rx"]:
            c.rx = P.parse_mhz(g["rx"])
        if g["dup"]:
            d = {v: k for k, v in P.DUPLEX_TEXT.items()}[g["dup"]]
            if d in ("+", "-"):
                off = P.parse_mhz(g["off"]) if g["off"] else (c.offset if c.duplex in ("+", "-") else
                                                               abs(P._std_shift(c.rx)) or 600_000)
                c.duplex, c.offset = d, abs(off)
            elif d == "split":
                if not g["off"]:
                    raise P.CpsFehler("Bei „Getrennt“ die TX-Frequenz eintragen.")
                c.duplex, c.offset = "split", P.parse_mhz(g["off"])
            else:
                c.duplex, c.offset = d, 0
        if g["ttx"]:
            c.tone_tx = _tone_take(g["ttx"])
        if g["trx"]:
            c.tone_rx = _tone_take(g["trx"])
        if g["pw"]:
            c.power = {v: k for k, v in P.POWER_TEXT.items()}[g["pw"]]
        if g["bw"]:
            c.narrow = g["bw"].startswith("Schmal")
        if g["scan"]:
            c.scan = g["scan"] == "ja"
        if g["bcl"]:
            c.bcl = g["bcl"] == "ja"
        if g["ptt"]:
            c.pttid = P.PTTID.index(g["ptt"])
        if g["scr"] and state["cp"].layout == "werk":
            c.scramble = P.SCRAMBLE.index(g["scr"])
        if want("comment"):
            c.comment = g["comment"]
        if not any(P.in_band(c.rx, b) for b in P.RX_BANDS):
            raise P.CpsFehler(f"{P.mhz(c.rx)} MHz kann das K5Plus nicht empfangen.")
        return c

    def apply_form() -> None:
        sel = selected()
        cp = state["cp"]
        if not sel:
            status("Erst einen Kanal oder leeren Platz wählen.", "achtung")
            return
        try:
            new = []
            for i in sel:
                base = cp.channels[i]
                if base is None:
                    if len(sel) > 1:
                        continue
                    if not fv["rx"].get().strip():
                        raise P.CpsFehler("RX-Frequenz fehlt.")
                    base = P.Channel(rx=P.parse_mhz(fv["rx"].get()))
                new.append((i, apply_to(base.copy(), len(sel) > 1)))
        except (P.CpsFehler, ValueError, KeyError) as e:
            status(f"Nicht übernommen: {e}", "achtung")
            return
        snapshot()
        for i, c in new:
            cp.channels[i] = c
        refresh(sel)
        fill_form()
        status(f"{len(new)} Kanal/Kanäle übernommen.", "ok")

    def new_channel() -> None:
        cp = state["cp"]
        sel = selected()
        free = cp.free_slots(sel[0] if sel else 0) or cp.free_slots()
        if not free:
            status("Alle 1000 Plätze sind belegt.", "achtung")
            return
        if not empty_var.get():
            empty_var.set(True)
            refresh([free[0]])
        tree.selection_set([str(free[0])])
        tree.see(str(free[0]))
        fill_form()

    def delete_sel() -> None:
        sel = [i for i in selected() if state["cp"].channels[i]]
        if not sel:
            return
        snapshot()
        for i in sel:
            state["cp"].channels[i] = None
        refresh([])
        status(f"{len(sel)} Kanal/Kanäle gelöscht (Rückgängig mit ↶).")

    def move(d: int) -> None:
        sel = selected()
        if not sel:
            return
        cp = state["cp"]
        if (d < 0 and sel[0] == 0) or (d > 0 and sel[-1] == P.CHANNELS - 1):
            return
        snapshot()
        order = sel if d < 0 else list(reversed(sel))
        for i in order:
            cp.channels[i + d], cp.channels[i] = cp.channels[i], cp.channels[i + d]
        if not empty_var.get():
            empty_var.set(True)
        refresh([i + d for i in sel])

    def copy_sel() -> None:
        state["clip"] = [state["cp"].channels[i].copy() for i in selected() if state["cp"].channels[i]]
        status(f"{len(state['clip'])} Kanal/Kanäle kopiert.")

    def paste() -> None:
        if not state["clip"]:
            status("Zwischenablage ist leer.")
            return
        sel = selected()
        place(state["clip"], sel[0] if sel else 0, False, "eingefügt")

    def place(chans, start, overwrite, what) -> None:
        try:
            cp = state["cp"]
            test = P.Codeplug.__new__(P.Codeplug)
            test.channels = list(cp.channels)
            P.Codeplug.place(test, chans, start, overwrite)
        except P.CpsFehler as e:
            status(str(e), "achtung")
            return
        snapshot()
        slots = cp.place(chans, start, overwrite)
        refresh(slots)
        status(f"{len(slots)} Kanäle {what} (Platz {slots[0] + 1}–{slots[-1] + 1}).", "ok")

    def sort_sel(key: str) -> None:
        sel = selected()
        snapshot()
        state["cp"].sort(key, sel if len(sel) > 1 else None)
        refresh(sel)
        status("Sortiert" + (" (Auswahl)." if len(sel) > 1 else " (alle belegten Plätze)."))

    def sort_menu() -> None:
        m = tk.Menu(win, tearoff=0, bg=C["card"], fg=C["text"], activebackground=C["blue"])
        for label, key in (("nach Frequenz", "freq"), ("nach Name", "name"), ("nach Subton", "ton")):
            m.add_command(label=label + (" (Auswahl)" if len(selected()) > 1 else ""),
                          command=lambda k=key: sort_sel(k))
        m.tk_popup(win.winfo_pointerx(), win.winfo_pointery())

    def sort_by(col: str) -> None:
        if col in ("rx", "name"):
            sort_sel("freq" if col == "rx" else "name")
        elif col == "ttx":
            sort_sel("ton")

    def compact() -> None:
        snapshot()
        state["cp"].compact()
        refresh([])
        status("Lücken geschlossen – alle Kanäle stehen jetzt ab Platz 1 hintereinander.")

    def select_dupes() -> None:
        groups = state["cp"].duplicates()
        ids = [str(i) for g in groups for i in g]
        refresh([int(x) for x in ids])
        status(f"{len(groups)} Gruppen doppelter Kanäle markiert." if groups else "Keine doppelten Kanäle.",
               "achtung" if groups else "ok")

    def slot_of(var) -> int:
        try:
            return max(0, min(P.CHANNELS - 1, int(var.get()) - 1))
        except ValueError:
            return 0

    def insert_template() -> None:
        sel = ttree.selection()
        if not sel:
            status("Erst eine Liste wählen.")
            return
        place(P.template(sel[0]), slot_of(t_slot), t_over.get(), f"aus „{P.TEMPLATES[sel[0]][0].split(' –')[0]}“")

    def make_raster() -> None:
        try:
            a, z = P.parse_mhz(rv["von"].get()), P.parse_mhz(rv["bis"].get())
            step = int(round(float(rv["step"].get().replace(",", ".")) * 1000))
            if step == 8333:
                step = 8333
            d = {"keine": "", "+": "+", "−": "-"}[rv["dup"].get()]
            off = P.parse_mhz(rv["off"].get()) if d else 0
            chans = P.raster(a, z, step, rv["prefix"].get().strip(), d, off, rx_only.get(), r_narrow.get())
        except (P.CpsFehler, ValueError, KeyError) as e:
            status(f"Raster: {e}", "achtung")
            return
        place(chans, slot_of(rv["slot"]), False, "als Raster erzeugt")

    # ----- Relais ------------------------------------------------------------------------------
    def show_reps() -> None:
        rtree.delete(*rtree.get_children())
        for n, r in enumerate(state["reps"]):
            rtree.insert("", "end", iid=str(n), values=(r.call, f"{r.out / 1e6:.4f}", f"{r.shift / 1e6:+g}", r.ctcss,
                                                      r.city, "" if r.distance is None else f"{r.distance:.0f}"))

    def search_repeaters() -> None:
        src = src_var.get()
        bands = tuple(b for b, v in (("2m", b2m), ("70cm", b70)) if v.get())
        home = None
        try:
            if loc_var.get().strip():
                home = P.position(loc_var.get())
            radius = float(rad_var.get().replace(",", "."))
        except (P.CpsFehler, ValueError) as e:
            status(f"Standort: {e}", "achtung")
            return
        cfg.update(standort=loc_var.get().strip(), umkreis=radius, quelle=src, token=tok_var.get().strip())
        save_cfg()
        if src.startswith("Tabelle"):
            path = filedialog.askopenfilename(parent=win, title="Relaisliste (CSV) wählen",
                                              filetypes=[("Tabelle", "*.csv *.txt"), ("Alle Dateien", "*")])
            if not path:
                return
            try:
                text = Path(path).read_bytes().decode("utf-8-sig", errors="replace")
                reps = P.parse_repeater_csv(text)
            except OSError as e:
                status(str(e), "achtung")
                return
            done(P.filter_repeaters(reps, home, radius if home else None, bands), Path(path).name)
            return
        if home is None:
            status("Für die Suche den Standort eintragen (QTH-Locator oder Breite, Länge).", "achtung")
            return

        def work():
            ctx = ssl_ctx() if ssl_ctx else None
            if src == "repeatermap.de":
                reps = P.fetch_repeatermap(tok_var.get(), *home, ctx=ctx, log=lambda t: events.put(("status", t)))
            else:
                reps = P.fetch_osm(*home, radius, ctx=ctx, log=lambda t: events.put(("status", t)))
            events.put(("call", lambda: done(P.filter_repeaters(reps, home, radius, bands), src)))

        run(work, f"Relais werden bei {src} gesucht …")

    def done(reps, src) -> None:
        state["reps"] = reps
        show_reps()
        rep_info.set(f"{len(reps)} analoge Relais aus {src}" + (" – sortiert nach Entfernung." if reps and
                                                                 reps[0].distance is not None else "."))
        status(f"{len(reps)} Relais gefunden.", "ok" if reps else "info")

    def take_repeaters() -> None:
        reps = state["reps"]
        sel = [reps[int(x)] for x in rtree.selection()] or reps
        if not sel:
            status("Erst Relais suchen.")
            return
        chans = [r.to_channel(NAME_STYLES[name_var.get()], tsq_var.get()) for r in sel]
        place(chans, slot_of(r_slot), False, "aus der Relaisliste übernommen")

    def save_reps() -> None:
        if not state["reps"]:
            return
        path = filedialog.asksaveasfilename(parent=win, defaultextension=".csv", initialfile="Relais.csv",
                                            filetypes=[("Tabelle", "*.csv")])
        if path:
            Path(path).write_text(P.repeater_csv(state["reps"]), encoding="utf-8")
            status(f"Relaisliste gespeichert: {Path(path).name}", "ok")

    # ----- Prüfen ------------------------------------------------------------------------------
    def run_check() -> None:
        ctree.delete(*ctree.get_children())
        res = P.check_all(state["cp"])
        for n, (i, t) in enumerate(res):
            ctree.insert("", "end", iid=f"{n}", values=(i + 1, t))
        check_info.set(f"{len(res)} Hinweise." if res else "Alles in Ordnung – keine Hinweise.")
        refresh()

    def jump(*_):
        sel = ctree.selection()
        if sel:
            i = int(ctree.item(sel[0], "values")[0]) - 1
            find_var.set("")
            refresh([i])

    ctree.bind("<Double-1>", jump)

    # ----- Dateien -----------------------------------------------------------------------------
    def ask_discard() -> bool:
        return not state["dirty"] or messagebox.askyesno(
            "Änderungen verwerfen?", "Die Kanalliste ist geändert und nicht gespeichert. Trotzdem weiter?",
            parent=win)

    def load(cp: P.Codeplug, path) -> None:
        state.update(cp=cp, path=path, dirty=False, undo=[], redo=[])
        layout_var.set(cp.layout)
        if fw_var is not None:
            fw_var.set(cp.layout)
        refresh([])

    def new_file() -> None:
        if ask_discard():
            load(P.Codeplug(layout=layout_var.get()), None)
            status("Neue, leere Kanalliste.")

    def open_file() -> None:
        if not ask_discard():
            return
        path = filedialog.askopenfilename(parent=win, title="Kanalliste öffnen", initialdir=str(Path.home()),
                                          filetypes=[("CHIRP-Datei oder Tabelle", "*.img *.csv"),
                                                     ("Alle Dateien", "*")])
        if not path:
            return
        try:
            if path.lower().endswith(".csv"):
                cp = P.Codeplug(layout=layout_var.get())
                for slot, c in P.csv_to_channels(Path(path).read_text(encoding="utf-8-sig", errors="replace")):
                    if slot is not None and 0 <= slot < P.CHANNELS and cp.channels[slot] is None:
                        cp.channels[slot] = c
                    else:
                        cp.place([c])
                load(cp, None)
                state["dirty"] = True
            else:
                load(P.Codeplug.from_img(Path(path).read_bytes()), path)
        except (OSError, P.CpsFehler, kanaele.KanalFehler) as e:
            messagebox.showerror("Kanalliste", str(e), parent=win)
            return
        status(f"Geöffnet: {Path(path).name} – {state['cp'].used()} Kanäle.", "ok")

    def save_file(as_new: bool = False) -> None:
        path = state["path"]
        if as_new or not path:
            path = filedialog.asksaveasfilename(
                parent=win, title="Kanalliste speichern", defaultextension=".img",
                initialfile=f"K5Plus-Kanaele-{time.strftime('%Y%m%d-%H%M')}.img", initialdir=str(Path.home()),
                filetypes=[("CHIRP-Datei", "*.img")])
            if not path:
                return
        Path(path).write_bytes(state["cp"].to_img())
        state.update(path=path, dirty=False)
        refresh()
        status(f"Gespeichert: {Path(path).name} (öffnet auch CHIRP, Modell Baofeng K5-Plus).", "ok")

    def csv_menu() -> None:
        m = tk.Menu(win, tearoff=0, bg=C["card"], fg=C["text"], activebackground=C["blue"])
        m.add_command(label="Als Tabelle exportieren (CHIRP-CSV) …", command=lambda: export_csv())
        m.add_command(label="Kanäle aus Tabelle importieren …", command=lambda: import_csv())
        m.add_command(label="Speichern unter …", command=lambda: save_file(True))
        m.tk_popup(win.winfo_pointerx(), win.winfo_pointery())

    def export_csv() -> None:
        path = filedialog.asksaveasfilename(parent=win, defaultextension=".csv", initialfile="K5Plus-Kanaele.csv",
                                            filetypes=[("Tabelle", "*.csv")])
        if path:
            Path(path).write_text(state["cp"].to_csv(), encoding="utf-8")
            status(f"Tabelle geschrieben: {Path(path).name}", "tabelle")

    def import_csv() -> None:
        path = filedialog.askopenfilename(parent=win, filetypes=[("Tabelle", "*.csv"), ("Alle Dateien", "*")])
        if not path:
            return
        chans = [c for _, c in P.csv_to_channels(Path(path).read_text(encoding="utf-8-sig", errors="replace"))]
        if not chans:
            status("Keine Kanäle in der Tabelle gefunden.", "achtung")
            return
        sel = selected()
        place(chans, sel[0] if sel else 0, False, "importiert")

    def change_layout() -> None:
        new = layout_var.get()
        cp = state["cp"]
        if new == cp.layout:
            return
        cp.set_layout(new)
        state["dirty"] = True
        if fw_var is not None:
            fw_var.set(new)
        refresh()
        status(f"Ziel: {P.LAYOUTS[new]} – Leistung wird beim Schreiben passend kodiert.")

    # ----- Gerät -------------------------------------------------------------------------------
    def run(fn, text: str) -> None:
        if state["busy"]:
            return
        state["busy"] = True
        status(text, "anschluss")
        prog["value"] = 0
        for b in (b_read, b_write):
            b.state(["disabled"])

        def go():
            try:
                fn()
            except Exception as e:  # noqa: BLE001
                msg = "".join(traceback.format_exception_only(type(e), e)).strip()
                events.put(("status", f"Fehler: {msg}"))
                events.put(("icon", "achtung"))
            finally:
                events.put(("idle", None))

        threading.Thread(target=go, daemon=True).start()

    def port() -> str:
        p = get_port() if get_port else ""
        if not p:
            raise P.CpsFehler("Kein Anschluss gewählt – im N8-Flasher unter 1 · Gerät wählen.")
        return p

    def read_device() -> None:
        if not ask_discard():
            return
        fw = layout_var.get()
        if not messagebox.askokcancel(
                "Vom Gerät lesen", f"Gerät mit {P.LAYOUTS[fw]} normal einschalten (nicht im Flash-Modus), Kabel "
                "oder Adapter anschließen. Dann OK.\n\nEs wird nur gelesen.", parent=win):
            return

        def work():
            img = kanaele.backup(port(), fw, lambda d, t: events.put(("prog", d * 100 // max(t, 1))))
            cp = P.Codeplug.from_img(img, fw)
            events.put(("call", lambda: (load(cp, None), status(f"Vom Gerät gelesen: {cp.used()} Kanäle. Tipp: "
                                                                  "gleich speichern.", "ok"))))

        run(work, "Kanalliste wird gelesen …")

    def write_device() -> None:
        cp = state["cp"]
        fw = layout_var.get()
        warn = [t for t in P.check_all(cp) if "gesperrt" in t[1] or "außerhalb des Geräts" in t[1]]
        text = (f"{cp.used()} Kanäle aufs Gerät ({P.LAYOUTS[fw]}) schreiben.\n\nAlle 1000 Speicherplätze werden "
                "ersetzt, Einstellungen bleiben. Vorher am besten die alte Liste sichern (Vom Gerät lesen → "
                "Speichern).\n\n")
        if warn:
            text += f"Hinweis: {len(warn)} Kanäle senden außerhalb der freigegebenen Bänder (siehe Prüfen).\n\n"
        text += "Gerät normal eingeschaltet (nicht im Flash-Modus)? Weiter?"
        if not messagebox.askyesno("Aufs Gerät schreiben?", text, icon="warning", parent=win):
            return
        img = cp.to_img()
        answer = {}
        ev = threading.Event()

        def between():
            def ask():
                answer["ok"] = messagebox.askokcancel(
                    "Gerät neu starten", "Einstellungen sind gelesen.\n\nGerät jetzt aus- und wieder einschalten "
                    "(normal), dann OK – danach wird die Kanalliste geschrieben.", parent=win)
                ev.set()

            events.put(("call", ask))
            ev.wait()
            if not answer["ok"]:
                raise kanaele.KanalFehler("Abgebrochen – nichts geschrieben.")

        def work():
            kanaele.restore(port(), fw, img, lambda d, t: events.put(("prog", d * 100 // max(t, 1))),
                            lambda t: events.put(("status", t)), between)
            events.put(("status", f"Fertig: {cp.used()} Kanäle sind auf dem Gerät."))
            events.put(("icon", "ok"))

        run(work, "Kanalliste wird geschrieben … Kabel nicht berühren.")

    def pump() -> None:
        try:
            while True:
                kind, val = events.get_nowait()
                if kind == "status":
                    status(val, "anschluss")
                elif kind == "icon":
                    status_icon.configure(image=ico(val))
                elif kind == "prog":
                    prog["value"] = val
                elif kind == "call":
                    val()
                elif kind == "idle":
                    state["busy"] = False
                    for b in (b_read, b_write):
                        b.state(["!disabled"])
        except queue.Empty:
            pass
        if win.winfo_exists():
            win.after(80, pump)

    def close() -> None:
        if ask_discard():
            win.destroy()

    find_var.trace_add("write", lambda *_: refresh())
    win.protocol("WM_DELETE_WINDOW", close)
    win.bind("<Control-s>", lambda e: save_file())
    win.bind("<Control-o>", lambda e: open_file())
    win.bind("<Control-z>", lambda e: undo())
    win.bind("<Control-y>", lambda e: redo())
    win.bind("<Control-f>", lambda e: find.focus_set())
    tree.bind("<Delete>", lambda e: delete_sel())
    tree.bind("<Control-c>", lambda e: copy_sel())
    tree.bind("<Control-v>", lambda e: paste())
    tree.bind("<Double-1>", lambda e: fill_form())

    refresh([])
    if demo:
        cp = state["cp"]
        cp.place(P.template("anruf"))
        cp.place(P.template("simplex2m")[20:28])
        reps = [P.Repeater("DB0ABC", 145_662_500, -600_000, "71.9", "Beispielstadt", "JO31NK", 51.40, 7.10,
                           source="Beispiel"),
                P.Repeater("DB0DEF", 439_087_500, -7_600_000, "67.0", "Musterberg", "JO31PL", 51.47, 7.30,
                           source="Beispiel"),
                P.Repeater("DB0GHI", 145_725_000, -600_000, "", "Probedorf", "JO31LJ", 51.38, 6.95,
                           source="Beispiel"),
                P.Repeater("DB0JKL", 438_950_000, -7_600_000, "123.0", "Testhausen", "JO31QI", 51.33, 7.38,
                           source="Beispiel")]
        home = P.position("JO31OK")
        state["reps"] = P.filter_repeaters(reps, home, 60)
        for r in state["reps"][:3]:
            cp.place([r.to_channel()])
        cp.place(P.template("pmr446")[:6])
        loc_var.set("JO31OK")
        show_reps()
        rep_info.set(f"{len(state['reps'])} analoge Relais (Beispieldaten) – sortiert nach Entfernung.")
        import os

        nb.select(int(os.environ.get("N8_CPS_SEITE", "2")))
        btree.selection_set("70cm")
        state["path"] = "Beispiel.img"
        refresh([1])
        fill_form()

    pump()
    win.update_idletasks()
    try:
        pane.sashpos(0, max(600, win.winfo_width() - 560))
    except tk.TclError:
        pass
    if not demo:
        ttree.selection_set("anruf")
        btree.selection_set("2m")

    if screenshot:
        def shot():
            from PIL import ImageGrab
            import os

            win.update()
            x, y = win.winfo_rootx(), win.winfo_rooty()
            w, h = win.winfo_width(), win.winfo_height()
            ImageGrab.grab(bbox=(x, y, x + w, y + h), xdisplay=os.environ.get("DISPLAY")).save(screenshot)
            root.destroy()

        win.after(1500, shot)
    return win
