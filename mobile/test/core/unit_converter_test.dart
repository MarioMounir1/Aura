// test/core/unit_converter_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:aura/core/utils/unit_converter.dart';

void main() {
  group('UnitConverter Tests', () {
    test('Weight conversion kg <-> lbs', () {
      const kg = 70.0;
      final lbs = UnitConverter.kgToLbs(kg);
      expect((lbs - 154.32).abs() < 0.1, isTrue);

      final backToKg = UnitConverter.lbsToKg(lbs);
      expect((backToKg - kg).abs() < 0.001, isTrue);
    });

    test('Height conversion cm <-> ft & in', () {
      // 175 cm ~= 5 ft 9 in (68.9 inches -> 69 inches)
      final ftIn = UnitConverter.cmToFeetInches(175.0);
      expect(ftIn.feet, equals(5));
      expect(ftIn.inches, equals(9));

      // 6 ft 0 in = 72 in = 182.88 cm
      final cm = UnitConverter.feetInchesToCm(6, 0);
      expect((cm - 182.88).abs() < 0.01, isTrue);
    });

    test('Formatting helpers output expected strings', () {
      expect(UnitConverter.formatWeight(75.0, UnitSystem.metric), equals('75.0 kg'));
      expect(UnitConverter.formatWeight(75.0, UnitSystem.imperial), equals('165.3 lbs'));

      expect(UnitConverter.formatHeight(175.0, UnitSystem.metric), equals('175 cm'));
      expect(UnitConverter.formatHeight(175.0, UnitSystem.imperial), equals('5\' 9"'));
    });

    test('a weight typed in pounds comes back as the same number', () {
      for (final typed in [45.0, 132.5, 135.0, 225.0, 880.0]) {
        final kg = UnitConverter.toKg(typed, UnitSystem.imperial);
        expect(double.parse(UnitConverter.editableWeight(kg, UnitSystem.imperial)), typed);
      }
      expect(UnitConverter.editableWeight(75.5, UnitSystem.metric), '75.5');
      expect(UnitConverter.editableWeight(75, UnitSystem.metric), '75');
      expect(UnitConverter.editableWeight(100, UnitSystem.metric), '100');
      expect(UnitConverter.editableWeight(UnitConverter.lbsToKg(180), UnitSystem.metric), '81.65');
    });

    test('one tap moves a set by 2.5 kg or 5 lbs and never below zero', () {
      expect(UnitConverter.stepWeight(50, 1, UnitSystem.metric), 52.5);
      final kg = UnitConverter.toKg(135, UnitSystem.imperial);
      expect(UnitConverter.shortWeight(UnitConverter.stepWeight(kg, 1, UnitSystem.imperial), UnitSystem.imperial), '140 lbs');
      expect(UnitConverter.stepWeight(1, -1, UnitSystem.imperial), 0);
    });

    test('coach texts written in kg follow the chosen unit', () {
      const note = 'Aim to match or beat 60kg × 8 reps, 1.6g per kg.';
      expect(UnitConverter.textInUnits(note, UnitSystem.metric), note);
      expect(UnitConverter.textInUnits(note, UnitSystem.imperial),
          'Aim to match or beat 132.3 lbs × 8 reps, 1.6g per kg.');
    });
  });
}
