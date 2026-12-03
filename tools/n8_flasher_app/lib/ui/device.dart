// Anschlüsse (USB und Bluetooth) für Flasher und Kanal-Editor gemeinsam.
import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart' show UniversalBle, BleConnectionState;

import '../core/ble_link.dart';
import '../core/bootloader.dart' show ChunkTunable;
import '../core/link.dart';
import '../core/serial_link.dart';

class PortEntry {
  final String name, description;
  const PortEntry(this.name, this.description);
  bool get isBle => isBleName(name);
  String get label => description.isEmpty ? name : '$name  $description';
}

class Devices extends ChangeNotifier {
  List<PortEntry> serial = [];
  List<PortEntry> ble = [];
  String? selected;
  String firmware = 'werk'; // was auf dem Gerät läuft (für die Kanalliste)

  /// Demo-Betrieb für Bildschirmfotos (keine echten Anschlüsse).
  bool demo = false;

  List<PortEntry> get all => [...serial, ...ble];
  bool get isBle => selected != null && isBleName(selected!);

  void refreshSerial({void Function(String)? log}) {
    if (demo) return;
    try {
      serial = [for (final p in listSerialPorts()) PortEntry(p.name, p.description)];
    } catch (e) {
      serial = [];
      log?.call('Anschlüsse nicht lesbar: $e');
    }
    if (selected == null || !all.any((p) => p.name == selected)) {
      selected = all.isNotEmpty ? all.first.name : null;
    }
    notifyListeners();
  }

  Future<List<FoundAdapter>> scanBle() async {
    final found = await scanAdapters();
    ble = [for (final a in found) PortEntry('$blePrefix${a.address}', '${a.name.isEmpty ? 'ohne Namen' : a.name} (Bluetooth)')];
    final tid = found.where((a) => a.isTidradio).toList();
    if (tid.isNotEmpty) selected = '$blePrefix${tid.first.address}';
    notifyListeners();
    return found;
  }

  void select(String? name) {
    selected = name;
    notifyListeners();
  }

  void setFirmware(String fw) {
    firmware = fw;
    notifyListeners();
  }

  // --- Verbindungen --------------------------------------------------------------------------
  // Eine Bluetooth-Verbindung bleibt zwischen zwei Abläufen offen (Flashtest → Flashen, Lesen → Schreiben):
  // das spart jedes Mal Verbinden, Dienstsuche und Baudraten-Abfrage.
  BleLink? _ble;

  Future<Link> open(String port, {(String, String)? channel}) async {
    if (isBleName(port)) {
      final c = _ble;
      if (channel == null && c != null && c.name == port && c.connected) {
        try {
          final st = await UniversalBle.getConnectionState(c.address);
          if (st == BleConnectionState.connected) {
            c.resetInput();
            return _Kept(c);
          }
        } catch (_) {}
      }
      await dropBle();
      final l = await BleLink.open(port, channel: channel);
      if (channel == null) {
        _ble = l;
        return _Kept(l);
      }
      return l;
    }
    return SerialLink.open(port);
  }

  Future<BleLink?> currentBle() async => _ble;

  void saveBleChannel(String port, String wr, String nt) => saveChannel(port.substring(blePrefix.length), wr, nt);

  Future<void> dropBle() async {
    final c = _ble;
    _ble = null;
    if (c != null) await c.close();
  }
}

/// Hülle um eine offen gehaltene Bluetooth-Verbindung: close() trennt nicht.
class _Kept extends Link implements ChunkTunable {
  final BleLink inner;
  _Kept(this.inner);

  @override
  String get name => inner.name;
  @override
  bool get isBle => true;
  @override
  RxBuffer get rx => inner.rx;
  @override
  int get txTotal => inner.txTotal;
  @override
  set txTotal(int v) => inner.txTotal = v;
  @override
  Future<void> write(Uint8List data) => inner.write(data);
  @override
  Future<void> close() async {}
  @override
  void resetInput() => inner.resetInput();
  @override
  Future<Uint8List?> readExact(int n, int deadline) => inner.readExact(n, deadline);
  @override
  Future<void> setFast(bool fast) => inner.setFast(fast);
  @override
  String describe() => inner.describe();
  @override
  String stats() => inner.stats();
  @override
  List<int> get chunkCandidates => inner.chunkCandidates;
  @override
  int get chunk => inner.chunk;
  @override
  set chunk(int v) => inner.chunk = v;
  @override
  void rememberChunk(int v) => inner.rememberChunk(v);
}
