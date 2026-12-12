import 'model.dart';

/// Invisible direction and isolate marks WhatsApp sprinkles into exports
/// (LRM before placeholders on iOS, isolates around @mentions, BOM).
final RegExp invisibleMarks =
    RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069\ufeff]');

// WhatsApp writes its notices in the exporting phone's language. The
// English wording plus French, Portuguese (Brazil and Portugal), Spanish
// and Turkish; members of one group can have phones in different
// languages, so every export is checked against all of them.

final RegExp _editedSuffix = RegExp(
  r'\s*[\u200e\u200f]*<(?:This message was edited'
  r'|Ce message a été modifié|Mensagem editada|Esta mensagem foi editada'
  r'|Se editó este mensaje\.?|Mensaje editado|Bu mesaj düzenlendi)>\s*$',
  caseSensitive: false,
);

// "IMG-20261031-WA0003.jpg (file attached)", and in other languages
// "(fichier joint)", "(arquivo anexado)", "(archivo adjunto)",
// "(dosya ekli)"... (a file name and a short note, nothing else).
final RegExp _androidAttached =
    RegExp(r'^(\S+?)\.\w{2,5} \(file attached\)', caseSensitive: false);
final RegExp _androidAttachedAnyLanguage =
    RegExp(r'^(\S+?)\.\w{2,5} \([^()\d]{3,30}\)$');
final RegExp _iosAttached = RegExp(r'^<attached: ([^>]+)>');

/// iOS writes a captioned photo as "caption image omitted" in one message.
/// Android's without-media export drops the caption entirely, so the
/// caption must never become a question.
const _iosOmitted = <String, MessageKind>{
  'image omitted': MessageKind.image,
  'video omitted': MessageKind.video,
  'audio omitted': MessageKind.audio,
  'sticker omitted': MessageKind.sticker,
  'gif omitted': MessageKind.gif,
  'document omitted': MessageKind.document,
  'contact card omitted': MessageKind.contact,
  // French
  'image absente': MessageKind.image,
  'vidéo absente': MessageKind.video,
  'audio omis': MessageKind.audio,
  'autocollant omis': MessageKind.sticker,
  'gif retiré': MessageKind.gif,
  'document omis': MessageKind.document,
  'fiche contact omise': MessageKind.contact,
  // Portuguese
  'imagem ocultada': MessageKind.image,
  'imagem omitida': MessageKind.image,
  'vídeo omitido': MessageKind.video,
  'áudio ocultado': MessageKind.audio,
  'áudio omitido': MessageKind.audio,
  'figurinha omitida': MessageKind.sticker,
  'autocolante omitido': MessageKind.sticker,
  'gif omitido': MessageKind.gif,
  'documento omitido': MessageKind.document,
  'cartão de contato omitido': MessageKind.contact,
  // Spanish
  'imagen omitida': MessageKind.image,
  'video omitido': MessageKind.video,
  'audio omitido': MessageKind.audio,
  'sticker omitido': MessageKind.sticker,
  'documento omitido.': MessageKind.document,
  'tarjeta de contacto omitida': MessageKind.contact,
  // Turkish
  'görüntü dahil edilmedi': MessageKind.image,
  'video dahil edilmedi': MessageKind.video,
  'ses dahil edilmedi': MessageKind.audio,
  'çıkartma dahil edilmedi': MessageKind.sticker,
  'gif dahil edilmedi': MessageKind.gif,
  'belge dahil edilmedi': MessageKind.document,
  'kişi kartı dahil edilmedi': MessageKind.contact,
};

/// iOS writes a captioned photo as "caption image omitted" in one message.
/// Android's without-media export drops the caption entirely, so the
/// caption must never become a question.
final RegExp _iosCaptionedMedia = RegExp(
  '(?:^|\\s)(${_iosOmitted.keys.map(RegExp.escape).join('|')})\$',
  caseSensitive: false,
);

const _deleted = {
  'this message was deleted',
  'you deleted this message',
  // French
  'ce message a été supprimé',
  'vous avez supprimé ce message',
  // Portuguese
  'esta mensagem foi apagada',
  'mensagem apagada',
  'você apagou esta mensagem',
  'esta mensagem foi eliminada',
  'eliminou esta mensagem',
  // Spanish
  'se eliminó este mensaje',
  'eliminaste este mensaje',
  'este mensaje fue eliminado',
  // Turkish
  'bu mesaj silindi',
  'bu mesajı sildiniz',
};

const _deletedByAdmin = [
  'this message was deleted by ',
  'you deleted this message as admin',
  'ce message a été supprimé par ',
  'esta mensagem foi apagada por ',
  'este mensaje fue eliminado por ',
  'se eliminó este mensaje por ',
  'bu mesaj yönetici ',
];

const _waiting = [
  'waiting for this message',
  'en attente de ce message',
  'aguardando mensagem',
  'aguardando esta mensagem',
  'esperando el mensaje',
  'esperando este mensaje',
  'bu mesaj bekleniyor',
];

const _location = [
  'location: ',
  'live location shared',
  'position : ',
  'position: ',
  'localização: ',
  'localização em tempo real',
  'ubicación: ',
  'ubicación en tiempo real',
  'konum: ',
  'canlı konum',
];

const _poll = [
  'POLL:',
  'SONDAGE :',
  'SONDAGE:',
  'ENQUETE:',
  'ENCUESTA:',
  'ANKET:'
];

/// Android writes media as one placeholder in angle brackets:
/// `<Media omitted>`, `<Médias omis>`, `<Mídia oculta>`,
/// `<Multimedia omitido>`, `<Medya dahil edilmedi>`,
/// `<View once message omitted>`... A whole message that is a short phrase
/// in angle brackets is one of those.
final RegExp _bracketPlaceholder = RegExp(r'^<[^<>\d]{4,48}>$');

class ClassifiedText {
  const ClassifiedText(this.text, this.kind, {required this.edited});
  final String text;
  final MessageKind kind;
  final bool edited;
}

/// Classifies the text part of a message line (everything after `Name: `).
///
/// [raw] still contains any leading LRM: on iOS a leading LRM marks a
/// placeholder or system notice rather than something a person typed.
ClassifiedText classifyMessageText(String raw) {
  var edited = false;
  var text = raw;
  if (_editedSuffix.hasMatch(text)) {
    edited = true;
    text = text.replaceFirst(_editedSuffix, '');
  }
  final hadLeadingMark = text.startsWith('\u200e');
  final clean = text.replaceAll(invisibleMarks, '').trim();
  final firstLine = clean.split('\n').first.trim();
  final lower = firstLine.toLowerCase();

  MessageKind? kind;
  final bare =
      lower.endsWith('.') ? lower.substring(0, lower.length - 1) : lower;
  if (lower == 'null' || _bracketPlaceholder.hasMatch(firstLine)) {
    kind = MessageKind.mediaOmitted;
  } else if (_deleted.contains(bare) || _deletedByAdmin.any(lower.startsWith)) {
    // Includes "This message was deleted by admin <name>".
    kind = MessageKind.deleted;
  } else if (_waiting.any(lower.startsWith)) {
    kind = MessageKind.unavailable;
  } else if (_iosOmitted.containsKey(lower)) {
    kind = _iosOmitted[lower];
  } else if (lower.endsWith('document omitted') ||
      lower.endsWith('document omis') ||
      lower.endsWith('documento omitido') ||
      lower.endsWith('belge dahil edilmedi')) {
    // iOS: "Report.pdf \u2022 3 pages document omitted"
    kind = MessageKind.document;
  } else if (_iosAttached.firstMatch(firstLine) case final m?) {
    kind = _kindFromFileName(m.group(1)!);
  } else if ((_androidAttached.firstMatch(firstLine) ??
          _androidAttachedAnyLanguage.firstMatch(firstLine))
      case final m?) {
    kind = _kindFromFileName(m.group(1)!);
  } else if (_location.any(lower.startsWith)) {
    kind = MessageKind.location;
  } else if (_poll.any(firstLine.startsWith)) {
    kind = MessageKind.poll;
  } else if (_iosCaptionedMedia.firstMatch(clean) case final m?) {
    kind = _iosOmitted[m.group(1)!.toLowerCase()];
  } else if (hadLeadingMark) {
    // iOS writes group notices as "<Group name>: \u200eTunde added Bola".
    kind = MessageKind.system;
  }
  return ClassifiedText(clean, kind ?? MessageKind.text, edited: edited);
}

MessageKind _kindFromFileName(String name) {
  final upper = name.toUpperCase();
  // iOS: 00000012-PHOTO-2026-10-31-14-05-12.jpg; Android: IMG-20261031-WA0003
  if (upper.contains('PHOTO') || upper.startsWith('IMG-')) {
    return MessageKind.image;
  }
  if (upper.contains('VIDEO') || upper.startsWith('VID-')) {
    return MessageKind.video;
  }
  if (upper.contains('AUDIO') ||
      upper.startsWith('PTT-') ||
      upper.startsWith('AUD-')) {
    return MessageKind.audio;
  }
  if (upper.contains('STICKER') || upper.startsWith('STK-')) {
    return MessageKind.sticker;
  }
  if (upper.contains('GIF')) return MessageKind.gif;
  return MessageKind.document;
}
