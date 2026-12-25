// lib/core/utils/unit_converter.dart
// Measurement units conversion and formatting utilities for Aura

enum UnitSystem {
  metric,   // kg, cm
  imperial, // lbs, ft/in
}

class UnitConverter {
  UnitConverter._();

  static const double _kgToLbsRatio = 2.20462262;
  static const double _inchToCmRatio = 2.54;

  // ── Weight ───────────────────────────────────────────────────

  /// Converts kilograms to pounds
  static double kgToLbs(double kg) => kg * _kgToLbsRatio;

  /// Converts pounds to kilograms
  static double lbsToKg(double lbs) => lbs / _kgToLbsRatio;

  /// Formats weight according to the active unit system
  static String formatWeight(double? weightKg, UnitSystem system, {int decimals = 1}) {
    if (weightKg == null) return '--';
    if (system == UnitSystem.imperial) {
      final lbs = kgToLbs(weightKg);
      return '${lbs.toStringAsFixed(decimals)} lbs';
    }
    return '${weightKg.toStringAsFixed(decimals)} kg';
  }

  /// Formats weight value only (numeric string)
  static String formatWeightValue(double? weightKg, UnitSystem system, {int decimals = 1}) {
    if (weightKg == null) return '';
    if (system == UnitSystem.imperial) {
      return kgToLbs(weightKg).toStringAsFixed(decimals);
    }
    return weightKg.toStringAsFixed(decimals);
  }

  static String weightUnit(UnitSystem system) =>
      system == UnitSystem.imperial ? 'lbs' : 'kg';

  /// A stored weight as a number to show or edit, without a needless ".0".
  static String editableWeight(double weightKg, UnitSystem system) =>
      trimmed(system == UnitSystem.imperial
          ? (kgToLbs(weightKg) * 10).round() / 10
          : weightKg);

  /// "60 kg" or "132.3 lbs".
  static String shortWeight(double weightKg, UnitSystem system) =>
      '${editableWeight(weightKg, system)} ${weightUnit(system)}';

  /// Reads a weight typed in the user's unit, as kilograms.
  static double toKg(double value, UnitSystem system) =>
      system == UnitSystem.imperial ? lbsToKg(value) : value;

  /// One tap on the plus of a set: 2.5 kg or 5 lbs, the usual smallest plates.
  static double weightStep(UnitSystem system) =>
      system == UnitSystem.imperial ? 5 : 2.5;

  /// A set's weight after [steps] taps on plus or minus.
  static double stepWeight(double weightKg, int steps, UnitSystem system) {
    final shown = system == UnitSystem.imperial
        ? (kgToLbs(weightKg) * 10).round() / 10
        : weightKg;
    return toKg(
        (shown + steps * weightStep(system)).clamp(0.0, 999.0), system);
  }

  static final _kgInText = RegExp(r'(\d+(?:\.\d+)?)\s*kg\b', caseSensitive: false);

  /// Coach texts and saved workouts are written in kg; shows them in [system].
  static String textInUnits(String text, UnitSystem system) =>
      system == UnitSystem.metric
          ? text
          : text.replaceAllMapped(
              _kgInText, (m) => shortWeight(double.parse(m[1]!), system));

  /// At most two decimals, and none that say nothing: "75", "75.5", "81.65".
  static String trimmed(double value) =>
      value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  // ── Height ───────────────────────────────────────────────────

  /// Converts centimeters to feet and inches record
  static ({int feet, int inches}) cmToFeetInches(double cm) {
    if (cm <= 0) return (feet: 0, inches: 0);
    final totalInches = (cm / _inchToCmRatio).round();
    final feet = totalInches ~/ 12;
    final inches = totalInches % 12;
    return (feet: feet, inches: inches);
  }

  /// Converts feet and inches to centimeters
  static double feetInchesToCm(int feet, int inches) {
    final totalInches = (feet * 12) + inches;
    return totalInches * _inchToCmRatio;
  }

  /// Formats height according to the active unit system
  static String formatHeight(double? heightCm, UnitSystem system) {
    if (heightCm == null || heightCm <= 0) return '--';
    if (system == UnitSystem.imperial) {
      final ftIn = cmToFeetInches(heightCm);
      return '${ftIn.feet}\' ${ftIn.inches}"';
    }
    return '${heightCm.toStringAsFixed(0)} cm';
  }

  /// Formats height value for single input or summary
  static String formatHeightValue(double? heightCm, UnitSystem system) {
    if (heightCm == null || heightCm <= 0) return '';
    if (system == UnitSystem.imperial) {
      final ftIn = cmToFeetInches(heightCm);
      return '${ftIn.feet}\' ${ftIn.inches}"';
    }
    return heightCm.toStringAsFixed(0);
  }
}
