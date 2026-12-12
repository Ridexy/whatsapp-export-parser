/// File-based import for the app (uses `dart:io`, so it is a separate
/// library from the pure core).
library;

import 'dart:io';

import 'package:archive/archive_io.dart';

import 'src/model.dart';
import 'src/export_parser.dart';

/// Parses the export at [path]. Zips are read through a file stream and only
/// the chat text inside is decompressed, so a large "with media" export
/// doesn't load its photos and videos into memory.
///
/// Synchronous and self-contained, so it can run inside `Isolate.run`.
ParsedChat parseWhatsAppExportFile(
  String path, {
  String? fileName,
  DateOrder? dateOrderHint,
}) {
  final name = fileName ?? baseName(path);
  final file = File(path);
  final raf = file.openSync();
  final head = raf.readSync(4);
  raf.closeSync();
  if (!isZip(head)) {
    return parseWhatsAppExport(file.readAsBytesSync(),
        fileName: name, dateOrderHint: dateOrderHint);
  }
  final input = InputFileStream(path);
  try {
    return parseWhatsAppArchive(ZipDecoder().decodeStream(input),
        fileName: name, dateOrderHint: dateOrderHint);
  } finally {
    input.closeSync();
  }
}
