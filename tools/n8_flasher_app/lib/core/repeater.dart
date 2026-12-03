// Relais (analog FM) aus OpenStreetMap, repeatermap.de oder Tabellen. Übernommen aus tools/n8_cps.py.
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'codeplug.dart';

class Repeater {
  String call;
  int out; // Ausgabe des Relais = Empfangsfrequenz am Gerät (Hz)
  int shift; // Eingabe − Ausgabe (Hz)
  String ctcss;
  String city;
  String locator;
  double? lat, lon;
  String mode;
  String source;
  double? distance;
  String note;

  Repeater({
    required this.call,
    required this.out,
    required this.shift,
    this.ctcss = '',
    this.city = '',
    this.locator = '',
    this.lat,
    this.lon,
    this.mode = 'FM',
    this.source = '',
    this.distance,
    this.note = '',
  });

  int get input => out + shift;
  String band() => out < 200000000 ? '2m' : (out < 500000000 ? '70cm' : '?');

  Channel toChannel({String nameStyle = 'call', bool toneRx = false}) {
    String name;
    if (nameStyle == 'call+ort' && city.isNotEmpty) {
      name = '$call $city';
    } else if (nameStyle == 'ort' && city.isNotEmpty) {
      name = city;
    } else {
      name = call;
    }
    final c = Channel(rx: out, name: cleanName(name));
    c.setTx(input);
    c.toneTx = ctcss.isNotEmpty ? normTone(ctcss) : '';
    c.toneRx = toneRx ? c.toneTx : '';
    c.narrow = mode.toUpperCase() == 'NFM';
    c.comment = [
      call,
      if (city.isNotEmpty) city,
      if (locator.isNotEmpty) locator,
      if (distance != null) '${distance!.toStringAsFixed(0)} km',
      if (source.isNotEmpty) source,
    ].join(' · ');
    return c;
  }
}

/// Maidenhead-Locator (4, 6 oder 8 Stellen) → Mitte des Feldes (Breite, Länge).
(double, double) locatorToLatLon(String loc) {
  final s = loc.trim().toUpperCase();
  if (!RegExp(r'^[A-R]{2}\d{2}([A-X]{2}(\d{2})?)?$').hasMatch(s)) {
    throw CpsFehler('„$loc“ ist kein QTH-Locator (z. B. JO31OK)');
  }
  double lon = (s.codeUnitAt(0) - 65) * 20 - 180;
  double lat = (s.codeUnitAt(1) - 65) * 10 - 90;
  lon += int.parse(s[2]) * 2;
  lat += int.parse(s[3]);
  var w = 2.0, h = 1.0;
  if (s.length >= 6) {
    w /= 24;
    h /= 24;
    lon += (s.codeUnitAt(4) - 65) * w;
    lat += (s.codeUnitAt(5) - 65) * h;
  }
  if (s.length == 8) {
    w /= 10;
    h /= 10;
    lon += int.parse(s[6]) * w;
    lat += int.parse(s[7]) * h;
  }
  return (lat + h / 2, lon + w / 2);
}

String latLonToLocator(double lat, double lon) {
  lon += 180;
  lat += 90;
  final a = String.fromCharCode(65 + (lon ~/ 20)) + String.fromCharCode(65 + (lat ~/ 10));
  lon %= 20;
  lat %= 10;
  final b = '${lon ~/ 2}${lat ~/ 1}';
  lon %= 2;
  lat %= 1;
  final c = String.fromCharCode(65 + (lon / (2 / 24)).floor()) + String.fromCharCode(65 + (lat / (1 / 24)).floor());
  return a + b + c;
}

/// 'JO31OK' oder '51.43, 7.01' → (Breite, Länge).
(double, double) position(String text) {
  final s = text.trim();
  final m = RegExp(r'^(-?\d+(?:[.,]\d+)?)\s*[;, ]\s*(-?\d+(?:[.,]\d+)?)$').firstMatch(s.replaceAll(', ', ';'));
  if (m != null) {
    final lat = double.parse(m.group(1)!.replaceAll(',', '.'));
    final lon = double.parse(m.group(2)!.replaceAll(',', '.'));
    if (lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180) return (lat, lon);
  }
  return locatorToLatLon(s);
}

double distanceKm((double, double) a, (double, double) b) {
  double rad(double d) => d * math.pi / 180;
  final la1 = rad(a.$1), lo1 = rad(a.$2), la2 = rad(b.$1), lo2 = rad(b.$2);
  final h = math.pow(math.sin((la2 - la1) / 2), 2) +
      math.cos(la1) * math.cos(la2) * math.pow(math.sin((lo2 - lo1) / 2), 2);
  return 6371.0 * 2 * math.asin(math.sqrt(math.min(1.0, h.toDouble())));
}

int? freqAny(Object? v) {
  if (v == null || v == '') return null;
  final s = v.toString().split(';').first.trim().toLowerCase().replaceAll(',', '.');
  try {
    return parseMhz(s);
  } on CpsFehler {
    return null;
  }
}

/// Ablage: '-0.6', '-600 kHz', '-7600000', '−7,6 MHz' → Hz (mit Vorzeichen).
int? shiftAny(Object? v) {
  if (v == null || v == '') return null;
  var s = v.toString().trim().toLowerCase().replaceAll(',', '.').replaceAll('−', '-').replaceAll(' ', '');
  final sign = s.startsWith('-') ? -1 : 1;
  s = s.replaceFirst(RegExp(r'^[+-]+'), '');
  double? mult;
  for (final (unit, m) in const [('mhz', 1e6), ('khz', 1e3), ('hz', 1.0)]) {
    if (s.endsWith(unit)) {
      s = s.substring(0, s.length - unit.length);
      mult = m;
    }
  }
  final x = double.tryParse(s);
  if (x == null) return null;
  mult ??= x < 50 ? 1e6 : (x < 50000 ? 1e3 : 1);
  return sign * (x * mult).round();
}

int stdShift(int out) {
  if (out >= 145550000 && out <= 146000000) return -600000;
  if (out >= 438000000 && out <= 440000000) return -7600000;
  if (out >= 434500000 && out <= 435000000) return -1600000;
  return 0;
}

const List<String> digitalKeys = ['dmr', 'dstar', 'd-star', 'c4fm', 'ysf', 'fusion', 'tetra', 'm17', 'p25', 'nxdn'];

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

/// Antwort der Overpass-API (OpenStreetMap) → Relais (nur analog FM).
List<Repeater> parseOsm(Object data) {
  final d = (data is String ? jsonDecode(data) : data) as Map;
  const p = 'communication:amateur_radio:';
  final out = <Repeater>[];
  for (final el in (d['elements'] as List? ?? const [])) {
    final t = ((el as Map)['tags'] as Map? ?? const {}).cast<String, dynamic>();
    final call = ((t['${p}callsign'] ?? t['name'] ?? '') as String).trim().toUpperCase();
    final f = freqAny(t['${p}repeater:frequency_out'] ?? t['${p}frequency_out'] ?? t['${p}repeater:frequency'] ??
        t['frequency']);
    if (call.isEmpty || f == null) continue;
    final mod = ((t['${p}repeater:modulation'] ?? '') as String).toUpperCase();
    final digital = digitalKeys.any((k) => t['$p$k'] == 'yes' || t['${p}repeater:$k'] == 'yes') ||
        digitalKeys.any((k) => mod.contains(k.toUpperCase()));
    if (digital && !mod.contains('F3E') && t['${p}analog'] != 'yes') continue;
    var shift = shiftAny(t['${p}repeater:shift']);
    if (shift == null) {
      final fin = freqAny(t['${p}repeater:frequency_in']);
      shift = fin != null ? fin - f : stdShift(f);
    }
    final center = el['center'] as Map?;
    final lat = ((el['lat'] ?? center?['lat']) as num?)?.toDouble();
    final lon = ((el['lon'] ?? center?['lon']) as num?)?.toDouble();
    var tone = (t['${p}repeater:ctcss'] ?? t['${p}ctcss'] ?? '') as String;
    try {
      tone = tone.isNotEmpty ? normTone(tone) : '';
    } on CpsFehler {
      tone = '';
    }
    out.add(Repeater(
      call: call,
      out: f,
      shift: shift,
      ctcss: tone,
      city: _cut(((t['addr:city'] ?? t['description'] ?? '') as String).trim(), 40),
      locator: (t['${p}locator'] as String?) ?? (lat != null && lon != null ? latLonToLocator(lat, lon) : ''),
      lat: lat,
      lon: lon,
      mode: mod.contains('11K') ? 'NFM' : 'FM',
      source: 'OSM',
    ));
  }
  return out;
}

/// Antwort der repeatermap.de-API (JSON, Liste unter "relais") → Relais (nur analog FM).
List<Repeater> parseRepeatermap(Object data) {
  final d = data is String ? jsonDecode(data) : data;
  final List items = d is Map ? (d['relais'] ?? d['repeaters'] ?? d['data'] ?? const []) as List : d as List;
  final out = <Repeater>[];
  for (final r0 in items) {
    if (r0 is! Map) continue;
    final r = r0.cast<String, dynamic>();
    final mode = '${r['mode'] ?? r['type'] ?? 'FM'}'.toUpperCase();
    if (!const {'FM', 'NFM', 'ANALOG', 'FM/ANALOG'}.contains(mode)) continue;
    final call = '${r['call'] ?? r['callsign'] ?? ''}'.trim().toUpperCase();
    final a = freqAny(r['tx'] ?? r['qrg'] ?? r['freq'] ?? r['frequency']);
    final b = freqAny(r['rx'] ?? r['input']);
    if (call.isEmpty || a == null) continue;
    var sh = shiftAny(r['shift']);
    int outf;
    if (b != null && sh == null) {
      outf = math.max(a, b);
      sh = math.min(a, b) - outf;
    } else {
      outf = a;
      sh ??= stdShift(a);
    }
    double? lat = double.tryParse('${r['lat'] ?? ''}'), lon = double.tryParse('${r['lon'] ?? ''}');
    if (lat == null || lon == null) lat = lon = null;
    final loc = '${r['locator'] ?? ''}';
    if (lat == null && loc.isNotEmpty) {
      try {
        (lat, lon) = locatorToLatLon(loc);
      } on CpsFehler {
        // ohne Position
      }
    }
    var tone = '${r['ctcss'] ?? r['tone'] ?? ''}';
    try {
      tone = tone.isNotEmpty ? normTone(tone) : '';
    } on CpsFehler {
      tone = '';
    }
    out.add(Repeater(
        call: call, out: outf, shift: sh, ctcss: tone,
        city: _cut('${r['qth'] ?? r['city'] ?? r['ort'] ?? ''}', 40), locator: loc, lat: lat, lon: lon,
        source: 'repeatermap.de'));
  }
  return out;
}

/// Relaisliste als Tabelle (CSV, Komma, Semikolon oder Tab). Auch CHIRP-CSV wird verstanden.
List<Repeater> parseRepeaterCsv(String text) {
  final rows = csvDicts(text, delims: const [';', ',', '\t']);
  if (rows.isNotEmpty && rows.first.containsKey('Location') && rows.first.containsKey('Duplex')) {
    return [
      for (final (_, c) in csvToChannels(text))
        Repeater(call: c.name, out: c.rx, shift: c.tx != null ? c.tx! - c.rx : 0, ctcss: c.toneTx, source: 'CSV',
            note: c.comment)
    ];
  }
  final out = <Repeater>[];
  for (final r in rows) {
    final mode = hdr(r, ['mode', 'betriebsart', 'modus', 'typ', 'type']).toUpperCase();
    if (mode.isNotEmpty && !(mode.contains('FM') || mode.contains('ANALOG'))) continue;
    final call = hdr(r, ['call', 'callsign', 'rufzeichen', 'relais', 'name']).toUpperCase();
    final a = freqAny(hdr(r, ['ausgabe', 'output', 'qrg', 'frequenz', 'frequency', 'tx', 'downlink', 'out']));
    final b = freqAny(hdr(r, ['eingabe', 'input', 'rx', 'uplink', 'in']));
    if (call.isEmpty || a == null) continue;
    final sh = shiftAny(hdr(r, ['ablage', 'shift', 'offset'])) ?? (b != null ? b - a : stdShift(a));
    final latS = hdr(r, ['lat', 'breite', 'latitude']), lonS = hdr(r, ['lon', 'lng', 'länge', 'laenge', 'longitude']);
    double? lat = double.tryParse(latS.replaceAll(',', '.')), lon = double.tryParse(lonS.replaceAll(',', '.'));
    if (lat == null || lon == null) lat = lon = null;
    final loc = hdr(r, ['locator', 'qth-locator', 'loc']);
    if (lat == null && loc.isNotEmpty) {
      try {
        (lat, lon) = locatorToLatLon(loc);
      } on CpsFehler {
        // ohne Position
      }
    }
    var tone = hdr(r, ['ctcss', 'subton', 'ton', 'tone']);
    try {
      tone = tone.isNotEmpty ? normTone(tone) : '';
    } on CpsFehler {
      tone = '';
    }
    out.add(Repeater(
        call: call, out: a, shift: sh, ctcss: tone, city: hdr(r, ['ort', 'qth', 'city', 'standort']), locator: loc,
        lat: lat, lon: lon, source: 'CSV'));
  }
  return out;
}

List<Repeater> filterRepeaters(List<Repeater> reps,
    {(double, double)? home, double? radiusKm, Set<String> bands = const {'2m', '70cm'}}) {
  final out = <Repeater>[];
  final seen = <String>{};
  for (final r in reps) {
    if (!bands.contains(r.band())) continue;
    if (!txAllowed(r.input) && r.shift != 0) r.note = 'Eingabe außerhalb CE HAM';
    if (home != null && r.lat != null && r.lon != null) {
      r.distance = distanceKm(home, (r.lat!, r.lon!));
      if (radiusKm != null && radiusKm > 0 && r.distance! > radiusKm) continue;
    } else if (home != null && radiusKm != null && radiusKm > 0) {
      continue; // ohne Position nicht einzuordnen
    }
    if (!seen.add('${r.call}|${r.out}')) continue;
    out.add(r);
  }
  out.sort((a, b) {
    final c = (a.distance ?? 1e9).compareTo(b.distance ?? 1e9);
    return c != 0 ? c : a.out.compareTo(b.out);
  });
  return out;
}

String repeaterCsv(List<Repeater> reps) {
  final sb = StringBuffer(csvRow(
      ['Rufzeichen', 'Ausgabe', 'Ablage', 'CTCSS', 'Ort', 'Locator', 'Lat', 'Lon', 'Entfernung', 'Quelle'], ';'));
  for (final r in reps) {
    final sh = r.shift / 1e6;
    sb.write(csvRow([
      r.call, (r.out / 1e6).toStringAsFixed(4), '${sh >= 0 ? '+' : ''}${sh.toStringAsFixed(3)}', r.ctcss, r.city,
      r.locator, r.lat?.toStringAsFixed(5) ?? '', r.lon?.toStringAsFixed(5) ?? '',
      r.distance?.toStringAsFixed(1) ?? '', r.source
    ], ';'));
  }
  return sb.toString();
}

// --- Online-Quellen ------------------------------------------------------------------------------
const List<String> overpassServers = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter'
];
const String repeatermapUrl = 'https://www.repeatermap.de/api.php';
const String userAgent = 'N8-K5Plus-CPS';

String overpassQuery(double lat, double lon, double radiusKm) {
  final r = (math.min(radiusKm, 300) * 1000).toInt();
  return '[out:json][timeout:90];nwr["communication:amateur_radio:repeater"="yes"](around:$r,'
      '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)});out center tags;';
}

Future<List<Repeater>> fetchOsm(double lat, double lon, double radiusKm, {void Function(String)? log}) async {
  Object? last;
  for (final url in overpassServers) {
    try {
      log?.call('OpenStreetMap (Overpass) fragen: ${Uri.parse(url).host} …');
      final r = await http
          .post(Uri.parse(url),
              headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
              body: {'data': overpassQuery(lat, lon, radiusKm)})
          .timeout(const Duration(seconds: 120));
      if (r.statusCode != 200) throw CpsFehler('HTTP ${r.statusCode}');
      return parseOsm(utf8.decode(r.bodyBytes));
    } catch (e) {
      last = e;
      log?.call('  nicht erreichbar: $e');
    }
  }
  throw CpsFehler('OpenStreetMap nicht erreichbar: $last');
}

Future<List<Repeater>> fetchRepeatermap(String token, {double? lat, double? lon, void Function(String)? log}) async {
  if (token.trim().isEmpty) {
    throw CpsFehler('repeatermap.de braucht einen Zugangsschlüssel (Token) – auf Anfrage beim Betreiber.');
  }
  final params = {'token': token.trim(), if (lat != null && lon != null) 'loc': latLonToLocator(lat, lon)};
  log?.call('repeatermap.de fragen …');
  final r = await http
      .get(Uri.parse(repeatermapUrl).replace(queryParameters: params),
          headers: {'User-Agent': userAgent, 'Accept': 'application/json'})
      .timeout(const Duration(seconds: 60));
  final body = utf8.decode(r.bodyBytes, allowMalformed: true).trimLeft();
  if (!(body.startsWith('{') || body.startsWith('['))) {
    throw CpsFehler('repeatermap.de hat keine Relaisliste geschickt – Zugangsschlüssel prüfen.');
  }
  return parseRepeatermap(body);
}
