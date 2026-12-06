// Seiten „Protokoll“ und „Über & Impressum“ – wie im N8-GD-88-CPS unter „System“.
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/applog.dart';
import '../core/firmware.dart';
import 'theme.dart';

/// Protokolldatei im Programm lesen: jeder Schritt und jeder abgefangene Fehler.
class LogPage extends StatefulWidget {
  const LogPage({super.key});

  @override
  State<LogPage> createState() => LogPageState();
}

class LogPageState extends State<LogPage> {
  List<String> lines = [];
  bool errorsOnly = false;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void reload() {
    setState(() => lines = AppLog.lines(800));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = errorsOnly ? AppLog.errorBlocks(lines) : lines;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: N8Block(
        title: 'Protokoll',
        icon: Icons.receipt_long_outlined,
        actions: [
          FilterChip(
            label: const Text('Nur Fehler'),
            selected: errorsOnly,
            checkmarkColor: N8.onBlue,
            selectedColor: N8.blue,
            labelStyle: TextStyle(color: errorsOnly ? N8.onBlue : N8.text),
            onSelected: (v) => setState(() => errorsOnly = v),
          ),
          const SizedBox(width: 8),
          IconButton(tooltip: 'Neu laden', icon: const Icon(Icons.refresh), onPressed: reload),
          IconButton(
            tooltip: 'Alles kopieren (für eine Rückmeldung)',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: shown.join('\n')));
              toast(context, 'Protokoll kopiert');
            },
          ),
          IconButton(
            tooltip: 'Ordner öffnen',
            icon: const Icon(Icons.folder_open_outlined),
            onPressed: AppLog.path.isEmpty ? null : () => launchUrl(Uri.file(File(AppLog.path).parent.path)),
          ),
        ],
        child: Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(AppLog.path.isEmpty ? 'Keine Protokolldatei (Ordner nicht beschreibbar).' : AppLog.path,
                style: dimStyle),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                    color: N8.bg, border: Border.all(color: N8.line), borderRadius: BorderRadius.circular(6)),
                padding: const EdgeInsets.all(8),
                child: shown.isEmpty
                    ? Center(child: Text(errorsOnly ? 'Keine Fehler protokolliert.' : 'Noch keine Einträge.', style: dimStyle))
                    : SelectionArea(
                        child: ListView.builder(
                          controller: scroll,
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final l = shown[i];
                            final err = l.contains('FEHLER');
                            final start = l.contains('=== N8-Flasher');
                            return Text(l,
                                style: monoStyle.copyWith(
                                    color: err ? N8.red : (start ? N8.blue : N8.dim),
                                    fontWeight: start ? FontWeight.bold : null));
                          },
                        ),
                      ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Über das Programm, Lizenzen und Impressum.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  Widget _link(String text, String url) =>
      TextButton.icon(icon: const Icon(Icons.open_in_new, size: 16), label: Text(text), onPressed: () => launchUrl(Uri.parse(url)));

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        N8Block(
          title: 'N8-Flasher $appVersion',
          icon: Icons.info_outline,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Image.asset('assets/n8_logo.png', height: 48, filterQuality: FilterQuality.medium),
              const SizedBox(width: 16),
              const Expanded(
                child: Text('Flasher und Kanal-Editor für das Baofeng K5Plus mit N8-K5Plus-Firmware. '
                    'Ein Projekt von Die N8schicht.'),
              ),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 4, children: [
              _link('GitHub', 'https://github.com/$repo'),
              _link('Releases', releasesUrl),
              _link('Handbuch', handbuchUrl),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        const N8Block(
          title: 'Sicherheit',
          icon: Icons.warning_amber_rounded,
          child: N8Note(
              'Flashen ist endgültig: Für die Platine YP07 gibt es keine Werks-Firmware zum Zurückspielen. '
              'Ab Werk sendet die N8-Firmware nur im Amateurfunk (FLOCK = CE HAM). '
              'Für den Betrieb des Funkgeräts, insbesondere für das Senden, ist allein der Nutzer verantwortlich.',
              color: N8.orange,
              icon: Icons.warning_amber_rounded),
        ),
        const SizedBox(height: 12),
        const N8Block(
          title: 'Lizenzen',
          icon: Icons.gavel_outlined,
          child: Text('Firmware und Flasher: GPL v3 (LICENSE im Repository). Grundlage der Firmware: '
              'bf-5rh-firmware-open. Verwendete Pakete und Schriften: THIRD_PARTY_NOTICES.md. '
              'In diesem Programm: Flutter (BSD), libserialport (LGPL v3), universal_ble, http, archive, crypto, '
              'image, url_launcher, file_picker, path_provider (jeweils BSD bzw. MIT).'),
        ),
        const SizedBox(height: 12),
        const N8Block(
          title: 'Impressum',
          icon: Icons.badge_outlined,
          child: Text('N8-K5Plus – ein Projekt von Die N8schicht\n\n'
              'Angaben gemäß § 5 DDG und verantwortlich nach § 18 Abs. 2 MStV: Dennis Prohl\n'
              'Kontakt: info(at)auf-der-nachtschicht.de\n\n'
              'Der Flasher verbindet sich nur mit GitHub (Releases laden) und, wenn gewünscht, mit OpenStreetMap '
              '(Relaisliste im Kanal-Editor). Er speichert nichts außerhalb dieses Rechners.'),
        ),
      ]),
    );
  }
}
