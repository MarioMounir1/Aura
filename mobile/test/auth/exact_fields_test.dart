import 'package:aura/features/auth/presentation/widgets/auth_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<TextField> fieldFor(WidgetTester tester, TextInputType type) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AuraInputField(
          controller: TextEditingController(),
          label: 'Field',
          hintText: 'Hint',
          prefixIcon: Icons.edit,
          keyboardType: type,
        ),
      ),
    ));
    return tester.widget<TextField>(find.byType(TextField));
  }

  testWidgets('emails and passwords are never autocorrected', (tester) async {
    for (final type in [
      TextInputType.emailAddress,
      TextInputType.visiblePassword,
    ]) {
      final field = await fieldFor(tester, type);
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
    }
    final name = await fieldFor(tester, TextInputType.name);
    expect(name.autocorrect, isTrue);
  });
}
