import 'package:aura/features/premium/data/creator_offer.dart';
import 'package:aura/features/premium/presentation/creator_code_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

PricingPhase _phase(String text, int micros) => PricingPhase(
    null, null, null, Price(text, micros, 'USD'), null);

SubscriptionOption _option(List<String> tags, PricingPhase? intro) =>
    SubscriptionOption('yearly:x', 'premium:yearly', 'premium', const [], tags,
        intro == null, null, false, _phase(r'$19.99', 19990000), null, intro,
        null, null);

StoreProduct _yearly(List<SubscriptionOption> options) => StoreProduct(
    'premium:yearly', '', '', 19.99, r'$19.99', 'USD',
    subscriptionOptions: options);

void main() {
  test('finds the creator offer and works out the discount', () {
    final offer = CreatorOffer.of(_yearly([
      _option(const [], null),
      _option(const ['rc-ignore-offer', 'creator-code'],
          _phase(r'$13.99', 13990000)),
    ]))!;
    expect(offer.percentOff, 30);
    expect(offer.firstYearPrice, r'$13.99');
    expect(offer.fullPrice, r'$19.99');
  });

  test('no discount without the tagged offer', () {
    expect(CreatorOffer.of(null), isNull);
    expect(
        CreatorOffer.of(_yearly([
          _option(const [], null),
          _option(const ['winter-sale'], _phase(r'$9.99', 9990000)),
        ])),
        isNull);
  });

  testWidgets('opens, sends the code and shows why it was refused',
      (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreatorCodeField(onApply: (code) async {
          sent.add(code);
          return "That code isn't valid.";
        }),
      ),
    ));
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Have a creator code? Save on yearly'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), ' SARA30 ');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(sent, ['SARA30']);
    expect(find.text("That code isn't valid."), findsOneWidget);
  });
}
