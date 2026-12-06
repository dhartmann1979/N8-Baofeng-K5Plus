import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:n8_flasher/core/bootloader.dart';
import 'package:n8_flasher/core/codeplug.dart';
import 'package:n8_flasher/core/firmware.dart';
import 'package:n8_flasher/core/kanaele.dart';
import 'package:n8_flasher/core/link.dart';
import 'package:n8_flasher/core/repeater.dart';

import 'fakes.dart';

Uint8List testFirmware(String variant, {int size = 40 * 1024 + 100}) {
  final fw = Uint8List(size);
  for (var i = 0; i < size; i++) {
    fw[i] = (i * 7 + 3) & 0xFF;
  }
  final bd = ByteData.sublistView(fw);
  bd.setUint32(0, 0x20002000, Endian.little);
  bd.setUint32(4, 0x08001101, Endian.little);
  final tag = 'N8VARIANT:$variant'.codeUnits;
  fw.setRange(2000, 2000 + tag.length, tag);
  return fw;
}

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

void main() {
  group('Bootloader', () {
    test('Firmware landet vollständig im Flash (USB, ohne Pause)', () async {
      final fw = testFirmware('YP07');
      final dev = FakeBootloader();
      final logs = <String>[];
      final stats = await flashFirmware(wrapBf(fw), dev, log: logs.add, pauseScale: 0.01);
      final enc = bfCrypt(fw);
      expect(dev.flash.sublist(0, enc.length), enc);
      expect(dev.ended, isTrue);
      expect(stats.wiederholt, 0);
      expect(stats.pauseAktiv, isFalse);
      expect(logs.last, 'succeed!');
    });

    test('verlorene Bestätigung: 0xE2 heißt „schon geschrieben“', () async {
      final fw = testFirmware('YP07');
      final dev = FakeBootloader()..loseAck.addAll({3, 17});
      final stats = await flashFirmware(wrapBf(fw), dev, pauseScale: 0.0001);
      expect(dev.flash.sublist(0, fw.length), bfCrypt(fw));
      expect(stats.bestaetigungVerloren, 2);
      expect(stats.pauseAktiv, isTrue, reason: 'nach der ersten Wiederholung wieder 20 ms Pause');
    });

    test('zerschnittenes Paket wird wiederholt', () async {
      final fw = testFirmware('YP07');
      final dev = FakeBootloader()..corrupt.addAll({0, 5});
      final stats = await flashFirmware(wrapBf(fw), dev, pauseScale: 0.0001);
      expect(dev.flash.sublist(0, fw.length), bfCrypt(fw));
      expect(stats.wiederholt, 2);
      expect(stats.bestaetigungVerloren, 0);
    });

    test('fatale Fehler (0xE4) brechen sofort ab', () async {
      final dev = _FatalBootloader();
      expect(() => flashFirmware(wrapBf(testFirmware('YP07')), dev, pauseScale: 0.0001),
          throwsA(isA<BootloaderError>().having((e) => e.denied, 'denied', isTrue)));
    });

    test('Bluetooth: Flashtest schreibt nie, schlechter Test sperrt das Flashen', () async {
      final dev = FakeBootloader()
        ..ble = true
        ..probeLoss = 0.6;
      await expectLater(flashFirmware(wrapBf(testFirmware('YP07')), dev, pauseScale: 0.0001),
          throwsA(isA<BootloaderError>()));
      expect(dev.written, 0);
    });

    test('Bluetooth: guter Test, dann Flashen', () async {
      final dev = FakeBootloader()..ble = true;
      final logs = <String>[];
      final (good, total) = await btFlashTest(dev, logs.add);
      expect((good, total), (8, 8));
      expect(dev.written, 0);
      await flashFirmware(wrapBf(testFirmware('NRF')), dev, log: logs.add, pauseScale: 0.0001);
      expect(dev.written, 41);
    });

    test('tote Leitung: drei Durchgänge, dann Fehler', () async {
      final dev = FakeBootloader()..dead = true;
      final logs = <String>[];
      await expectLater(flashFirmware(wrapBf(testFirmware('YP07')), dev, log: logs.add, pauseScale: 0.0001),
          throwsA(isA<BootloaderError>()));
      expect(logs.where((l) => l.startsWith('Übertragung neu')).length, 2);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('Abbild prüfen', () {
    test('N8-Abbild passt nur zur eigenen Platine', () {
      final bf = wrapBf(testFirmware('YP07'));
      expect(checkImage(bf, 'n8', 'YP07'), startsWith('N8-Firmware YP07'));
      expect(() => checkImage(bf, 'n8', 'NRF'), throwsA(isA<PruefFehler>()));
    });
    test('Systembereich nur bei Werks-Firmware', () {
      final bf = wrapBf(testFirmware('YP07'), Uint8List(100));
      expect(() => checkImage(bf, 'datei', 'YP07'), throwsA(isA<PruefFehler>()));
    });
    test('falsche Prüfsumme', () {
      expect(() => checkImage(wrapBf(testFirmware('NRF')), 'werk', 'NRF', sha256hex: '00'),
          throwsA(isA<PruefFehler>()));
    });
    test('Verschlüsselung wie n8_wrap.py (umkehrbar)', () {
      final fw = testFirmware('YP07');
      expect(unwrapBf(wrapBf(fw)).$1, fw);
    });
  });

  group('Kanalliste N8', () {
    test('Lesen im Voraus (4 gleichzeitig) mit Nachlesen', () async {
      final dev = FakeN8()..dropOnce.addAll({32 * 10, 32 * 500});
      dev.store[0] = Uint8List.fromList(Channel(rx: 145500000, name: 'S20').encode('n8'));
      final logs = <String>[];
      final mem = await readN8(dev, log: logs.add);
      expect(Channel.decode(mem.sublist(0, 32), 'n8')!.name, 'S20');
      expect(dev.ended, isTrue);
      expect(dev.maxInflight, lessThanOrEqualTo(4));
      expect(logs.single, contains('einzeln nachgelesen'));
    });

    test('Schreiben nur der Unterschiede', () async {
      final dev = FakeN8();
      final cp = Codeplug(null, 'n8')..place(template('pmr446'));
      final n = await writeN8(dev, cp.toMem());
      expect(n, 16);
      expect(dev.writesCh, 16);
      final dev2 = FakeN8()..store.addAll(dev.store);
      expect(await writeN8(dev2, cp.toMem()), 0);
    });

    test('Werks-Verschleierung ist symmetrisch', () {
      final d = Uint8List.fromList(List<int>.generate(64, (i) => i * 3));
      expect(werkCrypt(werkCrypt(d)), d);
    });
  });

  group('Codeplug wie n8_cps.py', () {
    for (final layout in ['n8', 'werk']) {
      test('Vorlagen und Raster, Layout $layout: Bytes, CSV und Prüfung gleich', () {
        final cp = Codeplug(null, layout);
        var pos = 0;
        for (final t in templates) {
          final slots = cp.place(t.build(), start: pos);
          pos = slots.last + 1;
        }
        cp.place(raster(144000000, 144100000, 12500, prefix: 'R', tone: 'D023I'), start: 900);
        cp.place(raster(430000000, 430050000, 12500), start: 950);
        final c = cp.channels[3]!
          ..scramble = layout == 'werk' ? 2 : 0
          ..bcl = true
          ..pttid = 2
          ..scan = false
          ..power = 'M';
        expect(c.name, isNotEmpty);
        expect(cp.toMem(), fixture('templates_$layout.mem'));
        expect(cp.toCsv(), File('test/fixtures/templates_$layout.csv').readAsStringSync());
        final checks = checkAll(cp).map((e) => '${e.$1}\t${e.$2}').join('\n');
        expect(checks, File('test/fixtures/check_$layout.txt').readAsStringSync());
      });
    }

    test('CHIRP-Datei hin und zurück, Kommentare bleiben', () {
      final cp = Codeplug(null, 'n8')..place(template('anruf'));
      cp.channels[0]!.comment = 'Hallo Welt';
      final back = Codeplug.fromImg(cp.toImg());
      expect(back.layout, 'n8');
      expect(back.channels[0]!.comment, 'Hallo Welt');
      expect(back.toMem(), cp.toMem());
    });

    test('Leistung wird zwischen Werk und N8 umgerechnet', () {
      final cp = Codeplug(null, 'werk')..place([Channel(rx: 145500000, power: 'L')]);
      final mem = convertLayout(cp.toMem(), 'werk', 'n8');
      expect(Channel.decode(mem.sublist(0, 32), 'n8')!.power, 'L');
      expect(mem[14], 2);
    });

    test('CSV einlesen (CHIRP) ergibt dieselben Kanäle', () {
      final cp = Codeplug(null, 'n8');
      for (final (slot, ch) in csvToChannels(File('test/fixtures/templates_n8.csv').readAsStringSync())) {
        cp.channels[slot!] = ch;
      }
      final ref = Codeplug(fixture('templates_n8.mem'), 'n8');
      for (var i = 0; i < channelCount; i++) {
        final a = cp.channels[i], b = ref.channels[i];
        expect(a == null, b == null, reason: 'Platz ${i + 1}');
        if (a != null) {
          expect([a.rx, a.tx, a.toneTx, a.toneRx, a.name, a.power, a.narrow, a.scan],
              [b!.rx, b.tx, b.toneTx, b.toneRx, b.name, b.power, b.narrow, b.scan],
              reason: 'Platz ${i + 1}');
        }
      }
    });

    test('Subtöne und Frequenzen', () {
      expect(normTone('88,5'), '88.5');
      expect(normTone('D23'), 'D023N');
      expect(normTone('023I'), 'D023I');
      expect(() => normTone('D024'), throwsA(isA<CpsFehler>()));
      expect(parseMhz('145,500'), 145500000);
      expect(parseMhz('145500 kHz'), 145500000);
      expect(toneDecode(toneEncode('D754I')), 'D754I');
    });
  });

  group('Relais', () {
    test('OpenStreetMap: nur analog, Ablage, Entfernung', () {
      const osm = '{"elements":['
          '{"type":"node","lat":51.5,"lon":7.0,"tags":{"communication:amateur_radio:callsign":"DB0XY",'
          '"communication:amateur_radio:repeater:frequency_out":"145.6875 MHz","communication:amateur_radio:repeater:shift":"-0.6",'
          '"communication:amateur_radio:repeater:ctcss":"71.9","addr:city":"Essen"}},'
          '{"type":"node","lat":51.6,"lon":7.1,"tags":{"communication:amateur_radio:callsign":"DB0DMR",'
          '"communication:amateur_radio:repeater:frequency_out":"439.1","communication:amateur_radio:dmr":"yes"}}]}';
      final reps = filterRepeaters(parseOsm(osm), home: position('JO31OK'), radiusKm: 100);
      expect(reps.length, 1);
      final c = reps.single.toChannel();
      expect(c.rx, 145687500);
      expect(c.tx, 145087500);
      expect(c.toneTx, '71.9');
      expect(reps.single.distance, lessThan(100));
    });

    test('repeatermap.de: Suche nach Locator und Subton von der Detailseite', () {
      const search = '<table class="table"><thead><tr><th>Rufzeichen</th><th>RX (MHz)</th><th>TX (MHz)</th>'
          '<th>Mode</th><th>QTH</th><th>Locator</th><th>Entfernung (km)</th><th>Karte</th></tr></thead><tbody>'
          '<tr><td><a href="detail.php?callsign=DB0HX">DB0HX</a></td><td><a href="index.php?qrg=431.6875#9/51.7652/9.3702">431.68750</a></td>'
          '<td><a href="#">439.28750</a></td><td>FM</td><td>H&ouml;xter</td><td>JO41QS</td><td>11.8</td>'
          '<td><a href="index.php#12/51.7652/9.3702">Karte</a></td></tr>'
          '<tr><td>DB0HX</td><td>430.41250</td><td>439.81250</td><td>DMR</td><td>Höxter</td><td>JO41QS</td><td>11.8</td><td></td></tr>'
          '<tr><td>DB0HX</td><td>430.41250</td><td>439.81250</td><td>C4FM</td><td>Höxter</td><td>JO41QS</td><td>11.8</td><td></td></tr>'
          '<tr><td>DB0UG</td><td>431.42500</td><td>439.02500</td><td>FM</td><td>Paderborn-Eggegebirge</td><td>JO41LT</td>'
          '<td>20.9</td><td><a href="index.php#12/51.8310/8.9535">Karte</a></td></tr>'
          '<tr><td>DB0BPY</td><td>1270.30000</td><td>1298.30000</td><td>FM</td><td>Bad Pyrmont</td><td>JO41PW</td><td>26.6</td><td></td></tr>'
          '<tr><td>DB0TEN</td><td>29.52000</td><td>29.62000</td><td>FM</td><td>Irgendwo</td><td>JO41PW</td><td>30.0</td><td></td></tr>'
          '</tbody></table>';
      final found = parseRepeatermapSearch(search);
      expect(found.map((r) => r.call), ['DB0HX', 'DB0UG', 'DB0BPY', 'DB0TEN']); // nur FM
      final hx = found.first;
      expect(hx.out, 439287500);
      expect(hx.shift, -7600000);
      expect(hx.city, 'Höxter');
      expect(hx.lat, closeTo(51.7652, 1e-6));
      final reps = filterRepeaters(found, home: position('JO41OR'), radiusKm: 50);
      expect(reps.map((r) => r.call), ['DB0HX', 'DB0UG']); // 23 cm und 10 m kann das Gerät nicht
      expect(reps.first.distance, closeTo(11.8, 1.5));

      const detail = '<h2>DB0UG</h2><table><tr><th>TX (MHz)</th><th>RX (MHz)</th><th>Offset</th><th>Mode</th>'
          '<th>Modus-Details</th><th>Bemerkungen</th><th>Echolink</th><th>Best&auml;tigt</th><th>Aktionen</th></tr>'
          '<tr><td>438.83750</td><td>431.23750</td><td>-7.60000</td><td>DMR</td><td>—</td><td>BM TS2 TG26345</td><td></td><td></td><td>Korrektur</td></tr>'
          '<tr><td>439.02500</td><td>431.42500</td><td>-7.60000</td><td>FM</td><td>—</td><td>CTCSS 67Hz</td><td></td><td></td><td>Korrektur</td></tr>'
          '</table>';
      final tones = parseRepeatermapDetail(detail);
      expect(tones, {439025000: '67.0'});
      final ch = (reps[1]..ctcss = tones[reps[1].out]!).toChannel();
      expect(ch.rx, 439025000);
      expect(ch.tx, 431425000);
      expect(ch.toneTx, '67.0');

      expect(toneFromText('Subton: 71,9 Hz, Tonruf 1750 Hz'), '71.9');
      expect(toneFromText('1750 Hz Ruf, Echolink #438372'), '');
      expect(toneFromText('PL 88.5'), '88.5');
      expect(repeatermapLocator('jo41or'), 'JO41OR');
      expect(repeatermapLocator('JO41'), 'JO41MM');
      expect(repeatermapLocator('51.77, 9.38'), latLonToLocator(51.77, 9.38));
    });

    test('Tabelle', () {
      final csv = parseRepeaterCsv('Rufzeichen;Ausgabe;Ablage;CTCSS;Locator\nDB0Q;145,775;-0,6;67;JO31\n');
      expect(csv.single.input, 145175000);
      expect(latLonToLocator(51.4375, 7.2083), 'JO31OK');
    });
  });

  test('RxBuffer: Frist und Teil-Lesen', () async {
    final b = RxBuffer();
    expect(await b.readExact(2, deadlineIn(const Duration(milliseconds: 20))), isNull);
    b.add([1, 2, 3]);
    expect(await b.readExact(2, deadlineIn(const Duration(milliseconds: 20))), [1, 2]);
    expect(b.available, 1);
  });
}

class _FatalBootloader extends FakeBootloader {
  @override
  void onFrame(Uint8List d) {
    if (d[1] == cmdUpdate) {
      reply(pack(cmdUpdate, 0xE4, const []));
      return;
    }
    super.onFrame(d);
  }
}
