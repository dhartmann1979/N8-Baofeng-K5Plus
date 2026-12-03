// Echte Release-Abbilder (CI: N8_BF_DIR=build/out) prüfen und an den nachgebauten Bootloader schicken.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:n8_flasher/core/bootloader.dart';
import 'package:n8_flasher/core/firmware.dart';

import 'fakes.dart';

void main() {
  final dir = Platform.environment['N8_BF_DIR'];
  final files = dir == null
      ? <File>[]
      : (Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.BF')).toList()
        ..sort((a, b) => a.path.compareTo(b.path)));
  test('echte Abbilder', () async {
    if (files.isEmpty) {
      markTestSkipped('N8_BF_DIR nicht gesetzt');
      return;
    }
    for (final f in files) {
      final bf = f.readAsBytesSync();
      final variant = f.path.contains('NRF') ? 'NRF' : 'YP07';
      // ignore: avoid_print
      print('${f.path}: ${checkImage(bf, 'n8', variant)}');
      final dev = FakeBootloader();
      await flashFirmware(bf, dev, pauseScale: 0.001);
      final (r1, _) = parseBf(bf);
      expect(dev.flash.sublist(0, r1.length), r1);
      expect(dev.ended, isTrue);
    }
  });
}
