import 'package:aura/core/error/error_handler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? message(Object error) => AppErrorHandler.permissionDeniedMessage(error);

  test('camera denied or restricted says camera access is off', () {
    for (final code in ['camera_access_denied', 'camera_access_restricted']) {
      expect(message(PlatformException(code: code)),
          'Camera access is off. Turn it on in Settings to scan meals.');
    }
  });

  test('photos denied or restricted says photo access is off', () {
    for (final code in ['photo_access_denied', 'photo_access_restricted']) {
      expect(message(PlatformException(code: code)),
          'Photo access is off. Turn it on in Settings to scan meals.');
    }
  });

  test('other errors are not permission errors', () {
    expect(message(PlatformException(code: 'already_active')), isNull);
    expect(message(Exception('camera_access_denied')), isNull);
  });
}
