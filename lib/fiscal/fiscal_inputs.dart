import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'nfce_rj.dart';
import 'pdf_adapter.dart';
import 'pdf_diag.dart';

/// No network call occurs during capture or validation.
class FiscalQrGate {
  bool _accepted = false;
  NfceQrRj? accept(Iterable<String?> values) {
    if (_accepted) return null;
    final valid = <Uri, NfceQrRj>{};
    for (final raw in values) {
      if (raw == null) continue;
      try {
        final qr = NfceQrRj.parse(raw);
        if (qr.environment == 1) valid[qr.url] = qr;
      } on FormatException {
        // Unsupported codes are ignored, never forwarded to a browser.
      }
    }
    if (valid.length != 1) return null;
    _accepted = true;
    return valid.values.single;
  }
}

class OfficialFiscalConsultation {
  final Future<bool> Function(Uri) _launch;
  OfficialFiscalConsultation({Future<bool> Function(Uri)? launch})
      : _launch = launch ?? _external;
  static Future<bool> _external(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  /// Call only after explicit confirmation. Opening is not fiscal authentication.
  Future<bool> open(NfceQrRj qr) async {
    final validated = NfceQrRj.parse(qr.url.toString());
    if (validated.environment != 1) {
      throw const FormatException('AMBIENTE_NAO_PRODUTIVO');
    }
    return _launch(validated.url);
  }
}

class FiscalPdfSelection {
  final int size;
  final Stream<List<int>> Function() open;
  const FiscalPdfSelection({required this.size, required this.open});
}

class FiscalPdfImport {
  final Future<FiscalPdfSelection?> Function() _pick;
  final Future<FiscalReceiptCandidate> Function(Uint8List) _read;
  bool _busy = false;
  FiscalPdfImport({Future<FiscalPdfSelection?> Function()? pick,
      Future<FiscalReceiptCandidate> Function(Uint8List)? read})
      : _pick = pick ?? _nativePick,
        _read = read ?? LocalFiscalPdfReader().read;

  static Future<FiscalPdfSelection?> _nativePick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['pdf'],
      allowMultiple: false, withData: false, withReadStream: true,
    );
    if (result == null) return null;
    final selected = result.files.single;
    final stream = selected.readStream;
    final path = selected.path;
    if (stream == null && path == null) {
      throw const FormatException('PDF_ARQUIVO_INACESSIVEL');
    }
    return FiscalPdfSelection(size: selected.size,
      open: () => stream ?? File(path!).openRead());
  }

  Future<FiscalReceiptCandidate?> select() async {
    if (_busy) throw StateError('IMPORTACAO_FISCAL_EM_ANDAMENTO');
    _busy = true;
    var stage = 'PICK';
    FiscalPdfDiag.mark('BEGIN');
    try {
      final selected = await _pick();
      if (selected == null) {
        FiscalPdfDiag.mark('CANCEL');
        return null;
      }
      FiscalPdfDiag.mark('PICK_OK', {'declared_bytes': selected.size});
      stage = 'READ_STREAM';
      if (selected.size < 5 || selected.size > LocalFiscalPdfReader.maxBytes) {
        throw const FormatException('PDF_TAMANHO_INVALIDO');
      }
      final bytes = BytesBuilder(copy: true);
      await for (final chunk in selected.open()) {
        if (chunk.length > LocalFiscalPdfReader.maxBytes - bytes.length) {
          throw const FormatException('PDF_TAMANHO_EXCEDIDO');
        }
        bytes.add(chunk);
      }
      FiscalPdfDiag.mark('STREAM_DONE', {'read_bytes': bytes.length});
      if (bytes.length != selected.size) {
        throw const FormatException('PDF_TAMANHO_DIVERGENTE');
      }
      stage = 'ADAPTER';
      final result = await _read(bytes.takeBytes());
      FiscalPdfDiag.mark('IMPORT_OK', {'items': result.items.length, 'issues': result.issues.length});
      return result;
    } catch (error) {
      FiscalPdfDiag.failure(stage, error);
      rethrow;
    } finally {
      _busy = false;
    }
  }
}
