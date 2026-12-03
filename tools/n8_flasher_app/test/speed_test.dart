// Zeitmodell USB (115200 Baud): alte feste Pause von 20 ms je Paket gegen die neue Regel (Pause erst nach einer
// Wiederholung). Ausgabe für das Handbuch; die Zahlen sind ein Modell, keine Messung am Gerät.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:n8_flasher/core/bootloader.dart';
import 'package:n8_flasher/core/firmware.dart';

import 'core_test.dart' show testFirmware;
import 'fakes.dart';

Future<double> run(Duration pause) async {
  final dev = FakeBootloader()
    ..wireUsPerByte = 86.8
    ..processUs = 6000; // angenommene Schreibzeit für 1 KB im Bootloader
  final Uint8List bf = wrapBf(testFirmware('YP07', size: 58 * 1024));
  final s = await flashFirmware(bf, dev, packagePause: pause);
  return s.sekunden;
}

void main() {
  test('USB-Zeitmodell: 58 KB Firmware', () async {
    final alt = await run(safePackagePause);
    final neu = await run(Duration.zero);
    // ignore: avoid_print
    print('USB-Modell 58 KB: alt ${alt.toStringAsFixed(1)} s, neu ${neu.toStringAsFixed(1)} s');
    expect(neu, lessThan(alt));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
