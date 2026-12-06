// N8-Flasher für das Baofeng K5Plus – Flasher und Kanal-Editor (N8-CPS) in einem Fenster.
//
//   n8_flasher                       normaler Start
//   n8_flasher --editor              gleich den Kanal-Editor öffnen
//   n8_flasher --pruefen DATEI.BF [--platine YP07|NRF]   nur eine .BF-Datei prüfen (ohne Fenster)
//
// Bildschirmfotos (tools/make_screenshots.sh): N8_SCREENSHOT=datei.png, N8_SCREEN=flasher|editor,
// N8_FLASHER_DEMO=vX.Y.Z (Beispieldaten), N8_CPS_SEITE=0..3 (Seite rechts im Editor),
// N8_SCREEN=protokoll|ueber für die Systemseiten.
//
// Aufbau wie das N8-GD-88-CPS: Kopfleiste mit N8-Logo und Anschluss, Navigation links,
// alle Seiten bleiben geladen (ein laufender Flashvorgang läuft beim Seitenwechsel weiter).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import 'core/applog.dart';
import 'core/firmware.dart';
import 'ui/device.dart';
import 'ui/editor_page.dart';
import 'ui/flasher_page.dart';
import 'ui/system_pages.dart';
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
  messengerKey.currentState?.showSnackBar(
    SnackBar(
      backgroundColor: N8.card,
      duration: const Duration(seconds: 10),
      content: Text(
        'Fehler: $e\nDer Ablauf wurde abgebrochen, das Programm läuft weiter. Einzelheiten: ${AppLog.path}',
        style: const TextStyle(color: N8.text),
      ),
    ),
  );
}

class N8App extends StatelessWidget {
  final bool startEditor;

  /// Beispieldaten statt echter Anschlüsse (Tests, sonst N8_FLASHER_DEMO)
  final String? demoTag;
  const N8App({super.key, this.startEditor = false, this.demoTag});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'N8-Flasher $appVersion – Baofeng K5Plus',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      theme: n8Theme(),
      home: HomePage(startEditor: startEditor, demoTag: demoTag),
    );
  }
}

class HomePage extends StatefulWidget {
  final bool startEditor;
  final String? demoTag;
  const HomePage({super.key, this.startEditor = false, this.demoTag});

  @override
  State<HomePage> createState() => _HomePageState();
}

class NavItem {
  final String label;
  final IconData icon;
  const NavItem(this.label, this.icon);
}

class NavGroup {
  final String label;
  final List<NavItem> items;
  const NavGroup(this.label, this.items);
}

/// Seiten in der Reihenfolge des IndexedStack
const navTree = [
  NavGroup('Gerät', [NavItem('Firmware flashen', Icons.system_update_alt), NavItem('Kanal-Editor', Icons.radio)]),
  NavGroup('System', [
    NavItem('Protokoll', Icons.receipt_long_outlined),
    NavItem('Über & Impressum', Icons.info_outline),
  ]),
];
const _screens = {'flasher': 0, 'editor': 1, 'protokoll': 2, 'ueber': 3};

class _HomePageState extends State<HomePage> {
  final Devices devices = Devices();
  final GlobalKey shotKey = GlobalKey();
  final logKey = GlobalKey<LogPageState>();
  late int page;
  late final AppLifecycleListener _life;
  final env = Platform.environment;
  String? get demo => widget.demoTag ?? (env['N8_FLASHER_DEMO']?.isNotEmpty == true ? env['N8_FLASHER_DEMO'] : null);

  @override
  void initState() {
    super.initState();
    page = widget.startEditor ? 1 : (_screens[env['N8_SCREEN']] ?? 0);
    if (demo != null) {
      devices
        ..demo = true
        ..serial = const [PortEntry('COM3', 'USB-SERIAL CH340')]
        ..selected = 'COM3';
    }
    _life = AppLifecycleListener(
      onExitRequested: () async {
        AppLog.cleanExit();
        return ui.AppExitResponse.exit;
      },
    );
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

  void go(int i) => setState(() => page = i);

  Future<void> _crashNotice() async {
    final last = AppLog.tail();
    await inform(
      context,
      'Programm wurde unerwartet beendet',
      'Beim letzten Mal hat sich der N8-Flasher unerwartet geschlossen. Das Protokoll liegt in\n${AppLog.path}\n\n'
          'Bitte bei einer Rückmeldung (Issue auf GitHub) diese Datei anhängen. Unter System › Protokoll '
          'lässt sie sich auch direkt ansehen und kopieren.'
          '${last.isEmpty ? '' : '\n\nLetzte Schritte:\n$last'}',
      icon: 'achtung',
    );
  }

  Future<void> _capture(String path) async {
    final boundary = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: double.tryParse(env['N8_SCREEN_SCALE'] ?? '') ?? 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
    exit(0);
  }

  Widget _header() {
    return ListenableBuilder(
      listenable: devices,
      builder: (context, _) {
        final port = devices.selected;
        final label = port == null
            ? 'kein Anschluss'
            : devices.all
                      .where((p) => p.name == port)
                      .map((p) => p.description.isEmpty ? p.name : '${p.name}  ${p.description}')
                      .firstOrNull ??
                  port;
        return Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(
            color: N8.card,
            border: Border(bottom: BorderSide(color: N8.line)),
          ),
          child: Row(
            children: [
              Image.asset('assets/n8_logo.png', height: 30, filterQuality: FilterQuality.medium),
              const SizedBox(width: 14),
              const Text(
                'K5Plus Flasher',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 0.5),
              ),
              const SizedBox(width: 12),
              Text('·  Baofeng K5Plus · ${demo ?? appVersion}', style: const TextStyle(color: N8.dim)),
              const Spacer(),
              Icon(devices.isBle ? Icons.bluetooth : Icons.usb, size: 18, color: port == null ? N8.dim : N8.blue),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: N8.dim)),
            ],
          ),
        );
      },
    );
  }

  Widget _nav() {
    var i = 0;
    return Material(
      color: N8.nav,
      child: Container(
        width: 220,
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: N8.line)),
        ),
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final g in navTree) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                child: Text(
                  g.label.toUpperCase(),
                  style: const TextStyle(color: N8.dim, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2),
                ),
              ),
              for (final item in g.items) _leaf(item, i++),
            ],
          ],
        ),
      ),
    );
  }

  Widget _leaf(NavItem item, int index) {
    final sel = page == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: ListTile(
        dense: true,
        tileColor: sel ? N8.blue.withValues(alpha: 0.15) : null,
        shape: sel ? const Border(left: BorderSide(color: N8.blue, width: 3)) : null,
        contentPadding: const EdgeInsets.only(left: 12, right: 8),
        leading: Icon(item.icon, size: 18, color: sel ? N8.blue : N8.dim),
        title: Text(item.label, style: TextStyle(color: sel ? N8.blue : null, fontSize: 14)),
        onTap: () {
          go(index);
          if (index == 2) logKey.currentState?.reload();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: shotKey,
      child: Scaffold(
        body: Column(
          children: [
            _header(),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _nav(),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: IndexedStack(
                        index: page,
                        children: [
                          FlasherPage(
                            devices: devices,
                            openEditor: () => go(1),
                            openLog: () {
                              go(2);
                              logKey.currentState?.reload();
                            },
                            demoTag: demo,
                          ),
                          EditorPage(
                            devices: devices,
                            demo: demo != null,
                            demoPage: int.tryParse(env['N8_CPS_SEITE'] ?? '') ?? 0,
                          ),
                          LogPage(key: logKey),
                          const AboutPage(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
