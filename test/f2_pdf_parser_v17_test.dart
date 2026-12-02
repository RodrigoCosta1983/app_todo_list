import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo_list/fiscal/nfce_rj.dart';

const basic = '''ITEM A (Código: A001 ) Vl. Total
Qtde.:0,375 UN: KG Vl. Unit.: 8,40 3,15
ITEM B (Código: B002 ) Vl. Total
\fQtde.:2 UN: UN Vl. Unit.: 5,49 10,98
Qtd. total de itens: 2
Valor total R\$: 14,13
Descontos R\$: 1,00
Valor a pagar R\$: 13,13
''';
String fixture(String name) => File('test/fixtures/$name.txt').readAsStringSync();
FiscalReceiptCandidate parse(String text) => SefazRjPdfTextParser.parse(text);
void verify79(FiscalReceiptCandidate receipt) {
  expect(receipt.items.length, 79);
  expect(receipt.declaredCount, 79);
  expect(receipt.grossCents, BigInt.from(60366));
  expect(receipt.sumItemCents, BigInt.from(60366));
  expect(receipt.discountCents, BigInt.from(200));
  expect(receipt.payableCents, BigInt.from(60166));
  expect(receipt.items.where((i) => i.quantity.contains(',')).length, 8);
  expect(receipt.issues, isEmpty);
  expect(receipt.fiscalAuthenticityVerified, isFalse);
}
void main() {
  test('PDFBOX_ORDEM_TEXTUAL_79', () => verify79(parse(fixture('ordem_textual'))));
  test('PDFBOX_ORDEM_VISUAL_79', () => verify79(parse(fixture('ordem_visual'))));
  test('PDFBOX_TODOS_CAMPOS_ORDEM_REPETICOES', () {
    final a = parse(fixture('ordem_textual'));
    final b = parse(fixture('ordem_visual'));
    List<List<Object>> fields(FiscalReceiptCandidate r) => r.items.map((i) => <Object>[
      i.description, i.code, i.quantity, i.unit, i.unitPrice, i.totalCents]).toList();
    expect(fields(a), fields(b));
    expect(a.items.map((i) => i.code).toSet().length, lessThan(79));
  });
  test('PDF_LEGADO_PAGINAS_DECIMAIS', () {
    final r = parse(basic);
    expect(r.structurallyConsistent, isTrue);
    expect(r.items.first.quantity, '0,375');
    expect(r.items.first.unitPrice, '8,40');
    expect(r.items.last.code, 'B002');
    expect(r.sumItemCents, BigInt.from(1413));
    expect(r.payableCents, BigInt.from(1313));
  });
  test('PDF_LEGADO_DESCONTO_AUSENTE', () {
    final r = parse(basic.replaceFirst('Descontos R\$: 1,00\n', ''));
    expect(r.discountCents, isNull);
    expect(r.issues, contains('DESCONTO_NAO_INFORMADO'));
  });
  test('PDF_LEGADO_DIVERGENCIAS_VISIVEIS', () {
    final r = parse(basic.replaceFirst('itens: 2', 'itens: 3').replaceFirst('14,13', '14,14'));
    expect(r.issues, containsAll(['CONTAGEM_DIVERGENTE','SOMA_ITENS_DIVERGENTE','TOTAL_PAGAR_DIVERGENTE']));
  });
  test('PDF_LINHA_INCOMPLETA_REJEITADA', () => expect(() => parse(basic.replaceFirst('10,98','')), throwsFormatException));
  test('PDF_RESUMO_DUPLICADO_REJEITADO', () => expect(() => parse('$basic\nValor total R\$: 14,13'), throwsFormatException));
  test('PDF_CENTAVOS_INVALIDOS_REJEITADOS', () => expect(() => parse(basic.replaceFirst('3,15','3,151')), throwsFormatException));
  test('PDF_SEM_TEXTO_REJEITADO', () => expect(() => parse(''), throwsFormatException));
  test('PDF_RESUMO_DESTACADO_INCONSISTENTE_REJEITADO', () => expect(() => parse(fixture('ordem_textual').replaceFirst('603,66','603,67')), throwsFormatException));
  test('PDF_RESUMO_DESTACADO_INCOMPLETO_REJEITADO', () => expect(() => parse(fixture('ordem_textual').replaceFirst('Valor pago R\$:', 'Rótulo desconhecido')), throwsFormatException));
  test('PDF_RESUMO_DESTACADO_DUPLICADO_REJEITADO', () => expect(() => parse('${fixture('ordem_textual')}\nDescontos R\$: 2,00'), throwsFormatException));
  test('PDF_MARCADOR_EXTRA_REJEITADO', () => expect(() => parse('$basic\nUN: UN'), throwsFormatException));
  test('PDF_QUEBRAS_ENTRE_CAMPOS', () {
    final t = basic.replaceFirst('Qtde.:0,375 UN: KG Vl. Unit.: 8,40 3,15', 'Qtde.:\n0,375\nUN:\nKG\nVl. Unit.:\n8,40\n3,15');
    expect(parse(t).structurallyConsistent, isTrue);
  });
}
