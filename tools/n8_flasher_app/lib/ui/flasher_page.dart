// N8-Flasher: Firmware, Werks-Firmware (NRF), Apps und Startbild aufspielen, Kanalliste sichern.
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/applog.dart';
import '../core/bootloader.dart';
import '../core/codeplug.dart' show Codeplug, CpsFehler, parseImg;
import '../core/firmware.dart';
import '../core/kanaele.dart' as kanaele;
import '../core/link.dart';
import 'device.dart';
import 'files.dart';
import 'theme.dart';

class FlasherPage extends StatefulWidget {
  final Devices devices;
  final VoidCallback openEditor;
  final VoidCallback? openLog;
  final String? demoTag;
  const FlasherPage({super.key, required this.devices, required this.openEditor, this.openLog, this.demoTag});

  @override
  State<FlasherPage> createState() => _FlasherPageState();
}

class _FlasherPageState extends State<FlasherPage> {
  Devices get dev => widget.devices;
  String variant = '';
  String source = 'n8';
  String? file;
  final List<bool> checks = [false, false, false];
  Release? release;
  String releaseText = 'Release wird gesucht …';
  bool checking = false;
  bool busy = false;
  String? btOk; // Anschluss, für den der Bluetooth-Flashtest bestanden wurde
  double progress = 0;
  String status = 'Bereit.';
  String statusIcon = 'info';
  final List<String> logLines = [];
  final ScrollController logScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    dev.addListener(_changed);
    log('N8-Flasher $appVersion · Zwischenspeicher: ${cachedDirText()}');
    if (widget.demoTag != null) {
      _demo(widget.demoTag!);
    } else {
      dev.refreshSerial(log: log);
      if (dev.all.isEmpty) setStatus('Kein Anschluss gefunden – Kabel einstecken und ↻ drücken.', 'achtung');
      loadRelease();
    }
  }

  void _demo(String tag) {
    variant = 'NRF';
    for (var i = 0; i < checks.length; i++) {
      checks[i] = true;
    }
    release = Release(tag, '', {'N8-K5Plus-NRF-$tag.BF': '', 'N8-K5Plus-$tag.zip': '', 'N8-K5Plus-$tag.BF': ''});
    status = 'Neuestes Release $tag gefunden.';
    statusIcon = 'ok';
    logLines
      ..clear()
      ..addAll([
        'N8-Flasher $tag',
        'Neuestes Release: $tag',
        'Statistik: 0 Wiederholungen, 0 verlorene Bestätigungen, 0 Neustarts · 58 Pakete in 5.7 s (10.2 KB/s)',
      ]);
  }

  String cachedDirText() {
    try {
      return cached('').parent.path;
    } catch (_) {
      return '–';
    }
  }

  @override
  void dispose() {
    dev.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void log(String msg) {
    AppLog.line(msg);
    if (!mounted) return;
    setState(() => logLines.add(msg));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (logScroll.hasClients) logScroll.jumpTo(logScroll.position.maxScrollExtent);
    });
  }

  void onProgress(int done, int total) {
    if (mounted) setState(() => progress = total > 0 ? done / total : 0);
  }

  void setStatus(String text, [String icon = 'info']) {
    AppLog.line('Status: $text');
    if (mounted) {
      setState(() {
        status = text;
        statusIcon = icon;
      });
    }
  }

  // --- Abläufe ---------------------------------------------------------------------------------
  Future<void> worker(Future<void> Function() fn) async {
    setState(() => busy = true);
    try {
      await fn();
    } on PruefFehler catch (e) {
      log('Abgebrochen, nichts geschrieben: $e');
      setStatus('Nichts geschrieben: $e', 'achtung');
    } on LinkError catch (e) {
      log('Anschluss-Fehler: $e');
      setStatus('Anschluss nicht nutzbar – richtiger Anschluss? Kabel fest?', 'achtung');
      await dev.dropBle();
    } catch (e, st) {
      AppLog.error(e, st, 'Flasher');
      log('$e');
      setStatus('Fehler: $e', 'achtung');
      await dev.dropBle();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<T> withLink<T>(Future<T> Function(Link l) fn) async {
    final l = await dev.open(dev.selected!);
    try {
      return await fn(l);
    } finally {
      await l.close();
    }
  }

  Future<void> loadRelease() async {
    if (checking) return;
    setState(() {
      checking = true;
      releaseText = 'Release wird gesucht …';
    });
    setStatus('GitHub wird geprüft …', 'release');
    try {
      final r = await latestRelease();
      release = r;
      log('Neuestes Release: ${r.tag} (${r.url})');
      if (appVersion != 'dev' && r.tag != appVersion) {
        log('Hinweis: Es gibt einen neueren N8-Flasher (${r.tag}) unter Releases.');
      }
      setStatus('Neuestes Release ${r.tag} gefunden.', 'ok');
    } catch (e) {
      release = null;
      releaseText = 'GitHub nicht erreichbar – eigene Datei geht trotzdem';
      log('GitHub-Prüfung fehlgeschlagen: $e');
      setStatus('Release nicht geladen: $e', 'achtung');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> scanBle() async {
    setStatus('Suche Bluetooth-Adapter (TIDRADIO TD-BL-1) …', 'bluetooth');
    await worker(() async {
      final found = await dev.scanBle();
      log('Bluetooth: ${found.length} Geräte gefunden${found.take(8).map((a) => '\n  ble:${a.address}  ${a.name}').join()}');
      final tid = found.any((a) => a.isTidradio);
      setStatus(
          tid
              ? 'TIDRADIO-Adapter gefunden – jetzt „Verbindung prüfen“.'
              : 'Kein TIDRADIO-Adapter gefunden. Adapter eingeschaltet und am Funkgerät?',
          tid ? 'ok' : 'achtung');
    });
  }

  Future<void> testLink() async {
    final port = dev.selected!;
    if (!await confirm(
        context,
        'Verbindung prüfen',
        'Gerät normal einschalten (nicht im Flash-Modus).\n\nDer Flasher meldet sich einmal wie CHIRP '
            '(Werks-Firmware) und einmal wie N8-K5Plus an und zeigt, wer antwortet. Es wird nichts gelesen oder '
            'geschrieben. Zeigt das Gerät danach „PC“ o. Ä., einfach aus- und wieder einschalten.',
        icon: 'anschluss')) {
      return;
    }
    await worker(() async {
      setStatus('Prüfe die Verbindung zum Funkgerät …', 'anschluss');
      log('Verbindung prüfen über $port:');
      String? who;
      if (dev.isBle) {
        who = await probeBle(port);
      } else {
        who = await withLink((l) => kanaele.probeOnce(l, log));
      }
      if (who != null) {
        dev.setFirmware(who);
        setStatus(
            '${who == 'werk' ? 'Werks-Firmware' : 'N8-K5Plus'} antwortet – die Verbindung reicht Daten mit 115200 Baud '
            'durch${dev.isBle ? ', Datenkanal gemerkt.' : '.'}',
            'ok');
      } else if (dev.isBle) {
        setStatus('Kein Datenkanal des Adapters liefert eine gültige Antwort – bitte mit Kabel arbeiten und das '
            'Protokoll schicken.', 'achtung');
      } else {
        setStatus('Keine gültige Antwort – Einzelheiten im Protokoll.', 'achtung');
      }
    });
  }

  /// Probiert jeden möglichen Datenkanal des Adapters; der funktionierende wird gemerkt (n8_kanaele._probe_ble).
  Future<String?> probeBle(String port) async {
    final first = await dev.open(port);
    final inner = first.describe();
    final ble = await dev.currentBle();
    if (ble != null && ble.adapter.isNotEmpty) {
      log('  Adapter erkannt: ${ble.adapter}');
      return kanaele.probeOnce(first, log);
    }
    log(inner);
    final pairs = ble == null ? <(String, String, String)>[] : ble.candidates();
    await dev.dropBle();
    log('  ${pairs.length} mögliche Datenkanäle');
    for (final (_, wr, nt) in pairs) {
      log('Datenkanal schreiben ${wr.substring(4, 8)} / melden ${nt.substring(4, 8)}:');
      await Future<void>.delayed(const Duration(seconds: 1));
      Link l;
      try {
        l = await dev.open(port, channel: (wr, nt));
      } catch (e) {
        log('  nicht nutzbar: $e');
        continue;
      }
      try {
        final who = await kanaele.probeOnce(l, log);
        if (who != null) {
          dev.saveBleChannel(port, wr, nt);
          log('  → Dieser Datenkanal funktioniert und wird gemerkt.');
          return who;
        }
      } finally {
        await l.close();
      }
    }
    return null;
  }

  Future<void> btFlashTestRun() async {
    final port = dev.selected!;
    if (!await confirm(
        context,
        'Bluetooth-Flashtest',
        '1. Funkgerät ausschalten, Adapter eingesteckt lassen.\n'
            '2. Beide Seitentasten halten und einschalten – das Display bleibt dunkel (Flash-Modus).\n\n'
            'Der Flasher schickt dann Testpakete in voller Größe mit einem Befehl, den der Bootloader nicht kennt. '
            'Er prüft sie und verwirft sie – es wird NICHTS geschrieben. Danach Gerät aus- und wieder einschalten.',
        icon: 'bluetooth')) {
      return;
    }
    await worker(() async {
      setStatus('Bluetooth-Flashtest läuft – es wird nichts geschrieben …', 'bluetooth');
      log('Bluetooth-Flashtest über $port:');
      final (good, total) = await withLink((l) => btFlashTest(l, log));
      if (good >= (total < btTestMinGood ? total : btTestMinGood)) {
        btOk = port;
        setStatus('Flashtest bestanden ($good/$total). Flashen per Bluetooth ist freigegeben – USB-Kabel trotzdem '
            'als Rückweg bereithalten.', 'ok');
      } else {
        btOk = null;
        setStatus('Flashtest nicht bestanden ($good/$total heil). Zum Flashen das USB-Kabel nehmen. Gerät aus- und '
            'wieder einschalten.', 'achtung');
      }
    });
  }

  Future<void> chooseFile() async {
    final p = await pickOpen('.BF-Datei wählen', const ['BF', 'bf']);
    setState(() {
      if (p != null) {
        file = p;
        source = 'datei';
      } else if (file == null) {
        source = 'n8';
      }
    });
  }

  /// Holt und prüft die gewählte Datei. Gibt (bf, beschreibung, bezeichnung) zurück.
  Future<(Uint8List, String, String)> prepare() async {
    if (source == 'n8') {
      final rel = release ?? await latestRelease();
      final a = rel.pick(variants[variant]!.asset);
      if (a == null) throw PruefFehler('Release ${rel.tag} hat keine Datei für Platine $variant.');
      final bf = await fetchCached(a.$1, a.$2, log, onProgress);
      return (bf, checkImage(bf, 'n8', variant), '${a.$1} (${rel.tag})');
    }
    if (source.startsWith('werk:')) {
      final (name, sha) = stock[source.substring(5)]!;
      final bf = await fetchCached(name, stockBase + name, log, onProgress);
      try {
        return (bf, checkImage(bf, 'werk', variant, sha256hex: sha), name);
      } on PruefFehler {
        try {
          cached(name).deleteSync();
        } catch (_) {}
        rethrow;
      }
    }
    final bf = File(file!).readAsBytesSync();
    return (bf, checkImage(bf, 'datei', variant), baseName(file!));
  }

  Future<void> startFlash() async {
    final port = dev.selected!, v = variant, src = source;
    setState(() => progress = 0);
    setStatus('Datei wird geholt und geprüft …', 'release');
    late Uint8List bf;
    late String desc, label;
    var ok = false;
    await worker(() async {
      (bf, desc, label) = await prepare();
      log('Geprüft: $label – $desc');
      ok = true;
    });
    if (!ok || !mounted) return;
    final werk = src.startsWith('werk');
    if (!await confirm(
        context,
        'Wirklich flashen?',
        'Platine: $v\nDatei: $label\n$desc\nAnschluss: $port\n\n'
            '${werk ? 'Danach läuft wieder die Werks-Firmware. Kanäle anschließend unter 4 · Kanalliste zurückspielen.\n\n' : ''}'
            '${dev.isBle ? 'ACHTUNG: Übertragung per Bluetooth (TD-BL-1) – experimentell. Bei Abbruch mit Kabel neu flashen.\n\n' : ''}'
            'Flashen ist endgültig. Jetzt schreiben?',
        ok: 'Flashen',
        warn: true)) {
      setStatus('Abgebrochen – nichts geschrieben.');
      return;
    }
    if (!mounted) return;
    if (!await confirm(
        context,
        'Flash-Modus',
        '1. Funkgerät ausschalten, Kabel eingesteckt lassen.\n'
            '2. Beide kleinen Seitentasten (unter der PTT) gedrückt halten.\n'
            '3. Einschalten – das Display bleibt dunkel.\n\n'
            'Dann OK drücken. Während des Schreibens Kabel und Gerät nicht berühren.',
        icon: 'flashen')) {
      setStatus('Abgebrochen – nichts geschrieben.');
      return;
    }
    await worker(() async {
      setStatus('Schreibe Firmware … nicht berühren!', 'flashen');
      await withLink((l) => flashFirmware(bf, l, log: log, progress: onProgress));
      if (werk) {
        setStatus('Werks-Firmware ist drauf. Kanäle unter 4 · Kanalliste zurückspielen.', 'ok');
        return;
      }
      setStatus('Firmware ist drauf. Jetzt fehlen noch die Apps (Menü, Einstellungen, FM …).', 'ok');
      if (!mounted) return;
      // ohne Apps zeigt das N8-Menü nur EMPTY – gleich anbieten, sie aufzuspielen
      if (await confirm(
          context,
          'Apps aufspielen',
          'Die Firmware ist drauf. Ohne Apps zeigt das N8-Menü nur EMPTY, und Einstellungen, FM-Radio und Suchlauf '
              'fehlen.\n\nGerät jetzt normal einschalten (nicht im Flash-Modus), Bereitschaftsanzeige abwarten, dann '
              'OK – die Apps und das Startbild werden aufgespielt.',
          icon: 'apps')) {
        await _installApps();
        setStatus('Firmware, Apps und Startbild sind drauf.', 'ok');
      } else {
        setStatus('Firmware ist drauf. Gerät normal starten, dann „Apps + Startbild aufspielen“.', 'ok');
      }
    });
  }

  Future<void> _installApps() async {
    final rel = release ?? await latestRelease();
    final a = rel.pick(zipAsset);
    if (a == null) throw PruefFehler('Release ${rel.tag} hat kein Paket mit Apps.');
    setStatus('Apps werden aufgespielt …', 'apps');
    final zip = await fetchCached(a.$1, a.$2, log, onProgress);
    await withLink((l) => installApps(l, zip, log, onProgress));
  }

  Future<void> startApps() async {
    if (!await confirm(
        context,
        'Apps + Startbild',
        'Nur mit N8-Firmware auf dem Gerät.\n\nGerät normal einschalten (nicht im Flash-Modus) und warten, bis die '
            'Bereitschaftsanzeige erscheint. Dann OK.',
        icon: 'apps')) {
      return;
    }
    setState(() => progress = 0);
    await worker(() async {
      await _installApps();
      setStatus('Apps und Startbild sind drauf.', 'ok');
    });
  }

  String fwText() => dev.firmware == 'werk' ? 'Werks-Firmware' : 'N8-K5Plus';

  Future<void> startBackup() async {
    final fw = dev.firmware;
    if (!await confirm(
        context,
        'Kanalliste sichern',
        'Gerät mit ${fwText()} normal einschalten (nicht im Flash-Modus), Kabel bzw. Adapter anschließen. Dann OK.\n\n'
            'Das Sichern liest nur – am Gerät wird nichts verändert. Danach wählst du, wo die Datei hinkommt.',
        icon: 'sichern')) {
      return;
    }
    setState(() => progress = 0);
    await worker(() async {
      setStatus('Kanalliste wird gelesen (${fwText()}) …', 'sichern');
      final img = await withLink((l) => kanaele.backup(l, fw, progress: onProgress, log: log));
      final path = await saveAs('Kanalliste sichern als …', 'K5Plus-Kanaele-${stamp()}.img', img);
      if (path == null) {
        setStatus('Gelesen, aber nicht gespeichert (Dialog abgebrochen).', 'achtung');
        return;
      }
      final (mem, _) = parseImg(img);
      final csvPath = withExtension(path, '.csv');
      File(csvPath).writeAsStringSync(Codeplug(mem, fw).toCsv());
      final n = kanaele.usedChannels(mem);
      log('Gesichert: $path ($n belegte Kanäle), Tabelle: ${baseName(csvPath)}');
      kanaele.summary(mem).forEach(log);
      setStatus('Kanalliste gesichert: $n Kanäle in ${baseName(path)}', 'ok');
    });
  }

  Future<void> startRestore() async {
    final fw = dev.firmware;
    final path = await pickOpen('Sicherung zum Zurückspielen wählen', const ['img']);
    if (path == null || !mounted) return;
    Uint8List img;
    Map<String, dynamic> meta;
    Uint8List mem;
    try {
      img = File(path).readAsBytesSync();
      (mem, meta) = parseImg(img);
    } on CpsFehler catch (e) {
      if (mounted) await inform(context, 'Kanalliste', e.message, icon: 'achtung');
      return;
    }
    final n = kanaele.usedChannels(mem);
    final herkunft = {'werk': 'Werks-Firmware', 'n8': 'N8-K5Plus'}[meta['n8_quelle']] ?? 'CHIRP';
    if (!mounted ||
        !await confirm(
            context,
            'Kanalliste zurückspielen?',
            '${baseName(path)}\n$n belegte Kanäle (gesichert mit $herkunft)\n\n'
                'Alle 1000 Speicherplätze im Gerät (${fwText()}) werden durch die Sicherung ersetzt. Einstellungen des '
                'Geräts bleiben, wie sie sind.\n\nGerät normal einschalten (nicht im Flash-Modus). Weiter?',
            warn: true,
            ok: 'Zurückspielen')) {
      return;
    }
    setState(() => progress = 0);
    await worker(() async {
      setStatus('Kanalliste wird zurückgespielt (${fwText()}) …', 'zurueck');
      final first = await dev.open(dev.selected!);
      Link? second;
      try {
        await kanaele.restore(() => first, () async => second = await dev.open(dev.selected!), fw, img,
            progress: onProgress, log: log, between: () async {
          await first.close();
          if (!mounted) return false;
          return confirm(
              context,
              'Gerät neu starten',
              'Einstellungen sind gelesen.\n\nGerät jetzt aus- und wieder einschalten (normal, nicht im Flash-Modus), '
                  'dann OK – danach wird die Kanalliste geschrieben.',
              icon: 'zurueck');
        });
      } finally {
        await first.close();
        await second?.close();
      }
      setStatus('Kanalliste ist zurück: $n Kanäle.', 'ok');
    });
  }

  Future<void> startCsv() async {
    final path = await pickOpen('CHIRP-Datei als Tabelle speichern', const ['img']);
    if (path == null) return;
    try {
      final cp = Codeplug.fromImg(File(path).readAsBytesSync());
      final out = withExtension(path, '.csv');
      File(out).writeAsStringSync(cp.toCsv());
      log('Tabelle geschrieben: $out (${cp.used()} Kanäle, CSV-Format von CHIRP)');
      setStatus('Tabelle ${baseName(out)} geschrieben.', 'tabelle');
    } on CpsFehler catch (e) {
      if (mounted) await inform(context, 'Kanalliste', e.message, icon: 'achtung');
    }
  }

  // --- Oberfläche ------------------------------------------------------------------------------
  String hint() {
    String h;
    if (variant.isEmpty) {
      h = 'Platine wählen.';
    } else if (variant == 'YP07') {
      h = 'Für YP07 ist keine Werks-Firmware bekannt – es gibt keinen Weg zurück.';
    } else if (source == 'n8') {
      h = 'NRF-Fassung ist experimentell. Erster Test nur mit LOW in eine Dummy-Load (Handbuch 4.6).';
    } else {
      h = 'Rückweg zur Werks-Firmware ist noch nicht an einem Gerät erprobt (Handbuch 4.7).';
    }
    if (bleBlock) {
      return 'Bluetooth: erst „Flashtest“ (Gerät im Flash-Modus, schreibt nichts). Der Bootloader verträgt keine '
          'Funkpausen über 10 ms – nur wenn die Testpakete heil ankommen, wird Flashen freigegeben.';
    }
    if (dev.isBle) return 'Bluetooth-Flashtest bestanden. Trotzdem experimentell: USB-Kabel als Rückweg bereithalten. $h';
    return h;
  }

  bool get bleBlock => dev.isBle && btOk != dev.selected && Platform.environment['N8_BLE_FLASH'] != '1';

  bool get flashReady =>
      dev.selected != null &&
      variant.isNotEmpty &&
      checks.every((c) => c) &&
      !busy &&
      !(source == 'datei' && file == null) &&
      !bleBlock;

  String relLine() {
    final r = release;
    if (r == null) return releaseText;
    if (variant.isEmpty) return '${r.tag} · erst Platine wählen';
    final a = r.pick(variants[variant]!.asset);
    return a != null ? '${r.tag} · ${a.$1}' : '${r.tag} · keine Datei für $variant';
  }

  Widget radio<T>(T value, T group, ValueChanged<T?>? onChanged, Widget label) {
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged(value),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        // ignore: deprecated_member_use
        Radio<T>(value: value, groupValue: group, onChanged: onChanged),
        Flexible(child: label),
      ]),
    );
  }

  Widget iconLabel(String icon, String text, {bool enabled = true}) => Row(mainAxisSize: MainAxisSize.min, children: [
        N8Icon(icon, size: 22, enabled: enabled),
        const SizedBox(width: 8),
        Flexible(child: Text(text, style: TextStyle(color: enabled ? N8.text : N8.faint))),
      ]);

  Widget deviceCard() {
    final ports = dev.all;
    final hasPort = dev.selected != null;
    return N8Card(
      icon: 'anschluss',
      title: '1 · Gerät',
      sub: 'Kabel oder Bluetooth-Adapter und Platine',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: hasPort && ports.any((p) => p.name == dev.selected) ? dev.selected : null,
              hint: const Text('Kein Anschluss'),
              dropdownColor: N8.navy,
              items: [
                for (final p in ports)
                  DropdownMenuItem(
                    value: p.name,
                    child: Row(children: [
                      N8Icon(p.isBle ? 'bluetooth' : 'anschluss', size: 18),
                      const SizedBox(width: 6),
                      Flexible(child: Text(p.label, overflow: TextOverflow.ellipsis)),
                    ]),
                  )
              ],
              onChanged: busy ? null : dev.select,
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
              tooltip: 'Anschlüsse neu suchen',
              onPressed: busy ? null : () => dev.refreshSerial(log: log),
              icon: const N8Icon('neu', size: 26)),
          IconButton(
              tooltip: 'Bluetooth-Adapter suchen (TIDRADIO TD-BL-1)',
              onPressed: busy ? null : scanBle,
              icon: const N8Icon('bluetooth', size: 26)),
        ]),
        const SizedBox(height: 8),
        const Text('Platine (Taste 8 beim Einschalten):', style: dimStyle),
        for (final v in variants.values)
          radio<String>(v.key, variant, busy ? null : (x) => setState(() => variant = x!),
              Text('${v.key} – Anzeige „${v.anzeige}“')),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          N8Button('Wie prüfe ich das?', icon: 'info', onPressed: () => inform(context, 'Platine prüfen',
              '1. Funkgerät ausschalten.\n2. Taste 8 gedrückt halten und einschalten.\n3. Anzeige ablesen:\n'
              '   • 5RHNRFB-YP07 → YP07\n   • 5RHNRF (ohne YP07) → NRF\n   • alles andere → NICHT flashen\n'
              '4. Ausschalten, ohne eine andere Taste zu drücken.', icon: 'platine')),
          N8Button('Verbindung prüfen', icon: 'anschluss', onPressed: hasPort && !busy ? testLink : null),
          N8Button('Flashtest', icon: 'bluetooth', onPressed: dev.isBle && !busy ? btFlashTestRun : null,
              tooltip: 'Bluetooth: prüft im Flash-Modus, ob ganze Pakete heil ankommen – schreibt nichts'),
        ]),
      ]),
    );
  }

  Widget sourceCard() {
    final nrf = variant == 'NRF';
    return N8Card(
      icon: 'release',
      title: '2 · Was aufspielen?',
      sub: 'Neueste Version aus GitHub',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        radio<String>('n8', source, busy ? null : (x) => setState(() => source = x!),
            iconLabel('flashen', 'Neueste N8-Firmware')),
        Padding(
          padding: const EdgeInsets.only(left: 40),
          child: Row(children: [
            Flexible(child: Text(relLine(), style: dimStyle)),
            const SizedBox(width: 8),
            TextButton.icon(
                onPressed: checking ? null : loadRelease,
                icon: const N8Icon('neu', size: 18),
                label: const Text('Erneut prüfen')),
          ]),
        ),
        for (final ver in stock.keys)
          radio<String>('werk:$ver', source, busy || !nrf ? null : (x) => setState(() => source = x!),
              iconLabel('werk', 'Werks-Firmware NRF $ver (Rückweg)', enabled: nrf)),
        radio<String>('datei', source, busy ? null : (_) => chooseFile(), iconLabel('datei', 'Eigene .BF-Datei …')),
        if (file != null) Padding(padding: const EdgeInsets.only(left: 40), child: Text(baseName(file!), style: dimStyle)),
      ]),
    );
  }

  Widget safetyCard() {
    const texts = [
      'Ich habe mit Taste 8 geprüft: Die Anzeige passt zur gewählten Platine.',
      'Meine Kanäle sind gesichert (unten bei 4 · Kanalliste oder mit CHIRP).',
      'Ich weiß: Flashen ist endgültig. Senden nur mit Amateurfunk-Zulassung (FLOCK = CE HAM).',
    ];
    return N8Card(
      icon: 'achtung',
      title: '3 · Sicherheit',
      sub: 'Erst alle Punkte bestätigen',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < texts.length; i++)
          InkWell(
            onTap: () => setState(() => checks[i] = !checks[i]),
            child: Row(children: [
              Checkbox(value: checks[i], onChanged: (v) => setState(() => checks[i] = v ?? false)),
              Flexible(child: Text(texts[i])),
            ]),
          ),
        const SizedBox(height: 4),
        Text(hint(), style: const TextStyle(color: N8.yellow)),
      ]),
    );
  }

  Widget channelCard() {
    final hasPort = dev.selected != null && !busy;
    return N8Card(
      icon: 'kanaele',
      title: '4 · Kanalliste',
      sub: 'Sichern und zurückspielen – als CHIRP-Datei (.img), Gerät normal eingeschaltet',
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
        const Text('Auf dem Gerät läuft:', style: dimStyle),
        radio<String>('werk', dev.firmware, (x) => dev.setFirmware(x!), const Text('Werks-Firmware')),
        radio<String>('n8', dev.firmware, (x) => dev.setFirmware(x!), const Text('N8-K5Plus')),
        const SizedBox(width: 12),
        N8Button('Kanal-Editor …', icon: 'kanaele', onPressed: widget.openEditor),
        N8Button('Sichern', icon: 'sichern', onPressed: hasPort ? startBackup : null),
        N8Button('Zurückspielen', icon: 'zurueck', onPressed: hasPort ? startRestore : null),
        N8Button('Tabelle (CSV)', icon: 'tabelle', onPressed: busy ? null : startCsv),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > 980;
      final top = wide
          ? IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: deviceCard()),
                const SizedBox(width: 12),
                Expanded(child: sourceCard()),
              ]),
            )
          : Column(children: [deviceCard(), const SizedBox(height: 12), sourceCard()]);
      return Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              top,
              const SizedBox(height: 12),
              safetyCard(),
              const SizedBox(height: 12),
              channelCard(),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              N8Button('Flashen', icon: 'flashen', accent: true, onPressed: flashReady ? startFlash : null),
              const SizedBox(width: 8),
              N8Button('Apps + Startbild aufspielen', icon: 'apps',
                  onPressed: dev.selected != null && release != null && !busy ? startApps : null),
              const Spacer(),
              TextButton(onPressed: () => launchUrl(Uri.parse(releasesUrl)), child: const Text('Releases')),
              TextButton(onPressed: () => launchUrl(Uri.parse(handbuchUrl)), child: const Text('Handbuch')),
              Tooltip(
                message: 'Protokolldatei mit allen Schritten und Fehlern:\n${AppLog.path}',
                child: TextButton(
                    onPressed: widget.openLog ??
                        (AppLog.path.isEmpty ? null : () => launchUrl(Uri.file(File(AppLog.path).parent.path))),
                    child: const Text('Protokoll')),
              ),
            ]),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: progress, minHeight: 8),
            ),
            const SizedBox(height: 6),
            Row(children: [
              N8Icon(statusIcon, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text(status, style: const TextStyle(color: N8.dim))),
            ]),
            const SizedBox(height: 6),
            Container(
              height: 96,
              decoration: BoxDecoration(color: N8.navy, border: Border.all(color: N8.line), borderRadius: BorderRadius.circular(6)),
              padding: const EdgeInsets.all(8),
              child: SelectionArea(
                child: ListView.builder(
                  controller: logScroll,
                  itemCount: logLines.length,
                  itemBuilder: (_, i) => Text(logLines[i], style: monoStyle),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Align(
              alignment: Alignment.centerRight,
              child: Text('N8-K5Plus · GPL v3 · Flashen auf eigene Verantwortung',
                  style: TextStyle(color: N8.faint, fontSize: 11)),
            ),
          ]),
        ),
      ]);
    });
  }
}
