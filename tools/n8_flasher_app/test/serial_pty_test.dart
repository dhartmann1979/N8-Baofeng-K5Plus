// Echte serielle Schnittstelle (libserialport) gegen nachgebaute Geräte an Pseudo-Terminals.
// Nur über test/pty/run.sh (setzt N8_PTY_N8), sonst übersprungen. Hat den Absturz aus 0.10.0 nachgestellt.
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:n8_flasher/core/firmware.dart' show installApps;
import 'package:n8_flasher/core/kanaele.dart' as kanaele;
import 'package:n8_flasher/core/serial_link.dart';

void main() {
  String? env(String k) => (Platform.environment[k] ?? '').isEmpty ? null : Platform.environment[k];
  final werk = env('N8_PTY_WERK');
  final n8 = env('N8_PTY_N8');
  test('USB: öffnen, lesen, schreiben, schließen – vielfach hintereinander', () async {
    for (var i = 0; i < 30; i++) {
      final l = await SerialLink.open(n8!);
      await l.close();
    }
    for (var round = 0; round < 3; round++) {
      var l = await SerialLink.open(n8!);
      expect(await kanaele.probeOnce(l, (_) {}), 'n8');
      await l.close();
      l = await SerialLink.open(n8);
      final img = await kanaele.backup(l, 'n8');
      await l.close();
      if (werk != null) {
        l = await SerialLink.open(werk);
        final imgW = await kanaele.backup(l, 'werk');
        await l.close();
        expect(imgW.length, greaterThan(0x8000));
      }
      final first = await SerialLink.open(n8);
      await kanaele.restore(() => first, () => SerialLink.open(n8), 'n8', img, log: (_) {});
      await first.close();
      await first.close(); // doppelt schließen darf nichts machen
      // Apps und Startbild wie „Apps + Startbild aufspielen“
      final bf = Directory(Platform.environment['N8_BF_DIR'] ?? '../../build/out');
      if (File('${bf.path}/apps/settings.app').existsSync()) {
        final z = Archive();
        for (final f in Directory('${bf.path}/apps').listSync().whereType<File>()) {
          final d = f.readAsBytesSync();
          z.addFile(ArchiveFile('apps/${f.uri.pathSegments.last}', d.length, d));
        }
        final logo = File('${bf.path}/n8-bootlogo.png').readAsBytesSync();
        z.addFile(ArchiveFile('n8-bootlogo.png', logo.length, logo));
        final a = await SerialLink.open(n8);
        await installApps(a, Uint8List.fromList(ZipEncoder().encode(z)), (_) {}, null);
        await a.close();
      }
    }
  }, skip: n8 == null ? 'ohne Pseudo-Terminals' : false, timeout: const Timeout(Duration(minutes: 3)));
}
