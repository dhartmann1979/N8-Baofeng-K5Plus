// Datei-Dialoge (öffnen, speichern) für Desktop.
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

String homeDir() => Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';

Future<String?> pickOpen(String title, List<String> extensions) async {
  final f = await FilePicker.pickFile(
    dialogTitle: title,
    initialDirectory: homeDir(),
    type: extensions.isEmpty ? FileType.any : FileType.custom,
    allowedExtensions: extensions.isEmpty ? null : extensions,
  );
  return f?.path;
}

/// Speichert [bytes] unter einem gewählten Namen; gibt den Pfad zurück (null = abgebrochen).
Future<String?> saveAs(String title, String fileName, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(
      dialogTitle: title, fileName: fileName, bytes: bytes, initialDirectory: homeDir());
  if (uri == null) return null;
  final path = uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
  // manche Plattformen schreiben die Datei nicht selbst
  final f = File(path);
  if (uri.scheme == 'file' && (!f.existsSync() || f.lengthSync() != bytes.length)) f.writeAsBytesSync(bytes);
  return path;
}

String stamp() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}';
}

String withExtension(String path, String ext) {
  final dot = path.lastIndexOf('.');
  final sep = path.lastIndexOf(Platform.pathSeparator);
  return (dot > sep ? path.substring(0, dot) : path) + ext;
}

String baseName(String path) => path.split(Platform.pathSeparator).last;
