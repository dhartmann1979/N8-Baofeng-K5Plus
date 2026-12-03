// N8-CPS – Kanalliste (Codeplug) des Baofeng K5Plus. Übernommen aus tools/n8_cps.py.
//
// Eine Codeplug-Datei ist die CHIRP-Datei (.img, Modell Baofeng K5-Plus). Der Editor ändert nur die 1000 Kanäle
// zu je 32 Byte ab Adresse 0x0000; alle anderen Bytes und unbekannte Bits im Kanal bleiben erhalten.
//
// Kanal (32 Byte): 0–3 RX (BCD, 10 Hz), 4–7 TX (FF FF FF FF = Senden aus), 8–9 RX-Subton, 10–11 TX-Subton,
// 12 S-Code, 13 PTT-ID, 14 Leistung (+ Verschlüsselung Bit 4–5 bei Werk), 15 Flags (0x40 schmal, 0x08 BCL,
// 0x04 Suchlauf), 16–19 frei, 20–31 Name.
// Leistung: Werks-Firmware 0/1/2 = H/L/M, N8-K5Plus 0/1/2 = H/M/L.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

const int channelCount = 1000;
const int chanSize = 32;
const int chanBytes = channelCount * chanSize;
const int nameLen = 12;

const List<(int, int)> segments = [(0x0000, 0x8040), (0x9000, 0x0040), (0xA000, 0x02C0), (0xD000, 0x0040)];
const int memTotal = 0x8380;
final Uint8List imgMagic = Uint8List.fromList([0x00, 0xff, ...'chirp'.codeUnits, 0xee, ...'img'.codeUnits, 0x00, 0x01]);
const Map<String, String> imgMeta = {
  'rclass': 'BFK5Plus',
  'vendor': 'Baofeng',
  'model': 'K5-Plus',
  'variant': '',
  'chirp_version': 'py3dev',
};

const List<double> ctcss = [
  67.0, 69.3, 71.9, 74.4, 77.0, 79.7, 82.5, 85.4, 88.5, 91.5, 94.8, 97.4, 100.0, 103.5, 107.2, 110.9, 114.8, 118.8,
  123.0, 127.3, 131.8, 136.5, 141.3, 146.2, 151.4, 156.7, 159.8, 162.2, 165.5, 167.9, 171.3, 173.8, 177.3, 179.9,
  183.5, 186.2, 189.9, 192.8, 196.6, 199.5, 203.5, 206.5, 210.7, 218.1, 225.7, 229.1, 233.6, 241.8, 250.3, 254.1,
];
final List<int> dcs = ([
  23, 25, 26, 31, 32, 36, 43, 47, 51, 53, 54, 65, 71, 72, 73, 74, 114, 115, 116, 122, 125, 131, 132, 134, 143, 145,
  152, 155, 156, 162, 165, 172, 174, 205, 212, 223, 225, 226, 243, 244, 245, 246, 251, 252, 255, 261, 263, 265, 266,
  271, 274, 306, 311, 315, 325, 331, 332, 343, 346, 351, 356, 364, 365, 371, 411, 412, 413, 423, 431, 432, 445, 446,
  452, 454, 455, 462, 464, 465, 466, 503, 506, 516, 523, 526, 532, 546, 565, 606, 612, 624, 627, 631, 632, 654, 662,
  664, 703, 712, 723, 731, 732, 734, 743, 754, 645,
]..sort());
final List<String> tones = [
  '',
  for (final t in ctcss) t.toStringAsFixed(1),
  for (final c in dcs) 'D${c.toString().padLeft(3, '0')}N',
  for (final c in dcs) 'D${c.toString().padLeft(3, '0')}I',
];

const List<String> powers = ['H', 'M', 'L'];
const Map<String, String> powerText = {'H': 'Hoch', 'M': 'Mittel', 'L': 'Niedrig'};
const Map<String, Map<String, int>> powerRaw = {
  'werk': {'H': 0, 'L': 1, 'M': 2},
  'n8': {'H': 0, 'M': 1, 'L': 2},
};
const List<String> pttIds = ['Aus', 'Anfang', 'Ende', 'Beides'];
const List<String> duplexes = ['', '+', '-', 'split', 'off'];
const Map<String, String> duplexText = {
  '': 'Simplex', '+': '+ Ablage', '-': '− Ablage', 'split': 'Getrennt', 'off': 'Nur Empfang'
};
const Map<String, String> layouts = {'werk': 'Werks-Firmware', 'n8': 'N8-K5Plus'};

typedef Range = (int, int);
const List<Range> rxBands = [
  (108000000, 135999999), (136000000, 174000000), (200000000, 260000000), (350000000, 390000000),
  (400000000, 520000000)
];
const Range airband = (108000000, 135999999);
const List<Range> txCeHam = [(144000000, 146000000), (430000000, 440000000)];
final List<int> pmrChannels = [for (var i = 0; i < 16; i++) 446006250 + i * 12500];
const List<int> freenetChannels = [149025000, 149037500, 149050000, 149087500, 149100000, 149112500];
final List<int> pmrFnChannels = [...pmrChannels, ...freenetChannels];
const String pmrFnHint = 'Senden auf PMR/Freenet nur mit FLOCK = CE+PMR/FN (ab Firmware 0.9.2): exakte Kanäle, '
    'simplex, schmal, höchstens 0,5 W, 180 s am Stück. Die Allgemeinzuteilung verlangt eine fest angebrachte Antenne.';

class CpsFehler implements Exception {
  final String message;
  CpsFehler(this.message);
  @override
  String toString() => message;
}

bool inBand(int f, Range b) => b.$1 <= f && f <= b.$2;
bool txAllowed(int? f, [List<Range> ranges = txCeHam]) => f != null && ranges.any((r) => inBand(f, r));

String mhz(int? hz, [int digits = 5]) => hz == null ? '' : (hz / 1e6).toStringAsFixed(digits);

int bcd(List<int> b) {
  var v = 0;
  for (final x in b.reversed) {
    v = v * 100 + (x >> 4) * 10 + (x & 0x0F);
  }
  return v;
}

List<int> toBcd(int v) {
  if (v < 0 || v > 99999999) throw CpsFehler('Frequenz ${v * 10} Hz nicht darstellbar');
  final out = <int>[];
  for (var i = 0; i < 4; i++) {
    final d = v % 100;
    out.add(((d ~/ 10) << 4) | (d % 10));
    v ~/= 100;
  }
  return out;
}

const Map<String, String> _umlaute = {'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'Ä': 'AE', 'Ö': 'OE', 'Ü': 'UE', 'ß': 'ss'};

/// Nur druckbare ASCII-Zeichen, höchstens 12 (Umlaute werden umschrieben).
String cleanName(String name) {
  final sb = StringBuffer();
  for (final r in name.runes) {
    final c = String.fromCharCode(r);
    final u = _umlaute[c];
    if (u != null) {
      sb.write(u);
    } else {
      sb.write(r >= 32 && r < 127 ? c : '_');
    }
  }
  final s = sb.toString().trim();
  return s.length > nameLen ? s.substring(0, nameLen) : s;
}

List<int> nameBytes(String name) {
  final b = ascii.encode(cleanName(name));
  return [...b, ...List<int>.filled(nameLen - b.length, 0xFF)];
}

String toneDecode(int v) {
  if (v == 0 || v == 0xFFFF) return '';
  if (v >= 0x0258) return (v / 10.0).toStringAsFixed(1);
  if (v > 0x69) {
    final i = v - 0x6A;
    return i < dcs.length ? 'D${dcs[i].toString().padLeft(3, '0')}I' : '';
  }
  final i = v - 1;
  return i >= 0 && i < dcs.length ? 'D${dcs[i].toString().padLeft(3, '0')}N' : '';
}

int toneEncode(String t) {
  t = normTone(t);
  if (t.isEmpty) return 0;
  if (t.startsWith('D')) {
    final code = int.parse(t.substring(1, 4));
    final i = dcs.indexOf(code);
    return i + 1 + (t[4] == 'I' ? 0x69 : 0);
  }
  return (double.parse(t) * 10).round();
}

/// Nimmt 88.5, "88,5", "D23", "D023N", "023I", "aus" … und gibt die Schreibweise der Liste zurück.
String normTone(Object? t) {
  if (t == null) return '';
  if (t is num) t = t.toDouble().toStringAsFixed(1);
  final s = t.toString().trim().toUpperCase().replaceAll(',', '.').replaceAll('HZ', '').trim();
  if (const {'', 'AUS', 'OFF', 'NONE', '-', '0', '0.0', 'KEIN'}.contains(s)) return '';
  final m = RegExp(r'^(?:DCS|D)\s*(\d{1,3})\s*([NIR]?)$').firstMatch(s) ??
      RegExp(r'^(0\d{2})\s*([NIR]?)$').firstMatch(s) ??
      RegExp(r'^(\d{3})\s*([NIR])$').firstMatch(s);
  if (m != null) {
    final code = int.parse(m.group(1)!);
    final pol = (m.group(2) ?? '').isEmpty ? 'N' : m.group(2)!;
    if (!dcs.contains(code)) throw CpsFehler('DCS-Code ${code.toString().padLeft(3, '0')} gibt es nicht');
    return 'D${code.toString().padLeft(3, '0')}${pol == 'I' || pol == 'R' ? 'I' : 'N'}';
  }
  final f = double.tryParse(s);
  if (f == null) throw CpsFehler('Subton „$t“ unbekannt');
  var best = ctcss.first;
  for (final c in ctcss) {
    if ((c - f).abs() < (best - f).abs()) best = c;
  }
  if ((best - f).abs() > 0.15) throw CpsFehler('CTCSS ${f.toStringAsFixed(1)} Hz gibt es nicht');
  return best.toStringAsFixed(1);
}

/// '145,500' / '145.5' / '145500000' / '145500 kHz' → Hz (auf 10 Hz gerundet)
int parseMhz(Object text) {
  var s = text.toString().trim().toLowerCase().replaceAll(',', '.').replaceAll(' ', '');
  if (s.isEmpty) throw CpsFehler('Frequenz fehlt');
  double? mult;
  for (final (unit, m) in const [('mhz', 1e6), ('khz', 1e3), ('hz', 1.0)]) {
    if (s.endsWith(unit)) {
      s = s.substring(0, s.length - unit.length);
      mult = m;
      break;
    }
  }
  final v = double.tryParse(s);
  if (v == null) throw CpsFehler('„$text“ ist keine Frequenz');
  mult ??= v < 10000 ? 1e6 : (v < 10000000 ? 1e3 : 1);
  final hz = (v * mult).round();
  return (hz / 10.0).round() * 10;
}

// ================================================================================================
// Kanal
// ================================================================================================
class Channel {
  int rx;
  String name;
  String duplex;
  int offset;
  String toneTx;
  String toneRx;
  String power;
  bool narrow;
  bool scan;
  bool bcl;
  int pttid;
  int scode;
  int scramble;
  String comment;
  Uint8List raw;

  Channel({
    required this.rx,
    this.name = '',
    this.duplex = '',
    this.offset = 0,
    this.toneTx = '',
    this.toneRx = '',
    this.power = 'H',
    this.narrow = false,
    this.scan = true,
    this.bcl = false,
    this.pttid = 0,
    this.scode = 0,
    this.scramble = 0,
    this.comment = '',
    Uint8List? raw,
  }) : raw = raw ?? Uint8List(0);

  int? get tx => switch (duplex) {
        'off' => null,
        'split' => offset,
        '+' => rx + offset,
        '-' => rx - offset,
        _ => rx,
      };

  String get mode => inBand(rx, airband) ? 'AM' : (narrow ? 'NFM' : 'FM');

  /// TX-Frequenz setzen und Ablage daraus ableiten (wie CHIRP).
  void setTx(int? t) {
    if (t == null) {
      duplex = 'off';
      offset = 0;
    } else if (t == rx) {
      duplex = '';
      offset = 0;
    } else if (!rxBands.any((b) => inBand(rx, b) && inBand(t, b))) {
      duplex = 'split';
      offset = t;
    } else {
      duplex = t > rx ? '+' : '-';
      offset = (t - rx).abs();
    }
  }

  Channel copy() => Channel(
      rx: rx, name: name, duplex: duplex, offset: offset, toneTx: toneTx, toneRx: toneRx, power: power,
      narrow: narrow, scan: scan, bcl: bcl, pttid: pttid, scode: scode, scramble: scramble, comment: comment,
      raw: Uint8List.fromList(raw));

  static Channel? decode(List<int> raw, [String layout = 'werk']) {
    if (raw.length != chanSize || raw[0] == 0xFF || (raw[0] == 0 && raw[1] == 0 && raw[2] == 0 && raw[3] == 0)) {
      return null;
    }
    final ch = Channel(rx: bcd(raw.sublist(0, 4)) * 10, raw: Uint8List.fromList(raw));
    if (raw[4] == 0xFF && raw[5] == 0xFF && raw[6] == 0xFF && raw[7] == 0xFF) {
      ch.setTx(null);
    } else {
      ch.setTx(bcd(raw.sublist(4, 8)) * 10);
    }
    ch.toneRx = toneDecode(raw[8] | (raw[9] << 8));
    ch.toneTx = toneDecode(raw[10] | (raw[11] << 8));
    ch.scode = raw[12];
    ch.pttid = raw[13] < pttIds.length ? raw[13] : 0;
    final p = layout == 'n8' ? raw[14] : raw[14] & 0x03;
    ch.power = powerRaw[layout]!.entries.firstWhere((e) => e.value == p, orElse: () => const MapEntry('H', 0)).key;
    ch.scramble = layout == 'werk' ? (raw[14] >> 4) & 0x03 : 0;
    ch.narrow = raw[15] & 0x40 != 0;
    ch.bcl = raw[15] & 0x08 != 0;
    ch.scan = raw[15] & 0x04 != 0;
    var nb = raw.sublist(20, 32);
    final cut = nb.indexWhere((b) => b == 0xFF || b == 0x00);
    if (cut >= 0) nb = nb.sublist(0, cut);
    ch.name = (nb.every((b) => b < 128) ? ascii.decode(nb) : latin1.decode(nb)).trim();
    return ch;
  }

  Uint8List encode([String layout = 'werk']) {
    final base = (raw.length == chanSize && raw[0] != 0xFF)
        ? Uint8List.fromList(raw)
        : Uint8List.fromList([...List<int>.filled(16, 0), ...List<int>.filled(16, 0xFF)]);
    base.setRange(0, 4, toBcd(rx ~/ 10));
    final t = tx;
    base.setRange(4, 8, t == null ? const [0xFF, 0xFF, 0xFF, 0xFF] : toBcd(t ~/ 10));
    final tr = toneEncode(toneRx), tt = toneEncode(toneTx);
    base[8] = tr & 0xFF;
    base[9] = tr >> 8;
    base[10] = tt & 0xFF;
    base[11] = tt >> 8;
    base[12] = scode & 0xFF;
    base[13] = pttid & 0x03;
    final p = powerRaw[layout]![power] ?? 0;
    if (layout == 'n8') {
      base[14] = p;
    } else {
      base[14] = (base[14] & 0xCC) | ((scramble & 0x03) << 4) | p;
    }
    final f = base[15] & ~(0x40 | 0x08 | 0x04) & 0xFF;
    base[15] = f | (narrow ? 0x40 : 0) | (bcl ? 0x08 : 0) | (scan ? 0x04 : 0);
    base.setRange(20, 32, nameBytes(name));
    return base;
  }
}

// ================================================================================================
// Speicherabbild und CHIRP-Datei
// ================================================================================================
int segOffset(int addr) {
  var off = 0;
  for (final (start, size) in segments) {
    if (start <= addr && addr < start + size) return off + addr - start;
    off += size;
  }
  throw ArgumentError(addr.toRadixString(16));
}

Uint8List blankMem() {
  final mem = Uint8List(memTotal)..fillRange(0, memTotal, 0xFF);
  for (final (start, size) in segments.skip(1)) {
    final o = segOffset(start);
    mem.fillRange(o, o + size, 0);
  }
  return mem;
}

int _indexOf(Uint8List data, Uint8List pat) {
  outer:
  for (var i = 0; i + pat.length <= data.length; i++) {
    for (var j = 0; j < pat.length; j++) {
      if (data[i + j] != pat[j]) continue outer;
    }
    return i;
  }
  return -1;
}

String _stamp() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)} ${two(n.hour)}:${two(n.minute)}';
}

Uint8List makeImg(Uint8List mem, Map<String, dynamic> meta) {
  if (mem.length != memTotal) throw CpsFehler('Speicherabbild hat ${mem.length} statt $memTotal Byte');
  final m = {...imgMeta, ...meta, 'n8_zeit': _stamp()};
  return Uint8List.fromList([...mem, ...imgMagic, ...ascii.encode(base64.encode(utf8.encode(jsonEncode(m))))]);
}

(Uint8List, Map<String, dynamic>) parseImg(Uint8List data) {
  var meta = <String, dynamic>{};
  final i = _indexOf(data, imgMagic);
  var mem = data;
  if (i >= 0) {
    try {
      meta = (jsonDecode(utf8.decode(base64.decode(ascii.decode(data.sublist(i + imgMagic.length)).trim()))) as Map)
          .cast<String, dynamic>();
    } catch (_) {
      meta = {};
    }
    mem = Uint8List.sublistView(data, 0, i);
  }
  if (mem.length != memTotal) throw CpsFehler('Keine K5Plus-Sicherung: ${mem.length} Byte statt $memTotal.');
  if (meta.isNotEmpty) {
    final vm = '${meta['vendor']}/${meta['model']}';
    if (vm != 'Baofeng/K5-Plus' && vm != 'Baofeng/5RM') {
      throw CpsFehler('CHIRP-Datei für ${meta['vendor']} ${meta['model']} – passt nicht zum K5Plus.');
    }
  }
  return (Uint8List.fromList(mem), meta);
}

List<Uint8List> channelsOf(Uint8List mem) =>
    [for (var i = 0; i < channelCount; i++) Uint8List.sublistView(mem, i * chanSize, (i + 1) * chanSize)];

class Codeplug {
  Uint8List mem;
  String layout;
  Map<String, dynamic> meta;
  late List<Channel?> channels;

  Codeplug([Uint8List? mem, String layout = 'n8', Map<String, dynamic>? meta])
      : mem = mem ?? blankMem(),
        layout = layouts.containsKey(layout) ? layout : 'werk',
        meta = {...?meta} {
    if (this.mem.length != memTotal) throw CpsFehler('Speicherabbild hat ${this.mem.length} statt $memTotal Byte');
    channels = [for (final raw in channelsOf(this.mem)) Channel.decode(raw, this.layout)];
    final comments = this.meta['n8_kommentare'];
    if (comments is Map) {
      comments.forEach((k, v) {
        final i = int.tryParse('$k');
        if (i != null && i >= 0 && i < channelCount && channels[i] != null) channels[i]!.comment = '$v';
      });
    }
  }

  factory Codeplug.fromImg(Uint8List data, [String? layout]) {
    final (mem, meta) = parseImg(data);
    final l = layout ?? (meta['n8_layout'] as String?) ?? (meta['n8_quelle'] as String?) ?? 'werk';
    return Codeplug(mem, l, meta);
  }

  Uint8List toMem() {
    final out = Uint8List.fromList(mem);
    for (var i = 0; i < channelCount; i++) {
      final ch = channels[i];
      out.setRange(i * chanSize, (i + 1) * chanSize, ch?.encode(layout) ?? List<int>.filled(chanSize, 0xFF));
    }
    return out;
  }

  Uint8List toImg() {
    final m = <String, dynamic>{};
    if (meta.containsKey('n8_quelle')) m['n8_quelle'] = meta['n8_quelle'];
    m['n8_layout'] = layout;
    final comments = <String, String>{
      for (var i = 0; i < channelCount; i++)
        if (channels[i] != null && channels[i]!.comment.isNotEmpty) '$i': channels[i]!.comment
    };
    if (comments.isNotEmpty) m['n8_kommentare'] = comments;
    return makeImg(toMem(), m);
  }

  /// Ziel-Firmware wechseln: Kanäle bleiben gleich (H/M/L), nur die Leistung wird anders kodiert.
  void setLayout(String l) {
    if (!layouts.containsKey(l)) throw CpsFehler(l);
    if (l == 'n8') {
      for (final c in channels) {
        c?.scramble = 0;
      }
    }
    layout = l;
  }

  int used() => channels.where((c) => c != null).length;

  List<int> freeSlots([int start = 0]) => [for (var i = start; i < channelCount; i++) if (channels[i] == null) i];

  List<int> place(List<Channel> chans, {int start = 0, bool overwrite = false}) {
    final slots = overwrite
        ? [for (var i = start; i < math.min(channelCount, start + chans.length); i++) i]
        : freeSlots(start).take(chans.length).toList();
    if (slots.length < chans.length) {
      throw CpsFehler('Nicht genug Platz: ${chans.length} Kanäle, aber nur ${slots.length} freie Plätze ab ${start + 1}.');
    }
    for (var i = 0; i < slots.length; i++) {
      channels[slots[i]] = chans[i].copy();
    }
    return slots;
  }

  void compact() {
    final full = channels.whereType<Channel>().toList();
    channels = [...full, ...List<Channel?>.filled(channelCount - full.length, null)];
  }

  void sort(String key, [List<int>? slots]) {
    final s = (slots != null && slots.isNotEmpty)
        ? ([...slots]..sort())
        : [for (var i = 0; i < channelCount; i++) if (channels[i] != null) i];
    final full = [for (final i in s) channels[i]].whereType<Channel>().toList();
    int cmp(Channel a, Channel b) {
      switch (key) {
        case 'name':
          final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return c != 0 ? c : a.rx.compareTo(b.rx);
        case 'ton':
          final c = a.toneRx.compareTo(b.toneRx);
          return c != 0 ? c : a.rx.compareTo(b.rx);
        default:
          final c = a.rx.compareTo(b.rx);
          return c != 0 ? c : a.name.compareTo(b.name);
      }
    }

    full.sort(cmp);
    final ordered = [...full, ...List<Channel?>.filled(s.length - full.length, null)];
    for (var i = 0; i < s.length; i++) {
      channels[s[i]] = ordered[i];
    }
  }

  List<List<int>> duplicates() {
    final seen = <String, List<int>>{};
    for (var i = 0; i < channelCount; i++) {
      final c = channels[i];
      if (c != null) seen.putIfAbsent('${c.rx}|${c.tx}|${c.toneTx}|${c.toneRx}', () => []).add(i);
    }
    return seen.values.where((v) => v.length > 1).toList();
  }

  Map<String, int> stats() {
    final out = <String, int>{};
    for (final c in channels) {
      if (c != null) out[bandOf(c.rx)] = (out[bandOf(c.rx)] ?? 0) + 1;
    }
    return out;
  }

  String toCsv() => channelsToCsv([
        for (var i = 0; i < channelCount; i++)
          if (channels[i] != null) (i, channels[i]!)
      ]);
}

/// Kanäle von einer Firmware auf die andere umschreiben (nur die Leistung unterscheidet sich).
Uint8List convertLayout(Uint8List mem, String src, String dst) {
  if (src == dst) return mem;
  final cp = Codeplug(mem, src);
  cp.setLayout(dst);
  return cp.toMem();
}

// ================================================================================================
// Prüfen
// ================================================================================================
List<String> check(Channel ch, [List<Range> txRanges = txCeHam]) {
  final out = <String>[];
  if (!rxBands.any((b) => inBand(ch.rx, b))) {
    out.add('RX ${mhz(ch.rx)} MHz liegt außerhalb der Empfangsbereiche des Geräts');
  }
  final t = ch.tx;
  if (t != null) {
    if (!rxBands.any((b) => inBand(t, b))) {
      out.add('TX ${mhz(t)} MHz liegt außerhalb des Geräts');
    } else if (inBand(t, (446000000, 446200000)) || inBand(t, (149000000, 149125000))) {
      if (!pmrFnChannels.contains(t)) {
        out.add('TX ${mhz(t)} MHz liegt nicht auf einem PMR-/Freenet-Kanal – auch mit FLOCK = CE+PMR/FN gesperrt');
      } else if (t != ch.rx) {
        out.add('PMR/Freenet nur simplex (TX = RX) – sonst auch mit FLOCK = CE+PMR/FN gesperrt');
      } else {
        out.add('Senden nur mit FLOCK = CE+PMR/FN (sonst gesperrt); Gerät sendet dort schmal mit höchstens 0,5 W');
      }
    } else if (!txAllowed(t, txRanges)) {
      out.add('TX ${mhz(t)} MHz außerhalb der Amateurfunkbänder – mit FLOCK = CE HAM gesperrt (besser „Nur Empfang“)');
    }
  }
  if (ch.rx % 2500 != 0 && ch.rx % 3125 != 0 && ch.rx % 4166 != 0) {
    out.add('Frequenz liegt auf keinem üblichen Raster (2,5 / 6,25 / 8,33 kHz)');
  }
  if (ch.name != cleanName(ch.name)) out.add('Name wird gekürzt oder enthält Sonderzeichen');
  if (ch.mode == 'AM' && t != null) out.add('Flugfunk (AM) – Senden nicht möglich');
  return out;
}

List<(int, String)> checkAll(Codeplug cp) {
  final out = <(int, String)>[];
  for (var i = 0; i < channelCount; i++) {
    final c = cp.channels[i];
    if (c != null) out.addAll(check(c).map((t) => (i, t)));
  }
  for (final g in cp.duplicates()) {
    final nums = g.map((i) => '${i + 1}').join(', ');
    for (final i in g.skip(1)) {
      out.add((i, 'doppelt (gleich wie Platz ${g.first + 1}; alle: $nums)'));
    }
  }
  out.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return out;
}

// ================================================================================================
// CSV (CHIRP-Format, dazu tolerantes Einlesen fremder Tabellen)
// ================================================================================================
const List<String> csvHeader = [
  'Location', 'Name', 'Frequency', 'Duplex', 'Offset', 'Tone', 'rToneFreq', 'cToneFreq', 'DtcsCode', 'DtcsPolarity',
  'RxDtcsCode', 'CrossMode', 'Mode', 'TStep', 'Skip', 'Power', 'Comment', 'URCALL', 'RPT1CALL', 'RPT2CALL', 'DVCODE'
];

String csvField(Object v, [String delim = ',']) {
  final s = '$v';
  if (s.contains(delim) || s.contains('"') || s.contains('\n') || s.contains('\r')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String csvRow(List<Object> row, [String delim = ',']) => '${row.map((v) => csvField(v, delim)).join(delim)}\r\n';

/// Kanal-Subtöne → CHIRP-Felder (Tone, rToneFreq, cToneFreq, DtcsCode, RxDtcsCode, Polarität, CrossMode).
(String, double, double, int, int, String, String) chirpTone(Channel c) {
  final t = c.toneTx, r = c.toneRx;
  var rtone = 88.5, ctone = 88.5;
  var dt = 23, rdt = 23;
  String kind(String x) => x.isEmpty ? '' : (x.startsWith('D') ? 'DTCS' : 'Tone');
  final kt = kind(t), kr = kind(r);
  if (kt == 'DTCS') dt = int.parse(t.substring(1, 4));
  if (kr == 'DTCS') rdt = int.parse(r.substring(1, 4));
  final pol = (kt == 'DTCS' ? t[4] : 'N').replaceAll('I', 'R') + (kr == 'DTCS' ? r[4] : 'N').replaceAll('I', 'R');
  if (kt.isEmpty && kr.isEmpty) return ('', rtone, ctone, dt, rdt, pol, 'Tone->Tone');
  if (kt == 'Tone' && kr.isEmpty) return ('Tone', double.parse(t), ctone, dt, rdt, pol, 'Tone->Tone');
  if (kt == 'Tone' && kr == 'Tone' && t == r) return ('TSQL', rtone, double.parse(t), dt, rdt, pol, 'Tone->Tone');
  if (kt == 'DTCS' && kr == 'DTCS' && t.substring(1, 4) == r.substring(1, 4)) {
    return ('DTCS', rtone, ctone, dt, dt, pol, 'Tone->Tone');
  }
  if (kt == 'Tone') rtone = double.parse(t);
  if (kr == 'Tone') ctone = double.parse(r);
  return ('Cross', rtone, ctone, dt, rdt, pol, '$kt->$kr');
}

String channelsToCsv(List<(int, Channel)> items) {
  final sb = StringBuffer(csvRow(csvHeader));
  String p3(int v) => v.toString().padLeft(3, '0');
  for (final (i, c) in items) {
    final (tm, rtone, ctone, dt, rdt, pol, cross) = chirpTone(c);
    final off = (c.duplex == '+' || c.duplex == '-' || c.duplex == 'split') ? c.offset : 0;
    sb.write(csvRow([
      i + 1, c.name, (c.rx / 1e6).toStringAsFixed(6), c.duplex, (off / 1e6).toStringAsFixed(6), tm,
      rtone.toStringAsFixed(1), ctone.toStringAsFixed(1), p3(dt), pol, p3(rdt), cross, c.mode, '5.00',
      c.scan ? '' : 'S', const {'H': '8.0W', 'M': '5.0W', 'L': '1.0W'}[c.power]!, c.comment, '', '', '', ''
    ]));
  }
  return sb.toString();
}

/// Einfacher CSV-Leser (Anführungszeichen, eingebettete Trennzeichen und Zeilenumbrüche).
List<List<String>> parseCsv(String text, String delim) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == delim) {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      if (row.any((f) => f.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    if (row.any((f) => f.isNotEmpty)) rows.add(row);
  }
  return rows;
}

List<Map<String, String>> csvDicts(String text, {List<String> delims = const [';', ',']}) {
  text = text.replaceFirst('﻿', '');
  final sample = text.length > 2000 ? text.substring(0, 2000) : text;
  int count(String d) => d.allMatches(sample).length;
  var delim = ',';
  if (count(';') > count(',')) {
    delim = ';';
  } else if (delims.contains('\t') && count('\t') > count(',')) {
    delim = '\t';
  }
  final rows = parseCsv(text, delim);
  if (rows.isEmpty) return [];
  final head = rows.first;
  return [
    for (final r in rows.skip(1))
      {for (var i = 0; i < head.length; i++) head[i]: i < r.length ? r[i] : ''}
  ];
}

String hdr(Map<String, String> row, List<String> names) {
  for (final n in names) {
    for (final e in row.entries) {
      if (e.key.trim().toLowerCase() == n) return e.value.trim();
    }
  }
  return '';
}

/// Liest CHIRP-CSV (auch aus anderen Geräten) – Rückgabe (Platz oder null, Kanal).
List<(int?, Channel)> csvToChannels(String text) {
  final out = <(int?, Channel)>[];
  for (final row in csvDicts(text)) {
    final freq = hdr(row, ['frequency', 'frequenz', 'rx', 'qrg', 'rx freq', 'receive frequency']);
    if (freq.isEmpty) continue;
    Channel ch;
    try {
      ch = Channel(rx: parseMhz(freq));
    } on CpsFehler {
      continue;
    }
    ch.name = cleanName(hdr(row, ['name', 'kanalname', 'call', 'rufzeichen']));
    final dup = hdr(row, ['duplex']).toLowerCase();
    final off = hdr(row, ['offset', 'ablage', 'shift']);
    final txf = hdr(row, ['tx', 'tx freq', 'transmit frequency']);
    try {
      if (dup == '+' || dup == '-' || dup == 'split') {
        ch.duplex = dup;
        ch.offset = off.isNotEmpty ? parseMhz(off).abs() : 0;
        if (dup == 'split') ch.offset = parseMhz(off);
      } else if (dup == 'off') {
        ch.duplex = 'off';
      } else if (txf.isNotEmpty) {
        ch.setTx(parseMhz(txf));
      }
    } on CpsFehler {
      // Ablage unlesbar: simplex lassen
    }
    final tm = hdr(row, ['tone']);
    final polRaw = hdr(row, ['dtcspolarity']);
    final pol = (polRaw.isEmpty ? 'NN' : polRaw).padRight(2, 'N');
    final rt = hdr(row, ['rtonefreq']).isEmpty ? '88.5' : hdr(row, ['rtonefreq']);
    final ct = hdr(row, ['ctonefreq']).isEmpty ? '88.5' : hdr(row, ['ctonefreq']);
    final dc = hdr(row, ['dtcscode']).isEmpty ? '023' : hdr(row, ['dtcscode']);
    final rdc = hdr(row, ['rxdtcscode']).isEmpty ? dc : hdr(row, ['rxdtcscode']);
    String d(String code, String p) => 'D${int.parse(code).toString().padLeft(3, '0')}${p == 'R' ? 'I' : 'N'}';
    try {
      if (tm == 'Tone') {
        ch.toneTx = normTone(rt);
      } else if (tm == 'TSQL') {
        ch.toneTx = ch.toneRx = normTone(ct);
      } else if (tm == 'DTCS') {
        ch.toneTx = d(dc, pol[0]);
        ch.toneRx = d(dc, pol[1]);
      } else if (tm == 'Cross') {
        final parts = (hdr(row, ['crossmode']).isEmpty ? 'Tone->Tone' : hdr(row, ['crossmode'])).split('->');
        final a = parts[0], b = parts.length > 1 ? parts[1] : '';
        ch.toneTx = a == 'Tone' ? normTone(rt) : (a == 'DTCS' ? d(dc, pol[0]) : '');
        ch.toneRx = b == 'Tone' ? normTone(ct) : (b == 'DTCS' ? d(rdc, pol[1]) : '');
      } else if (hdr(row, ['ctcss', 'subton', 'tone tx']).isNotEmpty) {
        ch.toneTx = normTone(hdr(row, ['ctcss', 'subton', 'tone tx']));
      }
    } catch (_) {
      // Subton unlesbar: ohne
    }
    ch.narrow = hdr(row, ['mode']).toUpperCase() == 'NFM';
    ch.scan = hdr(row, ['skip']).toUpperCase() != 'S';
    final pw = hdr(row, ['power']).toUpperCase().replaceAll(',', '.');
    if (pw.isNotEmpty) {
      final w = double.tryParse(pw.endsWith('W') ? pw.substring(0, pw.length - 1) : pw);
      ch.power = w != null
          ? (w >= 6 ? 'H' : (w >= 2.5 ? 'M' : 'L'))
          : (const {'HIGH': 'H', 'MID': 'M', 'MEDIUM': 'M', 'LOW': 'L'}[pw] ?? 'H');
    }
    ch.comment = hdr(row, ['comment', 'kommentar', 'bemerkung']);
    final loc = int.tryParse(hdr(row, ['location', 'platz', 'nr']));
    out.add((loc != null ? loc - 1 : null, ch));
  }
  return out;
}

// ================================================================================================
// Frequenzlisten (Vorlagen)
// ================================================================================================
Channel _ch(double fMhz, String name,
    {String duplex = '', int offset = 0, String toneTx = '', bool narrow = false, String power = 'H'}) {
  return Channel(
      rx: (fMhz * 1e6 / 10).round() * 10,
      name: name,
      duplex: duplex,
      offset: duplex == 'off' ? 0 : offset,
      toneTx: toneTx,
      narrow: narrow,
      power: power);
}

class Template {
  final String key, title;
  final List<Channel> Function() build;
  const Template(this.key, this.title, this.build);
}

List<Channel> _anruf() => [
      _ch(145.500, '2m Anruf'), _ch(433.500, '70cm Anruf'), _ch(144.800, 'APRS', duplex: 'off'),
      _ch(145.800, 'ISS Sprache', duplex: 'off'), _ch(145.825, 'ISS APRS', duplex: 'off'),
      _ch(437.800, 'ISS Relais', duplex: 'split', offset: 145990000, toneTx: '67.0'), _ch(145.575, 'Echolink'),
    ];

List<Channel> _simplex2m() => [
      for (var n = 16; n < 47; n++) _ch(145.0 + n * 0.0125, n == 40 ? 'S20 Anruf' : 'V$n'),
    ];

List<Channel> _simplex70() => [
      for (var n = 272; n < 289; n++) _ch(430.0 + n * 0.0125, n == 280 ? 'U280 Anruf' : 'U$n'),
    ];

List<Channel> _relais2m() => [
      for (var n = 48; n < 64; n++) _ch(145.0 + n * 0.0125, 'RV$n', duplex: '-', offset: 600000),
    ];

List<Channel> _relais70() => [
      for (var n = 692; n <= 754; n += 2) _ch(430.0 + n * 0.0125, 'RU$n', duplex: '-', offset: 7600000),
    ];

List<Channel> _pmr446() => [
      for (var i = 0; i < pmrChannels.length; i++)
        Channel(rx: pmrChannels[i], name: 'PMR ${i + 1}', narrow: true, power: 'L',
            comment: 'PMR446 – Senden nur mit FLOCK = CE+PMR/FN'),
    ];

List<Channel> _freenet() => [
      for (var i = 0; i < freenetChannels.length; i++)
        Channel(rx: freenetChannels[i], name: 'Freenet ${i + 1}', narrow: true, power: 'L',
            comment: 'Freenet – Senden nur mit FLOCK = CE+PMR/FN'),
    ];

List<Channel> _lpd() => [for (var i = 0; i < 69; i++) _ch(433.075 + i * 0.025, 'LPD ${i + 1}', duplex: 'off', narrow: true)];

List<Channel> _seefunk() {
  const simplex = [6, 8, 9, 10, 13, 15, 16, 17, 67, 69, 72, 73, 77];
  return [
    for (final n in simplex)
      _ch(n < 60 ? 156.050 + (n - 1) * 0.05 : 156.025 + (n - 60) * 0.05, n == 16 ? 'Kanal 16 Not' : 'Seefunk $n',
          duplex: 'off'),
  ];
}

List<Channel> _flugfunk() => [
      _ch(121.500, 'Luft Notfall', duplex: 'off'), _ch(123.450, 'Luft-Luft', duplex: 'off'),
      _ch(122.475, 'Segelflug 1', duplex: 'off'), _ch(123.500, 'Segelflug 2', duplex: 'off'),
    ];

const List<Template> templates = [
  Template('anruf', 'Anruf & Satelliten – 2 m/70 cm Anruf, APRS, ISS', _anruf),
  Template('simplex2m', '2 m FM-Simplex V16–V46 (12,5-kHz-Raster, S20 = 145,500)', _simplex2m),
  Template('simplex70', '70 cm FM-Simplex U272–U288 (433,400–433,600)', _simplex70),
  Template('relais2m', '2 m Relaisraster RV48–RV63 (−600 kHz)', _relais2m),
  Template('relais70', '70 cm Relaisraster RU692–RU754 (−7,6 MHz, Deutschland)', _relais70),
  Template('pmr446', 'PMR446 – 16 Kanäle, schmal, Niedrig (Senden: FLOCK = CE+PMR/FN)', _pmr446),
  Template('freenet', 'Freenet – 6 Kanäle (149 MHz), schmal, Niedrig (Senden: FLOCK = CE+PMR/FN)', _freenet),
  Template('lpd', 'LPD 433 – 69 Kanäle, nur Empfang', _lpd),
  Template('seefunk', 'Seefunk – Simplexkanäle, nur Empfang', _seefunk),
  Template('flugfunk', 'Flugfunk – Notfall, Segelflug (AM), nur Empfang', _flugfunk),
];

List<Channel> template(String key) {
  for (final t in templates) {
    if (t.key == key) return t.build();
  }
  throw CpsFehler('Vorlage „$key“ gibt es nicht. Vorhanden: ${templates.map((t) => t.key).join(', ')}');
}

// ================================================================================================
// Bandlisten (Bandplan, Raster)
// ================================================================================================
class Band {
  final String key, name;
  final int start, end, step;
  final bool tx;
  final List<(double, double, String)> segments;
  final String hinweis;
  const Band(this.key, this.name, this.start, this.end, this.step, this.tx, this.segments, [this.hinweis = '']);
}

const List<Band> bandList = [
  Band('2m', '2 m Amateurfunk', 144000000, 146000000, 12500, true, [
    (144.000, 144.150, 'Telegrafie, EME'), (144.150, 144.400, 'SSB, Telegrafie'), (144.400, 144.490, 'Baken'),
    (144.500, 144.794, 'Digitale Betriebsarten, SSTV'), (144.800, 144.800, 'APRS'), (144.800, 144.990, 'Digital'),
    (145.200, 145.575, 'FM-Simplex V16–V46'), (145.500, 145.500, 'Anruf S20'),
    (145.600, 145.7875, 'Relais-Ausgaben (−600 kHz)'), (145.800, 146.000, 'Satelliten'),
  ]),
  Band('70cm', '70 cm Amateurfunk', 430000000, 440000000, 12500, true, [
    (430.000, 432.000, 'Digital, Relais-Eingaben (+7,6 MHz)'), (432.000, 432.100, 'Telegrafie, EME'),
    (432.100, 432.400, 'SSB, Telegrafie'), (432.400, 432.490, 'Baken'), (432.500, 432.975, 'Digital'),
    (433.000, 433.375, 'Relais-Eingaben (+1,6 MHz)'), (433.400, 433.600, 'FM-Simplex U272–U288'),
    (433.500, 433.500, 'Anruf'), (434.600, 435.000, 'Relais-Ausgaben (−1,6 MHz)'), (435.000, 438.000, 'Satelliten'),
    (438.650, 439.425, 'Relais-Ausgaben (−7,6 MHz)'), (439.800, 440.000, 'Digital'),
  ]),
  Band('pmr', 'PMR446', 446006250, 446193750, 12500, false, [(446.00625, 446.19375, '16 Kanäle')], pmrFnHint),
  Band('freenet', 'Freenet', 149025000, 149112500, 12500, false, [(149.025, 149.1125, '6 Kanäle')], pmrFnHint),
  Band('lpd', 'LPD 433', 433075000, 434775000, 25000, false, [(433.075, 434.775, '69 Kanäle')],
      'Liegt im 70-cm-Band; LPD-Kanäle nur empfangen.'),
  Band('flug', 'Flugfunk (AM)', 118000000, 136975000, 8333, false,
      [(118.000, 136.975, 'Sprechfunk, 8,33-kHz-Raster'), (121.500, 121.500, 'Notfall')], 'Nur Empfang, AM.'),
  Band('see', 'Seefunk', 156000000, 162025000, 25000, false, [(156.800, 156.800, 'Kanal 16 Not/Anruf')],
      'Nur Empfang.'),
];

String bandOf(int f) {
  for (final b in bandList) {
    if (b.start <= f && f <= b.end) return b.name;
  }
  if (inBand(f, airband)) return 'Flugfunk (AM)';
  return 'Sonstige';
}

List<Channel> raster(int start, int end, int step,
    {String prefix = '', String duplex = '', int offset = 0, bool rxOnly = false, bool narrow = false,
    String tone = '', int limit = channelCount}) {
  if (step <= 0) throw CpsFehler('Schrittweite muss größer als 0 sein');
  if (end < start) throw CpsFehler('Ende liegt vor dem Anfang');
  final n = (end - start) ~/ step + 1;
  if (n > limit) throw CpsFehler('Das wären $n Kanäle – höchstens $limit.');
  final t = normTone(tone);
  return [
    for (var i = 0; i < n; i++)
      () {
        final f = ((start + i * step) / 10.0).round() * 10;
        var name = prefix.isNotEmpty ? '$prefix${i + 1}' : (f / 1e6).toStringAsFixed(4);
        if (prefix.isEmpty && name.contains('.')) {
          name = name.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
        }
        final c = Channel(rx: f, name: cleanName(name), narrow: narrow, toneTx: t);
        if (rxOnly) {
          c.duplex = 'off';
        } else if (duplex == '+' || duplex == '-') {
          c.duplex = duplex;
          c.offset = offset;
        }
        return c;
      }()
  ];
}
