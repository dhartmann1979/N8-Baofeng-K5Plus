// USB-Kabel (serielle Schnittstelle) über libserialport.
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'package:flutter_libserialport/flutter_libserialport.dart';

import 'link.dart';

class SerialPortInfo {
  final String name;
  final String description;
  SerialPortInfo(this.name, this.description);
}

List<SerialPortInfo> listSerialPorts() {
  final out = <SerialPortInfo>[];
  for (final n in SerialPort.availablePorts..sort()) {
    var desc = '';
    final p = SerialPort(n);
    try {
      desc = p.description ?? '';
      if (desc == 'n/a') desc = '';
    } catch (_) {
    } finally {
      p.dispose();
    }
    out.add(SerialPortInfo(n, desc));
  }
  return out;
}

class SerialLink extends Link {
  @override
  final String name;
  final SerialPort _port;
  _Reader? _reader;
  bool _closed = false;

  SerialLink._(this.name, this._port);

  @override
  bool get isBle => false;

  static Future<SerialLink> open(String name, {int baud = 115200}) async {
    final port = SerialPort(name);
    if (!port.openReadWrite()) {
      final err = SerialPort.lastError;
      port.dispose();
      throw LinkError('Anschluss $name lässt sich nicht öffnen: ${err?.message ?? 'unbekannter Fehler'}'
          ' – richtiger Anschluss? Kabel fest? Von einem anderen Programm belegt? Unter Linux: Mitglied der Gruppe dialout?');
    }
    try {
      final cfg = SerialPortConfig()
        ..baudRate = baud
        ..bits = 8
        ..parity = SerialPortParity.none
        ..stopBits = 1
        ..setFlowControl(SerialPortFlowControl.none)
        ..dtr = SerialPortDtr.on
        ..rts = SerialPortRts.on;
      // Die Einstellung gehört ab jetzt dem Anschluss und wird mit ihm freigegeben (dispose). Ein eigenes
      // cfg.dispose() gäbe sie doppelt frei – das hat in 0.10.0 das Programm abstürzen lassen.
      port.config = cfg;
      port.flush();
    } catch (e) {
      port.close();
      port.dispose();
      throw LinkError('Anschluss $name lässt sich nicht einstellen (115200 Baud): $e');
    }
    final link = SerialLink._(name, port);
    link._reader = await _Reader.start(port, link.rx.add, (e) => link._readError = e);
    return link;
  }

  String? _readError;

  @override
  Future<void> write(Uint8List data) async {
    if (_closed) throw LinkError('$name ist schon geschlossen');
    if (_readError != null) throw LinkError('$name: Verbindung unterbrochen ($_readError) – Kabel prüfen');
    var off = 0;
    while (off < data.length) {
      final int n;
      try {
        n = _port.write(Uint8List.sublistView(data, off), timeout: 3000);
      } catch (e) {
        throw LinkError('Schreiben auf $name fehlgeschlagen: $e');
      }
      if (n <= 0) throw LinkError('Schreiben auf $name fehlgeschlagen (Zeitüberschreitung) – Kabel prüfen');
      off += n;
    }
    txTotal += data.length;
  }

  @override
  void resetInput() {
    if (_closed) return;
    try {
      _port.flush(SerialPortBuffer.input);
    } catch (_) {}
    super.resetInput();
  }

  /// Schließt den Anschluss. Erst wenn der Lese-Ablauf sicher beendet ist, wird der Anschluss freigegeben –
  /// sonst greift er auf freigegebenen Speicher zu und das Programm stürzt ab. Mehrfaches Schließen ist harmlos.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final ok = await _reader?.stop() ?? true;
    try {
      _port.close();
    } catch (_) {}
    // Hängt der Lese-Ablauf wider Erwarten, bleibt der Speicher lieber belegt als freigegeben.
    if (ok) _port.dispose();
  }
}

/// Lese-Ablauf in einem eigenen Isolate. Anders als SerialPortReader (flutter_libserialport) hält er an, bevor
/// der Anschluss geschlossen wird: Haltesignal in gemeinsamem Speicher, Bestätigung per Nachricht.
class _Reader {
  final Isolate _iso;
  final ReceivePort _rx;
  final Pointer<Int32> _stop;
  final Completer<void> _done;
  _Reader._(this._iso, this._rx, this._stop, this._done);

  static Future<_Reader> start(SerialPort port, void Function(Uint8List) onData, void Function(String) onError) async {
    final stop = calloc<Int32>();
    final rx = ReceivePort();
    final done = Completer<void>();
    rx.listen((m) {
      if (m is Uint8List) {
        onData(m);
      } else if (m is String) {
        onError(m);
      } else if (m == null && !done.isCompleted) {
        done.complete();
      }
    });
    final iso = await Isolate.spawn(_loop, (port.address, stop.address, rx.sendPort), debugName: 'n8-serial');
    return _Reader._(iso, rx, stop, done);
  }

  static void _loop((int, int, SendPort) a) {
    final (portAddr, stopAddr, out) = a;
    final port = SerialPort.fromAddress(portAddr);
    final stop = Pointer<Int32>.fromAddress(stopAddr);
    try {
      while (stop.value == 0) {
        final first = port.read(1, timeout: 20); // wartet höchstens 20 ms
        if (first.isEmpty || stop.value != 0) continue;
        final n = port.bytesAvailable;
        if (n <= 0) {
          out.send(first);
          continue;
        }
        final rest = port.read(n); // ohne Warten
        final b = Uint8List(1 + rest.length)
          ..[0] = first[0]
          ..setRange(1, 1 + rest.length, rest);
        out.send(b);
      }
    } catch (e) {
      if (stop.value == 0) out.send('$e');
    }
    out.send(null);
  }

  /// true, wenn der Ablauf beendet ist.
  Future<bool> stop() async {
    _stop.value = 1;
    var ok = true;
    try {
      await _done.future.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      ok = false;
      _iso.kill(priority: Isolate.immediate);
    }
    _rx.close();
    if (ok) calloc.free(_stop);
    return ok;
  }
}
