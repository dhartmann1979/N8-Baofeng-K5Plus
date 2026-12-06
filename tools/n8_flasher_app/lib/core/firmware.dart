// Release aus GitHub holen, .BF-Abbilder prüfen, Apps und Startbild aufspielen. Übernommen aus
// tools/flasher/n8_flasher.py und tools/n8_wrap.py.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'ble_link.dart' show cacheDir;
import 'bootloader.dart' show region1Max, region2Max;
import 'cps_proto.dart';
import 'link.dart';

const String appVersion = String.fromEnvironment('N8_VERSION', defaultValue: 'dev');
const String repo = 'dhartmann1979/N8-Baofeng-K5Plus';
const String apiReleases = 'https://api.github.com/repos/$repo/releases?per_page=30';
const String releasesUrl = 'https://github.com/$repo/releases';
const String handbuchUrl = 'https://github.com/$repo/blob/main/docs/handbuch/de/Handbuch.md';
const String ua = 'N8-K5Plus-Flasher';

/// Werks-Firmware für NRF-Platinen (5RH10W-V05), gesammelt von Amo Xu BD4VOW – geladen und per SHA-256 geprüft.
const String stockBase =
    'https://raw.githubusercontent.com/amoxu/Baofeng-UV-5RM-5RH-RE/main/factory_firmware/NRF_FD6818/';
const Map<String, (String, String)> stock = {
  'V0.14': ('5RH_NRF_Fangti_V0.14_231124.BF', '376c93ee3ae1462a77c3a2c84ada3a780a6e9dee551f2f1aca4e15714b545664'),
  'V0.13': ('5RH_NRF_V0.13_231121.BF', 'e9680597d870ebf71ff823c99f7080f10388b089a3be69a01a2adf2ffa920759'),
};

class Variant {
  final String key, anzeige, chip;
  final RegExp asset;
  const Variant(this.key, this.anzeige, this.chip, this.asset);
}

final Map<String, Variant> variants = {
  'YP07': Variant('YP07', '5RHNRFB-YP07', 'FD6818B', RegExp(r'^N8-K5Plus-v[\d.]+\.BF$')),
  'NRF': Variant('NRF', '5RHNRF (ohne YP07)', 'FD6818', RegExp(r'^N8-K5Plus-NRF-v[\d.]+\.BF$')),
};
final RegExp zipAsset = RegExp(r'^N8-K5Plus-v[\d.]+\.zip$');
const List<String> appSlots = ['fm', 'chanmgr', 'satellite', 'scanqt', 'search', 'settings', 'spectrum', 'aprs'];
const int slotCount = 8;

class PruefFehler implements Exception {
  final String message;
  PruefFehler(this.message);
  @override
  String toString() => message;
}

class Release {
  final String tag, url;
  final Map<String, String> assets;
  Release(this.tag, this.url, this.assets);

  (String, String)? pick(RegExp pattern) {
    for (final e in assets.entries) {
      if (pattern.hasMatch(e.key)) return (e.key, e.value);
    }
    return null;
  }
}

Future<Uint8List> httpGet(String url, {ProgressFn? progress, String accept = 'application/octet-stream'}) async {
  final client = http.Client();
  try {
    final req = http.Request('GET', Uri.parse(url))
      ..headers['User-Agent'] = ua
      ..headers['Accept'] = accept;
    final resp = await client.send(req).timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) throw HttpException('HTTP ${resp.statusCode} für $url');
    final total = resp.contentLength ?? 0;
    final buf = BytesBuilder(copy: false);
    await for (final chunk in resp.stream.timeout(const Duration(seconds: 30))) {
      buf.add(chunk);
      if (progress != null && total > 0) progress(buf.length, total);
    }
    return buf.toBytes();
  } finally {
    client.close();
  }
}

/// Versionsnummer aus einem Tag wie v0.10.5 (sonst null).
List<int>? versionOf(String tag) {
  final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(tag.trim());
  return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
}

int compareVersions(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

/// Das Release mit der höchsten Versionsnummer (ohne Vorabversionen und Entwürfe). Nicht „Latest“ von GitHub:
/// das ist einfach das zuletzt fertig gewordene Release und kann eine ältere Nummer tragen.
Release newestOf(List data) {
  Map? best;
  List<int>? bestV;
  for (final r in data.whereType<Map>()) {
    if (r['draft'] == true || r['prerelease'] == true) continue;
    final v = versionOf('${r['tag_name']}');
    if (v == null) continue;
    if (bestV == null || compareVersions(v, bestV) > 0) {
      best = r;
      bestV = v;
    }
  }
  if (best == null) throw PruefFehler('Kein Release mit Versionsnummer gefunden.');
  final assets = <String, String>{
    for (final a in (best['assets'] as List? ?? const [])) '${a['name']}': '${a['browser_download_url']}'
  };
  return Release('${best['tag_name']}', '${best['html_url']}', assets);
}

Future<Release> latestRelease() async =>
    newestOf(jsonDecode(utf8.decode(await httpGet(apiReleases, accept: 'application/vnd.github+json'))) as List);

// --- .BF (KDH-Verschlüsselung, n8_wrap.py) -------------------------------------------------------
const int _pkg = 1024;
final Map<int, List<int>> _keys = {1: 'KDHT'.codeUnits, 2: 'RBGI'.codeUnits};

Uint8List bfCrypt(List<int> data) {
  final out = Uint8List.fromList(data);
  final n = (data.length + _pkg - 1) ~/ _pkg;
  for (var i = 0; i < n; i++) {
    final key = _keys[i % 3];
    if (i >= 2 && i < n - 2 && key != null) {
      final end = (i + 1) * _pkg < data.length ? (i + 1) * _pkg : data.length;
      for (var j = i * _pkg; j < end; j++) {
        final b = out[j], k = key[(j - i * _pkg) % 4];
        if (b != 0x00 && b != 0xFF && b != k && b != (k ^ 0xFF)) out[j] = b ^ k;
      }
    }
  }
  return out;
}

(Uint8List, Uint8List) unwrapBf(Uint8List bf) {
  final bd = ByteData.sublistView(bf);
  final parts = bf[0], lenFw = bd.getUint32(1), lenData = bd.getUint32(5);
  if (parts != 1 && parts != 2) throw PruefFehler('Kein .BF-Abbild (Teile = $parts)');
  if (bf.length < 16 + lenFw) throw PruefFehler('Datei ist kürzer als im Kopf angegeben.');
  final fw = bfCrypt(bf.sublist(16, 16 + lenFw));
  final data = parts == 2 && bf.length >= 16 + lenFw + lenData
      ? bf.sublist(16 + lenFw, 16 + lenFw + lenData)
      : Uint8List(0);
  return (fw, data);
}

Uint8List wrapBf(Uint8List fw, [Uint8List? data]) {
  final d = data ?? Uint8List(0);
  final head = Uint8List(16);
  final bd = ByteData.sublistView(head);
  head[0] = d.isEmpty ? 1 : 2;
  bd.setUint32(1, fw.length);
  bd.setUint32(5, d.length);
  return Uint8List.fromList([...head, ...bfCrypt(fw), ...d]);
}

String? variantOf(Uint8List fw) {
  final m = RegExp(r'N8VARIANT:([A-Z0-9]+)').firstMatch(latin1.decode(fw));
  return m?.group(1);
}

/// Prüft ein .BF-Abbild. kind: 'n8' | 'werk' | 'datei'. Gibt eine Kurzbeschreibung zurück.
String checkImage(Uint8List bf, String kind, String variant, {String? sha256hex}) {
  if (sha256hex != null && sha256.convert(bf).toString() != sha256hex) {
    throw PruefFehler('Prüfsumme der Werks-Firmware stimmt nicht – Download beschädigt oder falsche Datei.');
  }
  if (bf.length < 16 + 1024) throw PruefFehler('Datei ist zu klein für ein .BF-Abbild.');
  final bd = ByteData.sublistView(bf);
  final lenFw = bd.getUint32(1), lenData = bd.getUint32(5);
  Uint8List fw;
  try {
    (fw, _) = unwrapBf(bf);
  } on PruefFehler catch (e) {
    throw PruefFehler('Kein gültiges .BF-Abbild (${e.message}).');
  }
  if (lenFw < 1024) throw PruefFehler('Kein Firmware-Teil in der Datei.');
  if (bf.length < 16 + lenFw + lenData) throw PruefFehler('Datei ist kürzer als im Kopf angegeben.');
  if (lenFw > region1Max) throw PruefFehler('Firmware ist $lenFw Byte groß, erlaubt sind $region1Max.');
  // Teil 2 landet im Systembereich ab 0x1FFFE400 – nur geprüfte Werks-Abbilder dürfen ihn schreiben.
  if (lenData > 0 && kind != 'werk') {
    throw PruefFehler('Datei würde auch den Systembereich beschreiben – das macht der N8-Flasher nur bei Werks-Firmware.');
  }
  if (lenData > region2Max) throw PruefFehler('Teil 2 ist größer als der Systembereich (4 KB).');
  final fbd = ByteData.sublistView(fw);
  final sp = fbd.getUint32(0, Endian.little), reset = fbd.getUint32(4, Endian.little);
  if (sp >> 20 != 0x200 || reset < 0x08001000 || reset >= 0x08010000 || reset & 1 == 0) {
    throw PruefFehler('Startadresse passt nicht zum K5Plus (Anwendung ab 0x08001000).');
  }
  final found = variantOf(fw);
  if (kind == 'n8') {
    if (found == null) throw PruefFehler('Keine N8-Platinenkennung in der Datei.');
    if (found != variant) throw PruefFehler('Datei ist für Platine $found, gewählt ist $variant.');
  } else if (kind == 'werk') {
    if (variant != 'NRF') throw PruefFehler('Werks-Firmware gibt es nur für NRF-Platinen.');
    if (found != null) throw PruefFehler('Das ist keine Werks-Firmware.');
  } else if (found != null && found != variant) {
    throw PruefFehler('Datei ist N8-Firmware für Platine $found, gewählt ist $variant.');
  }
  final what = found != null ? 'N8-Firmware $found' : (kind == 'werk' ? 'Werks-Firmware' : 'Fremd-Firmware');
  final extra = lenData > 0 ? ' + $lenData Byte Konfiguration' : '';
  return '$what, $lenFw Byte$extra, Start 0x${(reset & ~1).toRadixString(16).toUpperCase().padLeft(8, '0')}';
}

// --- Zwischenspeicher ----------------------------------------------------------------------------
File cached(String name) {
  final d = Directory(cacheDir())..createSync(recursive: true);
  return File('${d.path}${Platform.pathSeparator}$name');
}

Future<Uint8List> fetchCached(String name, String url, LogFn log, ProgressFn? progress) async {
  final f = cached(name);
  if (f.existsSync() && f.lengthSync() > 0) {
    log('Aus dem Zwischenspeicher: ${f.path}');
    return f.readAsBytesSync();
  }
  log('Lade $name …');
  final data = await httpGet(url, progress: progress);
  f.writeAsBytesSync(data);
  log('Gespeichert: ${f.path} (${data.length} Byte)');
  return data;
}

// --- Startbild -----------------------------------------------------------------------------------
Uint8List logoToRgb565(Uint8List png) {
  final src = img.decodeImage(png);
  if (src == null) throw PruefFehler('Startbild nicht lesbar.');
  // „cover“: füllen und mittig zuschneiden (wie push_boot_logo.py)
  final ratio = src.width / src.height, dst = bootLogoW / bootLogoH;
  final int nw, nh;
  if (ratio > dst) {
    nh = bootLogoH;
    nw = (bootLogoH * ratio).round();
  } else {
    nw = bootLogoW;
    nh = (bootLogoW / ratio).round();
  }
  final scaled = img.copyResize(src, width: nw, height: nh, interpolation: img.Interpolation.cubic);
  final crop = img.copyCrop(scaled, x: (nw - bootLogoW) ~/ 2, y: (nh - bootLogoH) ~/ 2, width: bootLogoW, height: bootLogoH);
  final out = Uint8List(bootLogoSize);
  var i = 0;
  for (var y = 0; y < bootLogoH; y++) {
    for (var x = 0; x < bootLogoW; x++) {
      final p = crop.getPixel(x, y);
      final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
      final v = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3);
      out[i++] = v & 0xFF;
      out[i++] = (v >> 8) & 0xFF;
    }
  }
  return out;
}

/// Apps und Startbild aus dem Release-Paket aufspielen (N8-Firmware, Gerät normal eingeschaltet).
Future<void> installApps(Link port, Uint8List zipBytes, LogFn log, ProgressFn? progress) async {
  final z = ZipDecoder().decodeBytes(zipBytes);
  Uint8List? member(String suffix) {
    for (final f in z.files) {
      if (f.isFile && f.name.endsWith(suffix)) return Uint8List.fromList(f.content as List<int>);
    }
    return null;
  }

  final apps = <(int, String, Uint8List)>[];
  for (var slot = 0; slot < appSlots.length; slot++) {
    final d = member('apps/${appSlots[slot]}.app');
    if (d != null) apps.add((slot, appSlots[slot], d));
  }
  final logo = member('n8-bootlogo.png');
  if (apps.isEmpty) throw PruefFehler('Im Release-Paket sind keine Apps.');
  log('Verbinde mit dem Funkgerät (normal eingeschaltet, nicht im Flash-Modus) …');
  final cps = CpsSession(port);
  await cps.handshake();
  final t0 = nowUs();
  for (final (slot, app, data) in apps) {
    log('App $app → Platz $slot (${data.length} Byte)');
    await cps.pushApp(slot, data, progress: progress);
  }
  for (var slot = appSlots.length; slot < slotCount; slot++) {
    log('Platz $slot leeren');
    await cps.pushApp(slot, Uint8List(0));
  }
  if (logo != null) {
    log('N8-Startbild');
    await cps.pushLogo(logoToRgb565(logo), progress: progress);
  }
  await cps.end();
  log('Fertig in ${((nowUs() - t0) / 1e6).toStringAsFixed(1)} s – das Gerät startet neu.');
}
