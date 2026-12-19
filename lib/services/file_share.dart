import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

// Shares a file we made in memory (PDF or CSV) with the phone's share
// sheet: WhatsApp, Gmail, Drive, Files... On the web, where sharing
// files is often not possible, the browser downloads it instead.

/// Shares `bytes` as a file called `fileName`.
/// Returns false if the person closed the share sheet.
Future<bool> shareFile(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  String? text,
}) async {
  final ShareResult result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: mimeType, name: fileName)],
      fileNameOverrides: [fileName],
      text: text,
    ),
  );
  return result.status != ShareResultStatus.dismissed;
}

Future<bool> sharePdf(Uint8List bytes, String fileName, {String? text}) =>
    shareFile(
      bytes,
      fileName: fileName,
      mimeType: 'application/pdf',
      text: text,
    );

/// CSV text as a file. A "BOM" at the start tells Excel it is UTF-8, so
/// Urdu names show correctly.
Future<bool> shareCsv(String csv, String fileName) => shareFile(
  Uint8List.fromList(utf8.encode('\uFEFF$csv')),
  fileName: fileName,
  mimeType: 'text/csv',
);

/// A safe file name from a customer or shop name: "Zahid Khan" →
/// "zahid_khan". Anything that isn't a letter or digit becomes "_".
String fileSlug(String name) {
  final String slug = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return slug.isEmpty ? 'customer' : slug;
}
