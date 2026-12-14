// Saves files (the statement PDF, a backup) to the phone's Downloads folder,
// opens them, and picks a file to restore from, through MainActivity.kt
// (MediaStore on Android 10 and later).

import 'package:flutter/services.dart';

class StatementSaveException implements Exception {
  final String message;
  const StatementSaveException(this.message);
  @override
  String toString() => message;
}

class StatementFiles {
  static const channel = MethodChannel('metro_sathi/files');

  /// Returns the saved file's address (a content:// URI).
  static Future<String> saveToDownloads(String name, Uint8List bytes, {String mime = 'application/pdf'}) async {
    try {
      final uri = await channel.invokeMethod<String>('saveToDownloads', {'name': name, 'bytes': bytes, 'mime': mime});
      if (uri == null) throw const StatementSaveException('Could not save the PDF. Use Share instead.');
      return uri;
    } on PlatformException catch (e) {
      if (e.code == 'unsupported') {
        throw const StatementSaveException('Saving needs Android 10 or newer. Use Share instead.');
      }
      throw StatementSaveException('Could not save the PDF (${e.message}). Use Share instead.');
    }
  }

  /// False when no app on the phone can open PDFs.
  static Future<bool> openPdf(String uri) async =>
      await channel.invokeMethod<bool>('openPdf', {'uri': uri}) ?? false;

  /// Opens the phone's file picker and returns the chosen file's text, or
  /// null if the rider backs out.
  static Future<String?> pickTextFile() => channel.invokeMethod<String>('pickTextFile');
}
