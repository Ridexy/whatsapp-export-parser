/// Parse WhatsApp chat exports (`.txt` or `.zip`, iPhone and Android, any
/// locale) into typed messages. Pure Dart: works in Flutter, on the server
/// and on the web. For reading straight from a file path, import
/// `package:whatsapp_export_parser/io.dart`.
library;

export 'src/model.dart';
export 'src/export_parser.dart'
    show
        exportChatText,
        groupNameFromFileName,
        isZip,
        parseWhatsAppArchive,
        parseWhatsAppExport,
        parseWhatsAppText;
