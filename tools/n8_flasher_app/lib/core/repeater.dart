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
  String band() => out >= 144000000 && out <= 148000000
      ? '2m'
      : (out >= 420000000 && out <= 450000000 ? '70cm' : '?');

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

// --- repeatermap.de (öffentliche Suche, ohne Zugangsschlüssel) ---------------------------------

const Map<String, String> _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'auml': 'ä', 'ouml': 'ö', 'uuml': 'ü',
  'Auml': 'Ä', 'Ouml': 'Ö', 'Uuml': 'Ü', 'szlig': 'ß', 'eacute': 'é', 'minus': '−', 'ndash': '–', 'mdash': '—',
};

/// HTML-Schnipsel → reiner Text (Tags weg, Entitäten aufgelöst, Leerraum zusammengefasst).
String htmlText(String s) {
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ').replaceAll(RegExp(r'<[^>]*>'), ' ');
  s = s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
    final e = m.group(1)!;
    if (e.startsWith('#x') || e.startsWith('#X')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
    if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
    return _entities[e] ?? m.group(0)!;
  });
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Tabellenzeilen einer HTML-Seite: je Zeile (Zellentexte, Roh-HTML der Zeile, Kopfzeile?).
List<(List<String>, String, bool)> htmlRows(String html) {
  final out = <(List<String>, String, bool)>[];
  for (final tr in RegExp(r'<tr\b[^>]*>(.*?)</tr\s*>', caseSensitive: false, dotAll: true).allMatches(html)) {
    final raw = tr.group(1)!;
    final cells = RegExp(r'<t([hd])\b[^>]*>(.*?)(?=<t[hd]\b|$)', caseSensitive: false, dotAll: true)
        .allMatches(raw)
        .toList();
    if (cells.isEmpty) continue;
    out.add((
      [for (final c in cells) htmlText(c.group(2)!.replaceAll(RegExp(r'</t[hd]\s*>', caseSensitive: false), ''))],
      raw,
      cells.every((c) => c.group(1)!.toLowerCase() == 'h')
    ));
  }
  return out;
}

/// Spalten nach Überschrift finden ('rufzeichen' → Index …).
Map<String, int> _columns(List<String> head, Map<String, List<String>> keys) {
  final m = <String, int>{};
  for (var i = 0; i < head.length; i++) {
    final h = head[i].toLowerCase();
    for (final e in keys.entries) {
      if (!m.containsKey(e.key) && e.value.any((k) => h.startsWith(k))) {
        m[e.key] = i;
        break;
      }
    }
  }
  return m;
}

/// Subton aus freiem Text („CTCSS 67Hz“, „Subton: 71,9“, „PL 88.5“, „77 Hz“) – sonst ''.
/// 1750 Hz (Tonruf) und DCS werden ignoriert.
String toneFromText(String text) {
  final cands = [
    for (final m in RegExp(r'(?:ctcss|sub-?ton|pl-?ton|pl|tone?|ton)\b[^0-9]{0,12}?(\d{2,3}(?:[.,]\d{1,2})?)(?![\d])',
            caseSensitive: false)
        .allMatches(text))
      m.group(1)!,
    for (final m in RegExp(r'(?<![\d.,])(\d{2,3}(?:[.,]\d{1,2})?)\s*hz', caseSensitive: false).allMatches(text))
      m.group(1)!,
  ];
  for (final c in cands) {
    try {
      final t = normTone(c);
      if (t.isNotEmpty && !t.startsWith('D')) return t;
    } on CpsFehler {
      // kein CTCSS-Ton
    }
  }
  return '';
}

bool _analogFm(String mode) {
  final m = mode.toLowerCase();
  if (digitalKeys.any((k) => m.contains(k))) return false;
  return m.contains('fm') || m.contains('analog');
}

/// Suchseite von repeatermap.de (search.php?q=JO41OR) → Relais (nur analog FM).
/// Spalten: Rufzeichen, RX (Eingabe des Relais), TX (Ausgabe des Relais), Mode, QTH, Locator, Entfernung, Karte.
/// Den Subton nennt erst die Detailseite (siehe [parseRepeatermapDetail]).
List<Repeater> parseRepeatermapSearch(String html) {
  const keys = {
    'call': ['rufzeichen', 'callsign', 'call'],
    'rx': ['rx'],
    'tx': ['tx'],
    'mode': ['mode', 'betriebsart'],
    'qth': ['qth', 'ort', 'standort'],
    'loc': ['locator', 'loc'],
    'km': ['entfernung', 'distance', 'km'],
  };
  var col = const {'call': 0, 'rx': 1, 'tx': 2, 'mode': 3, 'qth': 4, 'loc': 5, 'km': 6};
  final out = <Repeater>[];
  for (final (cells, raw, head) in htmlRows(html)) {
    if (head || cells.any((c) => c.toLowerCase().startsWith('rufzeichen') || c.toLowerCase() == 'callsign')) {
      final m = _columns(cells, keys);
      if (m.containsKey('call') && m.containsKey('tx')) col = m;
      continue;
    }
    String cell(String k) => col[k] != null && col[k]! < cells.length ? cells[col[k]!] : '';
    final call = cell('call').toUpperCase();
    final outf = freqAny(cell('tx'));
    final inf = freqAny(cell('rx'));
    if (call.isEmpty || outf == null || !RegExp(r'^[A-Z0-9/]{3,}$').hasMatch(call)) continue;
    if (!_analogFm(cell('mode'))) continue;
    double? lat, lon;
    final pos = RegExp(r'#\d+/(-?\d+(?:\.\d+)?)/(-?\d+(?:\.\d+)?)').firstMatch(raw);
    if (pos != null) {
      lat = double.parse(pos.group(1)!);
      lon = double.parse(pos.group(2)!);
    }
    final loc = cell('loc').toUpperCase();
    if (lat == null && loc.isNotEmpty) {
      try {
        (lat, lon) = locatorToLatLon(loc);
      } on CpsFehler {
        // ohne Position
      }
    }
    out.add(Repeater(
        call: call,
        out: outf,
        shift: inf != null ? inf - outf : stdShift(outf),
        city: _cut(cell('qth'), 40),
        locator: loc,
        lat: lat,
        lon: lon,
        mode: cell('mode').toUpperCase() == 'NFM' ? 'NFM' : 'FM',
        distance: double.tryParse(cell('km').replaceAll(',', '.')),
        source: 'repeatermap.de'));
  }
  return out;
}

/// Detailseite (detail.php?callsign=DB0UG) → Ausgabefrequenz (Hz) → CTCSS-Ton aus „Modus-Details“/„Bemerkungen“.
Map<int, String> parseRepeatermapDetail(String html) {
  const keys = {
    'tx': ['tx'],
    'rx': ['rx'],
    'off': ['offset', 'ablage', 'shift'],
    'mode': ['mode', 'betriebsart'],
  };
  var col = const {'tx': 0, 'rx': 1, 'off': 2, 'mode': 3};
  final out = <int, String>{};
  for (final (cells, _, head) in htmlRows(html)) {
    if (head) {
      final m = _columns(cells, keys);
      if (m.containsKey('tx')) col = m;
      continue;
    }
    final i = col['tx']!;
    if (i >= cells.length) continue;
    final f = freqAny(cells[i]);
    if (f == null || f < 1000000) continue;
    final rest = [
      for (var j = 0; j < cells.length; j++)
        if (j != col['tx'] && j != col['rx'] && j != col['off']) cells[j]
    ].join(' ');
    final tone = toneFromText(rest);
    if (tone.isNotEmpty) out.putIfAbsent(f, () => tone);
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
const String repeatermapSearch = 'https://repeatermap.de/search.php';
const String repeatermapDetail = 'https://repeatermap.de/detail.php';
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

/// Locator für die Suche auf repeatermap.de: immer 6 Stellen (dort Umkreis fest 50 km um das Feld).
String repeatermapLocator(String text) {
  final s = text.trim().toUpperCase();
  if (RegExp(r'^[A-R]{2}\d{2}[A-X]{2}').hasMatch(s)) return s.substring(0, 6);
  final p = position(text);
  return latLonToLocator(p.$1, p.$2);
}

/// Relais um einen Locator von repeatermap.de (öffentliche Suche, ohne Token). Den Subton holt es von den
/// Detailseiten der gefundenen FM-Relais in 2 m und 70 cm.
Future<List<Repeater>> fetchRepeatermap(String where,
    {bool tones = true, http.Client? client, void Function(String)? log}) async {
  final c = client ?? http.Client();
  final headers = {'User-Agent': userAgent, 'Accept': 'text/html'};
  try {
    final loc = repeatermapLocator(where);
    log?.call('repeatermap.de: Relais um $loc (50 km) suchen …');
    final r = await c
        .get(Uri.parse(repeatermapSearch).replace(queryParameters: {'q': loc, 'lang': 'de'}), headers: headers)
        .timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) throw CpsFehler('repeatermap.de antwortet mit HTTP ${r.statusCode}');
    final reps = parseRepeatermapSearch(utf8.decode(r.bodyBytes, allowMalformed: true));
    if (!tones) return reps;
    final calls = {for (final x in reps) if (x.band() != '?') x.call}.toList();
    var done = 0;
    for (var i = 0; i < calls.length; i += 4) {
      await Future.wait([
        for (final call in calls.skip(i).take(4))
          () async {
            try {
              final d = await c
                  .get(Uri.parse(repeatermapDetail).replace(queryParameters: {'callsign': call, 'lang': 'de'}),
                      headers: headers)
                  .timeout(const Duration(seconds: 30));
              if (d.statusCode != 200) return;
              final t = parseRepeatermapDetail(utf8.decode(d.bodyBytes, allowMalformed: true));
              for (final x in reps) {
                if (x.call == call && t[x.out] != null) x.ctcss = t[x.out]!;
              }
            } catch (_) {
              // Subton fehlt dann – Relais bleibt in der Liste
            }
          }()
      ]);
      done = math.min(calls.length, i + 4);
      log?.call('repeatermap.de: Subtöne $done/${calls.length} …');
    }
    return reps;
  } on CpsFehler {
    rethrow;
  } catch (e) {
    throw CpsFehler('repeatermap.de nicht erreichbar: $e');
  } finally {
    if (client == null) c.close();
  }
}
