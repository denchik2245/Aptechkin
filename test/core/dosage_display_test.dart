import 'package:aptechka/core/utils/drug_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('concentration keeps the original units and basis', () {
    expect(dosageDisplay('3 мг/мл'), '3 мг/мл (0,3% м/об)');
    expect(dosageDisplay('0,05 мг/г'), '0,05 мг/г (0,005% м/м)');
    expect(dosageDisplay('0.3% w/v'), '0.3% w/v (3 мг/мл)');
    expect(dosageDisplay('2% м/м'), '2% м/м (20 мг/г)');
    for (final value in ['0,3%', '10% v/v', '500 мг', '1 мг/мл + 2 мг/мл']) {
      expect(dosageDisplay(value), value);
    }
  });
}
