// N8-Flasher für das Baofeng K5Plus – Flasher und Kanal-Editor (N8-CPS) in einem Fenster.
//
//   n8_flasher                       normaler Start
//   n8_flasher --editor              gleich den Kanal-Editor öffnen
//   n8_flasher --pruefen DATEI.BF [--platine YP07|NRF]   nur eine .BF-Datei prüfen (ohne Fenster)
//
// Bildschirmfotos (tools/make_screenshots.sh): N8_SCREENSHOT=datei.png, N8_SCREEN=flasher|editor,
// N8_FLASHER_DEMO=vX.Y.Z (Beispieldaten), N8_CPS_SEITE=0..3 (Seite rechts im Editor).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'core/applog.dart';
import 'core/firmware.dart';
import 'ui/device.dart';
import 'ui/editor_page.dart';
import 'ui/flasher_page.dart';
import 'ui/theme.dart';

Future<void> main(List<String> args) async {
  final i = args.indexOf('--pruefen');
  if (i >= 0 && i + 1 < args.length) {
    final p = args.indexOf('--platine');
    final variant = p >= 0 && p + 1 < args.length ? args[p + 1] : 'YP07';
    try {
      stdout.writeln(checkImage(File(args[i + 1]).readAsBytesSync(), 'datei', variant));
      exit(0);
    } on PruefFehler catch (e) {
      stdout.writeln('passt nicht: $e');
      exit(1);
    }
  }
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    AppLog.init(appVersion);
    // Kein Fehler soll das Fenster schließen: alles ins Protokoll und als Meldung unten im Fenster.
    FlutterError.onError = (d) {
      AppLog.error(d.exception, d.stack, 'Oberfläche');
      FlutterError.presentError(d);
    };
    ui.PlatformDispatcher.instance.onError = (e, st) {
      reportError(e, st);
      return true;
    };
    runApp(N8App(startEditor: args.contains('--editor')));
  }, reportError);
}

final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Unerwarteten Fehler protokollieren und anzeigen – das Programm läuft weiter.
void reportError(Object e, StackTrace st) {
  AppLog.error(e, st, 'unbehandelt');
  messengerKey.currentState?.showSnackBar(SnackBar(
    backgroundColor: N8.card,
    duration: const Duration(seconds: 10),
    content: Text('Fehler: $e\nDer Ablauf wurde abgebrochen, das Programm läuft weiter. Einzelheiten: ${AppLog.path}',
        style: const TextStyle(color: N8.text)),
  ));
}

class N8App extends StatelessWidget {
  final bool startEditor;
  const N8App({super.key, this.startEditor = false});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'N8-Flasher $appVersion – Baofeng K5Plus',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      theme: n8Theme(),
      home: HomePage(startEditor: startEditor),
    );
  }
}

class HomePage extends StatefulWidget {
  final bool startEditor;
  const HomePage({super.key, this.startEditor = false});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  final Devices devices = Devices();
  final GlobalKey shotKey = GlobalKey();
  late TabController tabs;
  late final AppLifecycleListener _life;
  final env = Platform.environment;
  String? get demo => env['N8_FLASHER_DEMO']?.isNotEmpty == true ? env['N8_FLASHER_DEMO'] : null;

  @override
  void initState() {
    super.initState();
    final editor = widget.startEditor || env['N8_SCREEN'] == 'editor';
    tabs = TabController(length: 2, vsync: this, initialIndex: editor ? 1 : 0);
    if (demo != null) {
      devices
        ..demo = true
        ..serial = const [PortEntry('COM3', 'USB-SERIAL CH340')]
        ..selected = 'COM3';
    }
    _life = AppLifecycleListener(onExitRequested: () async {
      AppLog.cleanExit();
      return ui.AppExitResponse.exit;
    });
    if (AppLog.lastRunCrashed && demo == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _crashNotice());
    }
    final shot = env['N8_SCREENSHOT'];
    if (shot != null && shot.isNotEmpty) {
      Timer(const Duration(milliseconds: 2500), () => _capture(shot));
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _crashNotice() async {
    final last = AppLog.tail();
    await inform(
        context,
        'Programm wurde unerwartet beendet',
        'Beim letzten Mal hat sich der N8-Flasher unerwartet geschlossen. Das Protokoll liegt in\n${AppLog.path}\n\n'
            'Bitte bei einer Rückmeldung (Issue auf GitHub) diese Datei anhängen.'
            '${last.isEmpty ? '' : '\n\nLetzte Schritte:\n$last'}',
        icon: 'achtung');
  }

  Future<void> _capture(String path) async {
    final boundary = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: double.tryParse(env['N8_SCREEN_SCALE'] ?? '') ?? 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final bannerH = h >= 900 ? 96.0 : (h >= 700 ? 72.0 : 0.0);
    return RepaintBoundary(
      key: shotKey,
      child: Scaffold(
        body: Column(children: [
          Container(
            color: N8.bg,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (bannerH > 0)
                Image.asset('assets/banner.png', height: bannerH, filterQuality: FilterQuality.medium)
              else
                const Text('N8 Flasher', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(width: 24),
              Expanded(
                child: TabBar(
                  controller: tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  tabs: const [
                    Tab(height: 54, icon: N8Icon('flashen', size: 26), text: 'Flasher'),
                    Tab(height: 54, icon: N8Icon('kanaele', size: 26), text: 'Kanal-Editor'),
                  ],
                ),
              ),
              Text(demo ?? appVersion, style: dimStyle),
            ]),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TabBarView(
              controller: tabs,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                FlasherPage(devices: devices, openEditor: () => tabs.animateTo(1), demoTag: demo),
                EditorPage(
                  devices: devices,
                  demo: demo != null,
                  demoPage: int.tryParse(env['N8_CPS_SEITE'] ?? '') ?? 0,
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
