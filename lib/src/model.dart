/// What a single line in an export represents once classified.
enum MessageKind {
  text,
  image,
  video,

  /// A voice note or audio file. Only identifiable on iOS exports or on
  /// exports that include media; Android text-only exports collapse every
  /// attachment into [mediaOmitted].
  audio,
  sticker,
  gif,
  document,
  contact,
  location,
  poll,

  /// An attachment whose type the export does not say (Android
  /// `<Media omitted>`, view-once placeholders, `null`).
  mediaOmitted,
  deleted,

  /// "Waiting for this message": the exporting phone never decrypted it.
  /// Other members' phones usually have the real text, so leave these out
  /// of anything that analyses message content.
  unavailable,

  /// Encryption notices, joins, leaves, subject changes and similar.
  system,
}

extension MessageKindX on MessageKind {
  bool get isMedia => switch (this) {
        MessageKind.image ||
        MessageKind.video ||
        MessageKind.audio ||
        MessageKind.sticker ||
        MessageKind.gif ||
        MessageKind.document ||
        MessageKind.mediaOmitted =>
          true,
        _ => false,
      };
}

/// How the day and month are ordered in the export's dates.
enum DateOrder { dmy, mdy, ymd }

/// Which app produced the export. Detected from the line format.
enum ExportPlatform { ios, android, unknown }

class ChatMessage {
  const ChatMessage({
    required this.index,
    required this.timestamp,
    required this.sender,
    required this.text,
    required this.kind,
    this.edited = false,
  });

  /// Position in the export, starting at 0.
  final int index;

  /// Wall-clock time exactly as written in the export.
  ///
  /// Exports carry no time zone, so this is stored as a "floating" time in a
  /// UTC [DateTime] purely to get DST-free arithmetic. It is NOT a UTC
  /// instant: two members in different time zones see different values for
  /// the same message.
  final DateTime timestamp;

  /// The sender as named on the exporting phone (contact name, profile name
  /// or phone number). Differs between phones for the same person. `null`
  /// for system messages.
  final String? sender;

  /// Message text with the export's direction marks and the
  /// `<This message was edited>` suffix removed. For media this is the
  /// placeholder (plus any caption).
  final String text;
  final MessageKind kind;
  final bool edited;

  bool get isSystem => kind == MessageKind.system;

  @override
  String toString() => '[$timestamp] $sender (${kind.name}): $text';
}

class Member {
  const Member(this.name, this.messageCount);

  final String name;
  final int messageCount;

  @override
  String toString() => '$name ($messageCount)';
}

class ParsedChat {
  const ParsedChat({
    required this.groupName,
    required this.messages,
    required this.members,
    required this.dateOrder,
    required this.platform,
    required this.unparsedLines,
    this.mediaFileNames = const [],
  });

  /// From the export file name ("WhatsApp Chat with X" / "WhatsApp Chat - X").
  /// `null` when the file name is not WhatsApp's default.
  final String? groupName;
  final List<ChatMessage> messages;

  /// Everyone who sent at least one non-system message, most active first.
  final List<Member> members;
  final DateOrder dateOrder;
  final ExportPlatform platform;

  /// Non-empty lines before the first message header. Should be 0 for a
  /// clean export; anything else is worth logging (without the content).
  final int unparsedLines;

  /// Attachment file names when the export was a zip with media.
  final List<String> mediaFileNames;

  bool get isGroup => members.length >= 3;

  DateTime? get firstTimestamp =>
      messages.isEmpty ? null : messages.first.timestamp;
  DateTime? get lastTimestamp =>
      messages.isEmpty ? null : messages.last.timestamp;
}

class ExportFormatException implements Exception {
  ExportFormatException(this.message);
  final String message;

  @override
  String toString() => 'ExportFormatException: $message';
}
