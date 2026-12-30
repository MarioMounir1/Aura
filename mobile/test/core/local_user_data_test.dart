import 'dart:io';

import 'package:aura/core/services/local_user_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late File photo;

  Future<Set<String>> keys() async =>
      (await SharedPreferences.getInstance()).getKeys();

  setUp(() {
    photo = File('${Directory.systemTemp.createTempSync().path}/meal.jpg')
      ..writeAsStringSync('photo');
    SharedPreferences.setMockInitialValues({
      'data_owner_id': 'anna',
      'app_language': 'ar',
      'in_app_review_prompt_count': 1,
      'cached_today_meals_2026-12-25': '[]',
      'cached_user_profile': '{}',
      'onboarding_completed_anna': true,
      'meal_photo_soup': photo.path,
      'unsent_workouts_anna': ['{"id":"1"}'],
    });
  });
  tearDown(() => photo.parent.deleteSync(recursive: true));

  test('a phone that had an account is told apart from a new one', () async {
    expect(await LocalUserData.hasSignedInBefore(), isTrue);
    // From before the app kept track of the owner.
    SharedPreferences.setMockInitialValues({'onboarding_completed_anna': true});
    expect(await LocalUserData.hasSignedInBefore(), isTrue);
    SharedPreferences.setMockInitialValues({'app_language': 'en'});
    expect(await LocalUserData.hasSignedInBefore(), isFalse);
  });

  test('someone else signing in finds nothing of the previous person',
      () async {
    await LocalUserData.claim('ben');
    expect(await keys(), {
      'data_owner_id',
      'app_language',
      'in_app_review_prompt_count',
      'unsent_workouts_anna', // still Anna's, sent when she signs in again
    });
    expect(photo.existsSync(), isFalse);
  });

  test('the same person signing in again keeps everything', () async {
    final before = await keys();
    await LocalUserData.claim('anna');
    expect(await keys(), before);
    expect(photo.existsSync(), isTrue);
  });

  test('data with no known owner is not handed to whoever signs in', () async {
    (await SharedPreferences.getInstance()).remove('data_owner_id');
    await LocalUserData.claim('ben');
    expect(await keys(), isNot(contains('cached_user_profile')));
  });

  test('an update keeps the data of someone already signed in', () async {
    (await SharedPreferences.getInstance()).remove('data_owner_id');
    await LocalUserData.rememberOwner('anna');
    await LocalUserData.claim('anna');
    expect(await keys(), contains('cached_user_profile'));
    expect(photo.existsSync(), isTrue);
    // These could still be a previous person's; the server has the real ones.
    expect(await keys(), isNot(contains('cached_today_meals_2026-12-25')));
  });

  test('a deleted account leaves only phone settings', () async {
    await LocalUserData.wipe();
    expect(await keys(), {'app_language', 'in_app_review_prompt_count'});
  });
}
