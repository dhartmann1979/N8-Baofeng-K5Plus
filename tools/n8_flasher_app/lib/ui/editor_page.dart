// Kanal-Editor (N8-CPS): Kanalliste bearbeiten, Frequenzlisten, Bandlisten, Relais, Prüfen.
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/ble_link.dart' show cacheDir;
import '../core/applog.dart';
import '../core/codeplug.dart';
import '../core/kanaele.dart' as kanaele;
import '../core/link.dart';
import '../core/repeater.dart';
import 'device.dart';
import 'files.dart';
import 'theme.dart';

class EditorPage extends StatefulWidget {
  final Devices devices;
  final bool demo;
  final int demoPage;
  const EditorPage({super.key, required this.devices, this.demo = false, this.demoPage = 0});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _Col {
  final String key, title;
  final double width;
  final bool right;
  const _Col(this.key, this.title, this.width, {this.right = false});
}

const List<_Col> _cols = [
  _Col('nr', 'Nr', 44, right: true),
  _Col('name', 'Name', 112),
  _Col('rx', 'RX MHz', 88, right: true),
  _Col('dup', 'Ablage', 92),
  _Col('tx', 'TX MHz', 88, right: true),
  _Col('ttx', 'Ton TX', 62),
  _Col('trx', 'Ton RX', 62),
  _Col('pw', 'Leist.', 62),
  _Col('bw', 'Breite', 58),
  _Col('scan', 'Scan', 48),
  _Col('band', 'Band', 96),
];

class _EditorPageState extends State<EditorPage> with SingleTickerProviderStateMixin {
  Devices get dev => widget.devices;
  Codeplug cp = Codeplug(null, 'n8');
  String? path;
  bool dirty = false;
  final List<List<Channel?>> undoStack = [], redoStack = [];
  final Set<int> sel = {};
  int? anchor;
  List<Channel?> clipboard = [];
  bool showEmpty = false;
  String search = '';
  late TabController tabs;
  bool busy = false;
  double progress = 0;
  String status = 'Neue Kanalliste – Vorlagen rechts, Kanäle unten bearbeiten.';
  String statusIcon = 'info';
  final ScrollController tableScroll = ScrollController();
  Map<int, List<String>> hints = {};

  // Bearbeiten
  final Map<String, TextEditingController> f = {
    for (final k in ['name', 'rx', 'off', 'ttx', 'trx', 'comment']) k: TextEditingController()
  };
  String? fDup, fPw, fBw, fScan, fBcl, fPtt, fScr;

  // Vorlagen, Raster, Relais
  String tplKey = templates.first.key;
  final TextEditingController startSlot = TextEditingController(text: '1');
  bool overwrite = false;
  String bandKey = bandList.first.key;
  final Map<String, TextEditingController> rg = {
    for (final k in ['von', 'bis', 'step', 'prefix', 'off', 'tone']) k: TextEditingController()
  };
  String rgDup = '';
  bool rgRxOnly = false, rgNarrow = false;
  final TextEditingController loc = TextEditingController(text: 'JO31OK');
  final TextEditingController radius = TextEditingController(text: '50');
  final TextEditingController token = TextEditingController();
  String repSource = 'osm';
  bool rep2m = true, rep70 = true, repToneRx = false;
  String nameStyle = 'call';
  List<Repeater> reps = [];
  final Set<int> repSel = {};
  List<(int, String)> checkResult = [];

  @override
  void initState() {
    super.initState();
    tabs = TabController(length: 4, vsync: this, initialIndex: widget.demoPage);
    _loadConfig();
    _fillBand();
    if (widget.demo) _demo();
    _recheck();
  }

  void _demo() {
    cp = Codeplug(null, 'n8');
    cp.place(template('anruf'));
    cp.place(template('relais2m'), start: 20);
    cp.place(template('pmr446'), start: 50);
    reps = filterRepeaters([
      Repeater(call: 'DB0WE', out: 145662500, shift: -600000, ctcss: '71.9', city: 'Essen', locator: 'JO31NK', lat: 51.45, lon: 7.01, source: 'OSM'),
      Repeater(call: 'DB0BO', out: 439100000, shift: -7600000, ctcss: '67.0', city: 'Bochum', locator: 'JO31OL', lat: 51.48, lon: 7.22, source: 'OSM'),
      Repeater(call: 'DB0DO', out: 145737500, shift: -600000, city: 'Dortmund', locator: 'JO31SM', lat: 51.51, lon: 7.47, source: 'OSM'),
      Repeater(call: 'DB0GE', out: 438775000, shift: -7600000, ctcss: '88.5', city: 'Gelsenkirchen', locator: 'JO31OM', lat: 51.52, lon: 7.10, source: 'OSM'),
      Repeater(call: 'DB0HAT', out: 145600000, shift: -600000, ctcss: '71.9', city: 'Hattingen', locator: 'JO31PJ', lat: 51.40, lon: 7.18, source: 'OSM'),
      Repeater(call: 'DB0MH', out: 439275000, shift: -7600000, city: 'Mülheim', locator: 'JO31MK', lat: 51.43, lon: 6.88, source: 'OSM'),
    ], home: position('JO31OK'), radiusKm: 50);
    repSel.addAll(List<int>.generate(reps.length, (i) => i));
    sel.add(21);
    _loadForm();
    status = 'Beispiel: Anruf, 2-m-Relaisraster und PMR446 eingefügt.';
    statusIcon = 'ok';
  }

  // --- Einstellungen merken ------------------------------------------------------------------
  File get _cfgFile => File('${cacheDir()}${Platform.pathSeparator}cps.json');

  void _loadConfig() {
    try {
      final m = jsonDecode(_cfgFile.readAsStringSync()) as Map;
      loc.text = '${m['standort'] ?? loc.text}';
      radius.text = '${m['radius'] ?? radius.text}';
      token.text = '${m['token'] ?? ''}';
      nameStyle = '${m['name'] ?? nameStyle}';
    } catch (_) {}
  }

  void _saveConfig() {
    try {
      _cfgFile.parent.createSync(recursive: true);
      _cfgFile.writeAsStringSync(jsonEncode(
          {'standort': loc.text, 'radius': radius.text, 'token': token.text, 'name': nameStyle}));
    } catch (_) {}
  }

  // --- Zustand ---------------------------------------------------------------------------------
  void setStatus(String t, [String icon = 'info']) {
    AppLog.line('Editor: $t');
    if (!mounted) return;
    setState(() {
      status = t;
      statusIcon = icon;
    });
  }

  void snapshot() {
    undoStack.add([for (final c in cp.channels) c?.copy()]);
    if (undoStack.length > 60) undoStack.removeAt(0);
    redoStack.clear();
    dirty = true;
  }

  void undo() {
    if (undoStack.isEmpty) return;
    redoStack.add([for (final c in cp.channels) c?.copy()]);
    setState(() => cp.channels = undoStack.removeLast());
    _recheck();
  }

  void redo() {
    if (redoStack.isEmpty) return;
    undoStack.add([for (final c in cp.channels) c?.copy()]);
    setState(() => cp.channels = redoStack.removeLast());
    _recheck();
  }

  void _recheck() {
    final h = <int, List<String>>{};
    for (final (i, t) in checkAll(cp)) {
      h.putIfAbsent(i, () => []).add(t);
    }
    hints = h;
  }

  List<int> get visible {
    final q = search.trim().toLowerCase();
    return [
      for (var i = 0; i < channelCount; i++)
        if ((cp.channels[i] != null || (showEmpty && q.isEmpty)) &&
            (q.isEmpty || _matches(cp.channels[i], i, q)))
          i
    ];
  }

  bool _matches(Channel? c, int i, String q) {
    if (c == null) return false;
    return c.name.toLowerCase().contains(q) || mhz(c.rx).contains(q) || '${i + 1}' == q || c.comment.toLowerCase().contains(q);
  }

  String toneShow(String t) => t;

  String cell(int i, String key) {
    final c = cp.channels[i];
    if (key == 'nr') return '${i + 1}';
    if (c == null) return key == 'name' ? '–' : '';
    return switch (key) {
      'name' => c.name,
      'rx' => mhz(c.rx),
      'dup' => c.duplex == '+' || c.duplex == '-'
          ? '${c.duplex == '-' ? '−' : '+'}${(c.offset / 1e6).toStringAsFixed(c.offset % 100000 == 0 ? 1 : 4)} MHz'
          : duplexText[c.duplex]!,
      'tx' => c.tx == null ? '–' : mhz(c.tx),
      'ttx' => c.toneTx,
      'trx' => c.toneRx,
      'pw' => powerText[c.power]!,
      'bw' => c.mode == 'AM' ? 'AM' : (c.narrow ? 'schmal' : 'breit'),
      'scan' => c.scan ? 'ja' : '–',
      'band' => bandOf(c.rx).replaceAll(' Amateurfunk', ''),
      _ => '',
    };
  }

  // --- Auswahl ---------------------------------------------------------------------------------
  void tapRow(int i) {
    final keys = HardwareKeyboard.instance;
    setState(() {
      if (keys.isShiftPressed && anchor != null) {
        final v = visible;
        final a = v.indexOf(anchor!), b = v.indexOf(i);
        if (a >= 0 && b >= 0) {
          sel
            ..clear()
            ..addAll(v.sublist(a < b ? a : b, (a < b ? b : a) + 1));
        }
      } else if (keys.isControlPressed || keys.isMetaPressed) {
        sel.contains(i) ? sel.remove(i) : sel.add(i);
        anchor = i;
      } else {
        sel
          ..clear()
          ..add(i);
        anchor = i;
      }
    });
    _loadForm();
  }

  void jumpTo(int i) {
    setState(() {
      if (cp.channels[i] == null) showEmpty = true;
      search = '';
      sel
        ..clear()
        ..add(i);
      anchor = i;
    });
    _loadForm();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final idx = visible.indexOf(i);
      if (idx >= 0 && tableScroll.hasClients) {
        tableScroll.animateTo((idx * 26.0 - 80).clamp(0, tableScroll.position.maxScrollExtent),
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  // --- Bearbeiten ------------------------------------------------------------------------------
  List<Channel> get selChannels => [for (final i in sel) if (cp.channels[i] != null) cp.channels[i]!];

  void _loadForm() {
    final chans = selChannels;
    String common(String Function(Channel) g) {
      if (chans.isEmpty) return '';
      final v = g(chans.first);
      return chans.every((c) => g(c) == v) ? v : '';
    }

    String? commonN(String Function(Channel) g) {
      if (chans.isEmpty) return null;
      final v = g(chans.first);
      return chans.every((c) => g(c) == v) ? v : null;
    }

    final multi = chans.length > 1;
    f['name']!.text = multi ? '' : common((c) => c.name);
    f['rx']!.text = multi ? '' : common((c) => mhz(c.rx));
    f['off']!.text = common((c) => c.duplex == 'split' ? mhz(c.offset) : (c.offset == 0 ? '' : mhz(c.offset, 4)));
    f['ttx']!.text = common((c) => c.toneTx);
    f['trx']!.text = common((c) => c.toneRx);
    f['comment']!.text = multi ? '' : common((c) => c.comment);
    fDup = commonN((c) => c.duplex);
    fPw = commonN((c) => c.power);
    fBw = commonN((c) => c.narrow ? 'n' : 'w');
    fScan = commonN((c) => c.scan ? 'j' : 'n');
    fBcl = commonN((c) => c.bcl ? 'j' : 'n');
    fPtt = commonN((c) => '${c.pttid}');
    fScr = commonN((c) => '${c.scramble}');
    setState(() => formGen++);
  }

  void apply() {
    if (sel.isEmpty) return;
    final multi = sel.length > 1;
    try {
      final rxText = f['rx']!.text.trim();
      final newRx = rxText.isEmpty ? null : parseMhz(rxText);
      final offText = f['off']!.text.trim();
      final ttx = normTone(f['ttx']!.text), trx = normTone(f['trx']!.text);
      final updated = <int, Channel>{};
      for (final i in sel) {
        var c = cp.channels[i]?.copy();
        if (c == null) {
          if (newRx == null) continue; // leerer Platz ohne Frequenz bleibt leer
          c = Channel(rx: newRx);
        }
        if (newRx != null) c.rx = newRx;
        if (!multi) c.name = cleanName(f['name']!.text);
        if (!multi) c.comment = f['comment']!.text.trim();
        if (fDup != null) {
          c.duplex = fDup!;
          if (fDup == '') c.offset = 0;
        }
        if (offText.isNotEmpty && (c.duplex == '+' || c.duplex == '-' || c.duplex == 'split')) {
          c.offset = c.duplex == 'split' ? parseMhz(offText) : parseMhz(offText).abs();
        }
        if (c.duplex == 'off') c.offset = 0;
        if (!multi || f['ttx']!.text.trim().isNotEmpty) c.toneTx = ttx;
        if (!multi || f['trx']!.text.trim().isNotEmpty) c.toneRx = trx;
        if (fPw != null) c.power = fPw!;
        if (fBw != null) c.narrow = fBw == 'n';
        if (fScan != null) c.scan = fScan == 'j';
        if (fBcl != null) c.bcl = fBcl == 'j';
        if (fPtt != null) c.pttid = int.parse(fPtt!);
        if (fScr != null && cp.layout == 'werk') c.scramble = int.parse(fScr!);
        c.encode(cp.layout); // prüft, ob sich der Kanal schreiben lässt
        updated[i] = c;
      }
      if (updated.isEmpty) {
        setStatus('Für einen leeren Platz zuerst die RX-Frequenz eintragen.', 'achtung');
        return;
      }
      snapshot();
      setState(() => updated.forEach((i, c) => cp.channels[i] = c));
      _recheck();
      final h = [for (final i in updated.keys) ...?hints[i]];
      setStatus(
          '${updated.length} Kanal${updated.length == 1 ? '' : 'e'} übernommen${h.isEmpty ? '.' : ' – Hinweis: ${h.first}'}',
          h.isEmpty ? 'ok' : 'achtung');
    } on CpsFehler catch (e) {
      setStatus(e.message, 'achtung');
    }
  }

  void newChannel() {
    final start = sel.isEmpty ? 0 : (sel.toList()..sort()).first;
    final free = cp.freeSlots(start);
    if (free.isEmpty) {
      setStatus('Kein freier Platz mehr.', 'achtung');
      return;
    }
    snapshot();
    setState(() => cp.channels[free.first] = Channel(rx: 145500000, name: 'NEU'));
    _recheck();
    jumpTo(free.first);
  }

  void deleteSel() {
    if (sel.isEmpty) return;
    snapshot();
    setState(() {
      for (final i in sel) {
        cp.channels[i] = null;
      }
    });
    _recheck();
    setStatus('${sel.length} Plätze geleert.');
  }

  void move(int d) {
    if (sel.isEmpty) return;
    final s = sel.toList()..sort();
    if (d < 0 && s.first == 0 || d > 0 && s.last == channelCount - 1) return;
    snapshot();
    setState(() {
      final order = d < 0 ? s : s.reversed.toList();
      for (final i in order) {
        final t = cp.channels[i + d];
        cp.channels[i + d] = cp.channels[i];
        cp.channels[i] = t;
      }
      sel
        ..clear()
        ..addAll(s.map((i) => i + d));
    });
    _recheck();
  }

  void copySel() {
    final s = sel.toList()..sort();
    clipboard = [for (final i in s) cp.channels[i]?.copy()];
    setStatus('${clipboard.length} Plätze kopiert.');
  }

  void paste() {
    if (clipboard.isEmpty) return;
    final start = sel.isEmpty ? 0 : (sel.toList()..sort()).first;
    try {
      snapshot();
      final slots = cp.place(clipboard.whereType<Channel>().toList(), start: start);
      setState(() {
        sel
          ..clear()
          ..addAll(slots);
      });
      _recheck();
      setStatus('${slots.length} Kanäle eingefügt (freie Plätze ab ${start + 1}).', 'ok');
    } on CpsFehler catch (e) {
      undoStack.removeLast();
      setStatus(e.message, 'achtung');
    }
  }

  void sortBy(String key) {
    snapshot();
    setState(() => cp.sort(key, sel.length > 1 ? sel.toList() : null));
    _recheck();
    setStatus(sel.length > 1 ? 'Auswahl sortiert.' : 'Alle Kanäle sortiert.');
  }

  void compact() {
    snapshot();
    setState(() => cp.compact());
    _recheck();
    setStatus('Lücken geschlossen – ${cp.used()} Kanäle ab Platz 1.');
  }

  void selectDupes() {
    final d = cp.duplicates();
    setState(() {
      sel
        ..clear()
        ..addAll([for (final g in d) ...g.skip(1)]);
    });
    setStatus(d.isEmpty ? 'Keine doppelten Kanäle.' : '${sel.length} doppelte Kanäle markiert (das erste bleibt).',
        d.isEmpty ? 'ok' : 'achtung');
  }

  void changeLayout(String l) {
    if (l == cp.layout) return;
    setState(() => cp.setLayout(l));
    dirty = true;
    setStatus('Ziel-Firmware: ${layouts[l]} – die Leistung wird beim Speichern passend geschrieben.');
  }

  // --- Dateien ---------------------------------------------------------------------------------
  Future<bool> _discardOk() async {
    if (!dirty) return true;
    return confirm(context, 'Änderungen verwerfen?', 'Die Kanalliste hat ungespeicherte Änderungen.',
        ok: 'Verwerfen', warn: true);
  }

  Future<void> newFile() async {
    if (!await _discardOk()) return;
    setState(() {
      cp = Codeplug(null, cp.layout);
      path = null;
      dirty = false;
      sel.clear();
      undoStack.clear();
      redoStack.clear();
    });
    _recheck();
    setStatus('Neue, leere Kanalliste.');
  }

  Future<void> openFile() async {
    if (!await _discardOk()) return;
    final p = await pickOpen('Kanalliste öffnen (CHIRP .img)', const ['img']);
    if (p == null) return;
    try {
      final c = Codeplug.fromImg(File(p).readAsBytesSync());
      setState(() {
        cp = c;
        path = p;
        dirty = false;
        sel.clear();
        undoStack.clear();
        redoStack.clear();
      });
      _recheck();
      setStatus('${baseName(p)}: ${cp.used()} Kanäle, Firmware ${layouts[cp.layout]}.', 'ok');
    } on CpsFehler catch (e) {
      setStatus(e.message, 'achtung');
    }
  }

  Future<void> saveFile() async {
    final p = await saveAs('Kanalliste speichern', path != null ? baseName(path!) : 'K5Plus-Kanaele-${stamp()}.img',
        cp.toImg());
    if (p == null) return;
    setState(() {
      path = p;
      dirty = false;
    });
    setStatus('Gespeichert: ${baseName(p)} (CHIRP öffnet die Datei direkt).', 'ok');
  }

  Future<void> exportCsv() async {
    final p = await saveAs('Als Tabelle (CSV) speichern',
        path != null ? baseName(withExtension(path!, '.csv')) : 'K5Plus-Kanaele-${stamp()}.csv',
        Uint8List.fromList(utf8.encode(cp.toCsv())));
    if (p != null) setStatus('Tabelle geschrieben: ${baseName(p)} (CSV-Format von CHIRP).', 'tabelle');
  }

  Future<void> importCsv() async {
    final p = await pickOpen('Tabelle (CSV) einlesen', const ['csv', 'txt']);
    if (p == null) return;
    try {
      final items = csvToChannels(File(p).readAsStringSync());
      if (items.isEmpty) {
        setStatus('Keine Kanäle in der Tabelle erkannt.', 'achtung');
        return;
      }
      final start = sel.isEmpty ? 0 : (sel.toList()..sort()).first;
      snapshot();
      final slots = cp.place([for (final (_, c) in items) c], start: start);
      setState(() {
        sel
          ..clear()
          ..addAll(slots);
      });
      _recheck();
      setStatus('${slots.length} Kanäle aus ${baseName(p)} eingefügt (ab Platz ${slots.first + 1}).', 'ok');
    } on CpsFehler catch (e) {
      setStatus(e.message, 'achtung');
    }
  }

  // --- Gerät -----------------------------------------------------------------------------------
  Future<void> readDevice() async {
    final port = dev.selected;
    if (port == null) {
      setStatus('Erst im Flasher einen Anschluss wählen.', 'achtung');
      return;
    }
    if (!await _discardOk() || !mounted) return;
    final fw = dev.firmware;
    if (!await confirm(context, 'Vom Gerät lesen',
        'Gerät mit ${layouts[fw]} normal einschalten (nicht im Flash-Modus), dann OK. Es wird nur gelesen.',
        icon: 'anschluss')) {
      return;
    }
    await _busy(() async {
      setStatus('Kanalliste wird gelesen (${layouts[fw]}) …', 'anschluss');
      final l = await dev.open(port);
      Uint8List img;
      try {
        img = await kanaele.backup(l, fw, progress: _prog, log: (m) => setStatus(m, 'anschluss'));
      } finally {
        await l.close();
      }
      setState(() {
        cp = Codeplug.fromImg(img, fw);
        path = null;
        dirty = true;
        sel.clear();
        undoStack.clear();
        redoStack.clear();
      });
      _recheck();
      setStatus('${cp.used()} Kanäle vom Gerät gelesen (${layouts[fw]}).', 'ok');
    });
  }

  Future<void> writeDevice() async {
    final port = dev.selected;
    if (port == null) {
      setStatus('Erst im Flasher einen Anschluss wählen.', 'achtung');
      return;
    }
    final fw = dev.firmware;
    final problems = checkAll(cp).length;
    if (!await confirm(
        context,
        'Aufs Gerät schreiben?',
        '${cp.used()} Kanäle → Gerät mit ${layouts[fw]}.\n'
            '${fw != cp.layout ? 'Die Liste ist für ${layouts[cp.layout]} – die Leistung wird umgerechnet.\n' : ''}'
            '${problems > 0 ? '$problems Hinweise in „Prüfen“.\n' : ''}\n'
            'Alle 1000 Speicherplätze werden ersetzt, Einstellungen bleiben. Gerät normal einschalten (nicht im '
            'Flash-Modus). Weiter?',
        ok: 'Schreiben',
        warn: true,
        icon: 'zurueck')) {
      return;
    }
    await _busy(() async {
      setStatus('Kanalliste wird geschrieben (${layouts[fw]}) …', 'zurueck');
      final first = await dev.open(port);
      Link? second;
      try {
        await kanaele.restore(() => first, () async => second = await dev.open(port), fw, cp.toImg(),
            progress: _prog, log: (m) => setStatus(m, 'zurueck'), between: () async {
          await first.close();
          if (!mounted) return false;
          return confirm(context, 'Gerät neu starten',
              'Einstellungen sind gelesen.\n\nGerät jetzt aus- und wieder einschalten (normal, nicht im Flash-Modus), '
              'dann OK – danach wird die Kanalliste geschrieben.',
              icon: 'zurueck');
        });
      } finally {
        await first.close();
        await second?.close();
      }
      setStatus('Kanalliste ist auf dem Gerät: ${cp.used()} Kanäle.', 'ok');
    });
  }

  void _prog(int d, int t) {
    if (mounted) setState(() => progress = t > 0 ? d / t : 0);
  }

  Future<void> _busy(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      progress = 0;
    });
    try {
      await fn();
    } catch (e, st) {
      AppLog.error(e, st, 'Kanal-Editor');
      setStatus('Fehler: $e', 'achtung');
      await dev.dropBle();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // --- Vorlagen, Raster, Relais ----------------------------------------------------------------
  int get _start => ((int.tryParse(startSlot.text.trim()) ?? 1) - 1).clamp(0, channelCount - 1);

  void insertChannels(List<Channel> chans, String what) {
    try {
      snapshot();
      final slots = cp.place(chans, start: _start, overwrite: overwrite);
      setState(() {
        sel
          ..clear()
          ..addAll(slots);
      });
      _recheck();
      setStatus('$what: ${slots.length} Kanäle auf Platz ${slots.first + 1}–${slots.last + 1}.', 'ok');
      if (slots.isNotEmpty) jumpTo(slots.first);
      setState(() => sel.addAll(slots));
    } on CpsFehler catch (e) {
      undoStack.removeLast();
      setStatus(e.message, 'achtung');
    }
  }

  void _fillBand() {
    final b = bandList.firstWhere((b) => b.key == bandKey);
    rg['von']!.text = mhz(b.start, 4);
    rg['bis']!.text = mhz(b.start + b.step * 7, 4);
    rg['step']!.text = _khz(b.step);
    rg['prefix']!.text = b.key.toUpperCase();
    rgRxOnly = !b.tx;
    rgNarrow = b.key == 'pmr' || b.key == 'freenet';
  }

  String _khz(int hz) {
    var t = (hz / 1000).toStringAsFixed(3);
    t = t.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return t.replaceAll('.', ',');
  }

  void makeRaster() {
    try {
      final step = (double.parse(rg['step']!.text.replaceAll(',', '.')) * 1000).round();
      final chans = raster(parseMhz(rg['von']!.text), parseMhz(rg['bis']!.text), step,
          prefix: rg['prefix']!.text.trim(),
          duplex: rgDup,
          offset: rg['off']!.text.trim().isEmpty ? 0 : parseMhz(rg['off']!.text).abs(),
          rxOnly: rgRxOnly,
          narrow: rgNarrow,
          tone: rg['tone']!.text);
      insertChannels(chans, 'Raster');
    } on CpsFehler catch (e) {
      setStatus(e.message, 'achtung');
    } on FormatException {
      setStatus('Schrittweite in kHz angeben, z. B. 12,5.', 'achtung');
    }
  }

  Future<void> findRepeaters() async {
    _saveConfig();
    await _busy(() async {
      final home = position(loc.text);
      final r = double.tryParse(radius.text.replaceAll(',', '.')) ?? 50;
      List<Repeater> found;
      if (repSource == 'osm') {
        found = await fetchOsm(home.$1, home.$2, r, log: (m) => setStatus(m, 'release'));
      } else if (repSource == 'rm') {
        found = await fetchRepeatermap(token.text, lat: home.$1, lon: home.$2, log: (m) => setStatus(m, 'release'));
      } else {
        final p = await pickOpen('Relaisliste (CSV) öffnen', const ['csv', 'txt']);
        if (p == null) return;
        found = parseRepeaterCsv(File(p).readAsStringSync());
      }
      final bands = {if (rep2m) '2m', if (rep70) '70cm'};
      setState(() {
        reps = filterRepeaters(found, home: home, radiusKm: repSource == 'csv' ? null : r, bands: bands);
        repSel
          ..clear()
          ..addAll(List<int>.generate(reps.length, (i) => i));
      });
      setStatus('${reps.length} analoge Relais gefunden${repSource == 'osm' ? ' (Daten © OpenStreetMap-Mitwirkende, ODbL)' : ''}.',
          reps.isEmpty ? 'achtung' : 'ok');
    });
  }

  void takeRepeaters() {
    final chosen = [for (var i = 0; i < reps.length; i++) if (repSel.contains(i)) reps[i]];
    if (chosen.isEmpty) return;
    try {
      insertChannels([for (final r in chosen) r.toChannel(nameStyle: nameStyle, toneRx: repToneRx)], 'Relais');
    } on CpsFehler catch (e) {
      setStatus(e.message, 'achtung');
    }
  }

  Future<void> saveRepeaters() async {
    final p = await saveAs('Relaisliste als CSV', 'Relais-${stamp()}.csv', Uint8List.fromList(utf8.encode(repeaterCsv(reps))));
    if (p != null) setStatus('Relaisliste gespeichert: ${baseName(p)}', 'tabelle');
  }

  // --- Oberfläche ------------------------------------------------------------------------------
  Widget toolbar() {
    Widget b(String t, String? i, VoidCallback? on, {bool accent = false, String? tip}) =>
        Padding(padding: const EdgeInsets.only(right: 6), child: N8Button(t, icon: i, onPressed: busy ? null : on, accent: accent, tooltip: tip));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        b('Neu', 'neu', newFile),
        b('Öffnen', 'datei', openFile),
        b('Speichern', 'sichern', saveFile),
        PopupMenuButton<String>(
          enabled: !busy,
          tooltip: 'Tabelle (CSV) einlesen oder speichern',
          color: N8.navy,
          onSelected: (v) => v == 'in' ? importCsv() : exportCsv(),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'out', child: Text('Als CSV speichern …')),
            PopupMenuItem(value: 'in', child: Text('CSV einlesen (ab Auswahl) …')),
          ],
          child: Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: N8.line, borderRadius: BorderRadius.circular(8)),
            child: const Row(children: [N8Icon('tabelle', size: 20), SizedBox(width: 8), Text('CSV ▾')]),
          ),
        ),
        const SizedBox(width: 10),
        b('Vom Gerät lesen', 'anschluss', readDevice, tip: 'Anschluss und Firmware wie im Flasher (4 · Kanalliste)'),
        b('Aufs Gerät schreiben', 'zurueck', writeDevice, accent: true),
        const SizedBox(width: 10),
        IconButton(tooltip: 'Rückgängig', onPressed: undoStack.isEmpty ? null : undo, icon: const Icon(Icons.undo)),
        IconButton(tooltip: 'Wiederholen', onPressed: redoStack.isEmpty ? null : redo, icon: const Icon(Icons.redo)),
      ]),
    );
  }

  Widget infoRow() {
    return Row(children: [
      Expanded(
        child: Text(
          '${path != null ? baseName(path!) : 'Neue Kanalliste'}${dirty ? ' • geändert' : ''} · ${cp.used()} von $channelCount Plätzen belegt',
          style: dimStyle,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const Text('Firmware:', style: dimStyle),
      const SizedBox(width: 6),
      SegmentedButton<String>(
        segments: [for (final e in layouts.entries) ButtonSegment(value: e.key, label: Text(e.value))],
        selected: {cp.layout},
        showSelectedIcon: false,
        onSelectionChanged: (s) => changeLayout(s.first),
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: N8.blue,
          selectedForegroundColor: N8.onBlue,
          backgroundColor: N8.navy,
          visualDensity: VisualDensity.compact,
        ),
      ),
    ]);
  }

  Widget table() {
    final v = visible;
    const rowH = 26.0;
    Widget header = Container(
      color: N8.navy,
      height: 30,
      child: Row(children: [
        for (final c in _cols)
          _cell(c, InkWell(
            onTap: c.key == 'name' || c.key == 'rx' ? () => sortBy(c.key == 'rx' ? 'freq' : 'name') : null,
            child: Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
          )),
        const Expanded(child: Padding(padding: EdgeInsets.only(left: 6), child: Text('Hinweis', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)))),
      ]),
    );
    return Column(children: [
      header,
      Expanded(
        child: ListView.builder(
          controller: tableScroll,
          itemExtent: rowH,
          itemCount: v.length,
          itemBuilder: (_, k) {
            final i = v[k];
            final c = cp.channels[i];
            final h = hints[i];
            final color = c == null
                ? N8.faint
                : (h != null ? N8.orange : (c.tx == null ? N8.sky : N8.text));
            final selected = sel.contains(i);
            return GestureDetector(
              onTap: () => tapRow(i),
              child: Container(
                color: selected ? N8.blue.withValues(alpha: 0.25) : (k.isOdd ? N8.rowOdd : N8.card),
                child: Row(children: [
                  for (final col in _cols)
                    _cell(col, Text(cell(i, col.key),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: col.key == 'nr' ? N8.dim : color, fontSize: 12.5))),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(h?.first ?? '', overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: N8.orange, fontSize: 12)),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _cell(_Col c, Widget child) => SizedBox(
        width: c.width,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Align(alignment: c.right ? Alignment.centerRight : Alignment.centerLeft, child: child),
        ),
      );

  Widget ops() {
    Widget o(String t, VoidCallback on) => Padding(
          padding: const EdgeInsets.only(right: 4),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                foregroundColor: N8.text,
                side: const BorderSide(color: N8.line),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                visualDensity: VisualDensity.compact),
            onPressed: busy ? null : on,
            child: Text(t),
          ),
        );
    return Wrap(runSpacing: 4, children: [
      o('Neu', newChannel),
      o('Löschen', deleteSel),
      o('▲', () => move(-1)),
      o('▼', () => move(1)),
      o('Kopieren', copySel),
      o('Einfügen', paste),
      PopupMenuButton<String>(
        tooltip: 'Sortieren (Auswahl oder alle)',
        color: N8.navy,
        onSelected: sortBy,
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'freq', child: Text('nach Frequenz')),
          PopupMenuItem(value: 'name', child: Text('nach Name')),
          PopupMenuItem(value: 'ton', child: Text('nach Subton')),
        ],
        child: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(border: Border.all(color: N8.line), borderRadius: BorderRadius.circular(20)),
          child: const Text('Sortieren ▾'),
        ),
      ),
      o('Lücken schließen', compact),
      o('Doppelte', selectDupes),
    ]);
  }

  int formGen = 0;

  Widget _drop<T>(String label, T? value, List<(T, String)> items, ValueChanged<T?> on, {double width = 150}) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T>(
        key: ValueKey('$label/$formGen/$value'),
        isExpanded: true,
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        dropdownColor: N8.navy,
        hint: Text(sel.length > 1 ? '(unverändert)' : '', style: dimStyle),
        items: [for (final (v, t) in items) DropdownMenuItem(value: v, child: Text(t, overflow: TextOverflow.ellipsis))],
        onChanged: on,
      ),
    );
  }

  Widget _field(String key, String label, {double width = 150, String? hint}) => SizedBox(
        width: width,
        child: TextField(
          controller: f[key],
          decoration: InputDecoration(labelText: label, hintText: hint ?? (sel.length > 1 ? '(unverändert)' : null)),
          onSubmitted: (_) => apply(),
        ),
      );

  Widget editor() {
    final n = sel.length;
    final title = n == 0
        ? 'Kanal bearbeiten – erst in der Liste wählen'
        : (n == 1 ? 'Platz ${sel.first + 1} bearbeiten' : '$n Plätze gemeinsam bearbeiten (leer = unverändert)');
    final offLabel = fDup == 'split' ? 'TX MHz' : 'Ablage MHz';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const N8Icon('kanaele', size: 22),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _field('name', 'Name', width: 140),
        _field('rx', 'RX MHz', width: 120),
        _drop<String>('Ablage', fDup, [for (final d in duplexes) (d, duplexText[d]!)], (v) => setState(() => fDup = v)),
        _field('off', offLabel, width: 120),
        _toneField('ttx', 'Ton TX'),
        _toneField('trx', 'Ton RX'),
        _drop<String>('Leistung', fPw, [for (final p in powers) (p, powerText[p]!)], (v) => setState(() => fPw = v),
            width: 120),
        _drop<String>('Breite', fBw, const [('w', 'Breit 25 kHz'), ('n', 'Schmal 12,5 kHz')], (v) => setState(() => fBw = v)),
        _drop<String>('Suchlauf', fScan, const [('j', 'ja'), ('n', 'nein')], (v) => setState(() => fScan = v), width: 110),
        _drop<String>('Sperre belegt', fBcl, const [('j', 'ja'), ('n', 'nein')], (v) => setState(() => fBcl = v),
            width: 130),
        _drop<String>('PTT-ID', fPtt, [for (var i = 0; i < pttIds.length; i++) ('$i', pttIds[i])],
            (v) => setState(() => fPtt = v), width: 120),
        if (cp.layout == 'werk')
          _drop<String>('Verschlüsselung', fScr, const [('0', 'Aus'), ('1', '1'), ('2', '2'), ('3', '3')],
              (v) => setState(() => fScr = v), width: 140),
        _field('comment', 'Kommentar', width: 320),
        N8Button('Übernehmen', icon: 'ok', accent: true, onPressed: n == 0 || busy ? null : apply),
      ]),
    ]);
  }

  Widget _toneField(String key, String label) => SizedBox(
        width: 124,
        child: TextField(
          controller: f[key],
          decoration: InputDecoration(
            labelText: label,
            hintText: sel.length > 1 ? '(unverändert)' : 'aus',
            suffixIconConstraints: const BoxConstraints(maxWidth: 28, maxHeight: 28),
            suffixIcon: PopupMenuButton<String>(
              tooltip: 'Subton wählen (CTCSS oder DCS)',
              padding: EdgeInsets.zero,
              color: N8.navy,
              icon: const Icon(Icons.arrow_drop_down, size: 20),
              onSelected: (t) => setState(() => f[key]!.text = t),
              itemBuilder: (_) => [
                const PopupMenuItem(value: '', height: 30, child: Text('aus')),
                for (final t in tones.skip(1)) PopupMenuItem(value: t, height: 30, child: Text(t)),
              ],
            ),
          ),
          onSubmitted: (_) => apply(),
        ),
      );

  // --- rechte Seite ----------------------------------------------------------------------------
  Widget _startRow({bool withOverwrite = true}) => Row(children: [
        const Text('ab Platz', style: dimStyle),
        const SizedBox(width: 6),
        SizedBox(width: 70, child: TextField(controller: startSlot)),
        if (withOverwrite) ...[
          const SizedBox(width: 8),
          Checkbox(value: overwrite, onChanged: (v) => setState(() => overwrite = v ?? false)),
          const Text('überschreiben'),
        ],
      ]);

  Widget pageTemplates() => Padding(padding: const EdgeInsets.only(top: 8), child: _pageTemplates());

  Widget _pageTemplates() {
    final t = templates.firstWhere((t) => t.key == tplKey);
    final preview = t.build();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Vorlagen – feste Frequenzlisten zum Einfügen', style: dimStyle),
      const SizedBox(height: 6),
      Expanded(
        flex: 3,
        // eigenes Material: sonst verdeckt die Karte die Auswahlfarbe der Zeilen (Ablauftest fand das)
        child: Material(
          type: MaterialType.transparency,
          child: ListView(children: [
          for (final x in templates)
            ListTile(
              dense: true,
              selected: x.key == tplKey,
              selectedTileColor: N8.blue.withValues(alpha: 0.18),
              selectedColor: N8.blue,
              leading: const N8Icon('kanaele', size: 20),
              title: Text(x.title, style: const TextStyle(fontSize: 13)),
              trailing: Text('${x.build().length}', style: dimStyle),
              onTap: () => setState(() => tplKey = x.key),
            ),
          ]),
        ),
      ),
      const Divider(),
      Expanded(
        flex: 2,
        child: ListView(children: [
          for (final c in preview.take(60))
            Text('${mhz(c.rx).padLeft(10)}  ${c.name.padRight(12)}  ${duplexText[c.duplex]}${c.toneTx.isNotEmpty ? '  ${c.toneTx}' : ''}',
                style: monoStyle),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        _startRow(),
        const Spacer(),
        N8Button('Einfügen', icon: 'kanaele', accent: true, onPressed: busy ? null : () => insertChannels(t.build(), t.title.split(' – ').first)),
      ]),
      const SizedBox(height: 4),
      const Text('PMR446 und Freenet sind Simplex-Kanäle (schmal, Niedrig) – Senden dort nur mit FLOCK = CE+PMR/FN. '
          'Ab Werk sendet das Gerät nur im Amateurfunk (FLOCK = CE HAM).', style: TextStyle(color: N8.yellow, fontSize: 12)),
    ]);
  }

  Widget pageBands() => Padding(padding: const EdgeInsets.only(top: 8), child: _pageBands());

  Widget _pageBands() {
    final b = bandList.firstWhere((b) => b.key == bandKey);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Bandplan (IARU Region 1, vereinfacht)', style: dimStyle),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final x in bandList)
          ChoiceChip(
            label: Text(x.name),
            selected: x.key == bandKey,
            selectedColor: N8.blue,
            labelStyle: TextStyle(color: x.key == bandKey ? N8.onBlue : N8.text),
            checkmarkColor: N8.onBlue,
            backgroundColor: N8.navy,
            onSelected: (_) => setState(() {
              bandKey = x.key;
              _fillBand();
            }),
          ),
      ]),
      const SizedBox(height: 8),
      Text('${mhz(b.start, 4)} – ${mhz(b.end, 4)} MHz · Raster ${_khz(b.step)} kHz · '
          '${b.tx ? 'Senden ab Werk erlaubt (CE HAM)' : 'ab Werk nur Empfang'}', style: const TextStyle(fontSize: 13)),
      if (b.hinweis.isNotEmpty) Text(b.hinweis, style: const TextStyle(color: N8.yellow, fontSize: 12)),
      const SizedBox(height: 6),
      Expanded(
        child: Container(
          decoration: BoxDecoration(color: N8.navy, borderRadius: BorderRadius.circular(6)),
          child: ListView(padding: const EdgeInsets.all(8), children: [
            for (final (a, z, t) in b.segments)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(
                      width: 170,
                      child: Text(a == z ? a.toStringAsFixed(4) : '${a.toStringAsFixed(4)} – ${z.toStringAsFixed(4)}',
                          style: monoStyle)),
                  Expanded(child: Text(t, style: const TextStyle(fontSize: 13))),
                ]),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      const Text('Raster erzeugen', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: 110, child: TextField(controller: rg['von'], decoration: const InputDecoration(labelText: 'von MHz'))),
        SizedBox(width: 110, child: TextField(controller: rg['bis'], decoration: const InputDecoration(labelText: 'bis MHz'))),
        SizedBox(width: 90, child: TextField(controller: rg['step'], decoration: const InputDecoration(labelText: 'Schritt kHz'))),
        SizedBox(width: 90, child: TextField(controller: rg['prefix'], decoration: const InputDecoration(labelText: 'Name'))),
        _drop<String>('Ablage', rgDup, const [('', 'Simplex'), ('+', '+ Ablage'), ('-', '− Ablage')],
            (v) => setState(() => rgDup = v ?? ''), width: 120),
        SizedBox(width: 90, child: TextField(controller: rg['off'], decoration: const InputDecoration(labelText: 'MHz'))),
        SizedBox(width: 90, child: TextField(controller: rg['tone'], decoration: const InputDecoration(labelText: 'Ton TX'))),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: rgRxOnly, onChanged: (v) => setState(() => rgRxOnly = v ?? false)),
          const Text('Nur Empfang'),
          Checkbox(value: rgNarrow, onChanged: (v) => setState(() => rgNarrow = v ?? false)),
          const Text('Schmal'),
        ]),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        _startRow(),
        const Spacer(),
        N8Button('Erzeugen', icon: 'kanaele', accent: true, onPressed: busy ? null : makeRaster),
      ]),
    ]);
  }

  Widget pageRepeaters() => Padding(padding: const EdgeInsets.only(top: 8), child: _pageRepeaters());

  Widget _pageRepeaters() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
            width: 170,
            child: TextField(
                controller: loc,
                decoration: const InputDecoration(labelText: 'Standort', helperText: 'Locator oder Breite, Länge'))),
        SizedBox(width: 90, child: TextField(controller: radius, decoration: const InputDecoration(labelText: 'Umkreis km'))),
        _drop<String>('Quelle', repSource, const [('osm', 'OpenStreetMap'), ('rm', 'repeatermap.de'), ('csv', 'Tabelle (CSV)')],
            (v) => setState(() => repSource = v ?? 'osm'), width: 170),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: rep2m, onChanged: (v) => setState(() => rep2m = v ?? true)),
          const Text('2 m'),
          Checkbox(value: rep70, onChanged: (v) => setState(() => rep70 = v ?? true)),
          const Text('70 cm'),
        ]),
        if (repSource == 'rm')
          SizedBox(width: 220, child: TextField(controller: token, decoration: const InputDecoration(labelText: 'Token (repeatermap.de)'))),
        N8Button('Suchen', icon: 'release', accent: true, onPressed: busy ? null : findRepeaters),
      ]),
      const SizedBox(height: 8),
      Container(
        color: N8.navy,
        height: 26,
        child: const Row(children: [
          SizedBox(width: 36),
          SizedBox(width: 80, child: Text('Rufz.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          SizedBox(width: 86, child: Text('Ausgabe', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          SizedBox(width: 62, child: Text('Ablage', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          SizedBox(width: 50, child: Text('Ton', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          SizedBox(width: 54, child: Text('km', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
          Expanded(child: Text('Ort', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: reps.length,
          itemExtent: 28,
          itemBuilder: (_, i) {
            final r = reps[i];
            final sh = r.shift / 1e6;
            return InkWell(
              onTap: () => setState(() => repSel.contains(i) ? repSel.remove(i) : repSel.add(i)),
              child: Container(
                color: i.isOdd ? N8.rowOdd : Colors.transparent,
                child: Row(children: [
                  SizedBox(
                      width: 36,
                      child: Checkbox(
                          value: repSel.contains(i),
                          onChanged: (v) => setState(() => v == true ? repSel.add(i) : repSel.remove(i)))),
                  SizedBox(width: 80, child: Text(r.call, style: const TextStyle(fontSize: 12.5))),
                  SizedBox(width: 86, child: Text(mhz(r.out, 4), style: const TextStyle(fontSize: 12.5))),
                  SizedBox(width: 62, child: Text('${sh >= 0 ? '+' : ''}${sh.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12.5))),
                  SizedBox(width: 50, child: Text(r.ctcss, style: const TextStyle(fontSize: 12.5))),
                  SizedBox(width: 54, child: Text(r.distance?.toStringAsFixed(0) ?? '', style: const TextStyle(fontSize: 12.5))),
                  Expanded(
                      child: Text('${r.city}${r.note.isNotEmpty ? ' · ${r.note}' : ''}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: r.note.isNotEmpty ? N8.orange : N8.text))),
                ]),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _drop<String>('Name', nameStyle, const [('call', 'Rufzeichen'), ('call+ort', 'Rufz. + Ort'), ('ort', 'Ort')],
            (v) => setState(() => nameStyle = v ?? 'call'), width: 140),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: repToneRx, onChanged: (v) => setState(() => repToneRx = v ?? false)),
          const Text('Ton auch beim Empfang'),
        ]),
        _startRow(withOverwrite: false),
        TextButton(onPressed: reps.isEmpty ? null : saveRepeaters, child: const Text('Als CSV …')),
        N8Button('Übernehmen (${repSel.length})', icon: 'kanaele', accent: true,
            onPressed: repSel.isEmpty || busy ? null : takeRepeaters),
      ]),
      const SizedBox(height: 4),
      const Text('Daten OpenStreetMap: © OpenStreetMap-Mitwirkende, ODbL. repeatermap.de braucht einen Zugangsschlüssel '
          '(auf Anfrage beim Betreiber). Nur analoge FM-Relais.', style: TextStyle(color: N8.dim, fontSize: 11.5)),
    ]);
  }

  Widget pageCheck() => Padding(padding: const EdgeInsets.only(top: 8), child: _pageCheck());

  Widget _pageCheck() {
    final res = checkAll(cp);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        N8Icon(res.isEmpty ? 'ok' : 'achtung', size: 28),
        const SizedBox(width: 8),
        Expanded(
            child: Text(res.isEmpty ? 'Keine Hinweise – die Liste passt.' : '${res.length} Hinweise',
                style: const TextStyle(fontWeight: FontWeight.bold))),
      ]),
      const SizedBox(height: 4),
      const Text('Antippen springt zum Kanal. Senden ab Werk nur im Amateurfunk (FLOCK = CE HAM).', style: dimStyle),
      const SizedBox(height: 6),
      Expanded(
        child: ListView.builder(
          itemCount: res.length,
          itemBuilder: (_, k) {
            final (i, t) = res[k];
            return InkWell(
              onTap: () => jumpTo(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 50, child: Text('${i + 1}', style: const TextStyle(color: N8.dim))),
                  Expanded(child: Text(t, style: const TextStyle(color: N8.orange, fontSize: 13))),
                ]),
              ),
            );
          },
        ),
      ),
      const Divider(),
      const Text('Belegung nach Band', style: dimStyle),
      Wrap(spacing: 8, children: [
        for (final e in (cp.stats().entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
          Chip(label: Text('${e.key}: ${e.value}'), backgroundColor: N8.navy),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        toolbar(),
        const SizedBox(height: 6),
        infoRow(),
        const SizedBox(height: 8),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 3,
              child: Container(
                decoration: BoxDecoration(color: N8.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: N8.line)),
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const N8Icon('kanaele', size: 26),
                    const SizedBox(width: 8),
                    const Text('Kanäle', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Suchen (Name, MHz, Nr)'),
                        onChanged: (v) => setState(() => search = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Checkbox(value: showEmpty, onChanged: (v) => setState(() => showEmpty = v ?? false)),
                    const Text('Leere Plätze zeigen'),
                  ]),
                  const SizedBox(height: 6),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: table())),
                  const SizedBox(height: 6),
                  ops(),
                  const SizedBox(height: 8),
                  editor(),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Container(
                decoration: BoxDecoration(color: N8.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: N8.line)),
                child: Column(children: [
                  TabBar(controller: tabs, tabs: const [
                    Tab(icon: N8Icon('kanaele', size: 20), text: 'Frequenzlisten'),
                    Tab(icon: N8Icon('tabelle', size: 20), text: 'Bandlisten'),
                    Tab(icon: N8Icon('release', size: 20), text: 'Relais'),
                    Tab(icon: N8Icon('achtung', size: 20), text: 'Prüfen'),
                  ]),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: TabBarView(controller: tabs, children: [pageTemplates(), pageBands(), pageRepeaters(), pageCheck()]),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        if (busy) LinearProgressIndicator(value: progress, minHeight: 6),
        const SizedBox(height: 4),
        Row(children: [
          N8Icon(statusIcon, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(status, style: const TextStyle(color: N8.dim), overflow: TextOverflow.ellipsis)),
        ]),
      ]),
    );
  }
}
