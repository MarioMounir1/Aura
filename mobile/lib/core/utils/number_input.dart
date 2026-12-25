// lib/core/utils/number_input.dart
// Reads numbers the way people type them.

/// Accepts a decimal comma ("75,5") and Arabic digits. Null if unreadable.
double? parseDecimal(String? text) => double.tryParse(_normalize(text));

/// Same as [parseDecimal], for whole numbers.
int? parseWhole(String? text) => int.tryParse(_normalize(text));

String _normalize(String? text) => (text ?? '')
    .trim()
    .replaceAll(RegExp('[,٫،]'), '.')
    .replaceAllMapped(RegExp('[٠-٩]'),
        (m) => (m[0]!.codeUnitAt(0) - 0x0660).toString());
