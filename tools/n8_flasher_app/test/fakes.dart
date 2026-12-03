// Nachgebaute Geräte für die Tests: KDH-Bootloader (Flash-Modus) und N8-K5Plus (CPS) über eine Schein-Leitung.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:n8_flasher/core/bootloader.dart' as bl;
import 'package:n8_flasher/core/cps_proto.dart' as cps;
import 'package:n8_flasher/core/link.dart';

/// Leitung mit Laufzeit: Antworten kommen nach [latency] im Empfangspuffer an.
abstract class FakeLink extends Link {
  @override
  String get name => 'fake';
  @override
  bool get isBle => ble;
  bool ble = false;
  Duration latency = const Duration(microseconds: 200);
  int writes = 0;

  /// Zeitmodell Kabel: µs je Byte auf der Leitung (115200 Baud ≈ 86,8 µs) und Verarbeitung im Gerät.
  double wireUsPerByte = 0;
  int processUs = 0;
  int _lastRequestLen = 0;

  void reply(List<int> bytes) {
    final copy = List<int>.from(bytes);
    final d = wireUsPerByte > 0
        ? Duration(microseconds: ((_lastRequestLen + copy.length) * wireUsPerByte).round() + processUs)
        : latency;
    Timer(d, () => rx.add(copy));
  }

  void onFrame(Uint8List data);

  @override
  Future<void> write(Uint8List data) async {
    writes++;
    _lastRequestLen = data.length;
    txTotal += data.length;
    onFrame(data);
  }

  @override
  Future<void> close() async {}
}

class FakeBootloader extends FakeLink {
  final Uint8List flash = Uint8List(bl.region1Max)..fillRange(0, bl.region1Max, 0xFF);
  int expected = 0; // nächste Paketnummer
  int declared = -1;
  bool handshaken = false;
  bool ended = false;
  int written = 0;

  /// Diese Paketnummern: Paket wird geschrieben, aber die Antwort geht verloren (einmalig).
  final Set<int> loseAck = {};

  /// Diese Paketnummern: Paket kommt zerschnitten an (Antwort 0xE1, einmalig).
  final Set<int> corrupt = {};

  /// Dauerhaft keine Antwort auf Datenpakete (z. B. Leitung tot).
  bool dead = false;

  /// Bluetooth-Test: Anteil zerschnittener Testpakete.
  double probeLoss = 0;
  final Random rnd = Random(7);

  List<int> frame(int cmd, int args) => bl.pack(cmd, args, const []);

  @override
  void onFrame(Uint8List d) {
    if (d.length < 8 || d[0] != bl.header) return;
    final cmd = d[1], args = d[2], len = (d[3] << 8) | d[4];
    if (d.length != 8 + len) {
      reply(frame(cmd, 0xE1));
      return;
    }
    final crc = crc16xmodem(d, 1, 5 + len);
    if (((d[5 + len] << 8) | d[6 + len]) != crc) {
      reply(frame(cmd, 0xE1));
      return;
    }
    switch (cmd) {
      case bl.cmdHandshake:
        handshaken = true;
        expected = 0;
        reply(frame(cmd, bl.ack));
      case bl.cmdDataPackages:
        declared = d[5];
        expected = 0;
        reply(frame(cmd, bl.ack));
      case bl.cmdUpdate:
        if (dead) return;
        if (corrupt.remove(args)) {
          reply(frame(cmd, 0xE1));
          return;
        }
        if (args != (expected & 0xFF)) {
          reply(frame(cmd, 0xE2)); // Paketnummer passt nicht zur Schreibadresse
          return;
        }
        flash.setRange(expected * 1024, expected * 1024 + 1024, d.sublist(5, 5 + 1024));
        expected++;
        written++;
        if (loseAck.remove(args)) return;
        reply(frame(cmd, bl.ack));
      case bl.cmdUpdateEnd:
        ended = true;
        reply(frame(cmd, bl.ack));
      case bl.cmdProbe:
        reply(frame(cmd, rnd.nextDouble() < probeLoss ? 0xE1 : 0xE5));
      default:
        reply(frame(cmd, 0xE5));
    }
  }
}

/// N8-K5Plus im CPS-Modus mit 1000 Kanälen, VFO und Kontakten.
class FakeN8 extends FakeLink {
  final Map<int, Uint8List> store = {};
  bool session = false;
  int maxInflight = 0;
  int _pending = 0;
  int reads = 0, writesCh = 0;
  bool ended = false;
  final Set<int> dropOnce = {};

  FakeN8() {
    for (var n = 0; n < 1000; n++) {
      store[n * 32] = Uint8List(32)..fillRange(0, 32, 0xFF);
    }
    store[0x8000] = Uint8List(64);
    for (var i = 0; i < 20; i++) {
      store[0xA020 + i * 16] = Uint8List(16)..fillRange(0, 16, 0xFF);
    }
  }

  List<int> _buf = [];

  @override
  void onFrame(Uint8List data) {
    if (!session) {
      if (String.fromCharCodes(data) == 'PROGRAMBF-5RH') {
        session = true;
        reply([0x06]);
      }
      return;
    }
    _buf.addAll(data);
    while (_buf.length >= 8) {
      if (_buf[0] != cps.cpsHeader) {
        _buf.removeAt(0);
        continue;
      }
      final len = (_buf[4] << 8) | _buf[5];
      if (_buf.length < 8 + len) break;
      final f = Uint8List.fromList(_buf.sublist(0, 8 + len));
      _buf = _buf.sublist(8 + len);
      _handle(f);
    }
  }

  void _handle(Uint8List f) {
    final cmd = f[1], addr = (f[2] << 8) | f[3], len = (f[4] << 8) | f[5];
    final data = f.sublist(6, 6 + len);
    _pending++;
    if (_pending > maxInflight) maxInflight = _pending;
    Timer(latency, () => _pending--);
    switch (cmd) {
      case cps.cmdRead:
        reads++;
        if (dropOnce.remove(addr)) return;
        final d = store[addr];
        reply(d == null ? cps.encodeFrame(cps.cmdError, addr, [0x02]) : cps.encodeFrame(cmd, addr, d));
      case cps.cmdWrite:
        writesCh++;
        store[addr] = Uint8List.fromList(data);
        reply(cps.encodeFrame(cmd, addr, const []));
      case cps.cmdEnd:
        ended = true;
        session = false;
        reply(cps.encodeFrame(cmd, addr, const []));
      default:
        reply(cps.encodeFrame(cmd, addr, const []));
    }
  }
}
