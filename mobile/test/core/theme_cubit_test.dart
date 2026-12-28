import 'package:aura/core/theme/theme_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('starts dark and remembers the choice', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await ThemeCubit.getSavedThemeMode(), ThemeMode.dark);

    final cubit = ThemeCubit(ThemeMode.dark);
    await cubit.setThemeMode(ThemeMode.light);
    expect(cubit.state, ThemeMode.light);
    expect(await ThemeCubit.getSavedThemeMode(), ThemeMode.light);

    await cubit.setThemeMode(ThemeMode.dark);
    expect(await ThemeCubit.getSavedThemeMode(), ThemeMode.dark);
  });
}
