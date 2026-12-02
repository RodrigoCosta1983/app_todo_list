import 'package:flutter_test/flutter_test.dart';
import 'f2_pdf_parser_v17_test.dart' as reference;

const block = '79\n603,66\n2,00\n601,66\nValor pago R\$:\n601,66\n0,00\n44,37\n';
const tax = 'Informação dos Tributos Totais Incidentes (Lei Federal 12.741/2012) R\$';
String android() => reference.fixture('ordem_android');
void reject(String input) => expect(() => reference.parse(input), throwsFormatException);
void main() {
  test('ANDROID_RESUMO_E_TRIBUTOS_79', () => reference.verify79(reference.parse(android())));
  test('ANDROID_TODOS_CAMPOS_IGUAIS_A_REFERENCIA', () {
    final a = reference.parse(android());
    final b = reference.parse(reference.fixture('ordem_visual'));
    expect(a.items.length, b.items.length);
    for (var i = 0; i < a.items.length; i++) {
      final x = a.items[i];
      final y = b.items[i];
      expect([x.description, x.code, x.quantity, x.unit, x.unitPrice, x.totalCents],
          [y.description, y.code, y.quantity, y.unit, y.unitPrice, y.totalCents]);
    }
  });
  test('ANDROID_TRIBUTOS_NAO_SOMADOS', () {
    final r = reference.parse(android().replaceFirst('44,37\n', '99,99\n'));
    reference.verify79(r);
  });
  test('ANDROID_TRIBUTOS_SEM_ROTULO_REJEITADOS', () => reject(android().replaceFirst(tax, '')));
  test('ANDROID_TRIBUTOS_SEM_VALOR_REJEITADOS', () => reject(android().replaceFirst('44,37\n', '')));
  test('ANDROID_TRIBUTOS_CENTAVOS_INVALIDOS_REJEITADOS', () => reject(android().replaceFirst('44,37\n', '44,371\n')));
  test('ANDROID_PAGAMENTO_DIVERGENTE_REJEITADO', () => reject(android().replaceFirst('Valor pago R\$:\n601,66', 'Valor pago R\$:\n601,65')));
  test('ANDROID_TROCO_NAO_ZERO_REJEITADO', () => reject(android().replaceFirst('0,00\n44,37', '1,00\n44,37')));
  test('ANDROID_CONTAGEM_DIVERGENTE_REJEITADA', () => reject(android().replaceFirst('79\n603,66', '78\n603,66')));
  test('ANDROID_SOMA_DIVERGENTE_REJEITADA', () => reject(android().replaceFirst('603,66\n', '603,67\n')));
  test('ANDROID_DESCONTO_DIVERGENTE_REJEITADO', () => reject(android().replaceFirst('2,00\n601,66', '3,00\n601,66')));
  test('ANDROID_BLOCO_DUPLICADO_REJEITADO', () => reject(android().replaceFirst(block, '$block$block')));
  test('ANDROID_VALOR_EXTRA_REJEITADO', () => reject(android().replaceFirst('44,37\n', '44,37\n1,00\n')));
  test('ANDROID_ROTULO_TRIBUTOS_DUPLICADO_REJEITADO', () => reject('$tax\n${android()}'));
  test('ANDROID_LINHA_ITEM_INCOMPLETA_REJEITADA', () => reject(android().replaceFirst('Vl. Total\n2,69', 'Vl. Total\n')));
}
