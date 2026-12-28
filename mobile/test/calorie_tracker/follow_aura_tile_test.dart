import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/features/calorie_tracker/presentation/widgets/follow_aura_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');

  Future<List<String>> pump(WidgetTester tester, {required bool opens}) async {
    final urls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') urls.add(call.arguments['url'] as String);
      return opens;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: const Scaffold(body: FollowAuraTile()),
    ));
    return urls;
  }

  testWidgets('opens the Aura pages', (tester) async {
    final urls = await pump(tester, opens: true);
    await tester.tap(find.text('@aura_ai_coach'));
    await tester.tap(find.text('@aura_fitness30'));
    await tester.pump();
    expect(urls, [
      'https://www.instagram.com/aura_ai_coach/',
      'https://www.tiktok.com/@aura_fitness30',
    ]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('says so when a page cannot be opened', (tester) async {
    await pump(tester, opens: false);
    await tester.tap(find.text('TikTok'));
    await tester.pump();
    expect(find.text("Couldn't open TikTok"), findsOneWidget);
  });
}
