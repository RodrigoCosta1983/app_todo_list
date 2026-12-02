// HML-only PDF diagnostics. Never log document text, paths or exception messages.
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class FiscalPdfDiag {
  static const _known = <String>{
    'PDF_TAMANHO_EXCEDIDO', 'PDF_CABECALHO_INVALIDO',
    'PDF_PAGINAS_INVALIDAS', 'PDF_PAGINAS_DIVERGENTES',
    'PDF_PAGINA_SEM_TEXTO', 'PDF_TEXTO_EXCEDIDO',
    'PDF_ARQUIVO_INACESSIVEL', 'PDF_TAMANHO_INVALIDO',
    'PDF_TAMANHO_DIVERGENTE', 'TEXTO_INVALIDO',
    'LAYOUT_INCOMPLETO_OU_NAO_SUPORTADO',
    'RESUMO_FISCAL_AUSENTE_OU_AMBIGUO', 'CONTAGEM_INVALIDA',
    'VALOR_INVALIDO', 'CENTAVOS_NAO_EXATOS',
    'QUANTIDADE_INVALIDA', 'ITEM_INVALIDO',
  };
  static void mark(String event, [Map<String, int> counts = const {}]) {
    final fields = counts.entries.map((e) => '${e.key}=${e.value}').join(' ');
    debugPrintSynchronously('F2PDF_DIAG $event $fields');
  }
  static void failure(String stage, Object error) {
    final String code;
    if (error is FormatException) {
      code = _known.contains(error.message) ? error.message : 'FORMAT_OTHER';
    } else if (error is MissingPluginException) {
      code = 'MISSING_PLUGIN';
    } else if (error is PlatformException) {
      code = 'PLATFORM_EXCEPTION';
    } else if (error is FileSystemException) {
      code = 'FILESYSTEM_EXCEPTION';
    } else if (error is StateError) {
      code = 'STATE_ERROR';
    } else {
      code = 'OTHER_EXCEPTION';
    }
    debugPrintSynchronously('F2PDF_DIAG FAIL stage=$stage code=$code');
  }
}
