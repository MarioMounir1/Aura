import 'package:aura/core/services/app_switches.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Future<Map<String, dynamic>> Function() answer;
  late DateTime now;
  late int asked;
  late AppSwitches switches;
  List<bool> state() =>
      [switches.value.coach, switches.value.ads, switches.value.trial];

  setUp(() {
    now = DateTime(2026);
    asked = 0;
    answer = () async => {'coach': false, 'ads': true, 'trial': true};
    switches = AppSwitches(() {
      asked++;
      return answer();
    }, now: () => now);
  });

  const safe = [true, false, false];

  test('safe until the server answers, then follows it', () async {
    expect(state(), safe);
    await switches.refresh();
    expect(state(), [false, true, true]);
  });

  test('goes back to safe when the server cannot be reached', () async {
    await switches.refresh();
    answer = () async => throw Exception('offline');
    await switches.refresh(force: true);
    expect(state(), safe);
    // And asks again at the next chance.
    answer = () async => {'coach': true, 'ads': true, 'trial': true};
    await switches.refresh();
    expect(state(), [true, true, true]);
  });

  test('an answer it does not understand is safe', () async {
    answer = () async => {'ads': 'yes'};
    await switches.refresh();
    expect(state(), safe);
  });

  test('does not ask again within five minutes', () async {
    await Future.wait([switches.refresh(), switches.refresh()]);
    await switches.refresh();
    expect(asked, 1);
    now = now.add(const Duration(minutes: 6));
    await switches.refresh();
    expect(asked, 2);
  });
}
