// Protokolldatei des N8-Flashers: jede Meldung, jeder abgefangene Fehler mit Aufrufstapel.
// Liegt in ~/.n8-k5plus-flasher/protokoll.log (bis 1 MB, danach protokoll.1.log).
// Die Datei „laeuft“ zeigt beim nächsten Start, dass das Programm unerwartet beendet wurde.
import 'dart:io';

import 'ble_link.dart' show cacheDir;

class AppLog {
  static File? _file;
  static File? _marker;
  static bool _lastRunCrashed = false;

  static String get path => _file?.path ?? '';
  static bool get lastRunCrashed => _lastRunCrashed;

  static void init(String version) {
    try {
      final dir = Directory(cacheDir())..createSync(recursive: true);
      final sep = Platform.pathSeparator;
      _file = File('${dir.path}${sep}protokoll.log');
      _marker = File('${dir.path}${sep}laeuft');
      _lastRunCrashed = _marker!.existsSync();
      if (_file!.existsSync() && _file!.lengthSync() > 1 << 20) {
        _file!.renameSync('${dir.path}${sep}protokoll.1.log');
      }
      _marker!.writeAsStringSync('$pid');
      line('=== N8-Flasher $version gestartet (${Platform.operatingSystem} ${Platform.operatingSystemVersion})'
          '${_lastRunCrashed ? ' – letzter Lauf wurde unerwartet beendet' : ''}');
    } catch (_) {
      _file = null;
    }
  }

  static void line(String msg) {
    final f = _file;
    if (f == null) return;
    try {
      // sofort und ungepuffert schreiben: bei einem Absturz steht der letzte Schritt schon in der Datei
      f.writeAsStringSync('${DateTime.now().toIso8601String().substring(0, 23)}  $msg\n',
          mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  static void error(Object e, StackTrace? st, [String where = '']) {
    line('FEHLER${where.isEmpty ? '' : ' ($where)'}: $e');
    if (st != null) line(st.toString().trimRight().split('\n').take(25).map((l) => '    $l').join('\n'));
  }

  /// Die letzten [n] Zeilen der Protokolldatei (Seite „Protokoll“).
  static List<String> lines([int n = 800]) {
    try {
      final f = _file;
      if (f == null || !f.existsSync()) return const [];
      final all = f.readAsLinesSync();
      return all.length > n ? all.sublist(all.length - n) : all;
    } catch (_) {
      return const [];
    }
  }

  /// Nur die Fehler mit ihrem Aufrufstapel (eingerückte Folgezeilen) und den Startzeilen.
  static List<String> errorBlocks(List<String> lines) {
    final out = <String>[];
    var inErr = false;
    for (final l in lines) {
      if (l.contains('=== N8-Flasher') || l.contains('FEHLER')) {
        inErr = l.contains('FEHLER');
        out.add(l);
      } else if (inErr && l.startsWith('    ')) {
        out.add(l);
      } else {
        inErr = false;
      }
    }
    return out;
  }

  /// Letzte Zeilen für die Meldung nach einem unerwarteten Ende.
  static String tail([int n = 12]) {
    try {
      final f = _file;
      if (f == null || !f.existsSync()) return '';
      final lines = f.readAsLinesSync();
      final start = lines.lastIndexWhere((l) => l.contains('=== N8-Flasher')); // dieser Start
      final prev = lines.sublist(0, start < 0 ? lines.length : start);
      return prev.skip(prev.length > n ? prev.length - n : 0).join('\n');
    } catch (_) {
      return '';
    }
  }

  static void cleanExit() {
    line('=== beendet');
    try {
      _marker?.deleteSync();
    } catch (_) {}
  }
}
