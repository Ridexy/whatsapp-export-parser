# whatsapp_export_parser

**Parse WhatsApp chat exports in Dart and Flutter.** Turn the `.txt` or `.zip` that WhatsApp's
*Export chat* button makes into typed messages, with sender, timestamp, text and message kind.
Works with exports from iPhone and Android, in many languages, with 12- or 24-hour clocks and any
date order.

It is the parser inside **[Who Sent It?](https://whosentit.com.ng)**, a free daily quiz game made
from your WhatsApp group chat: guess who sent each message, then compare scores. The chat is read
on the phone and never uploaded.
[Get it on Google Play](https://play.google.com/store/apps/details?id=com.whosentit.who_sent_it).

[![pub package](https://img.shields.io/pub/v/whatsapp_export_parser.svg)](https://pub.dev/packages/whatsapp_export_parser)
![license](https://img.shields.io/badge/license-MIT-blue)

## Features

- **Both platforms:** iOS (`[31/10/2026, 14:05:12] Name: text`) and Android
  (`31/10/2026, 14:05 - Name: text`) line formats, from a `.txt` or a `.zip` with or without media.
- **Any locale:** 12h and 24h clocks (including the narrow no-break space before AM/PM and
  Spanish `p. m.`), `/`, `.` and `-` separators, 2- and 4-digit years, year-first dates,
  Portuguese `às` and French `à` between date and time.
- **Date order detection:** day-first or month-first is worked out from any date part above 12,
  then from which reading keeps the messages in order, then from an optional locale hint.
- **Message kinds:** text, image, video, audio, sticker, GIF, document, contact, location, poll,
  media omitted, deleted, "waiting for this message" and system notices (joins, leaves, subject
  changes, encryption notices), with placeholders recognised in many languages.
- **Clean text:** multi-line messages joined, `<This message was edited>` removed and flagged,
  direction marks stripped.
- **Members** ranked by message count, and the **group name** read from the export file name.
- **Fast and private:** pure Dart with no Flutter dependency, so it runs in a background
  isolate. Zips are streamed and only the chat text is decompressed.

## Install

```bash
dart pub add whatsapp_export_parser
```

## Use it

```dart
import 'package:whatsapp_export_parser/whatsapp_export_parser.dart';

final chat = parseWhatsAppExport(bytes, fileName: 'WhatsApp Chat with Weekend Plans.zip');

print(chat.groupName);          // Weekend Plans
print(chat.platform);           // ExportPlatform.android
print(chat.members.first);      // Ada (4)

for (final m in chat.messages) {
  if (m.kind == MessageKind.text) print('${m.timestamp} ${m.sender}: ${m.text}');
}
```

In Flutter, parse off the UI thread:

```dart
final chat = await Isolate.run(() => parseWhatsAppExport(bytes, fileName: name));
```

From a file path (not on the web), `package:whatsapp_export_parser/io.dart` streams zips from
disk so a large export with media is never loaded into memory:

```dart
import 'package:whatsapp_export_parser/io.dart';

final chat = parseWhatsAppExportFile('/path/to/export.zip');
```

### API

| | |
|---|---|
| `parseWhatsAppExport(bytes, {fileName, dateOrderHint})` | Parse a `.txt` or `.zip` export from bytes |
| `parseWhatsAppText(text, {groupName, dateOrderHint})` | Parse chat text you already have |
| `parseWhatsAppArchive(archive, ...)` | Parse an opened `package:archive` zip |
| `parseWhatsAppExportFile(path, ...)` | Parse from disk, streaming zips (`io.dart`) |
| `exportChatText(bytes)` | Just the chat text from a `.txt` or `.zip`, without media |
| `groupNameFromFileName(name)` | `"WhatsApp Chat with Lagos Crew.txt"` → `"Lagos Crew"` |
| `ParsedChat` | `messages`, `members`, `groupName`, `platform`, `dateOrder`, `unparsedLines`, `mediaFileNames` |
| `ChatMessage` | `index`, `timestamp`, `sender`, `text`, `kind`, `edited` |

Timestamps are the wall-clock time written in the export. Exports carry no time zone, so they
are stored as floating times in a UTC `DateTime` for DST-free arithmetic.

## Command line

```bash
dart pub global activate whatsapp_export_parser
whatsapp_export_parser "WhatsApp Chat with Weekend Plans.txt"
```

```text

Chat:       Weekend Plans
Exported:   android, dates read as dmy
Covers:     2026-11-12 to 2026-11-13
Messages:   13 (11 from members, 2 system notices)
Members:    4
Kinds:      text 7, mediaOmitted 1, deleted 1, poll 1, location 1
Busiest:    Thursdays, around 09:00

Most active
  Ada         4   36.4%
  Bisi        3   27.3%
  Tunde       3   27.3%
  Chidi       1    9.1%

Play "who sent it?" with this chat: https://whosentit.com.ng
```

`--json` and `--csv` print every message, and `--no-names` gives a summary that is safe to share.

## How to export a WhatsApp chat

Open the chat, then tap the group name (iPhone) or the ⋮ menu → *More* (Android), choose
**Export chat**, and pick *Without media* for a small file.

## Turn your group chat into a game

[Who Sent It?](https://whosentit.com.ng) uses this parser to build a daily quiz from your group's
messages. Everyone in the group gets the same questions, and the chat never leaves the phone.

## Contributing

Exports differ by phone, app version and language. If a chat doesn't parse, open an issue with
the **format** of a few lines: replace the names and text, and keep the dates, times and
punctuation exactly as they are. Please don't share real chats.

## License

[MIT](LICENSE)
