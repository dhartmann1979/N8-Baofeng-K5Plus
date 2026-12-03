// Programmier-Schnittstelle der N8-K5Plus-Firmware (src/cps): Rahmen A6 | cmd | addr16 | len16 | data | crc16.
import 'dart:typed_data';

import 'link.dart';

const int cpsHeader = 0xA6;
const int cmdRead = 0x52;
const int cmdWrite = 0x57;
const int cmdEnd = 0x45;
const int cmdReadLogo = 0x4C;
const int cmdWriteLogo = 0x6C;
const int cmdAppErase = 0x41;
const int cmdAppWrite = 0x61;
const int cmdSatWrite = 0x53;
const int cmdError = 0xEE;
const Map<int, String> cpsErrNames = {0x01: 'bad CRC', 0x02: 'bad address', 0x03: 'bad length'};

final Uint8List cpsHello = Uint8List.fromList('PROGRAMBF-5RH'.codeUnits);
const int cpsAck = 0x06;
const int handshakeAttempts = 5;
const Duration handshakeTimeout = Duration(seconds: 1);
const Duration cpsFrameTimeout = Duration(seconds: 2);
const Duration eraseTimeout = Duration(seconds: 20);
const int cpsRetries = 5;

const int overlaySlotSize = 32 * 1024;
const int overlaySlotCount = 8;
const int bootLogoW = 160, bootLogoH = 128;
const int bootLogoSize = bootLogoW * bootLogoH * 2;
const int appChunk = 512;
const int logoChunk = 512;

/// Lesen im Voraus: so viele Anfragen gleichzeitig unterwegs (Empfangsring der Firmware: 256 Byte).
const int readWindow = 4;

class CpsError implements Exception {
  final String message;
  CpsError(this.message);
  @override
  String toString() => message;
}

Uint8List encodeFrame(int cmd, int addr, List<int> data) {
  final out = Uint8List(1 + 5 + data.length + 2);
  out[0] = cpsHeader;
  out[1] = cmd;
  out[2] = (addr >> 8) & 0xFF;
  out[3] = addr & 0xFF;
  out[4] = (data.length >> 8) & 0xFF;
  out[5] = data.length & 0xFF;
  out.setRange(6, 6 + data.length, data);
  final crc = crc16xmodem(out, 1, 6 + data.length);
  out[6 + data.length] = (crc >> 8) & 0xFF;
  out[7 + data.length] = crc & 0xFF;
  return out;
}

class CpsFrame {
  final int cmd, addr;
  final Uint8List data;
  CpsFrame(this.cmd, this.addr, this.data);
}

class CpsSession {
  final Link port;
  int readsPipelined = 0;
  int readsSingle = 0;

  CpsSession(this.port);

  /// Anmeldung: „PROGRAMBF-5RH“ → 0x06.
  Future<void> handshake() async {
    for (var i = 0; i < handshakeAttempts; i++) {
      port.resetInput();
      await port.write(cpsHello);
      final a = await port.readExact(1, deadlineIn(handshakeTimeout));
      if (a != null && a[0] == cpsAck) return;
    }
    throw CpsError('Keine Anmeldung nach $handshakeAttempts Versuchen – falscher Anschluss, Kabel, oder auf dem Gerät '
        'läuft nicht N8-K5Plus (normal eingeschaltet, nicht im Flash-Modus?)');
  }

  Future<CpsFrame?> recv(int deadline) async {
    while (true) {
      final b = await port.readExact(1, deadline);
      if (b == null) return null;
      if (b[0] == cpsHeader) break;
    }
    final head = await port.readExact(5, deadline);
    if (head == null) return null;
    final len = (head[3] << 8) | head[4];
    Uint8List data = Uint8List(0);
    if (len > 0) {
      final d = await port.readExact(len, deadline);
      if (d == null) return null;
      data = d;
    }
    final tail = await port.readExact(2, deadline);
    if (tail == null) return null;
    final expected = crc16xmodem([...head, ...data]);
    if (((tail[0] << 8) | tail[1]) != expected) return null;
    return CpsFrame(head[0], (head[1] << 8) | head[2], data);
  }

  Future<CpsFrame> send(int cmd, int addr, [List<int> data = const [], Duration timeout = cpsFrameTimeout]) async {
    final frame = encodeFrame(cmd, addr, data);
    for (var i = 0; i < cpsRetries; i++) {
      port.resetInput();
      await port.write(frame);
      final deadline = deadlineIn(timeout);
      CpsFrame? r;
      // nur die Antwort auf genau diese Anfrage zählt (verspätete Antworten von früher überspringen)
      while (true) {
        r = await recv(deadline);
        if (r == null || (r.addr == addr && (r.cmd == cmd || r.cmd == cmdError))) break;
      }
      if (r == null) continue;
      if (r.cmd == cmdError) {
        final code = r.data.isNotEmpty ? r.data[0] : 0xFF;
        throw CpsError('cmd=${hex2(cmd)} addr=${hex4(addr)} denied: ${cpsErrNames[code] ?? 'unknown ${hex2(code)}'}');
      }
      return r;
    }
    throw CpsError('Keine Antwort auf cmd=${hex2(cmd)} nach $cpsRetries Versuchen');
  }

  /// Viele Lese-Anfragen mit [readWindow] gleichzeitig unterwegs. Antworten werden über die Adresse zugeordnet;
  /// was fehlt oder gestört ankommt, wird einzeln nachgelesen.
  Future<Map<int, Uint8List>> readMany(List<int> addrs, {ProgressFn? progress, int window = readWindow}) async {
    final out = <int, Uint8List>{};
    var next = 0;
    var inflight = <int>[];
    port.resetInput();
    var done = 0;
    while (next < addrs.length || inflight.isNotEmpty) {
      while (inflight.length < window && next < addrs.length) {
        final a = addrs[next++];
        await port.write(encodeFrame(cmdRead, a, const []));
        inflight.add(a);
      }
      final r = await recv(deadlineIn(const Duration(milliseconds: 800)));
      if (r == null) {
        // Unterbrochen: Rest einzeln nachlesen
        for (final a in inflight) {
          final f = await send(cmdRead, a);
          out[a] = f.data;
          readsSingle++;
          progress?.call(++done, addrs.length);
        }
        inflight = [];
        port.resetInput();
        continue;
      }
      if (!inflight.contains(r.addr)) continue; // verspätete Antwort von früher
      if (r.cmd == cmdError) {
        final code = r.data.isNotEmpty ? r.data[0] : 0xFF;
        if (code == 0x01) {
          // CRC-Fehler auf dem Hinweg: einzeln nachlesen
          inflight.remove(r.addr);
          final f = await send(cmdRead, r.addr);
          out[r.addr] = f.data;
          readsSingle++;
          progress?.call(++done, addrs.length);
          continue;
        }
        throw CpsError('Lesen ${hex4(r.addr)} abgelehnt: ${cpsErrNames[code] ?? 'unknown ${hex2(code)}'}');
      }
      inflight.remove(r.addr);
      out[r.addr] = r.data;
      readsPipelined++;
      progress?.call(++done, addrs.length);
    }
    return out;
  }

  Future<void> pushApp(int slot, Uint8List payload, {ProgressFn? progress}) async {
    if (slot < 0 || slot >= overlaySlotCount) throw CpsError('slot $slot out of range');
    if (payload.length > overlaySlotSize) throw CpsError('app is ${payload.length}B, slot holds ${overlaySlotSize}B');
    await send(cmdAppErase, slot);
    final padded = Uint8List(((payload.length + appChunk - 1) ~/ appChunk) * appChunk);
    padded.fillRange(0, padded.length, 0xFF);
    padded.setRange(0, payload.length, payload);
    for (var off = 0; off < padded.length; off += appChunk) {
      await send(cmdAppWrite, off, Uint8List.sublistView(padded, off, off + appChunk));
      progress?.call(off + appChunk, padded.length);
    }
  }

  Future<void> pushLogo(Uint8List rgb565, {ProgressFn? progress}) async {
    if (rgb565.length != bootLogoSize) throw CpsError('logo is ${rgb565.length}B, expected ${bootLogoSize}B');
    for (var off = 0; off < rgb565.length; off += logoChunk) {
      await send(cmdWriteLogo, off, Uint8List.sublistView(rgb565, off, off + logoChunk),
          off == 0 ? eraseTimeout : cpsFrameTimeout);
      progress?.call(off + logoChunk, rgb565.length);
    }
  }

  /// CMD_END: Gerät bestätigt und startet neu.
  Future<void> end() async {
    await send(cmdEnd, 0);
  }
}
