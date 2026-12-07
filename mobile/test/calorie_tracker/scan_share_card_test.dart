import 'package:flutter_test/flutter_test.dart';

import 'package:aura/features/calorie_tracker/presentation/widgets/scan_share_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders a PNG share card without a photo', (tester) async {
    late List<int> png;
    await tester.runAsync(() async {
      png = await ScanShareCard.render(const ScanShareData(
        foodName: 'Grilled chicken with rice and a very long side salad description',
        calories: 1820,
        protein: 182,
        carbs: 95,
        fats: 27,
      ));
    });

    // PNG signature
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    // IHDR width/height = 1080 x 1350 (big-endian at bytes 16..23)
    int be(int o) => (png[o] << 24) | (png[o + 1] << 16) | (png[o + 2] << 8) | png[o + 3];
    expect(be(16), 1080);
    expect(be(20), 1350);
  });
}
