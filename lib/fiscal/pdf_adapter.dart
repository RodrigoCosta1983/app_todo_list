import 'dart:io';
import 'dart:typed_data';
import 'package:read_pdf_text/read_pdf_text.dart';
import 'nfce_rj.dart';
import 'pdf_diag.dart';

/// Adaptador local candidato. Android/iOS: plugin nativo; sem rede ou gravação de listas.
class LocalFiscalPdfReader {
  static const maxBytes = 12 * 1024 * 1024;
  static const maxPages = 50;
  static const maxText = 2000000;
  final Future<int> Function(String) _count;
  final Future<List<String>> Function(String) _pages;
  final Directory _tempRoot;
  LocalFiscalPdfReader({Future<int> Function(String)? count,
    Future<List<String>> Function(String)? pages, Directory? tempRoot})
      : _count = count ?? ReadPdfText.getPDFlength,
        _pages = pages ?? ReadPdfText.getPDFtextPaginated,
        _tempRoot = tempRoot ?? Directory.systemTemp;
  Future<FiscalReceiptCandidate> read(Uint8List bytes) async {
    var stage = 'HEADER';
    try {
      FiscalPdfDiag.mark('ADAPTER_BEGIN', {'bytes': bytes.length});
      if (bytes.length > maxBytes) {
        throw const FormatException('PDF_TAMANHO_EXCEDIDO');
      }
      if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
        throw const FormatException('PDF_CABECALHO_INVALIDO');
      }
      final snapshot = Uint8List.fromList(bytes);
      stage = 'TEMP_DIR';
      final dir = await _tempRoot.createTemp('fiscal_');
      try {
        stage = 'TEMP_WRITE';
        final file = await File('${dir.path}${Platform.pathSeparator}input.pdf')
            .writeAsBytes(snapshot, flush: true);
        FiscalPdfDiag.mark('TEMP_WRITE_OK');
        stage = 'PAGE_COUNT';
        final count = await _count(file.path);
        FiscalPdfDiag.mark('PAGE_COUNT_OK', {'pages': count});
        if (count < 1 || count > maxPages) {
          throw const FormatException('PDF_PAGINAS_INVALIDAS');
        }
        stage = 'PAGE_TEXT';
        final pages = await _pages(file.path);
        FiscalPdfDiag.mark('PAGE_TEXT_OK', {'pages': pages.length});
        if (pages.length != count) {
          throw const FormatException('PDF_PAGINAS_DIVERGENTES');
        }
        final text = StringBuffer();
        stage = 'NORMALIZE';
        var index = 0;
        for (final page in pages) {
          FiscalPdfDiag.mark('PAGE_CHARS', {'page': ++index, 'chars': page.length, 'trimmed': page.trim().length});
          if (page.trim().isEmpty) {
            throw const FormatException('PDF_PAGINA_SEM_TEXTO');
          }
          text.writeln(page.replaceAll('\u00a0', ' ').replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
          if (text.length > maxText) {
            throw const FormatException('PDF_TEXTO_EXCEDIDO');
          }
        }
        stage = 'PARSE';
        FiscalPdfDiag.mark('PARSE_BEGIN', {'chars': text.length});
        final result = SefazRjPdfTextParser.parse(text.toString());
        FiscalPdfDiag.mark('PARSE_OK', {'items': result.items.length, 'declared': result.declaredCount, 'issues': result.issues.length});
        return result;
      } finally {
        try {
          await dir.delete(recursive: true);
          FiscalPdfDiag.mark('CLEANUP_OK');
        } catch (error) {
          FiscalPdfDiag.failure('CLEANUP', error);
          rethrow;
        }
      }
    } catch (error) {
      FiscalPdfDiag.failure(stage, error);
      rethrow;
    }
  }
}
