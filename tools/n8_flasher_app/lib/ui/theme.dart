// N8-Design wie beim N8-GD-88 (CPS): Nachtblau-Schwarz, N8-Blau #5AC8FA als Akzent mit dunkler Schrift,
// Kopfleiste mit N8-Logo und Navigation links. Iconset aus tools/flasher/make_art.py.
import 'dart:io';

import 'package:material_ui/material_ui.dart';

class N8 {
  static const bg = Color(0xFF0B0F1A);
  static const card = Color(0xFF111827);
  static const card2 = Color(0xFF172133);
  static const nav = Color(0xFF0E1424);
  static const line = Color(0xFF243247);
  static const text = Color(0xFFFFFFFF);
  static const dim = Color(0xFF9AAABE);
  static const faint = Color(0xFF56647A);
  /// N8-Blau, der Akzent (Schrift darauf schwarz)
  static const blue = Color(0xFF5AC8FA);
  static const onBlue = Colors.black;
  static const sky = Color(0xFF5AC8FA);
  static const purple = Color(0xFFBF5AF2);
  static const yellow = Color(0xFFFFD60A);
  static const orange = Color(0xFFFF9F0A);
  static const green = Color(0xFF30D158);
  static const red = Color(0xFFFF453A);
  static const navy = Color(0xFF172133);
  static const rowOdd = Color(0xFF0E1524);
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
      onPrimary: N8.onBlue,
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
      checkColor: const WidgetStatePropertyAll(N8.onBlue),
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? N8.blue : N8.navy),
      side: const BorderSide(color: N8.dim),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
          ? N8.faint
          : (s.contains(WidgetState.selected) ? N8.yellow : N8.dim)),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: N8.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: N8.line),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: N8.card2,
      contentTextStyle: TextStyle(color: N8.text),
    ),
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
            foregroundColor: N8.onBlue,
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
        borderRadius: BorderRadius.circular(10),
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
          style: FilledButton.styleFrom(backgroundColor: warn ? N8.orange : N8.blue, foregroundColor: N8.onBlue),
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

/// Hinweiskasten wie beim N8-GD-88 (Info blau, Warnung orange).
class N8Note extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const N8Note(this.text, {super.key, this.color = N8.blue, this.icon = Icons.info_outline});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          border: Border.all(color: color.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ]),
      );
}

/// Block mit Titelzeile wie im N8-GD-88-CPS.
class N8Block extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Widget child;
  final List<Widget> actions;
  const N8Block({super.key, required this.title, required this.child, this.icon, this.actions = const []});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: N8.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: N8.line),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (icon != null) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(icon, color: N8.blue, size: 20)),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            ...actions,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      );
}

/// Kurze Meldung unten im Fenster (wie toast() im N8-GD-88-CPS).
void toast(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text, style: const TextStyle(color: N8.text)),
    backgroundColor: error ? N8.red : N8.card2,
  ));
}
