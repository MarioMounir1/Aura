import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/dashboard_bloc.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/dashboard_state.dart';
import 'package:aura/features/calorie_tracker/presentation/home_shell_screen.dart';
import 'package:aura/features/calorie_tracker/presentation/meals_dashboard_screen.dart';
import 'package:aura/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:aura/features/profile/presentation/bloc/profile_event.dart';
import 'package:aura/features/profile/presentation/bloc/profile_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ProfileBloc extends Mock implements ProfileBloc {}

class _DashboardBloc extends Mock implements DashboardBloc {}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    registerFallbackValue(LoadProfile());
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// Today never fully settles (shimmers and retries), so this just lets the
  /// sheets slide in and out.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpToday(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final profile = _ProfileBloc();
    when(() => profile.state).thenReturn(ProfileInitial());
    when(() => profile.stream).thenAnswer((_) => const Stream.empty());
    final dashboard = _DashboardBloc();
    when(() => dashboard.state).thenReturn(DashboardInitial());
    when(() => dashboard.stream).thenAnswer((_) => const Stream.empty());
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider<ProfileBloc>.value(value: profile),
        BlocProvider<DashboardBloc>.value(value: dashboard),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const MealsDashboard()),
    ));
    await settle(tester);
  }

  testWidgets('the sample meal says so and cannot be saved', (tester) async {
    HomeShellScreen.firstScan = FirstScan.sample;
    await pumpToday(tester);

    expect(find.textContaining('Sample meal'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
    expect(find.text('Share'), findsNothing);
    expect(HomeShellScreen.firstScan, isNull, reason: 'only once');

    await tester.tap(find.text('Close'));
    await settle(tester);
    expect(find.textContaining('Sample meal'), findsNothing);
    expect(find.textContaining('Nothing logged yet'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.startsWith('meal_')), isEmpty);
  });

  testWidgets('the camera icon offers the gallery too', (tester) async {
    await pumpToday(tester);
    await tester.tap(find.byTooltip('Snap a meal'));
    await settle(tester);
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Pick from gallery'), findsOneWidget);
  });

  testWidgets('logging by hand starts on the meal the button named',
      (tester) async {
    await pumpToday(tester);
    final label = find.byWidgetPredicate((w) =>
        w is Text && RegExp(r'^Log (Breakfast|Lunch|Dinner|Snack)$').hasMatch(w.data ?? ''));
    final meal = tester.widget<Text>(label.first).data!.substring(4);
    await tester.ensureVisible(label.first);
    await tester.tap(label.first);
    await settle(tester);
    await tester.tap(find.text('Enter Manually'));
    await settle(tester);

    final chip = tester.widget<ChoiceChip>(find.ancestor(
        of: find.textContaining(meal), matching: find.byType(ChoiceChip)));
    expect(chip.selected, isTrue);
  });
}
