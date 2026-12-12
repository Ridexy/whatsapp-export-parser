import 'dart:io';

import 'package:whatsapp_export_parser/whatsapp_export_parser.dart';

void main() {
  // An export as bytes: a .txt, or the .zip WhatsApp makes with or without media.
  final bytes =
      File('example/WhatsApp Chat with Weekend Plans.txt').readAsBytesSync();
  final chat = parseWhatsAppExport(bytes,
      fileName: 'WhatsApp Chat with Weekend Plans.txt');

  print(
      '${chat.groupName}: ${chat.messages.length} messages, ${chat.members.length} members');
  for (final m in chat.messages.where((m) => m.kind == MessageKind.text)) {
    print('${m.timestamp} ${m.sender}: ${m.text}');
  }
}
