import 'package:aura/core/utils/number_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads a decimal comma, a point and Arabic digits', () {
    expect(parseDecimal('75,5'), 75.5);
    expect(parseDecimal(' 75.5 '), 75.5);
    expect(parseDecimal('٧٥٫٥'), 75.5);
    expect(parseWhole('٢٥'), 25);
  });

  test('says it cannot read anything else', () {
    for (final text in [null, '', 'abc', '1,2,3', '75 kg']) {
      expect(parseDecimal(text), isNull, reason: '$text');
    }
    expect(parseWhole('25,5'), isNull);
  });
}
