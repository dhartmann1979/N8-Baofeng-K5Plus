// KDH-Bootloader des K5Plus (Flash-Modus): Firmware schreiben, Bluetooth-Flashtest.
//
// Übernommen aus tools/flash.py mit allen Schutzmechanismen:
//  * Fehlercode aus Befehls- ODER Argument-Feld, Abbruch nur bei 0xE3/0xE4.
//  * Bis zu 5 (Bluetooth 10) Wiederholungen je Paket, 0xE2 nach unklarer Antwort = Paket ist schon geschrieben.
//  * Bis zu 3 Durchgänge ab Anmeldung und Paket 0.
//  * Bluetooth: vor dem ersten Schreiben 8 Testpakete mit unbekanntem Befehl (0x7F), mindestens 7 müssen heil
//    ankommen – geschrieben wird dabei nie etwas.
// Schneller als flash.py: keine feste Pause nach jedem Paket, solange alles glatt geht (sobald ein Paket
// wiederholt werden muss, gilt wieder die alte Pause von 20 ms), Empfang ereignisgesteuert statt in 30-ms-Scheiben,
// Bluetooth mit größeren Stücken, wenn der Adapter sie im Flashtest heil durchreicht.
import 'dart:typed_data';

import 'link.dart';

const int header = 0xAA;
const int footer = 0xEF;
const int cmdHandshake = 0x01;
const int cmdUpdate = 0x03;
const int cmdDataPackages = 0x04;
const int cmdDataPackages2 = 0x05;
const int cmdUpdateEnd = 0x45;
const int cmdProbe = 0x7F;
const int ack = 0x06;

const int chunkSize = 1024;
const int region1Max = 0xF000;
const int region2Max = 0x1000;
const Duration frameTimeout = Duration(seconds: 2);
const int maxRetries = 5;
const int bleDataRetries = 10;
const int transferAttempts = 3;
const Duration retryPause = Duration(milliseconds: 100);
const Duration bleRetryPause = Duration(milliseconds: 300);
const Duration safePackagePause = Duration(milliseconds: 20);
const int btTestFrames = 8;
const int btTestMinGood = 7;

const Map<int, String> errorNames = {
  0xE1: 'Handshake code error',
  0xE2: 'Data verification error (retryable)',
  0xE3: 'Incorrect address error',
  0xE4: 'Flash write error',
  0xE5: 'Command error',
};
const Set<int> fatalErrors = {0xE3, 0xE4};

String errorName(int code) => errorNames[code] ?? 'Unknown error code ${hex2(code)}';

class BootloaderError implements Exception {
  final String message;
  final bool denied;
  BootloaderError(this.message, {this.denied = false});
  @override
  String toString() => message;
}

class FlashStats {
  int wiederholt = 0;
  int bestaetigungVerloren = 0;
  int neustarts = 0;
  int pakete = 0;
  int bytes = 0;
  int startUs = 0;
  int endUs = 0;
  bool pauseAktiv = false;

  double get sekunden => (endUs - startUs) / 1e6;
  String summary() {
    final s = sekunden;
    final rate = s > 0 ? (bytes / 1024 / s).toStringAsFixed(1) : '–';
    return 'Statistik: $wiederholt Wiederholungen, $bestaetigungVerloren verlorene Bestätigungen, '
        '$neustarts Neustarts · $pakete Pakete in ${s.toStringAsFixed(1)} s ($rate KB/s)';
  }
}

Uint8List pack(int cmd, int args, List<int> data) {
  final out = Uint8List(1 + 4 + data.length + 3);
  out[0] = header;
  out[1] = cmd;
  out[2] = args;
  out[3] = (data.length >> 8) & 0xFF;
  out[4] = data.length & 0xFF;
  out.setRange(5, 5 + data.length, data);
  final crc = crc16xmodem(out, 1, 5 + data.length);
  out[5 + data.length] = (crc >> 8) & 0xFF;
  out[6 + data.length] = crc & 0xFF;
  out[7 + data.length] = footer;
  return out;
}

sealed class Outcome {}

class FrameOutcome extends Outcome {
  final int cmd, args;
  FrameOutcome(this.cmd, this.args);
}

class TimeoutOutcome extends Outcome {
  final bool sawBytes;
  TimeoutOutcome(this.sawBytes);
}

class MalformedOutcome extends Outcome {
  final String msg;
  MalformedOutcome(this.msg);
}

Future<Outcome> readFrame(Link port, Duration timeout) async {
  final deadline = deadlineIn(timeout);
  var saw = false;
  while (true) {
    final b = await port.readExact(1, deadline);
    if (b == null) return TimeoutOutcome(saw);
    saw = true;
    if (b[0] == header) break;
  }
  final head = await port.readExact(4, deadline);
  if (head == null) return TimeoutOutcome(true);
  final len = (head[2] << 8) | head[3];
  Uint8List data = Uint8List(0);
  if (len > 0) {
    final d = await port.readExact(len, deadline);
    if (d == null) return TimeoutOutcome(true);
    data = d;
  }
  final crcB = await port.readExact(2, deadline);
  if (crcB == null) return TimeoutOutcome(true);
  final foot = await port.readExact(1, deadline);
  if (foot == null) return TimeoutOutcome(true);
  final body = <int>[...head, ...data];
  final expected = crc16xmodem(body);
  final got = (crcB[0] << 8) | crcB[1];
  if (expected != got) {
    return MalformedOutcome('CRC mismatch: expected ${expected.toRadixString(16).toUpperCase().padLeft(4, '0')}, '
        'got ${got.toRadixString(16).toUpperCase().padLeft(4, '0')}');
  }
  return FrameOutcome(head[0], head[1]);
}

class Bootloader {
  final Link port;
  final LogFn log;
  final FlashStats stats = FlashStats();

  /// Pause nach jedem Datenpaket. Beginnt bei 0 und wird nach der ersten Wiederholung auf 20 ms gesetzt.
  Duration packagePause;

  /// Für Tests: Pausen verkürzen.
  final double pauseScale;

  Bootloader(this.port, {LogFn? log, this.packagePause = Duration.zero, this.pauseScale = 1.0})
      : log = log ?? ((_) {});

  Duration _scaled(Duration d) => Duration(microseconds: (d.inMicroseconds * pauseScale).round());

  Future<(int, int)> sendCommand(int cmd, int args, List<int> data,
      {int retries = maxRetries, bool tolerateNoResponse = false}) async {
    final frame = pack(cmd, args, data);
    var lastError = '(no attempts made)';
    var sawAny = false;
    var unclear = false;
    final pauseD = _scaled(port.isBle ? bleRetryPause : retryPause);

    for (var attempt = 0; attempt < retries; attempt++) {
      if (attempt > 0) {
        stats.wiederholt++;
        if (packagePause < safePackagePause) {
          packagePause = safePackagePause; // ab jetzt vorsichtig wie flash.py
          stats.pauseAktiv = true;
        }
        await pause(pauseD);
      }
      port.resetInput();
      try {
        await port.write(frame);
      } catch (e) {
        lastError = 'write failed: $e';
        continue;
      }
      final outcome = await readFrame(port, frameTimeout);
      switch (outcome) {
        case FrameOutcome(cmd: final rc, args: final ra):
          sawAny = true;
          if (ra == ack && !errorNames.containsKey(rc)) return (rc, ra);
          final code = errorNames.containsKey(rc) ? rc : ra;
          final detail = '${errorName(code)} (Antwort ${hex2(rc)}/${hex2(ra)}, Versuch ${attempt + 1}/$retries)';
          if (fatalErrors.contains(code)) {
            throw BootloaderError('denied: cmd=${hex2(cmd)}: $detail', denied: true);
          }
          if (cmd == cmdUpdate && code == 0xE2 && unclear) {
            stats.bestaetigungVerloren++;
            log('  Paket $args: Bestätigung war verloren, Paket ist schon geschrieben');
            return (rc, ack);
          }
          unclear = code == 0xE1;
          lastError = detail;
        case TimeoutOutcome(sawBytes: final s):
          if (s) sawAny = true;
          lastError = 'timed out waiting for response';
          unclear = true;
        case MalformedOutcome(msg: final m):
          sawAny = true;
          lastError = m;
          unclear = true;
      }
    }
    if (tolerateNoResponse && !sawAny) {
      log('    (no ACK)');
      return (cmd, ack);
    }
    throw BootloaderError('cmd=${hex2(cmd)} failed after $retries retries: $lastError');
  }

  Future<void> handshake() => sendCommand(cmdHandshake, 0, 'BOOTLOADER'.codeUnits);

  Future<void> sendRegion(String label, Uint8List payload, ProgressFn? progress, int doneBefore, int allTotal) async {
    final total = payload.isEmpty ? 0 : (payload.length + chunkSize - 1) ~/ chunkSize;
    log('$label: ${payload.length} bytes, $total packages');
    final retries = port.isBle ? bleDataRetries : maxRetries;
    for (var seq = 0; seq < total; seq++) {
      final start = seq * chunkSize;
      final end = (start + chunkSize < payload.length) ? start + chunkSize : payload.length;
      final chunk = Uint8List(chunkSize)..setRange(0, end - start, payload, start);
      await sendCommand(cmdUpdate, seq & 0xFF, chunk, retries: retries);
      stats.pakete++;
      stats.bytes += end - start;
      if (packagePause > Duration.zero) await pause(_scaled(packagePause));
      progress?.call(doneBefore + seq + 1, allTotal);
    }
  }

  /// Testpakete in voller Größe (1032 Byte) mit unbekanntem Befehl: heil → 0xE5, zerschnitten → 0xE1.
  Future<(int, int)> linkTest({int frames = btTestFrames}) async {
    var good = 0;
    for (var n = 0; n < frames; n++) {
      port.resetInput();
      final payload = Uint8List.fromList(List<int>.generate(chunkSize, (i) => (n * 37 + i) & 0xFF));
      final t0 = nowUs();
      await port.write(pack(cmdProbe, n & 0xFF, payload));
      final sent = (nowUs() - t0) / 1000;
      final o = await readFrame(port, frameTimeout);
      String verdict;
      if (o is FrameOutcome && o.cmd == cmdProbe && o.args == 0xE5) {
        good++;
        verdict = 'heil angekommen';
      } else if (o is FrameOutcome) {
        verdict = 'zerschnitten (Antwort ${hex2(o.cmd)}/${hex2(o.args)})';
      } else {
        verdict = 'keine gültige Antwort';
      }
      log('  Testpaket ${n + 1}/$frames: $verdict, gesendet in ${sent.toStringAsFixed(0)} ms');
      await pause(_scaled(bleRetryPause)); // Antworten auf Bruchstücke abwarten und verwerfen
    }
    port.resetInput();
    return (good, frames);
  }
}

/// .BF-Datei: Kopf `>BLL` (Teile, Länge Firmware, Länge Daten), Daten ab Byte 16.
(Uint8List, Uint8List) parseBf(Uint8List raw) {
  if (raw.length < 16) throw BootloaderError('too small to be a .BF file (${raw.length} bytes)');
  final bd = ByteData.sublistView(raw);
  final parts = raw[0];
  final lenFw = bd.getUint32(1);
  final lenData = bd.getUint32(5);
  if (parts != 1 && parts != 2) {
    throw BootloaderError('unexpected region count $parts in header (expected 1 or 2)');
  }
  if (raw.length < 16 + lenFw) {
    throw BootloaderError('header claims region1=${lenFw}B but file only has ${raw.length - 16}B');
  }
  final r1 = Uint8List.sublistView(raw, 16, 16 + lenFw);
  var r2 = Uint8List(0);
  if (parts == 2) {
    if (raw.length < 16 + lenFw + lenData) {
      throw BootloaderError('header claims region2=${lenData}B but file only has ${raw.length - 16 - lenFw}B');
    }
    r2 = Uint8List.sublistView(raw, 16 + lenFw, 16 + lenFw + lenData);
  }
  return (r1, r2);
}

/// Für Bluetooth-Verbindungen: Stückgröße wählen, Testpakete senden. Gibt (heil, gesamt) zurück.
/// [chunkSizes]: Kandidaten, größte zuerst; die erste, die den Test besteht, bleibt eingestellt.
abstract class ChunkTunable {
  List<int> get chunkCandidates;
  int get chunk;
  set chunk(int v);
  void rememberChunk(int v);
}

Future<(int, int)> btLinkTestAdaptive(Bootloader bl, LogFn log) async {
  final p = bl.port;
  await p.setFast(true);
  if (p is! ChunkTunable) return bl.linkTest();
  final t = p as ChunkTunable;
  var result = (0, btTestFrames);
  for (final c in t.chunkCandidates) {
    t.chunk = c;
    log('Testpakete ohne Bestätigung, Bluetooth-Stücke zu $c Byte:');
    result = await bl.linkTest();
    if (result.$1 >= btTestMinGood) {
      t.rememberChunk(c);
      return result;
    }
    if (c != t.chunkCandidates.last) {
      log('  → mit $c Byte nicht sicher, nächster Versuch mit kleineren Stücken');
    }
  }
  return result;
}

/// Bluetooth-Flashtest im Flash-Modus: Anmeldung, dann Testpakete. Schreibt nie etwas.
Future<(int, int)> btFlashTest(Link port, LogFn log) async {
  final bl = Bootloader(port, log: log);
  log(port.describe());
  await bl.handshake();
  log('Bootloader meldet sich.');
  final r = await btLinkTestAdaptive(bl, log);
  log('Ergebnis: ${r.$1} von ${r.$2} heil. ${port.stats()}');
  return r;
}

/// Firmware schreiben. [port] ist schon geöffnet; geschlossen wird er vom Aufrufer.
Future<FlashStats> flashFirmware(Uint8List bf, Link port,
    {LogFn? log, ProgressFn? progress, double pauseScale = 1.0, Duration packagePause = Duration.zero}) async {
  final lg = log ?? (_) {};
  final (region1, region2) = parseBf(bf);
  if (region1.length > region1Max) {
    throw BootloaderError('region1 is ${region1.length} bytes, exceeds the 60KB application area ($region1Max bytes)');
  }
  if (region2.length > region2Max) {
    throw BootloaderError('region2 is ${region2.length} bytes, exceeds the 4KB system-bootloader area ($region2Max bytes)');
  }
  final r1p = (region1.length + chunkSize - 1) ~/ chunkSize;
  final r2p = region2.isEmpty ? 0 : (region2.length + chunkSize - 1) ~/ chunkSize;
  if (r1p > 255 || r2p > 255) throw BootloaderError('more than 255 packages in one region');

  final bl = Bootloader(port, log: lg, pauseScale: pauseScale, packagePause: packagePause);
  final ble = port.isBle;
  if (ble) lg(port.describe());
  bl.stats.startUs = nowUs();

  lg('handshake...');
  try {
    await bl.handshake();
  } on BootloaderError catch (e) {
    if (!ble) rethrow;
    final got = port.rx.total;
    throw BootloaderError('Bootloader antwortet nicht über Bluetooth – es wurde nichts geschrieben, das Gerät ist '
        'unverändert. (${port.stats()}) '
        '${got > 0 ? 'Es kamen Bytes zurück, aber kein gültiger Rahmen – vermutlich ist das der Befehlskanal des Adapters statt des Datenkanals, oder die Baudrate passt nicht. Erst „Verbindung prüfen“ drücken (Gerät normal an): Der Flasher probiert alle Kanäle und merkt sich den richtigen. ' : 'Es kam gar nichts zurück: Gerät wirklich im Flash-Modus (Display dunkel)? Sonst reicht der Adapter den Bootloader nicht durch. '}'
        'Zum Flashen ist das Kabel der sichere Weg. [$e]');
  }

  if (ble) {
    final (good, total) = await btLinkTestAdaptive(bl, lg);
    if (good < (total < btTestMinGood ? total : btTestMinGood)) {
      throw BootloaderError('Bluetooth-Funktest nicht bestanden: $good von $total Testpaketen kamen heil an. Es wurde '
          'nichts geschrieben, das Gerät ist unverändert. Der Bootloader beendet ein Paket nach ~10 ms ohne Byte; über '
          'diese Bluetooth-Verbindung entstehen längere Pausen. Zum Flashen das USB-Kabel nehmen (oder Handbuch 4.9: '
          'kürzeres Verbindungsintervall).');
    }
  }
  final allTotal = r1p + r2p;
  final t0 = nowUs();
  bl.stats.startUs = t0;
  for (var transfer = 0; transfer < transferAttempts; transfer++) {
    try {
      if (transfer > 0) {
        bl.stats.neustarts++;
        lg('Übertragung neu ab Paket 0 (Durchgang ${transfer + 1}/$transferAttempts)...');
        await pause(Duration(milliseconds: (1000 * pauseScale).round()));
        port.resetInput();
        await bl.handshake();
      }
      lg('region1 (application, 0x08001000+): declared packages: $r1p');
      await bl.sendCommand(cmdDataPackages, 0, [r1p & 0xFF]);
      await bl.sendRegion('sending region1', region1, progress, 0, allTotal);
      if (r2p > 0) {
        lg('region2 (system bootloader, 0x1FFFE400+): declared packages: $r2p');
        await bl.sendCommand(cmdDataPackages2, 0, [r2p & 0xFF]);
        await bl.sendRegion('sending region2', region2, progress, r1p, allTotal);
      } else {
        lg('region2: empty, skipping CMD_UPDATE_DATA_PACKAGES2');
      }
      break;
    } on BootloaderError catch (e) {
      if (e.denied) rethrow;
      if (transfer == transferAttempts - 1) {
        if (ble) {
          throw BootloaderError('Flashen per Bluetooth nach $transferAttempts Durchgängen abgebrochen. Die Firmware ist '
              'unvollständig, der Bootloader aber unverändert: Gerät aus, wieder im Flash-Modus einschalten und per '
              'USB-Kabel flashen (oder nochmal per Bluetooth). [$e]');
        }
        rethrow;
      }
      lg('Paket ging nicht durch ($e).');
    }
  }
  lg('finished...');
  await bl.sendCommand(cmdUpdateEnd, 0, const [], retries: 2, tolerateNoResponse: true);
  bl.stats.endUs = nowUs();
  lg(bl.stats.summary() + (bl.stats.pauseAktiv ? ' (nach Wiederholung mit 20 ms Pause je Paket)' : ''));
  lg('succeed!');
  return bl.stats;
}
