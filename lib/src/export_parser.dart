import 'dart:convert';

import 'package:archive/archive.dart';

import 'model.dart';
import 'message_classifier.dart';

// Date: 31/10/2026, 10/31/26, 31.10.26, 2026-10-31 ...
const _date = r'(\d{1,4})[./-](\d{1,2})[./-](\d{1,4})';
// Time: 14:05, 14:05:12, 2:05 PM, 2:05:12 PM (narrow no-break space),
// 14.05 (some locales), "a. m." (Spanish).
const _time = r'(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?'
    r'(?:\s*([AaPp])\.?\s?[Mm]\.?)?';

// Between date and time: ", " (English, Spanish), a space (Portuguese,
// Turkish), or a word: "31/10/2026 à 14:05" (French), "às" (Portuguese).
const _between = r'(?:,?\s+(?:à|às|a las|um)\s+|,?\s+)';

/// iOS: `[31/10/2026, 14:05:12] Name: text`
final RegExp _iosHeader = RegExp('^\\[$_date$_between$_time\\]\\s?(.*)\$');

/// Android: `31/10/2026, 14:05 - Name: text`
final RegExp _androidHeader = RegExp('^$_date$_between$_time\\s+-\\s(.*)\$');

final RegExp _leadingMarks = RegExp('^[\u200e\u200f\ufeff]+');

class _RawHeader {
  _RawHeader(this.match, this.platform);
  final RegExpMatch match;
  final ExportPlatform platform;
  final List<String> continuation = [];

  String group(int i) => match.group(i) ?? '';
  String get rest => match.group(8) ?? '';
}

/// Parses a WhatsApp export as shared to the app: either the `.txt` itself
/// or the `.zip` that iOS (and Android "with media") produce.
///
/// Pure and synchronous so the app can run it with `Isolate.run`.
ParsedChat parseWhatsAppExport(
  List<int> bytes, {
  String? fileName,
  DateOrder? dateOrderHint,
}) {
  if (isZip(bytes)) {
    return parseWhatsAppArchive(ZipDecoder().decodeBytes(bytes),
        fileName: fileName, dateOrderHint: dateOrderHint);
  }
  return _parse(bytes, const [], fileName, dateOrderHint);
}

/// Parses an already-opened export zip. Only the chat text entry is read,
/// so a zip opened from a file stream never loads its media into memory.
ParsedChat parseWhatsAppArchive(
  Archive archive, {
  String? fileName,
  DateOrder? dateOrderHint,
}) {
  final files = archive.files
      .where((f) => f.isFile && !f.name.startsWith('__MACOSX'))
      .toList();
  final chat = _chatEntry(files);
  final media = [
    for (final f in files)
      if (f != chat) _baseName(f.name),
  ];
  return _parse(chat.content, media, fileName, dateOrderHint);
}

/// The chat text of an export (`.txt`, or the chat file inside a `.zip`),
/// without any media. Handy for storing a chat without its attachments.
String exportChatText(List<int> bytes) {
  if (!isZip(bytes)) return utf8.decode(bytes, allowMalformed: true);
  final files = ZipDecoder()
      .decodeBytes(bytes)
      .files
      .where((f) => f.isFile && !f.name.startsWith('__MACOSX'))
      .toList();
  final chat = _chatEntry(files);
  return utf8.decode(chat.content, allowMalformed: true);
}

ArchiveFile _chatEntry(List<ArchiveFile> files) {
  // iOS: `_chat.txt`. Android with media: `WhatsApp Chat with X.txt` next
  // to the attachments, which can include .txt documents people shared.
  final texts =
      files.where((f) => f.name.toLowerCase().endsWith('.txt')).toList();
  final chat = texts
          .where((f) => _baseName(f.name) == '_chat.txt')
          .firstOrNull ??
      texts.where((f) => groupNameFromFileName(f.name) != null).firstOrNull ??
      (texts..sort((a, b) => b.size.compareTo(a.size))).firstOrNull;
  if (chat == null) {
    throw ExportFormatException('The zip does not contain a chat .txt file');
  }
  return chat;
}

ParsedChat _parse(List<int> textBytes, List<String> media, String? fileName,
    DateOrder? dateOrderHint) {
  final text = utf8.decode(textBytes, allowMalformed: true);
  final chat = parseWhatsAppText(
    text,
    groupName: fileName == null ? null : groupNameFromFileName(fileName),
    dateOrderHint: dateOrderHint,
  );
  return ParsedChat(
    groupName: chat.groupName,
    messages: chat.messages,
    members: chat.members,
    dateOrder: chat.dateOrder,
    platform: chat.platform,
    unparsedLines: chat.unparsedLines,
    mediaFileNames: media,
  );
}

/// Parses the text of `_chat.txt` / `WhatsApp Chat with X.txt`.
///
/// [dateOrderHint] is only used when every date in the export is ambiguous
/// (day and month both <= 12) and chronology does not settle it. Pass the
/// phone's locale order; it defaults to day-first.
ParsedChat parseWhatsAppText(
  String text, {
  String? groupName,
  DateOrder? dateOrderHint,
}) {
  final lines = const LineSplitter().convert(text);
  final headers = <_RawHeader>[];
  var unparsed = 0;

  for (final rawLine in lines) {
    final line = rawLine.replaceFirst(_leadingMarks, '');
    final ios = _iosHeader.firstMatch(line);
    final android = ios == null ? _androidHeader.firstMatch(line) : null;
    final match = ios ?? android;
    if (match != null && _plausibleDate(match)) {
      headers.add(_RawHeader(
          match, ios != null ? ExportPlatform.ios : ExportPlatform.android));
    } else if (headers.isNotEmpty) {
      // Multi-line message: keep the original line, marks included.
      headers.last.continuation.add(rawLine);
    } else if (line.trim().isNotEmpty) {
      unparsed++;
    }
  }
  if (headers.isEmpty) {
    throw ExportFormatException('No WhatsApp messages found in this file');
  }

  final order = _decideDateOrder(headers, dateOrderHint ?? DateOrder.dmy);
  final normalizedGroup = groupName?.replaceAll(invisibleMarks, '').trim();
  final messages = <ChatMessage>[];
  for (final h in headers) {
    final timestamp = _timestamp(h, order);
    if (timestamp == null) {
      // Header-looking line that is not a valid date in the chosen order:
      // treat it as text belonging to the previous message.
      if (messages.isNotEmpty) {
        final prev = messages.removeLast();
        messages.add(ChatMessage(
          index: prev.index,
          timestamp: prev.timestamp,
          sender: prev.sender,
          text: [prev.text, h.match.group(0)!, ...h.continuation].join('\n'),
          kind: prev.kind,
          edited: prev.edited,
        ));
      }
      continue;
    }
    final body = [h.rest, ...h.continuation].join('\n');
    messages
        .add(_buildMessage(messages.length, timestamp, body, normalizedGroup));
  }

  final counts = <String, int>{};
  for (final m in messages) {
    if (m.sender != null) counts[m.sender!] = (counts[m.sender!] ?? 0) + 1;
  }
  final members = [for (final e in counts.entries) Member(e.key, e.value)]
    ..sort((a, b) => b.messageCount != a.messageCount
        ? b.messageCount.compareTo(a.messageCount)
        : a.name.compareTo(b.name));

  final iosCount =
      headers.where((h) => h.platform == ExportPlatform.ios).length;
  return ParsedChat(
    groupName: normalizedGroup,
    messages: messages,
    members: members,
    dateOrder: order,
    platform: iosCount * 2 >= headers.length
        ? ExportPlatform.ios
        : ExportPlatform.android,
    unparsedLines: unparsed,
  );
}

ChatMessage _buildMessage(
    int index, DateTime timestamp, String body, String? groupName) {
  final sep = body.indexOf(': ');
  if (sep <= 0) {
    // "Tunde added Bola", encryption notice, subject change...
    return ChatMessage(
      index: index,
      timestamp: timestamp,
      sender: null,
      text: body.replaceAll(invisibleMarks, '').trim(),
      kind: MessageKind.system,
    );
  }
  final sender = body.substring(0, sep).replaceAll(invisibleMarks, '').trim();
  final classified = classifyMessageText(body.substring(sep + 2));
  final isSystem = classified.kind == MessageKind.system ||
      (groupName != null && sender == groupName) ||
      _looksLikeSystemNotice(sender);
  return ChatMessage(
    index: index,
    timestamp: timestamp,
    sender: isSystem ? null : sender,
    text: classified.text,
    kind: isSystem ? MessageKind.system : classified.kind,
    edited: classified.edited,
  );
}

/// Android notices such as `Tunde changed the subject from "A: B" to "C"`
/// contain ": " too, so a "sender" that reads like a sentence is not a person.
bool _looksLikeSystemNotice(String sender) =>
    sender.length > 60 ||
    sender.contains('"') ||
    sender.contains('\u201c') ||
    sender.contains(' changed the ') ||
    sender.contains(' changed this ') ||
    // French, Portuguese, Spanish, Turkish ("changed the subject" etc.)
    sender.contains(' a modifié ') ||
    sender.contains(' a changé ') ||
    sender.contains(' alterou ') ||
    sender.contains(' mudou ') ||
    sender.contains(' cambió ') ||
    sender.contains(' değiştirdi');

// WhatsApp's default export file names, by language:
//   WhatsApp Chat with Lagos Crew.txt / WhatsApp Chat - Lagos Crew.zip
//   Discussion WhatsApp avec Lagos Crew.txt     (French)
//   Conversa do WhatsApp com Lagos Crew.txt     (Portuguese)
//   Chat de WhatsApp con Lagos Crew.txt         (Spanish)
//   Lagos Crew ile WhatsApp Sohbeti.txt         (Turkish)
final List<RegExp> _exportFileNames = [
  RegExp(r'^WhatsApp Chat (?:with|-) (.+)$'),
  RegExp(r'^Discussion WhatsApp (?:avec|-) (.+)$'),
  RegExp(r'^Conversa do WhatsApp (?:com|-) (.+)$'),
  RegExp(r'^Chat de WhatsApp (?:con|-) (.+)$'),
  RegExp(r'^WhatsApp Sohbeti - (.+)$'),
  RegExp(r'^(.+) ile WhatsApp Sohbeti$'),
];

/// Group name from WhatsApp's default export file name (any of the
/// languages above), e.g. `WhatsApp Chat with Lagos Crew.txt` (Android) or
/// `WhatsApp Chat - Lagos Crew.zip` (iOS). Returns `null` otherwise.
String? groupNameFromFileName(String fileName) {
  final base = _baseName(fileName)
      .replaceFirst(RegExp(r'\.(?:txt|zip)$'), '')
      .replaceFirst(RegExp(r' \(\d+\)$'), '');
  for (final pattern in _exportFileNames) {
    final m = pattern.firstMatch(base);
    if (m != null) return m.group(1)!.replaceAll(invisibleMarks, '').trim();
  }
  return null;
}

/// Whether [b] starts with the zip file signature.
bool isZip(List<int> b) =>
    b.length > 4 &&
    b[0] == 0x50 &&
    b[1] == 0x4B &&
    b[2] == 0x03 &&
    b[3] == 0x04;

String baseName(String path) => _baseName(path);

String _baseName(String path) => path.split(RegExp(r'[/\\]')).last;

bool _plausibleDate(RegExpMatch m) {
  final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
  final c = int.parse(m.group(3)!);
  final h = int.parse(m.group(4)!), min = int.parse(m.group(5)!);
  if (b < 1 || h > 23 || min > 59) return false;
  if (m.group(1)!.length == 4) return b <= 12 && c >= 1 && c <= 31;
  return a >= 1 && a <= 31 && b <= 31 && (a <= 12 || b <= 12);
}

DateOrder _decideDateOrder(List<_RawHeader> headers, DateOrder hint) {
  if (headers.any((h) => h.group(1).length == 4)) return DateOrder.ymd;
  final firstOver12 = headers.any((h) => int.parse(h.group(1)) > 12);
  final secondOver12 = headers.any((h) => int.parse(h.group(2)) > 12);
  if (firstOver12 && !secondOver12) return DateOrder.dmy;
  if (secondOver12 && !firstOver12) return DateOrder.mdy;

  // Every date is ambiguous (only ever days 1-12): pick the order that keeps
  // the messages in chronological order.
  int inversions(DateOrder o) {
    var count = 0;
    DateTime? prev;
    for (final h in headers) {
      final t = _timestamp(h, o);
      if (t == null) {
        count += 1000;
        continue;
      }
      if (prev != null && t.isBefore(prev)) count++;
      prev = t;
    }
    return count;
  }

  final dmy = inversions(DateOrder.dmy), mdy = inversions(DateOrder.mdy);
  if (dmy == mdy) return hint;
  return dmy < mdy ? DateOrder.dmy : DateOrder.mdy;
}

DateTime? _timestamp(_RawHeader h, DateOrder order) {
  final a = int.parse(h.group(1)), b = int.parse(h.group(2));
  final c = int.parse(h.group(3));
  final (year, month, day) = switch (order) {
    DateOrder.dmy => (c, b, a),
    DateOrder.mdy => (c, a, b),
    DateOrder.ymd => (a, b, c),
  };
  final fullYear = year < 100 ? 2000 + year : year;
  var hour = int.parse(h.group(4));
  final minute = int.parse(h.group(5));
  final second = int.tryParse(h.group(6)) ?? 0;
  final ampm = h.group(7).toLowerCase();
  if (ampm.isNotEmpty) {
    if (hour < 1 || hour > 12) return null;
    if (ampm == 'a' && hour == 12) hour = 0;
    if (ampm == 'p' && hour != 12) hour += 12;
  }
  if (month < 1 || month > 12 || day < 1) return null;
  final t = DateTime.utc(fullYear, month, day, hour, minute, second);
  return t.day == day && t.month == month ? t : null;
}
