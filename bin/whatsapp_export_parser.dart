// Command-line front end for whatsapp_export_parser.
//
//   dart pub global activate whatsapp_export_parser
//   whatsapp_export_parser "WhatsApp Chat with Lagos Crew.zip"
//   whatsapp_export_parser chat.txt --json > messages.json
//   whatsapp_export_parser chat.txt --csv > messages.csv
//
// Everything runs locally. Nothing is uploaded.
import 'dart:convert';
import 'dart:io';

import 'package:whatsapp_export_parser/io.dart';
import 'package:whatsapp_export_parser/whatsapp_export_parser.dart';

const _usage = '''
Parse a WhatsApp chat export (.txt or .zip) and print a summary, JSON or CSV.

Usage: whatsapp_export_parser <export.txt|export.zip> [options]

Options
  --json          Print every message as JSON
  --csv           Print every message as CSV
  --date-order    dmy, mdy or ymd, used only when the dates are ambiguous
  --no-names      Leave member names out of the summary (safe to share)
  -h, --help      Show this help

Turn your group chat into a daily "who sent it?" quiz: https://whosentit.com.ng
''';

void main(List<String> args) {
  if (args.isEmpty || args.contains('-h') || args.contains('--help')) {
    stdout.write(_usage);
    exitCode = args.isEmpty ? 64 : 0;
    return;
  }
  final files = args.where((a) => !a.startsWith('--')).toList();
  if (files.length != 1) {
    stderr.writeln('Give exactly one export file.\n');
    stderr.write(_usage);
    exitCode = 64;
    return;
  }
  DateOrder? hint;
  final orderArg = args.indexOf('--date-order');
  if (orderArg != -1) {
    final value = orderArg + 1 < args.length ? args[orderArg + 1] : '';
    hint = DateOrder.values.where((o) => o.name == value).firstOrNull;
    if (hint == null) {
      stderr.writeln('--date-order must be dmy, mdy or ymd');
      exitCode = 64;
      return;
    }
    files.remove(value);
  }

  final path = files.single;
  if (!File(path).existsSync()) {
    stderr.writeln('No such file: $path');
    exitCode = 66;
    return;
  }

  final ParsedChat chat;
  try {
    chat = parseWhatsAppExportFile(path, dateOrderHint: hint);
  } on ExportFormatException catch (e) {
    stderr.writeln('Could not read this export: ${e.message}');
    exitCode = 65;
    return;
  }

  if (args.contains('--json')) {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert({
      'groupName': chat.groupName,
      'platform': chat.platform.name,
      'dateOrder': chat.dateOrder.name,
      'members': [
        for (final m in chat.members)
          {'name': m.name, 'messages': m.messageCount}
      ],
      'messages': [for (final m in chat.messages) messageToJson(m)],
    }));
    return;
  }
  if (args.contains('--csv')) {
    final out = StringBuffer('index,timestamp,sender,kind,edited,text\n');
    for (final m in chat.messages) {
      out.writeln([
        m.index,
        _iso(m.timestamp),
        _csv(m.sender ?? ''),
        m.kind.name,
        m.edited,
        _csv(m.text),
      ].join(','));
    }
    stdout.write(out);
    return;
  }
  stdout.write(summary(chat, names: !args.contains('--no-names')));
}

/// One message as a JSON-friendly map. The timestamp is the wall-clock time
/// written in the export, with no time zone.
Map<String, Object?> messageToJson(ChatMessage m) => {
      'index': m.index,
      'timestamp': _iso(m.timestamp),
      'sender': m.sender,
      'kind': m.kind.name,
      'text': m.text,
      if (m.edited) 'edited': true,
    };

String summary(ParsedChat chat, {bool names = true}) {
  final b = StringBuffer();
  final kinds = <MessageKind, int>{};
  final hours = List.filled(24, 0);
  final weekdays = List.filled(7, 0);
  for (final m in chat.messages) {
    kinds[m.kind] = (kinds[m.kind] ?? 0) + 1;
    if (m.isSystem) continue;
    hours[m.timestamp.hour]++;
    weekdays[m.timestamp.weekday - 1]++;
  }
  int peak(List<int> xs) => xs.indexOf(xs.reduce((a, c) => a > c ? a : c));
  const days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];
  final sent = chat.messages.where((m) => !m.isSystem).length;

  b.writeln();
  b.writeln(
      'Chat:       ${names ? (chat.groupName ?? '(name not in file name)') : '(hidden)'}');
  b.writeln(
      'Exported:   ${chat.platform.name}, dates read as ${chat.dateOrder.name}');
  if (chat.messages.isNotEmpty) {
    b.writeln(
        'Covers:     ${_day(chat.firstTimestamp!)} to ${_day(chat.lastTimestamp!)}');
  }
  b.writeln('Messages:   ${chat.messages.length} ($sent from members, '
      '${kinds[MessageKind.system] ?? 0} system notices)');
  b.writeln('Members:    ${chat.members.length}');
  final sortedKinds = kinds.entries
      .where((e) => e.key != MessageKind.system)
      .toList()
    ..sort((a, c) => c.value.compareTo(a.value));
  b.writeln(
      'Kinds:      ${sortedKinds.map((e) => '${e.key.name} ${e.value}').join(', ')}');
  if (sent > 0) {
    b.writeln('Busiest:    ${days[peak(weekdays)]}s, around '
        '${peak(hours).toString().padLeft(2, '0')}:00');
  }
  if (chat.unparsedLines > 0) {
    b.writeln(
        'Warning:    ${chat.unparsedLines} lines before the first message were skipped');
  }
  if (names && chat.members.isNotEmpty) {
    b.writeln();
    b.writeln('Most active');
    final top = chat.members.take(10).toList();
    final width = top.map((m) => m.name.length).reduce((a, c) => a > c ? a : c);
    for (final m in top) {
      final pct = sent == 0 ? 0 : m.messageCount * 100 / sent;
      b.writeln(
          '  ${m.name.padRight(width)}  ${m.messageCount.toString().padLeft(6)}  '
          '${pct.toStringAsFixed(1).padLeft(5)}%');
    }
    if (chat.members.length > 10) {
      b.writeln('  … and ${chat.members.length - 10} more');
    }
  }
  b.writeln();
  b.writeln('Play "who sent it?" with this chat: https://whosentit.com.ng');
  return b.toString();
}

String _two(int n) => n.toString().padLeft(2, '0');
String _day(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';
String _iso(DateTime t) =>
    '${_day(t)}T${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
String _csv(String s) =>
    RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
