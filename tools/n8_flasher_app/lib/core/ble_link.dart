// Bluetooth-LE-Programmieradapter (z. B. TIDRADIO TD-BL-1) wie eine serielle Schnittstelle nutzen.
//
// Übernommen aus tools/n8_ble.py: TD-BL-1 Dienst FF00, Daten FF02 → FF01, AT-Befehle FF22 → FF21,
// Baudrate per AT+BAUD? prüfen und bei Bedarf mit AT+BAUD=7 / AT+RST auf 115200 stellen, doppelte Meldungen
// (BlueZ) erkennen und verwerfen, funktionierenden Datenkanal je Adapter merken. Nie den Telink-OTA-Dienst
// beschreiben. Schneller als n8_ble.py: alle Stücke eines Rahmens auf einmal in die Warteschlange, größere
// Stücke, wenn der Adapter sie im Flashtest nachweislich heil durchreicht (Wahl wird je Adapter gemerkt).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'bootloader.dart' show ChunkTunable;
import 'link.dart';

const String blePrefix = 'ble:';

String _u(String short) => '0000$short-0000-1000-8000-00805f9b34fb';

/// Bekannte Belegungen „serielle Schnittstelle über BLE“: (Dienst, Schreiben, Melden)
final List<(String, String, String)> knownChannels = [
  (_u('ffe0'), _u('ffe1'), _u('ffe1')), // HM-10/CC254x
  (_u('ffe0'), _u('ffe2'), _u('ffe1')),
  ('6e400001-b5a3-f393-e0a9-e50e24dcca9e', '6e400002-b5a3-f393-e0a9-e50e24dcca9e',
      '6e400003-b5a3-f393-e0a9-e50e24dcca9e'), // Nordic UART
  (_u('fff0'), _u('fff2'), _u('fff1')),
  (_u('ff00'), _u('ff02'), _u('ff01')), // TIDRADIO TD-BL-1
  ('49535343-fe7d-4ae5-8fa9-9fafd205e455', '49535343-8841-43f4-a8d4-ecbe34729bb3',
      '49535343-1e4d-4bd9-ba61-23c647249616'), // Microchip
];
const Set<String> skipServices = {'00001800', '00001801', '0000180a', '0000180f'};
const List<String> nameHints = ['TIDRADIO', 'TD-BL', 'BL-1', 'KIT'];
final String atWrite = _u('ff22');
final String atNotify = _u('ff21');
const Map<int, int> atBaudCodes = {9600: 2, 38400: 5, 57600: 6, 115200: 7};

bool isBleName(String port) => port.toLowerCase().startsWith(blePrefix);

bool _isOta(String uuid) => uuid.toLowerCase().contains('1911'); // Telink-OTA: nie beschreiben

bool _canWrite(BleCharacteristic c) =>
    c.properties.contains(CharacteristicProperty.write) ||
    c.properties.contains(CharacteristicProperty.writeWithoutResponse);
bool _canNotify(BleCharacteristic c) =>
    c.properties.contains(CharacteristicProperty.notify) || c.properties.contains(CharacteristicProperty.indicate);

class ChannelChoice {
  final String service, write, notify, why;
  ChannelChoice(this.service, this.write, this.notify, this.why);
}

ChannelChoice chooseChannel(List<BleService> services) {
  final chars = <String, (String, BleCharacteristic)>{};
  for (final s in services) {
    for (final c in s.characteristics) {
      chars.putIfAbsent(c.uuid.toLowerCase(), () => (s.uuid.toLowerCase(), c));
    }
  }
  for (final (svc, wr, nt) in knownChannels) {
    final w = chars[wr], n = chars[nt];
    if (w != null && n != null && w.$1 == svc && n.$1 == svc && _canNotify(n.$2)) {
      return ChannelChoice(svc, wr, nt, 'bekannte Belegung');
    }
  }
  for (final s in services) {
    final su = s.uuid.toLowerCase();
    if (skipServices.contains(su.substring(0, 8)) || _isOta(su)) continue;
    final wr = s.characteristics.where((c) => _canWrite(c) && !_isOta(c.uuid)).toList();
    final nt = s.characteristics.where(_canNotify).toList();
    if (wr.isNotEmpty && nt.isNotEmpty) {
      return ChannelChoice(su, wr.first.uuid.toLowerCase(), nt.first.uuid.toLowerCase(), 'automatisch gewählt');
    }
  }
  throw LinkError('Kein serieller Datenkanal gefunden (kein Dienst mit Schreib- und Melde-Merkmal).');
}

/// Alle möglichen (Dienst, Schreiben, Melden)-Paare – erst die bekannte Wahl, dann die übrigen.
List<(String, String, String)> channelCandidates(List<BleService> services) {
  final out = <(String, String, String)>[];
  try {
    final c = chooseChannel(services);
    out.add((c.service, c.write, c.notify));
  } on LinkError {
    // keine bekannte Wahl
  }
  final pairs = <(bool, String, String, String)>[];
  for (final s in services) {
    final su = s.uuid.toLowerCase();
    if (skipServices.contains(su.substring(0, 8)) || _isOta(su)) continue;
    final wrs = s.characteristics.where((c) => _canWrite(c) && !_isOta(c.uuid)).map((c) => c.uuid.toLowerCase());
    final nts = s.characteristics.where(_canNotify).map((c) => c.uuid.toLowerCase());
    for (final w in wrs) {
      for (final n in nts) {
        pairs.add((w.substring(0, 7) != n.substring(0, 7), su, w, n));
      }
    }
  }
  pairs.sort((a, b) {
    final x = (a.$1 ? 1 : 0).compareTo(b.$1 ? 1 : 0);
    if (x != 0) return x;
    final y = a.$2.compareTo(b.$2);
    if (y != 0) return y;
    final z = a.$3.compareTo(b.$3);
    return z != 0 ? z : a.$4.compareTo(b.$4);
  });
  for (final p in pairs) {
    if (!out.any((o) => o.$1 == p.$2 && o.$2 == p.$3 && o.$3 == p.$4)) out.add((p.$2, p.$3, p.$4));
  }
  return out;
}

// --- gemerkte Einstellungen je Adapter ---------------------------------------------------------
String cacheDir() {
  final env = Platform.environment['N8_FLASHER_CACHE'];
  if (env != null && env.isNotEmpty) return env;
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';
  return '$home${Platform.pathSeparator}.n8-k5plus-flasher';
}

File _store(String name) => File('${cacheDir()}${Platform.pathSeparator}$name');

Map<String, dynamic> _readJson(String name) {
  try {
    return (jsonDecode(_store(name).readAsStringSync()) as Map).cast<String, dynamic>();
  } catch (_) {
    return <String, dynamic>{};
  }
}

void _writeJson(String name, Map<String, dynamic> data) {
  final f = _store(name);
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(data));
}

(String, String)? savedChannel(String address) {
  final v = _readJson('bluetooth.json')[address.toUpperCase()];
  if (v is List && v.length >= 2) return (v[0] as String, v[1] as String);
  return null;
}

void saveChannel(String address, String wr, String nt) {
  final d = _readJson('bluetooth.json');
  d[address.toUpperCase()] = [wr, nt];
  _writeJson('bluetooth.json', d);
}

int? savedChunk(String address) => (_readJson('bluetooth-stuecke.json')[address.toUpperCase()] as num?)?.toInt();

void saveChunk(String address, int chunk) {
  final d = _readJson('bluetooth-stuecke.json');
  d[address.toUpperCase()] = chunk;
  _writeJson('bluetooth-stuecke.json', d);
}

// --- Suche -------------------------------------------------------------------------------------
class FoundAdapter {
  final String address, name;
  FoundAdapter(this.address, this.name);
  bool get isTidradio => nameHints.any((h) => name.toUpperCase().contains(h));
}

Future<List<FoundAdapter>> scanAdapters({Duration timeout = const Duration(seconds: 6)}) async {
  try {
    await UniversalBle.requestPermissions();
  } catch (_) {}
  final found = <String, String>{};
  final sub = UniversalBle.scanStream.listen((d) {
    final n = d.name ?? '';
    if (!found.containsKey(d.deviceId) || (found[d.deviceId]!.isEmpty && n.isNotEmpty)) found[d.deviceId] = n;
  });
  try {
    await UniversalBle.startScan();
    await Future<void>.delayed(timeout);
  } finally {
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
    await sub.cancel();
  }
  final out = found.entries.map((e) => FoundAdapter(e.key, e.value)).toList();
  out.sort((a, b) {
    int k(FoundAdapter x) => x.isTidradio ? 0 : (x.name.isEmpty ? 2 : 1);
    final c = k(a).compareTo(k(b));
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return out;
}

// --- Verbindung --------------------------------------------------------------------------------
class BleLink extends Link implements ChunkTunable {
  final String address;
  final int baudrate;
  final (String, String)? forcedChannel;
  late List<BleService> services;
  late String _svc, _wr, _nt;
  String channelText = '';
  String adapter = '';
  bool _withResponse = true;
  bool _dedup = Platform.environment['N8_BLE_DEDUP'] == '1';
  List<int>? _last;
  int mtu = 23;
  int _chunk = 20;
  final List<StreamSubscription<Uint8List>> _subs = [];
  final List<Uint8List> _at = [];
  Completer<void>? _atWait;
  bool _connected = false;

  BleLink._(this.address, this.baudrate, this.forcedChannel);

  @override
  String get name => '$blePrefix$address';
  @override
  bool get isBle => true;
  bool get connected => _connected;

  static Future<BleLink> open(String portName, {int baud = 115200, (String, String)? channel}) async {
    final l = BleLink._(portName.substring(blePrefix.length), baud, channel);
    try {
      await l._open();
    } catch (_) {
      await l.close();
      rethrow;
    }
    return l;
  }

  Future<void> _connect() async {
    Object? last;
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        await UniversalBle.connect(address, timeout: const Duration(seconds: 30));
        services = await UniversalBle.discoverServices(address);
        _connected = true;
        return;
      } catch (e) {
        last = e; // BlueZ meldet kurz nach einer Trennung oft „In Progress“
        await pause(const Duration(seconds: 2));
      }
    }
    throw LinkError('Keine Verbindung zum Adapter $address – eingeschaltet? Odmaster getrennt? ($last)');
  }

  List<(String, String, String)> candidates() => channelCandidates(services);

  bool _has(String uuid) => services.any((s) => s.characteristics.any((c) => c.uuid.toLowerCase() == uuid));

  String _serviceOf(String uuid) {
    for (final s in services) {
      for (final c in s.characteristics) {
        if (c.uuid.toLowerCase() == uuid) return s.uuid.toLowerCase();
      }
    }
    return '?';
  }

  BleCharacteristic? _char(String uuid) {
    for (final s in services) {
      for (final c in s.characteristics) {
        if (c.uuid.toLowerCase() == uuid) return c;
      }
    }
    return null;
  }

  Future<void> _open() async {
    await _connect();
    if (_has(atWrite) && _has(atNotify)) await _setupTidradio();
    final chosen = forcedChannel ?? (adapter.isNotEmpty ? null : savedChannel(address));
    if (chosen != null) {
      _wr = chosen.$1;
      _nt = chosen.$2;
      _svc = _serviceOf(_wr);
      channelText = 'Dienst $_svc, Schreiben $_wr, Melden $_nt (${forcedChannel != null ? 'Versuch' : 'geprüft'})';
    } else {
      final c = chooseChannel(services);
      _svc = c.service;
      _wr = c.write;
      _nt = c.notify;
      channelText = 'Dienst $_svc, Schreiben $_wr, Melden $_nt (${c.why})';
    }
    if (_isOta(_wr)) throw LinkError('Der gewählte Kanal ist der OTA-Dienst des Adapters – wird nie beschrieben.');
    final wc = _char(_wr);
    _withResponse = wc != null && wc.properties.contains(CharacteristicProperty.write) &&
        Platform.environment['N8_BLE_NORESP'] != '1';
    await _subscribe(_serviceOf(_nt), _nt, _onData);
    try {
      final m = await UniversalBle.requestMtu(address, 247);
      mtu = m > 23 ? m : 23;
    } catch (_) {
      mtu = 23;
    }
    final env = int.tryParse(Platform.environment['N8_BLE_CHUNK'] ?? '');
    _chunk = env != null ? env.clamp(20, 244) : (savedChunk(address) ?? 20);
    if (_chunk > mtu - 3 && mtu - 3 >= 20) _chunk = mtu - 3;
  }

  Future<void> _subscribe(String svc, String ch, void Function(Uint8List) cb) async {
    _subs.add(UniversalBle.characteristicValueStream(address, ch).listen(cb));
    final c = _char(ch);
    if (c != null && !c.properties.contains(CharacteristicProperty.notify)) {
      await UniversalBle.subscribeIndications(address, svc, ch);
    } else {
      await UniversalBle.subscribeNotifications(address, svc, ch);
    }
  }

  // --- TIDRADIO: AT-Kanal --------------------------------------------------------------------
  void _onAt(Uint8List data) {
    _at.add(Uint8List.fromList(data));
    final w = _atWait;
    _atWait = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  Future<String> at(String command, {Duration wait = const Duration(seconds: 2)}) async {
    _at.clear();
    await UniversalBle.write(address, _serviceOf(atWrite), atWrite, Uint8List.fromList(latin1.encode('$command\r\n')));
    final deadline = deadlineIn(wait);
    while (nowUs() < deadline) {
      final text = latin1.decode(_at.expand((e) => e).toList());
      if (text.contains('OK') || text.contains('ERROR') || (text.startsWith('+') && text.endsWith('\n'))) break;
      final w = _atWait ??= Completer<void>();
      try {
        await w.future.timeout(const Duration(milliseconds: 50));
      } on TimeoutException {
        // weiter warten
      }
    }
    await pause(const Duration(milliseconds: 150)); // doppelte Meldungen abwarten
    var packets = List<Uint8List>.from(_at);
    if (packets.length >= 2 && packets.length.isEven) {
      var doubled = true;
      for (var i = 0; i < packets.length; i += 2) {
        if (!_eq(packets[i], packets[i + 1])) {
          doubled = false;
          break;
        }
      }
      if (doubled) {
        _dedup = true;
        packets = [for (var i = 0; i < packets.length; i += 2) packets[i]];
      }
    }
    return latin1.decode(packets.expand((e) => e).toList()).trim();
  }

  Future<int?> _adapterBaud() async {
    final m = RegExp(r'BAUD:\s*(\d+)').firstMatch(await at('AT+BAUD?'));
    return m == null ? null : int.parse(m.group(1)!);
  }

  Future<void> _setupTidradio() async {
    await _subscribe(_serviceOf(atNotify), atNotify, _onAt);
    final nameResp = await at('AT+NAME?');
    var have = await _adapterBaud();
    var note = '';
    if (have != baudrate && atBaudCodes.containsKey(baudrate)) {
      await at('AT+BAUD=${atBaudCodes[baudrate]}');
      try {
        await at('AT+RST', wait: const Duration(seconds: 1));
      } catch (_) {}
      await _unsubscribeAll();
      try {
        await UniversalBle.disconnect(address);
      } catch (_) {}
      _connected = false;
      await pause(const Duration(seconds: 3));
      await _connect();
      await _subscribe(_serviceOf(atNotify), atNotify, _onAt);
      final now = await _adapterBaud();
      if (now != baudrate) throw LinkError('Adapter-Baudrate ließ sich nicht auf $baudrate stellen (meldet $now).');
      note = ', umgestellt von $have';
      have = now;
    }
    var label = nameResp.replaceAll('+NAME:', '').replaceAll('OK', '').trim();
    if (label.isEmpty) label = 'TIDRADIO';
    adapter = '$label, Adapter-Baudrate $have$note${_dedup ? ', doppelte Meldungen gefiltert' : ''}';
  }

  static bool _eq(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onData(Uint8List data) {
    if (_dedup) {
      if (_last != null && _eq(data, _last!)) {
        _last = null; // zweite Hälfte eines doppelt gelieferten Pakets
        return;
      }
      _last = Uint8List.fromList(data);
    }
    rx.add(data);
  }

  @override
  String describe() {
    final mode = _withResponse ? 'mit Bestätigung' : 'ohne Bestätigung';
    return 'Bluetooth $address: $channelText; MTU $mtu, Pakete $_chunk Byte, schreiben $mode'
        '${adapter.isNotEmpty ? '; $adapter' : ''}';
  }

  @override
  Future<void> setFast(bool fast) async {
    final c = _char(_wr);
    final props = c?.properties ?? const <CharacteristicProperty>[];
    _withResponse = props.contains(CharacteristicProperty.write) &&
        !(fast && props.contains(CharacteristicProperty.writeWithoutResponse));
  }

  // ChunkTunable: größte sichere Stückgröße zuerst, 20 Byte als Rückfall (n8_ble.py)
  @override
  List<int> get chunkCandidates {
    final big = (mtu - 3).clamp(20, 240);
    final env = int.tryParse(Platform.environment['N8_BLE_CHUNK'] ?? '');
    if (env != null) return [env.clamp(20, 244)];
    return big >= 60 ? [big, 20] : [20];
  }

  @override
  int get chunk => _chunk;
  @override
  set chunk(int v) => _chunk = v;
  @override
  void rememberChunk(int v) {
    try {
      saveChunk(address, v);
    } catch (_) {}
  }

  @override
  Future<void> write(Uint8List data) async {
    // alle Stücke sofort in die Warteschlange: kein Warten auf den Rückweg je Stück
    final futures = <Future<void>>[];
    for (var i = 0; i < data.length; i += _chunk) {
      final end = i + _chunk < data.length ? i + _chunk : data.length;
      futures.add(UniversalBle.write(address, _svc, _wr, Uint8List.sublistView(data, i, end),
          withoutResponse: !_withResponse));
    }
    await Future.wait(futures);
    txTotal += data.length;
  }

  Future<void> _unsubscribeAll() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }

  @override
  Future<void> close() async {
    await _unsubscribeAll();
    if (_connected) {
      try {
        await UniversalBle.disconnect(address);
      } catch (_) {}
    }
    _connected = false;
  }
}

/// Dienste und Merkmale auflisten (ohne etwas zu senden).
Future<String> bleInfo(String address) async {
  final lines = <String>[];
  try {
    await UniversalBle.connect(address, timeout: const Duration(seconds: 30));
    final services = await UniversalBle.discoverServices(address);
    for (final s in services) {
      lines.add('Dienst ${s.uuid}');
      for (final c in s.characteristics) {
        lines.add('  Merkmal ${c.uuid}  [${c.properties.map((p) => p.name).join(', ')}]');
      }
    }
    try {
      final c = chooseChannel(services);
      lines.add('Datenkanal: ${c.service} – schreiben ${c.write}, melden ${c.notify} (${c.why})');
    } on LinkError catch (e) {
      lines.add(e.message);
    }
  } finally {
    try {
      await UniversalBle.disconnect(address);
    } catch (_) {}
  }
  return lines.join('\n');
}
