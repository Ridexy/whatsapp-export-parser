import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:test/test.dart';
import 'package:whatsapp_export_parser/io.dart';
import 'package:whatsapp_export_parser/whatsapp_export_parser.dart';

void main() {
  group('iOS export', () {
    const export = '''
[03/10/2026, 09:15:02] Lagos Crew: \u200eMessages and calls are end-to-end encrypted. No one outside of this chat, not even WhatsApp, can read or listen to them.
[03/10/2026, 09:15:02] Lagos Crew: \u200eTunde created group "Lagos Crew"
[03/10/2026, 09:16:40] Tunde: Abeg who finished the jollof?
[03/10/2026, 09:17:01] Bola Work: Not me o, I was at work all day
and I came back late
[03/10/2026, 21:02:13] Chioma \u{1F338}: \u200eimage omitted
[13/10/2026, 22:45:00] Chioma \u{1F338}: \u200eaudio omitted
[13/10/2026, 22:46:10] Bola Work: \u200eThis message was deleted.
[14/10/2026, 07:00:00] Tunde: Morning people, time to go \u200e<This message was edited>
[14/10/2026, 07:01:00] Tunde: \u200e<attached: 00000012-PHOTO-2026-10-14-07-01-00.jpg>
[14/10/2026, 07:02:00] Bola Work: Location: https://maps.google.com/?q=6.45,3.39
''';

    late ParsedChat chat;
    setUp(() => chat = parseWhatsAppText(export, groupName: 'Lagos Crew'));

    test('detects platform and day-first dates', () {
      expect(chat.platform, ExportPlatform.ios);
      expect(chat.dateOrder, DateOrder.dmy);
      expect(
          chat.messages.first.timestamp, DateTime.utc(2026, 10, 3, 9, 15, 2));
      expect(chat.unparsedLines, 0);
    });

    test('group notices are system messages, not a member', () {
      expect(chat.messages.take(2).every((m) => m.isSystem), isTrue);
      expect(chat.members.map((m) => m.name),
          unorderedEquals(['Tunde', 'Bola Work', 'Chioma \u{1F338}']));
    });

    test('joins multi-line messages', () {
      expect(chat.messages[3].text,
          'Not me o, I was at work all day\nand I came back late');
    });

    test('classifies placeholders and strips marks', () {
      final kinds = chat.messages.map((m) => m.kind).toList();
      expect(kinds.sublist(4), [
        MessageKind.image,
        MessageKind.audio,
        MessageKind.deleted,
        MessageKind.text,
        MessageKind.image,
        MessageKind.location,
      ]);
      final edited = chat.messages[7];
      expect(edited.text, 'Morning people, time to go');
      expect(edited.edited, isTrue);
    });
  });

  group('Android export', () {
    test('12-hour clock with narrow no-break space, month-first', () {
      const export = '''
10/31/26, 12:05\u202fAM - Messages and calls are end-to-end encrypted.
10/31/26, 12:30\u202fPM - Tunde: Lunch is ready if anyone is around
10/31/26, 2:05\u202fpm - Bola: <Media omitted>
11/1/26, 9:00\u202fAM - Chi: null
11/1/26, 9:01\u202fAM - Tunde added Dami
11/1/26, 9:02\u202fAM - Chi: PTT-20261101-WA0003.opus (file attached)
''';
      final chat = parseWhatsAppText(export);
      expect(chat.platform, ExportPlatform.android);
      expect(chat.dateOrder, DateOrder.mdy);
      expect(chat.messages.map((m) => m.timestamp.hour), [0, 12, 14, 9, 9, 9]);
      expect(chat.messages.map((m) => m.kind), [
        MessageKind.system,
        MessageKind.text,
        MessageKind.mediaOmitted,
        MessageKind.mediaOmitted,
        MessageKind.system,
        MessageKind.audio,
      ]);
      // Most messages first, ties alphabetical.
      expect(chat.members.map((m) => m.name), ['Chi', 'Bola', 'Tunde']);
    });

    test('dotted dates with two-digit years', () {
      final chat = parseWhatsAppText(
          '31.10.26, 14:05 - Anna: Wir sehen uns morgen fr\u00fch\n');
      expect(chat.messages.single.timestamp, DateTime.utc(2026, 10, 31, 14, 5));
    });

    test('subject change containing ": " is not a member', () {
      final chat = parseWhatsAppText(
          '01/10/2026, 10:00 - Tunde changed the subject from "Crew: 2025" to "Crew"\n'
          '01/10/2026, 10:01 - Tunde: New name, new us\n');
      expect(chat.messages.first.isSystem, isTrue);
      expect(chat.members.single.name, 'Tunde');
    });

    test('counts junk before the first message', () {
      final chat =
          parseWhatsAppText('garbage line\n01/10/2026, 10:01 - A: hi there\n');
      expect(chat.unparsedLines, 1);
      expect(chat.messages, hasLength(1));
    });
  });

  test('admin deletions and undecrypted messages are not text', () {
    final chat = parseWhatsAppText('''
01/10/2026, 10:00 - A: This message was deleted by admin Bisi
01/10/2026, 10:01 - B: Waiting for this message. This may take a while.
[01/10/2026, 10:02:00] C: \u200eThis message was deleted by admin Ade.
[01/10/2026, 10:03:00] C: \u200eWaiting for this message. Check your phone.
''');
    expect(chat.messages.map((m) => m.kind), [
      MessageKind.deleted,
      MessageKind.unavailable,
      MessageKind.deleted,
      MessageKind.unavailable,
    ]);
  });

  test('iOS captioned media is media, not text', () {
    final chat = parseWhatsAppText('''
[01/10/2026, 10:00:00] A: Available now 64GB \u200eimage omitted
[01/10/2026, 10:01:00] B: Look at this one
second line \u200evideo omitted
[01/10/2026, 10:02:00] C: I think the image omitted part was wrong
''');
    expect(chat.messages.map((m) => m.kind),
        [MessageKind.image, MessageKind.video, MessageKind.text]);
  });

  group('date order', () {
    test('resolves all-ambiguous dates by chronology', () {
      // Read month-first these go Jan 2, Jan 3, Feb 1, Mar 1 (in order).
      // Read day-first they go Feb 1, Mar 1, Jan 2, Jan 3 (out of order).
      const export = '''
1/2/26, 10:00 - A: one two three four
1/3/26, 10:00 - B: one two three four
2/1/26, 10:00 - C: one two three four
3/1/26, 10:00 - A: one two three four
''';
      expect(parseWhatsAppText(export).dateOrder, DateOrder.mdy);
    });

    test('falls back to the locale hint on a true tie', () {
      const export = '05/05/2026, 10:00 - A: same day\n';
      expect(parseWhatsAppText(export).dateOrder, DateOrder.dmy);
      expect(parseWhatsAppText(export, dateOrderHint: DateOrder.mdy).dateOrder,
          DateOrder.mdy);
    });

    test('year-first', () {
      final chat = parseWhatsAppText('[2026-10-31, 14:05:00] A: hello there\n');
      expect(chat.dateOrder, DateOrder.ymd);
      expect(chat.messages.single.timestamp, DateTime.utc(2026, 10, 31, 14, 5));
    });
  });

  group('files', () {
    test('group name from default file names', () {
      expect(groupNameFromFileName('WhatsApp Chat with Lagos Crew.txt'),
          'Lagos Crew');
      expect(groupNameFromFileName('/tmp/x/WhatsApp Chat - Lagos Crew.zip'),
          'Lagos Crew');
      expect(groupNameFromFileName('WhatsApp Chat with Fam \u{1F3E0} (1).txt'),
          'Fam \u{1F3E0}');
      expect(groupNameFromFileName('chat.txt'), isNull);
    });

    test('reads _chat.txt from an iOS zip', () {
      final archive = Archive()
        ..add(ArchiveFile.bytes(
            '_chat.txt',
            utf8.encode(
                '\ufeff[01/10/2026, 10:00:00] A: hello there everyone\n')))
        ..add(ArchiveFile.bytes(
            '00000003-PHOTO-2026-10-01-10-00-00.jpg', [1, 2, 3]));
      final bytes = ZipEncoder().encode(archive);
      final chat =
          parseWhatsAppExport(bytes, fileName: 'WhatsApp Chat - Fam.zip');
      expect(chat.groupName, 'Fam');
      expect(chat.messages.single.sender, 'A');
      expect(chat.mediaFileNames, ['00000003-PHOTO-2026-10-01-10-00-00.jpg']);
    });

    test('picks the chat, not a shared .txt, from an Android media zip', () {
      final archive = Archive()
        ..add(ArchiveFile.bytes('notes.txt', utf8.encode('shopping list\n')))
        ..add(ArchiveFile.bytes('WhatsApp Chat with Fam.txt',
            utf8.encode('01/10/2026, 10:00 - A: hello there everyone\n')))
        ..add(ArchiveFile.bytes('PTT-20261001-WA0001.opus', [1, 2, 3]));
      final chat = parseWhatsAppExport(ZipEncoder().encode(archive),
          fileName: 'WhatsApp Chat with Fam.zip');
      expect(chat.groupName, 'Fam');
      expect(chat.messages.single.text, 'hello there everyone');
      expect(chat.mediaFileNames,
          containsAll(['notes.txt', 'PTT-20261001-WA0001.opus']));
    });

    test('reads a zip from disk without loading the media', () {
      final dir = Directory.systemTemp.createTempSync('wsi');
      final archive = Archive()
        ..add(ArchiveFile.bytes('_chat.txt',
            utf8.encode('[01/10/2026, 10:00:00] A: hello there everyone\n')))
        ..add(ArchiveFile.bytes('00000004-VIDEO.mp4', List.filled(1 << 20, 7)));
      final path = '${dir.path}/WhatsApp Chat - Fam.zip';
      File(path).writeAsBytesSync(ZipEncoder().encode(archive));
      final chat = parseWhatsAppExportFile(path);
      expect(chat.groupName, 'Fam');
      expect(chat.messages.single.text, 'hello there everyone');
      dir.deleteSync(recursive: true);
    });

    test('extracts only the chat text from a zip', () {
      final archive = Archive()
        ..add(ArchiveFile.bytes('_chat.txt',
            utf8.encode('[01/10/2026, 10:00:00] A: hello there everyone\n')))
        ..add(ArchiveFile.bytes('00000004-VIDEO.mp4', [1, 2, 3]));
      expect(exportChatText(ZipEncoder().encode(archive)),
          '[01/10/2026, 10:00:00] A: hello there everyone\n');
      expect(exportChatText(utf8.encode('plain')), 'plain');
    });

    test('rejects files that are not exports', () {
      expect(() => parseWhatsAppExport(utf8.encode('hello\nworld')),
          throwsA(isA<ExportFormatException>()));
    });
  });
}
