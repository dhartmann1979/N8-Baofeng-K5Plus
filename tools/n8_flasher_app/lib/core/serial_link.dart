// USB-Kabel (serielle Schnittstelle) über libserialport.
import 'dart:async';
import 'dart:typed_data';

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
  SerialPortReader? _reader;
  StreamSubscription<Uint8List>? _sub;

  SerialLink._(this.name, this._port);

  @override
  bool get isBle => false;

  static Future<SerialLink> open(String name, {int baud = 115200}) async {
    final port = SerialPort(name);
    if (!port.openReadWrite()) {
      final err = SerialPort.lastError;
      port.dispose();
      throw LinkError('Anschluss $name lässt sich nicht öffnen: ${err?.message ?? 'unbekannter Fehler'}'
          ' – richtiger Anschluss? Kabel fest? Unter Linux: Mitglied der Gruppe dialout?');
    }
    final cfg = SerialPortConfig()
      ..baudRate = baud
      ..bits = 8
      ..parity = SerialPortParity.none
      ..stopBits = 1
      ..setFlowControl(SerialPortFlowControl.none)
      ..dtr = SerialPortDtr.on
      ..rts = SerialPortRts.on;
    port.config = cfg;
    cfg.dispose();
    port.flush();
    final link = SerialLink._(name, port);
    // kurze Wartezeit im Lese-Ablauf: Antworten kommen ohne Verzögerung durch
    link._reader = SerialPortReader(port, timeout: 20);
    link._sub = link._reader!.stream.listen(link.rx.add, onError: (_) {});
    return link;
  }

  @override
  Future<void> write(Uint8List data) async {
    var off = 0;
    while (off < data.length) {
      final n = _port.write(Uint8List.sublistView(data, off), timeout: 3000);
      if (n <= 0) throw LinkError('Schreiben auf $name fehlgeschlagen');
      off += n;
    }
    txTotal += data.length;
  }

  @override
  void resetInput() {
    try {
      _port.flush(SerialPortBuffer.input);
    } catch (_) {}
    super.resetInput();
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    _reader?.close();
    try {
      _port.close();
    } catch (_) {}
    _port.dispose();
  }
}
