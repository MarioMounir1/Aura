// lib/core/utils/local_day.dart
// The day and clock of this phone, as the server and saved data need them.

/// Today on this phone, as "YYYY-MM-DD".
String todayKey() => DateTime.now().toIso8601String().split('T')[0];

/// An offset the way the server reads it: "+03:00".
String utcOffsetName(Duration offset) {
  final minutes = offset.inMinutes.abs();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${offset.isNegative ? '-' : '+'}${two(minutes ~/ 60)}:${two(minutes % 60)}';
}
