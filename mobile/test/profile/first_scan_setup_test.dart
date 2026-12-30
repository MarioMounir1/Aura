import 'package:aura/core/cubit/unit_cubit.dart';
import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/core/utils/unit_converter.dart';
import 'package:aura/features/calorie_tracker/presentation/home_shell_screen.dart';
import 'package:aura/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:aura/features/profile/presentation/bloc/profile_event.dart';
import 'package:aura/features/profile/presentation/bloc/profile_state.dart';
import 'package:aura/features/profile/presentation/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ProfileBloc extends Mock implements ProfileBloc {}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    registerFallbackValue(LoadProfile());
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HomeShellScreen.firstScan = null;
  });

  Future<_ProfileBloc> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bloc = _ProfileBloc();
    when(() => bloc.state).thenReturn(ProfileInitial());
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider<ProfileBloc>.value(value: bloc),
        BlocProvider(create: (_) => UnitCubit(UnitSystem.metric)),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const OnboardingScreen()),
    ));
    await tester.pumpAndSettle();
    return bloc;
  }

  /// Types into the field that has the focus, as a person would.
  Future<void> typeFocused(WidgetTester tester, String text) async {
    tester.testTextInput.enterText(text);
    await tester.pumpAndSettle();
  }

  testWidgets('sign-up to sample meal: 5 taps after the account, 7 in all',
      (tester) async {
    final bloc = await pump(tester);
    var taps = 0;
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text).hitTestable().first);
      await tester.tap(find.text(text).hitTestable().first);
      await tester.pumpAndSettle();
      taps++;
    }

    await tap('Lose Weight Slowly');
    await tap('Female');
    // No taps between the fields.
    await typeFocused(tester, '30');
    await typeFocused(tester, '165');
    await typeFocused(tester, '60');
    await tap('Continue');
    await tap('Lightly Active');

    expect(find.text('Scan your first meal'), findsOneWidget);
    await tester.ensureVisible(find.text('Try a sample meal'));
    await tester.tap(find.text('Try a sample meal'));
    await tester.pump(const Duration(milliseconds: 50));
    taps++;

    expect(taps, 5);
    expect(HomeShellScreen.firstScan, FirstScan.sample);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(HomeShellScreen.askNotificationsAfterMealKey), isTrue);

    final saved = verify(() => bloc.add(captureAny())).captured.single
        as UpdateProfileEvent;
    expect(saved.gender, 'female');
    expect((saved.age, saved.heightCm, saved.weightKg), (30, 165, 60));
    expect((saved.goal, saved.activityLevel), ('lose', 'lightly_active'));
    // (10*60 + 6.25*165 - 5*30 - 161) * 1.375 - 300
    expect(saved.dailyCalorieGoal, 1515);
  });

  testWidgets('pressing Next out of habit does not skip a field',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Lose Weight Slowly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Male'));
    await tester.pumpAndSettle();
    for (final text in ['28', '175', '82']) {
      await typeFocused(tester, text);
      await tester.testTextInput.receiveAction(
          text == '82' ? TextInputAction.done : TextInputAction.next);
      await tester.pumpAndSettle();
    }
    expect(
        tester
            .widgetList<EditableText>(find.byType(EditableText))
            .map((f) => f.controller.text),
        ['28', '175', '82']);
  });

  testWidgets('nothing is picked for the user', (tester) async {
    await pump(tester);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    await tester.tap(find.text('Maintain Weight'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Please choose male or female'), findsOneWidget);
  });
}
