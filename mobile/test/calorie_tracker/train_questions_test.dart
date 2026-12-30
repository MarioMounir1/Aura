import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/features/calorie_tracker/data/models/workout_models.dart';
import 'package:aura/features/calorie_tracker/presentation/workout_plan_wizard.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('two questions, then the plan', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Object? sent;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        sent = options.data;
        handler.resolve(Response(
            requestOptions: options, statusCode: 200, data: {'data': {}}));
      }));
    var confirmed = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          child: WorkoutPlanWizard(
              dio: dio, isArabic: false, onRoutineConfirmed: () => confirmed++),
        ),
      ),
    ));

    await tester.tap(find.text('2 days'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only dumbbells'));
    await tester.pumpAndSettle();

    expect(sent, {
      'daysPerWeek': 2,
      'splitType': 'full_body_2',
      'splitName': 'Full Body (2 Days)',
      'equipment': 'dumbbells',
    });
    expect(confirmed, 1);
  });

  test('every plan trains as many days as asked for', () {
    for (var days = 1; days <= 6; days++) {
      for (final plan in RoutineCatalogue.forDays(days)) {
        expect(plan.breakdown.where((d) => d != 'Rest').length, days,
            reason: plan.name);
      }
    }
  });
}
