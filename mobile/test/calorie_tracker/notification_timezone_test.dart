import 'package:aura/core/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('timezone is sent as a UTC offset the server can parse', () {
    String f(int minutes) =>
        NotificationService.utcOffsetName(Duration(minutes: minutes));
    expect(f(180), '+03:00');
    expect(f(120), '+02:00');
    expect(f(0), '+00:00');
    expect(f(330), '+05:30');
    expect(f(-570), '-09:30');
  });
}
