// Kanalliste sichern und zurückspielen – mit Werks-Firmware (Klon-Protokoll wie CHIRP, BFK5Plus) und mit
// N8-K5Plus (eigene Programmier-Schnittstelle). Übernommen aus tools/n8_kanaele.py.
import 'dart:typed_data';

import 'codeplug.dart';
import 'cps_proto.dart';
import 'link.dart';

class KanalFehler implements Exception {
  final String message;
  KanalFehler(this.message);
  @override
  String toString() => message;
}

typedef LinkOpener = Future<Link> Function(String port, {(String, String)? channel});

const int block = 0x40;
final Uint8List werkIdent = Uint8List.fromList('PROGRAMBFNORMALU'.codeUnits);
final List<(Uint8List, int)> werkMagics = [
  (Uint8List.fromList([0x46]), 16),
  (Uint8List.fromList([0x4d]), 15),
  (
    Uint8List.fromList([
      0x53, 0x45, 0x4E, 0x44, 0x21, 0x05, 0x0D, 0x01, 0x01, 0x01, 0x04, 0x11, 0x08, 0x05, 0x0D, 0x0D, 0x01, 0x11,
      0x0F, 0x09, 0x12, 0x09, 0x10, 0x04, 0x00
    ]),
    1
  ),
];
final Uint8List werkSymbol = Uint8List.fromList('CO 7'.codeUnits);

/// Verschleierung der Werks-Firmware (beidseitig gleich).
Uint8List werkCrypt(List<int> data) {
  final out = Uint8List(data.length);
  for (var i = 0; i < data.length; i++) {
    final b = data[i], s = werkSymbol[i % 4];
    out[i] = (s != 32 && b != 0 && b != 255 && b != s && b != (s ^ 255)) ? b ^ s : b;
  }
  return out;
}

Iterable<int> blocks() sync* {
  for (final (start, size) in segments) {
    for (var a = start; a < start + size; a += block) {
      yield a;
    }
  }
}

class WerkSession {
  final Link ser;
  WerkSession(this.ser);

  Future<void> ident() async {
    for (var i = 0; i < 3; i++) {
      ser.resetInput();
      await ser.write(werkIdent);
      final a = await ser.readExact(1, deadlineIn(const Duration(milliseconds: 1500)));
      if (a != null && a[0] == 0x06) {
        for (final (magic, n) in werkMagics) {
          await ser.write(magic);
          if (await ser.readExact(n, deadlineIn(const Duration(seconds: 2))) == null) {
            throw KanalFehler('Gerät antwortet nicht vollständig auf die Anmeldung.');
          }
        }
        return;
      }
    }
    throw KanalFehler('Keine Antwort von der Werks-Firmware – Gerät eingeschaltet (normal, nicht im Flash-Modus)? '
        'Richtiger Anschluss? Läuft vielleicht N8-K5Plus?');
  }

  Future<Uint8List> read(int addr) async {
    await ser.write(Uint8List.fromList([0x52, addr >> 8, addr & 0xFF, block]));
    final d = await ser.readExact(block + 4, deadlineIn(const Duration(seconds: 2)));
    if (d == null) throw KanalFehler('Lesen bei ${hex4(addr)}: keine vollständige Antwort.');
    return werkCrypt(d.sublist(4));
  }

  Future<void> write(int addr, List<int> data) async {
    await ser.write(Uint8List.fromList([0x57, addr >> 8, addr & 0xFF, block, ...werkCrypt(data)]));
    final a = await ser.readExact(1, deadlineIn(const Duration(seconds: 2)));
    if (a == null || a[0] != 0x06) throw KanalFehler('Schreiben bei ${hex4(addr)}: Gerät hat nicht bestätigt.');
  }
}

Future<Uint8List> readWerk(Link ser, {ProgressFn? progress}) async {
  final s = WerkSession(ser);
  await s.ident();
  final total = memTotal ~/ block;
  final out = BytesBuilder();
  var i = 0;
  for (final a in blocks()) {
    out.add(await s.read(a));
    progress?.call(++i, total);
  }
  return out.toBytes();
}

Future<void> writeWerk(Link ser, Uint8List mem, {ProgressFn? progress}) async {
  final s = WerkSession(ser);
  await s.ident();
  final total = memTotal ~/ block;
  var i = 0;
  for (final a in blocks()) {
    await s.write(a, mem.sublist(i * block, (i + 1) * block));
    progress?.call(++i, total);
  }
}

// --- N8-K5Plus -----------------------------------------------------------------------------------
const int n8Vfo = 0x8000;
const int n8Contacts = 0xA020;
const int n8ContactSize = 16;
const int n8ContactCount = 20;

Future<Uint8List> readN8(Link ser, {ProgressFn? progress, LogFn? log}) async {
  final mem = Uint8List(memTotal)..fillRange(0, memTotal, 0xFF);
  for (final (start, size) in [segments[1], segments[3]]) {
    final o = segOffset(start);
    mem.fillRange(o, o + size, 0);
  }
  final s = CpsSession(ser);
  await s.handshake();
  final addrs = [
    for (var n = 0; n < channelCount; n++) n * chanSize,
    n8Vfo,
    for (var i = 0; i < n8ContactCount; i++) n8Contacts + i * n8ContactSize,
  ];
  final t0 = nowUs();
  final got = await s.readMany(addrs, progress: progress, window: ser.isBle ? 2 : readWindow);
  for (var n = 0; n < channelCount; n++) {
    final d = got[n * chanSize]!;
    if (d.length != chanSize) throw KanalFehler('Kanal ${n + 1}: ${d.length} statt $chanSize Byte');
    mem.setRange(n * chanSize, (n + 1) * chanSize, d);
  }
  final vfo = got[n8Vfo]!;
  final vo = segOffset(n8Vfo);
  mem.setRange(vo, vo + (vfo.length < 0x40 ? vfo.length : 0x40), vfo);
  for (var i = 0; i < n8ContactCount; i++) {
    final a = n8Contacts + i * n8ContactSize;
    final c = got[a]!;
    final o = segOffset(a);
    for (var j = 0; j < n8ContactSize; j++) {
      mem[o + j] = j < c.length ? c[j] : 0xFF;
    }
  }
  log?.call('Gelesen in ${((nowUs() - t0) / 1e6).toStringAsFixed(1)} s '
      '(${s.readsPipelined} im Voraus, ${s.readsSingle} einzeln nachgelesen)');
  await s.end();
  return mem;
}

/// Schreibt nur Kanäle, die sich vom Gerät unterscheiden. [known]: schon gelesener Gerätestand (spart das Lesen).
Future<int> writeN8(Link ser, Uint8List mem, {ProgressFn? progress, LogFn? log, Uint8List? known}) async {
  final want = channelsOf(mem);
  final s = CpsSession(ser);
  await s.handshake();
  final t0 = nowUs();
  // erst alles lesen (im Voraus, schnell), dann nur die Unterschiede schreiben (eins nach dem anderen)
  final have = <int, Uint8List>{};
  if (known != null) {
    final k = channelsOf(known);
    for (var n = 0; n < channelCount; n++) {
      have[n * chanSize] = k[n];
    }
  } else {
    have.addAll(await s.readMany([for (var n = 0; n < channelCount; n++) n * chanSize],
        progress: (d, t) => progress?.call(d ~/ 2, channelCount), window: ser.isBle ? 2 : readWindow));
  }
  final diff = [
    for (var n = 0; n < channelCount; n++)
      if (!_eq(have[n * chanSize]!, want[n])) n
  ];
  var i = 0;
  for (final n in diff) {
    await s.send(cmdWrite, n * chanSize, want[n]);
    i++;
    progress?.call(channelCount ~/ 2 + (i * (channelCount - channelCount ~/ 2)) ~/ (diff.isEmpty ? 1 : diff.length),
        channelCount);
  }
  progress?.call(channelCount, channelCount);
  await s.end();
  log?.call('${diff.length} von $channelCount Speicherplätzen geändert, die übrigen waren schon gleich '
      '(${((nowUs() - t0) / 1e6).toStringAsFixed(1)} s).');
  return diff.length;
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// --- Verbindung prüfen ---------------------------------------------------------------------------
Future<Uint8List> _collect(Link ser, Duration d) async {
  final deadline = deadlineIn(d);
  final buf = BytesBuilder();
  while (nowUs() < deadline) {
    if (!await ser.rx.waitData(deadline)) break;
    buf.add(ser.rx.takeAvailable());
    final b = buf.toBytes();
    if (b.isNotEmpty && b[0] == 0x06) break;
  }
  return buf.toBytes();
}

/// Fragt im Normalbetrieb, welche Firmware antwortet ("werk", "n8" oder null) – nur Anmeldung.
Future<String?> probeOnce(Link ser, LogFn log) async {
  if (ser.isBle) log(ser.describe());
  String? answer;
  for (final (name, hello) in [('werk', werkIdent), ('n8', cpsHello)]) {
    ser.resetInput();
    await ser.write(hello);
    final got = await _collect(ser, const Duration(seconds: 2));
    final shown = got.take(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    log('  Anmeldung $name: ${got.isNotEmpty ? 'Antwort $shown' : 'keine Antwort'}');
    if (got.isNotEmpty && got[0] == 0x06) {
      answer = name;
      if (name == 'n8') await ser.write(encodeFrame(cmdEnd, 0, const [])); // N8: Sitzung beenden
      break;
    }
  }
  if (ser.isBle) log('  ${ser.stats()}');
  return answer;
}

// --- Abläufe -------------------------------------------------------------------------------------
Future<Uint8List> backup(Link ser, String firmware, {ProgressFn? progress, LogFn? log}) async {
  final mem = firmware == 'werk'
      ? await readWerk(ser, progress: progress)
      : await readN8(ser, progress: progress, log: log);
  return makeImg(mem, {'n8_quelle': firmware});
}

/// Kanäle aus der Sicherung, alles andere (Einstellungen) vom Gerät.
Uint8List mergeChannels(Uint8List base, Uint8List backupMem) =>
    Uint8List.fromList([...backupMem.sublist(0, chanBytes), ...base.sublist(chanBytes)]);

/// Zurückspielen. Bei der Werks-Firmware braucht es zwei Sitzungen (lesen, Gerät neu starten, schreiben):
/// [reopen] öffnet den Anschluss erneut, [between] fragt den Neustart ab.
Future<void> restore(Link Function() current, Future<Link> Function() reopen, String firmware, Uint8List img,
    {ProgressFn? progress, LogFn? log, Future<bool> Function()? between}) async {
  var (mem, meta) = parseImg(img);
  final src = (meta['n8_layout'] ?? meta['n8_quelle'] ?? 'werk') as String;
  if ((src == 'werk' || src == 'n8') && src != firmware) {
    log?.call('Sicherung stammt von ${src == 'werk' ? 'der Werks-Firmware' : 'N8-K5Plus'} – '
        'Leistungsstufen werden umgerechnet.');
    mem = convertLayout(mem, src, firmware);
  }
  if (firmware == 'n8') {
    await writeN8(current(), mem, progress: progress, log: log);
    return;
  }
  log?.call('Einstellungen vom Gerät lesen …');
  final cur = await readWerk(current(), progress: progress);
  final merged = mergeChannels(cur, mem);
  if (between != null && !await between()) throw KanalFehler('Abgebrochen – nichts geschrieben.');
  log?.call('Kanalliste schreiben …');
  final l = await reopen();
  await writeWerk(l, merged, progress: progress);
}

List<String> summary(Uint8List mem, [int limit = 8]) {
  final lines = <String>[];
  final cp = Codeplug(mem, 'werk');
  for (var i = 0; i < channelCount && lines.length < limit; i++) {
    final c = cp.channels[i];
    if (c != null) lines.add('  ${'${i + 1}'.padLeft(4)}  ${mhz(c.rx).padLeft(10)} MHz  ${c.name}');
  }
  return lines;
}

int usedChannels(Uint8List mem) => channelsOf(mem).where((c) => c[0] != 0xFF).length;
