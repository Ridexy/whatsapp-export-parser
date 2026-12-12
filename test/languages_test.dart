import 'package:test/test.dart';
import 'package:whatsapp_export_parser/whatsapp_export_parser.dart';

/// How each language's phone writes WhatsApp's own notices into an export.
class _Lang {
  const _Lang({
    required this.media,
    required this.deleted,
    required this.edited,
    required this.iosImage,
    required this.attached,
    required this.androidBetween,
    required this.fileName,
  });
  final String media; // Android "<Media omitted>"
  final String deleted;
  final String edited; // suffix on an edited message
  final String iosImage;
  final String attached; // Android "(file attached)"
  final String androidBetween; // between date and time
  final String fileName; // Android export file name for "Lagos Crew"
}

const _langs = {
  'en': _Lang(
    media: '<Media omitted>',
    deleted: 'This message was deleted',
    edited: '<This message was edited>',
    iosImage: 'image omitted',
    attached: '(file attached)',
    androidBetween: ', ',
    fileName: 'WhatsApp Chat with Lagos Crew.txt',
  ),
  'fr': _Lang(
    media: '<Médias omis>',
    deleted: 'Ce message a été supprimé',
    edited: '<Ce message a été modifié>',
    iosImage: 'image absente',
    attached: '(fichier joint)',
    androidBetween: ' à ',
    fileName: 'Discussion WhatsApp avec Lagos Crew.txt',
  ),
  'pt': _Lang(
    media: '<Mídia oculta>',
    deleted: 'Mensagem apagada',
    edited: '<Mensagem editada>',
    iosImage: 'imagem ocultada',
    attached: '(arquivo anexado)',
    androidBetween: ' ',
    fileName: 'Conversa do WhatsApp com Lagos Crew.txt',
  ),
  'es': _Lang(
    media: '<Multimedia omitido>',
    deleted: 'Se eliminó este mensaje.',
    edited: '<Se editó este mensaje.>',
    iosImage: 'imagen omitida',
    attached: '(archivo adjunto)',
    androidBetween: ', ',
    fileName: 'Chat de WhatsApp con Lagos Crew.txt',
  ),
  'tr': _Lang(
    media: '<Medya dahil edilmedi>',
    deleted: 'Bu mesaj silindi',
    edited: '<Bu mesaj düzenlendi>',
    iosImage: 'görüntü dahil edilmedi',
    attached: '(dosya ekli)',
    androidBetween: ' ',
    fileName: 'Lagos Crew ile WhatsApp Sohbeti.txt',
  ),
};

const _people = ['Kemi', 'Tunde', 'Bisi', 'Amaka', 'Dayo'];

/// The same made-up group chat, as an Android phone in [l]'s language
/// would export it. Typed messages are identical; WhatsApp's own notices
/// differ.
String _androidExport(_Lang l) {
  final b = StringBuffer();
  var t = DateTime.utc(2026, 8, 1, 8);
  String header(DateTime t) {
    final d = '${t.day.toString().padLeft(2, '0')}/'
        '${t.month.toString().padLeft(2, '0')}/${t.year}';
    final h = '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
    return '$d${l.androidBetween}$h - ';
  }

  for (var i = 0; i < 400; i++) {
    t = t.add(const Duration(hours: 7, minutes: 13));
    final who = _people[(i * 7 + i ~/ 5) % _people.length];
    final String text;
    switch (i % 9) {
      case 0:
        text = l.media;
      case 1:
        text = l.deleted;
      case 2:
        text =
            'IMG-2026${i.toString().padLeft(4, '0')}-WA0001.jpg ${l.attached}';
      case 3:
        text = 'Okay so message number $i is about the jollof ${l.edited}';
      default:
        text = '$who says message number $i about the weekend plan '
            '${i % 4 == 0 ? 'haha' : ''}';
    }
    b.writeln('${header(t)}$who: $text');
  }
  return b.toString();
}

void main() {
  group('reads exports from phones in other languages', () {
    for (final MapEntry(key: code, value: l) in _langs.entries) {
      test('$code: placeholders, deletions, edits and attachments', () {
        final chat = parseWhatsAppText(_androidExport(l));
        expect(chat.unparsedLines, 0);
        expect(chat.messages, hasLength(400));
        final kinds = [for (final m in chat.messages.take(4)) m.kind];
        expect(kinds, [
          MessageKind.mediaOmitted,
          MessageKind.deleted,
          MessageKind.image,
          MessageKind.text,
        ]);
        final edited = chat.messages[3];
        expect(edited.edited, isTrue);
        expect(edited.text, 'Okay so message number 3 is about the jollof');
        expect(chat.members, hasLength(5));
      });

      test('$code: group name from the export file name', () {
        expect(groupNameFromFileName(l.fileName), 'Lagos Crew');
      });

      test('$code: iOS media placeholder, with and without a caption', () {
        final chat = parseWhatsAppText(
          '[01/08/2026, 10:00:00] Kemi: ‎${l.iosImage}\n'
          '[01/08/2026, 10:01:00] Kemi: look at this one ‎${l.iosImage}\n',
        );
        expect(
            chat.messages.map((m) => m.kind), everyElement(MessageKind.image));
      });
    }

    test('Turkish dotted dates and Spanish p. m. times', () {
      final tr = parseWhatsAppText(
          '17.11.2026 18:37 - Kemi: Merhaba nasılsınız bugün\n');
      expect(tr.messages.single.timestamp, DateTime.utc(2026, 11, 17, 18, 37));
      final es = parseWhatsAppText(
          '17/11/26, 6:37 p. m. - Kemi: Hola a todos los amigos\n');
      expect(es.messages.single.timestamp, DateTime.utc(2026, 11, 17, 18, 37));
    });

    test('Portuguese "às" and French "à" between date and time', () {
      final pt = parseWhatsAppText(
          '17/11/2026 às 18:37 - Kemi: Olá pessoal tudo bem\n');
      expect(pt.messages.single.sender, 'Kemi');
      final fr = parseWhatsAppText(
          '[17/11/2026 à 18:37:05] Kemi: Salut tout le monde\n');
      expect(
          fr.messages.single.timestamp, DateTime.utc(2026, 11, 17, 18, 37, 5));
    });

    test('a typed message in angle brackets with numbers is still text', () {
      final chat = parseWhatsAppText('01/08/2026, 10:00 - Kemi: <3 you all>\n');
      expect(chat.messages.single.kind, MessageKind.text);
    });
  });
}
