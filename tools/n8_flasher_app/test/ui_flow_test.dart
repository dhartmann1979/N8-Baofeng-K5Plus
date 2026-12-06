// Ablauftest der Oberfläche (wie die uiFlowTests beim N8-GD-88): jede Seite der Navigation öffnen und
// prüfen, dass sie ohne Fehler zeichnet. Läuft mit Beispieldaten, ohne Anschluss und ohne Netz.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:n8_flasher/core/applog.dart';
import 'package:n8_flasher/main.dart';

void main() {
  testWidgets('Navigation: alle Seiten öffnen', (tester) async {
    // breit genug für die Testschrift (jedes Zeichen ein Quadrat, breiter als die echte Schrift)
    tester.view.physicalSize = const Size(2400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const N8App(demoTag: 'v9.9.9'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('K5Plus Flasher'), findsOneWidget);
    expect(find.text('1 · Gerät'), findsOneWidget);
    expect(find.textContaining('COM3'), findsWidgets);

    await tester.tap(find.text('Kanal-Editor').first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Kanäle'), findsWidgets);

    await tester.tap(find.text('Protokoll').first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Nur Fehler'), findsOneWidget);

    await tester.tap(find.text('Über & Impressum'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Impressum'), findsWidgets);
    expect(find.textContaining('Flashen ist endgültig'), findsOneWidget);

    await tester.tap(find.text('Firmware flashen'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('3 · Sicherheit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Protokoll: „Nur Fehler“ behält Fehler mit Aufrufstapel und Startzeilen', () {
    final lines = [
      '2026-12-06T10:00:00.000  === N8-Flasher v0.11.0 gestartet (linux)',
      '2026-12-06T10:00:01.000  Release gefunden',
      '2026-12-06T10:00:02.000  FEHLER (USB): Zeitüberschreitung',
      '    #0      SerialLink.read (package:n8_flasher/core/serial_link.dart:88)',
      '    #1      Bootloader.flash',
      '2026-12-06T10:00:03.000  Neuer Versuch',
      '    eingerückt, aber kein Fehler',
    ];
    expect(AppLog.errorBlocks(lines), [lines[0], lines[2], lines[3], lines[4]]);
  });
}
