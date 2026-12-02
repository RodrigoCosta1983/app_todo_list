import 'pdf_diag.dart';

/// Núcleo isolado F2. Não consulta rede, não usa armazenamento e não altera listas.
class NfceQrRj {
  final Uri url;
  final String accessKey;
  final int version;
  final int environment;
  const NfceQrRj._(this.url, this.accessKey, this.version, this.environment);

  /// Validação estrutural, não autenticação fiscal. Apenas emissão normal RJ.
  static NfceQrRj parse(String input) {
    final raw = input.trim();
    if (raw.length > 2048 || RegExp(r'[\x00-\x20\x7f\\]').hasMatch(raw)) {
      throw const FormatException('QR_INVALIDO');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' ||
        uri.host != 'consultadfe.fazenda.rj.gov.br' || uri.userInfo.isNotEmpty ||
        uri.hasPort || uri.hasFragment || uri.path != '/consultaNFCe/QRCode') {
      throw const FormatException('DESTINO_NAO_AUTORIZADO');
    }
    final params = uri.queryParametersAll;
    if (params.length != 1 || params['p']?.length != 1) {
      throw const FormatException('PARAMETROS_QR_INVALIDOS');
    }
    final parts = params['p']!.single.split('|');
    if (parts.length < 3) throw const FormatException('QR_INCOMPLETO');
    final key = parts[0];
    if (!RegExp(r'^[0-9]{44}$').hasMatch(key) ||
        key.substring(0, 2) != '33' || key.substring(20, 22) != '65') {
      throw const FormatException('CHAVE_NFCE_RJ_INVALIDA');
    }
    var sum = 0;
    var weight = 2;
    for (var i = 42; i >= 0; i--) {
      sum += int.parse(key[i]) * weight;
      weight = weight == 9 ? 2 : weight + 1;
    }
    final remainder = sum % 11;
    if (int.parse(key[43]) != (remainder < 2 ? 0 : 11 - remainder)) {
      throw const FormatException('DIGITO_VERIFICADOR_INVALIDO');
    }
    if (key[34] != '1') {
      throw const FormatException('TIPO_EMISSAO_AINDA_NAO_SUPORTADO');
    }
    if (parts[2] != '1' && parts[2] != '2') {
      throw const FormatException('AMBIENTE_INVALIDO');
    }
    switch (parts[1]) {
      case '2':
        if (parts.length != 5 ||
            !RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(parts[3]) ||
            !RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(parts[4])) {
          throw const FormatException('PARAMETROS_V2_INVALIDOS');
        }
        break;
      case '3':
        if (parts.length != 3) throw const FormatException('PARAMETROS_V3_INVALIDOS');
        break;
      default:
        throw const FormatException('VERSAO_NAO_SUPORTADA');
    }
    // Reconstroi a URL com destino fixo, sem encaminhar parametros extras.
    final safe = Uri.https('consultadfe.fazenda.rj.gov.br', '/consultaNFCe/QRCode', {'p': parts.join('|')});
    return NfceQrRj._(safe, key, int.parse(parts[1]), int.parse(parts[2]));
  }
}

/// Valores originais em decimal brasileiro, sem conversao para double.
class FiscalItem {
  final String description, code, quantity, unit, unitPrice, originalText;
  final BigInt totalCents;
  const FiscalItem({required this.description, required this.code,
    required this.quantity, required this.unit, required this.unitPrice,
    required this.totalCents, required this.originalText});
}

class FiscalReceiptCandidate {
  final List<FiscalItem> items;
  final int declaredCount;
  final BigInt grossCents, payableCents;
  final BigInt? discountCents;
  final List<String> issues;
  final String provenance = 'PDF_TEXT_SEFAZ_RJ';
  final bool fiscalAuthenticityVerified = false;
  FiscalReceiptCandidate._(List<FiscalItem> items, this.declaredCount,
      this.grossCents, this.discountCents, this.payableCents, List<String> issues)
      : items = List.unmodifiable(items), issues = List.unmodifiable(issues);
  BigInt get sumItemCents => items.fold(BigInt.zero, (sum, item) => sum + item.totalCents);
  bool get structurallyConsistent => issues.isEmpty;
}

class SefazRjPdfTextParser {
  static const _number = r'(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,[0-9]+)?';
  static const _gap = r'[ \t\n]+';
  static const _space = r'[ \t\n]*';
  static const _header = r'^[ \t]*(.+?)[ \t]+\(Código:[ \t]*([^\r\n()]+?)[ \t]*\)';
  static const _fields = 'Qtde\\.:$_space($_number)${_gap}UN:$_space'
      '(\\S+)${_gap}Vl\\. Unit\\.:$_space($_number)';
  static final _row = RegExp('$_header${_gap}Vl\\. Total$_gap$_fields'
      '$_gap($_number)[ \\t]*\$', multiLine: true);
  static final _rowTextOrder = RegExp('$_header$_gap$_fields${_gap}Vl\\. Total'
      '$_gap($_number)[ \\t]*\$', multiLine: true);

  // Observed PDFBox content-stream order: the summary value column appears
  // between a page-ending item header and its continuation. Only the complete,
  // unambiguous layout below is eligible; never pair arbitrary number lists.
  static final _detachedValues = RegExp(
      r'(?<=Vl\. Total)[ \t]*\n[ \t\n]*([0-9]{1,5})[ \t]*\n[ \t]*(' +
      _number + r')[ \t]*\n[ \t]*(' + _number + r')[ \t]*\n[ \t]*(' +
      _number + r')[ \t]*\n[ \t]*Valor pago R\$:[ \t]*\n[ \t]*(' +
      _number + r')[ \t]*\n[ \t]*(' + _number +
      r')[ \t]*\n[ \t\n]*(?=Qtde\.:)', multiLine: true);
  static final _detachedLabels = RegExp(
      r'^[ \t]*Qtd\. total de itens:[ \t]*\n[ \t]*Valor total R\$:[ \t]*\n'
      r'[ \t]*Descontos R\$:[ \t]*\n[ \t]*Valor a pagar R\$:[ \t]*\n'
      r'[ \t]*Forma de pagamento:[ \t]*\n[ \t]*[^\n:]+[ \t]*\n'
      r'[ \t]*Troco[ \t]*$', multiLine: true);

  // Android print: complete previous item, detached summary + tax column,
  // then next item. Tax has a distinct label after the payment labels.
  static const _taxLabel =
      r'Informação dos Tributos Totais Incidentes (Lei Federal 12.741/2012) R$';
  static final _androidValues = RegExp(
      '^[ \\t]*([0-9]{1,5})[ \\t]*\\n[ \\t]*($_number)[ \\t]*\\n'
      '[ \\t]*($_number)[ \\t]*\\n[ \\t]*($_number)[ \\t]*\\n'
      r'[ \t]*Valor pago R\$:[ \t]*\n'
      '[ \\t]*($_number)[ \\t]*\\n[ \\t]*($_number)[ \\t]*\\n'
      '[ \\t]*($_number)[ \\t]*\\n[ \\t\\n]*(?=$_header)',
      multiLine: true);
  static final _androidTax = RegExp(
      '^[ \\t\\n]*${RegExp.escape(_taxLabel)}[ \\t]*(?=\\n|\$)');

  static List<RegExpMatch> _summaryAdjacentRows(String text) =>
      <RegExpMatch>[..._row.allMatches(text), ..._rowTextOrder.allMatches(text)]
        ..sort((a, b) => a.start.compareTo(b.start));

  static String _restoreAndroidSummary(String text, RegExpMatch v,
      RegExpMatch l) {
    if (v.end >= l.start) {
      throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
    }
    final tax = _androidTax.firstMatch(text.substring(l.end));
    final before = _summaryAdjacentRows(text.substring(0, v.start));
    final between = _summaryAdjacentRows(text.substring(v.end, l.start));
    if (tax == null || before.isEmpty || between.isEmpty ||
        text.substring(before.last.end, v.start).trim().isNotEmpty ||
        between.first.start != 0 ||
        text.substring(v.end + between.last.end, l.start).trim().isNotEmpty ||
        ['Valor pago R\$:', 'Forma de pagamento:', 'Troco', _taxLabel]
            .any((label) => RegExp(RegExp.escape(label)).allMatches(text).length != 1) ||
        _cents(v[4]!) != _cents(v[5]!) || _cents(v[6]!) != BigInt.zero) {
      throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
    }
    // Validate cents of tax independently; never include it in the payable.
    _cents(v[7]!);
    final summary = 'Qtd. total de itens: ${v[1]}\n'
        'Valor total R\$: ${v[2]}\nDescontos R\$: ${v[3]}\n'
        'Valor a pagar R\$: ${v[4]}\n$_taxLabel ${v[7]}';
    FiscalPdfDiag.mark('PARSER_DETACHED_SUMMARY', {'blocks': 1});
    return text.replaceRange(l.start, l.end + tax.end, summary)
        .replaceRange(v.start, v.end, '\n');
  }

  static String _restoreDetachedSummary(String text) {
    final labels = _detachedLabels.allMatches(text).toList();
    final values = _detachedValues.allMatches(text).toList();
    final androidValues = _androidValues.allMatches(text).toList();
    if (androidValues.isNotEmpty) {
      if (labels.length != 1 || values.isNotEmpty || androidValues.length != 1) {
        throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
      }
      return _restoreAndroidSummary(text, androidValues.single, labels.single);
    }
    if (labels.isEmpty && values.isEmpty) return text;
    if (labels.length != 1 || values.length != 1 ||
        values.single.end >= labels.single.start ||
        _cents(values.single[4]!) != _cents(values.single[5]!) ||
        _cents(values.single[6]!) != BigInt.zero) {
      throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
    }
    final v = values.single;
    final l = labels.single;
    // Values are moved, not recomputed. Require reconciliation after parsing.
    final summary = 'Qtd. total de itens: ${v[1]}\n'
        'Valor total R\$: ${v[2]}\nDescontos R\$: ${v[3]}\n'
        'Valor a pagar R\$: ${v[4]}';
    FiscalPdfDiag.mark('PARSER_DETACHED_SUMMARY', {'blocks': 1});
    return text.replaceRange(l.start, l.end, summary)
        .replaceRange(v.start, v.end, '\n');
  }

  static BigInt _cents(String value) {
    if (!RegExp('^$_number\$').hasMatch(value)) throw const FormatException('VALOR_INVALIDO');
    final parts = value.replaceAll('.', '').split(',');
    final fraction = parts.length == 2 ? parts[1] : '';
    if (fraction.length > 2) throw const FormatException('CENTAVOS_NAO_EXATOS');
    return BigInt.parse(parts[0]) * BigInt.from(100) + BigInt.parse(fraction.padRight(2, '0'));
  }

  static String? _single(String input, String label, {bool optional = false}) {
    final labels = RegExp(RegExp.escape(label)).allMatches(input).length;
    if (optional && labels == 0) return null;
    final matches = RegExp('^[ \\t]*${RegExp.escape(label)}[ \\t\\n]*($_number)[ \\t]*\$', multiLine: true).allMatches(input).toList();
    if (labels != 1 || matches.length != 1) throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
    return matches.single[1];
  }

  /// Entrada: texto layout extraido localmente, não os bytes do PDF.
  /// Somente o layout de consulta simplificada RJ observado. Não adivinha linhas.
  static FiscalReceiptCandidate parse(String input) {
    if (input.isEmpty || input.length > 2000000) throw const FormatException('TEXTO_INVALIDO');
    final source = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
        .replaceAll('\f', '\n').replaceAll('\u00a0', ' ');
    // Check summary label uniqueness before any reordering.
    for (final label in ['Qtd. total de itens:', 'Valor total R\$:',
        'Descontos R\$:', 'Valor a pagar R\$:']) {
      if (RegExp(RegExp.escape(label)).allMatches(source).length > 1) {
        throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
      }
    }
    final text = _restoreDetachedSummary(source);
    final detached = text != source;
    final matches = <RegExpMatch>[
      ..._row.allMatches(text), ..._rowTextOrder.allMatches(text),
    ]..sort((a, b) => a.start.compareTo(b.start));
    var previousEnd = -1;
    for (final match in matches) {
      if (match.start < previousEnd) {
        throw const FormatException('LAYOUT_INCOMPLETO_OU_NAO_SUPORTADO');
      }
      previousEnd = match.end;
    }
    // Aggregate structure only. No matched content, monetary values or keys.
    FiscalPdfDiag.mark('PARSER_LAYOUT', {
      'rows': matches.length,
      'qty_labels': RegExp(r'Qtde\.:').allMatches(text).length,
      'total_labels': RegExp(r'Vl\. Total').allMatches(text).length,
      'total_eol': RegExp(r'Vl\. Total[ \t]*$', multiLine: true).allMatches(text).length,
      'code_labels': RegExp(r'\(Código:').allMatches(text).length,
      'unit_labels': RegExp(r'UN:').allMatches(text).length,
      'price_labels': RegExp(r'Vl\. Unit\.:').allMatches(text).length,
      'count_labels': RegExp(r'Qtd\. total de itens:').allMatches(text).length,
      'gross_labels': RegExp(r'Valor total R\$:').allMatches(text).length,
      'discount_labels': RegExp(r'Descontos R\$:').allMatches(text).length,
      'payable_labels': RegExp(r'Valor a pagar R\$:').allMatches(text).length,
    });
    if (matches.isEmpty || matches.length > 5000 ||
        [r'\(Código:', r'Qtde\.:', r'UN:', r'Vl\. Unit\.:', r'Vl\. Total']
            .any((label) => RegExp(label).allMatches(text).length != matches.length)) {
      throw const FormatException('LAYOUT_INCOMPLETO_OU_NAO_SUPORTADO');
    }
    final countRaw = _single(text, 'Qtd. total de itens:')!;
    if (!RegExp(r'^[0-9]{1,5}$').hasMatch(countRaw)) throw const FormatException('CONTAGEM_INVALIDA');
    final count = int.parse(countRaw);
    final gross = _cents(_single(text, 'Valor total R\$:')!);
    final discountRaw = _single(text, 'Descontos R\$:', optional: true);
    final discount = discountRaw == null ? null : _cents(discountRaw);
    final payable = _cents(_single(text, 'Valor a pagar R\$:')!);
    final items = <FiscalItem>[];
    for (final m in matches) {
      final quantity = m[3]!;
      if (BigInt.parse(quantity.replaceAll(RegExp(r'[,.]'), '')) <= BigInt.zero) {
        throw const FormatException('QUANTIDADE_INVALIDA');
      }
      final description = m[1]!.trim();
      final code = m[2]!.trim();
      if (description.isEmpty || code.isEmpty) throw const FormatException('ITEM_INVALIDO');
      items.add(FiscalItem(description: description, code: code, quantity: quantity,
        unit: m[4]!, unitPrice: m[5]!, totalCents: _cents(m[6]!), originalText: m[0]!));
    }
    final issues = <String>[];
    if (items.length != count) issues.add('CONTAGEM_DIVERGENTE');
    if (items.fold(BigInt.zero, (sum, item) => sum + item.totalCents) != gross) issues.add('SOMA_ITENS_DIVERGENTE');
    if (discount == null) {
      issues.add('DESCONTO_NAO_INFORMADO');
    } else if (gross - discount != payable) {
      issues.add('TOTAL_PAGAR_DIVERGENTE');
    }
    if (detached && issues.isNotEmpty) {
      throw const FormatException('RESUMO_FISCAL_AUSENTE_OU_AMBIGUO');
    }
    return FiscalReceiptCandidate._(items, count, gross, discount, payable, issues);
  }
}
