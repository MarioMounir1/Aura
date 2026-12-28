import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/features/calorie_tracker/presentation/widgets/active_workout_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> calls;
  setUp(() => calls = []);

  Widget panel(List<bool> done,
          {String? next = 'Incline Dumbbell Press', bool isArabic = false}) =>
      ActiveExercisePanel(
        name: 'Barbell Bench Press',
        position: 'Exercise 1 of 5',
        detail: 'Chest · Last 80 kg × 8',
        thumbnailUrl: null,
        unit: 'kg',
        sets: [
          for (final d in done) ActiveSetData(weight: '82.5', reps: 10, isDone: d)
        ],
        nextExercise: next,
        isArabic: isArabic,
        onShowGuide: () => calls.add('guide'),
        onStepWeight: (s, n) => calls.add('weight $s $n'),
        onStepReps: (s, n) => calls.add('reps $s $n'),
        onEditWeight: (s) => calls.add('editWeight $s'),
        onEditReps: (s) => calls.add('editReps $s'),
        onToggleSet: (s) => calls.add('toggle $s'),
        onAddSet: () => calls.add('add'),
        onRemoveSet: () => calls.add('remove'),
        onExerciseDone: () => calls.add('exerciseDone'),
        onOpenNext: () => calls.add('openNext'),
      );

  Future<void> pump(WidgetTester tester, Widget child,
      {double scale = 1, double width = 390}) async {
    tester.view.physicalSize = Size(width, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: app!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            ActiveWorkoutHeader(
              elapsed: '1:12:04',
              isArabic: false,
              onEnd: () => calls.add('end'),
              onShowExercises: () => calls.add('list'),
            ),
            child,
            RestTimerBar(
              remaining: '1:24',
              isArabic: false,
              onAdd: () => calls.add('rest+'),
              onSkip: () => calls.add('skip'),
            ),
          ]),
        ),
      ),
    ));
  }

  testWidgets('works on the first unfinished set', (tester) async {
    await pump(tester, panel([true, false, false]));
    expect(find.text('Finish Set 2'), findsOneWidget);
    expect(find.text('Next Exercise'), findsNothing);

    await tester.tap(find.byTooltip('More Weight'));
    await tester.tap(find.byTooltip('Fewer Reps'));
    await tester.tap(find.text('Finish Set 2'));
    await tester.tap(find.text('Set 1')); // undo
    await tester.tap(find.text('Set 3')); // not started: nothing happens
    expect(calls, ['weight 1 1', 'reps 1 -1', 'toggle 1', 'toggle 0']);
  });

  testWidgets('moving on with sets left does not finish the exercise',
      (tester) async {
    await pump(tester, panel([true, false]));
    await tester.tap(find.text('Incline Dumbbell Press'));
    expect(calls, ['openNext']);
  });

  testWidgets('offers the next step once every set is done', (tester) async {
    await pump(tester, panel([true, true]));
    await tester.tap(find.text('Next Exercise'));
    await pump(tester, panel([true, true], next: null));
    await tester.tap(find.text('Finish Workout'));
    expect(calls, ['exerciseDone', 'exerciseDone']);
  });

  testWidgets('controls are at least 44 points tall', (tester) async {
    await pump(tester, panel([false, false]));
    for (final f in [
      find.byTooltip('More Weight'),
      find.byTooltip('Fewer Reps'),
      find.byTooltip('All Exercises'),
      find.widgetWithText(TextButton, 'End'),
      find.widgetWithText(TextButton, '+30s'),
      find.widgetWithText(FilledButton, 'Skip'),
    ]) {
      expect(tester.getSize(f).height, greaterThanOrEqualTo(44));
    }
  });

  // An overflow fails the test on its own.
  for (final width in [320.0, 390.0]) {
    testWidgets('fits at 1.5x text, $width wide', (tester) async {
      await pump(tester, panel([true, false, false]), scale: 1.5, width: width);
      await pump(tester, panel([true, false], isArabic: true),
          scale: 1.5, width: width);
    });
  }
}
