/// One useful line about a scanned meal, judged against the rest of the day.
/// The meal's own numbers are already on screen, so this never repeats them.
({String text, bool isWarning})? scanTip({
  required int calories,
  required int protein,
  required int carbs,
  required int fats,
  required int eatenCalories,
  required int eatenProtein,
  required int eatenCarbs,
  required int eatenFats,
  required int calorieTarget,
  required int proteinTarget,
  required int carbsTarget,
  required int fatsTarget,
}) {
  if (calorieTarget <= 0) return null;
  if (calories < 10) {
    return (text: "Barely any calories, so it doesn't change your day.", isWarning: false);
  }

  final caloriesLeft = calorieTarget - eatenCalories - calories;
  final proteinLeft = proteinTarget - eatenProtein - protein;
  final carbsOver = eatenCarbs + carbs - carbsTarget;
  final fatsOver = eatenFats + fats - fatsTarget;

  if (caloriesLeft < 0) {
    return (
      text: 'This puts you ${-caloriesLeft} kcal over your goal for today. '
          'A smaller portion or a light next meal helps.',
      isWarning: true,
    );
  }
  if (fatsTarget > 0 && fatsOver > 0) {
    return (
      text: 'This puts you ${fatsOver}g over your fats for today. '
          'Go lean next: chicken, fish or beans.',
      isWarning: true,
    );
  }
  if (carbsTarget > 0 && carbsOver > 0) {
    return (
      text: 'This puts you ${carbsOver}g over your carbs for today. '
          'Go for protein and vegetables next.',
      isWarning: true,
    );
  }
  if (proteinTarget > 0 && proteinLeft <= 0) {
    return (text: 'Your protein goal for today is done. $caloriesLeft kcal left.', isWarning: false);
  }
  if (proteinLeft > 30 && protein * 4 < calories * 0.15) {
    return (
      text: 'Low in protein, and you still need ${proteinLeft}g today. '
          'Try eggs, tuna or Greek yogurt next.',
      isWarning: false,
    );
  }
  return (
    text: proteinTarget > 0
        ? 'Fits your day. $caloriesLeft kcal left, with ${proteinLeft}g of protein to go.'
        : 'Fits your day. $caloriesLeft kcal left.',
    isWarning: false,
  );
}
