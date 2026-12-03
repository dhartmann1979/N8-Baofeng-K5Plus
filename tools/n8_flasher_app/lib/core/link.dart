// Gemeinsame Schnittstelle für USB-Kabel und Bluetooth-Adapter: ein Byte-Strom mit Empfangspuffer.
import 'dart:async';
import 'dart:typed_data';

/// Monotone Uhr für alle Fristen (unabhängig von der Systemzeit).
final Stopwatch _clock = Stopwatch()..start();
int nowUs() => _clock.elapsedMicroseconds;


int deadlineIn(Duration d) => nowUs() + d.inMicroseconds;

Future<void> pause(Duration d) => Future<void>.delayed(d);

class LinkError implements Exception {
  final String message;
  LinkError(this.message);
  @override
  String toString() => message;
}

/// Empfangspuffer: Daten kommen ereignisgesteuert an, Leser warten ohne Abfrageschleife.
class RxBuffer {
  final List<int> _buf = <int>[];
  int _head = 0;
  Completer<void>? _waiter;
  int total = 0;
  final BytesBuilder first = BytesBuilder();

  int get available => _buf.length - _head;

  void add(List<int> data) {
    if (data.isEmpty) return;
    _buf.addAll(data);
    total += data.length;
    if (first.length < 32) {
      first.add(data.take(32 - first.length).toList());
    }
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  void clear() {
    _buf.clear();
    _head = 0;
  }

  Uint8List _take(int n) {
    final out = Uint8List.fromList(_buf.sublist(_head, _head + n));
    _head += n;
    if (_head > 4096 && _head * 2 > _buf.length) {
      _buf.removeRange(0, _head);
      _head = 0;
    }
    return out;
  }

  /// Wartet, bis etwas im Puffer ist oder die Frist (µs, [nowUs]) abläuft.
  Future<bool> waitData(int deadline) async {
    while (available == 0) {
      final rest = deadline - nowUs();
      if (rest <= 0) return false;
      final w = _waiter ??= Completer<void>();
      try {
        await w.future.timeout(Duration(microseconds: rest));
      } on TimeoutException {
        return available > 0;
      }
    }
    return true;
  }

  /// Genau [n] Byte – oder null, wenn die Frist abläuft (dann bleibt der Rest im Puffer).
  Future<Uint8List?> readExact(int n, int deadline) async {
    while (available < n) {
      final rest = deadline - nowUs();
      if (rest <= 0) return null;
      final w = _waiter ??= Completer<void>();
      try {
        await w.future.timeout(Duration(microseconds: rest));
      } on TimeoutException {
        if (available < n) return null;
      }
    }
    return _take(n);
  }

  /// Was gerade da ist (höchstens [max] Byte), ohne zu warten.
  Uint8List takeAvailable([int max = 1 << 30]) {
    final n = available < max ? available : max;
    return _take(n);
  }
}

abstract class Link {
  /// Anschlussname, z. B. COM3, /dev/ttyUSB0 oder ble:AA:BB:…
  String get name;
  bool get isBle;
  final RxBuffer rx = RxBuffer();
  int txTotal = 0;

  Future<void> write(Uint8List data);
  Future<void> close();

  void resetInput() => rx.clear();
  Future<Uint8List?> readExact(int n, int deadline) => rx.readExact(n, deadline);

  /// Bluetooth: ohne Bestätigung schreiben (schneller). Kabel: ohne Wirkung.
  Future<void> setFast(bool fast) async {}

  String describe() => name;

  String stats() {
    final f = rx.first.toBytes();
    final first = f.isEmpty ? '–' : f.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    return 'gesendet $txTotal Byte, empfangen ${rx.total} Byte (erste: $first)';
  }
}

typedef LogFn = void Function(String msg);
typedef ProgressFn = void Function(int done, int total);

String hex2(int v) => '0x${v.toRadixString(16).toUpperCase().padLeft(2, '0')}';
String hex4(int v) => '0x${v.toRadixString(16).toUpperCase().padLeft(4, '0')}';

int crc16xmodem(List<int> data, [int start = 0, int? end]) {
  var crc = 0;
  final e = end ?? data.length;
  for (var i = start; i < e; i++) {
    crc ^= data[i] << 8;
    for (var b = 0; b < 8; b++) {
      crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x1021) : (crc << 1);
    }
    crc &= 0xFFFF;
  }
  return crc;
}
