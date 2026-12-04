// N8-Design: Farben wie src/ui/n8icons.rs und der Logosatz, Iconset aus tools/flasher/make_art.py.
import 'dart:io';

import 'package:flutter/material.dart';

class N8 {
  static const bg = Color(0xFF0B1020);
  static const card = Color(0xFF141C3A);
  static const line = Color(0xFF26325E);
  static const text = Color(0xFFFFFFFF);
  static const dim = Color(0xFF9FB0D8);
  static const faint = Color(0xFF56608A);
  static const blue = Color(0xFF0A84FF);
  static const sky = Color(0xFF5AC8FA);
  static const purple = Color(0xFFBF5AF2);
  static const yellow = Color(0xFFFFD60A);
  static const orange = Color(0xFFFF9F0A);
  static const green = Color(0xFF30D158);
  static const red = Color(0xFFFF453A);
  static const navy = Color(0xFF0C1230);
  static const rowOdd = Color(0xFF101836);
}

ThemeData n8Theme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: const ColorScheme.dark(
      primary: N8.blue,
      secondary: N8.sky,
      tertiary: N8.purple,
      surface: N8.card,
      error: N8.red,
      onPrimary: Colors.white,
      onSurface: N8.text,
    ),
    scaffoldBackgroundColor: N8.bg,
    visualDensity: VisualDensity.compact,
  );
  return base.copyWith(
    textTheme: base.textTheme
        .copyWith(
          titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: 14), // Eingabefelder
          bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 14),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
        )
        .apply(bodyColor: N8.text, displayColor: N8.text),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: N8.navy,
      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: OutlineInputBorder(borderSide: BorderSide(color: N8.line)),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: N8.line)),
      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: N8.blue)),
      labelStyle: TextStyle(color: N8.dim),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: N8.line,
        foregroundColor: N8.text,
        disabledBackgroundColor: const Color(0xFF1A2246),
        disabledForegroundColor: N8.faint,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? N8.blue : N8.navy),
      side: const BorderSide(color: N8.dim),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
          ? N8.faint
          : (s.contains(WidgetState.selected) ? N8.yellow : N8.dim)),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: N8.card),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: N8.blue, linearTrackColor: N8.navy),
    tabBarTheme: const TabBarThemeData(
      labelColor: N8.text,
      unselectedLabelColor: N8.dim,
      indicatorColor: N8.yellow,
      dividerColor: N8.line,
    ),
    dividerColor: N8.line,
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(color: N8.navy, border: Border.fromBorderSide(BorderSide(color: N8.line))),
      textStyle: TextStyle(color: N8.text),
    ),
  );
}

/// Icon aus dem N8-Iconset (assets/icons/NAME.png).
class N8Icon extends StatelessWidget {
  final String name;
  final double size;
  final bool enabled;
  const N8Icon(this.name, {super.key, this.size = 22, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    final img = Image.asset('assets/icons/$name.png', width: size, height: size, filterQuality: FilterQuality.medium);
    return enabled ? img : Opacity(opacity: 0.35, child: img);
  }
}

/// Knopf mit N8-Icon.
class N8Button extends StatelessWidget {
  final String text;
  final String? icon;
  final VoidCallback? onPressed;
  final bool accent;
  final String? tooltip;
  const N8Button(this.text, {super.key, this.icon, this.onPressed, this.accent = false, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final style = accent
        ? FilledButton.styleFrom(
            backgroundColor: N8.blue,
            textStyle: const TextStyle(fontWeight: FontWeight.bold),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14))
        : null;
    final child = Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[N8Icon(icon!, size: accent ? 24 : 20, enabled: onPressed != null), const SizedBox(width: 8)],
      Text(text),
    ]);
    final b = FilledButton(style: style, onPressed: onPressed, child: child);
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

/// Karte mit großem Icon, Titel und Untertitel wie im bisherigen Flasher.
class N8Card extends StatelessWidget {
  final String icon, title;
  final String sub;
  final Widget child;
  const N8Card({super.key, required this.icon, required this.title, this.sub = '', required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: N8.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: N8.line),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          N8Icon(icon, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: N8.dim, fontSize: 12.5)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Padding(padding: const EdgeInsets.only(left: 52), child: child),
      ]),
    );
  }
}

const TextStyle dimStyle = TextStyle(color: N8.dim, fontSize: 13);
final TextStyle monoStyle = TextStyle(
    fontFamily: Platform.isWindows ? 'Consolas' : 'DejaVu Sans Mono',
    fontFamilyFallback: const ['Liberation Mono', 'Menlo', 'monospace'],
    fontSize: 12,
    color: N8.dim,
    height: 1.35);

Future<bool> confirm(BuildContext context, String title, String text,
    {String ok = 'OK', bool warn = false, String icon = 'info'}) async {
  final r = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      icon: N8Icon(warn ? 'achtung' : icon, size: 44),
      title: Text(title),
      content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: SingleChildScrollView(child: Text(text))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: warn ? N8.orange : N8.blue),
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<void> inform(BuildContext context, String title, String text, {String icon = 'info'}) async {
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: N8Icon(icon, size: 44),
      title: Text(title),
      content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560), child: SingleChildScrollView(child: SelectableText(text))),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
    ),
  );
}
