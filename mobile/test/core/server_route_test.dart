import 'dart:async';
import 'dart:io';

import 'package:aura/core/network/server_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const headStart = Duration(milliseconds: 40);
  Future<String> after(int ms, String value) =>
      Future.delayed(Duration(milliseconds: ms), () => value);
  Future<String> failAfter(int ms, String error) => Future.delayed(
      Duration(milliseconds: ms), () => throw SocketException(error));

  Future<String> race(
    Future<String> Function() first,
    Future<String> Function() second, {
    List<String>? discarded,
  }) =>
      firstToConnect(first, second,
          headStart: headStart, discard: (s) => discarded?.add(s));

  test('the normal address is used alone when it answers', () async {
    var secondTried = false;
    final result = await race(() => after(1, 'normal'), () {
      secondTried = true;
      return after(1, 'backup');
    });
    await Future<void>.delayed(headStart * 2);
    expect(result, 'normal');
    expect(secondTried, isFalse);
  });

  test('a blocked address that never answers does not hold up the backup',
      () async {
    final result =
        await race(() => Completer<String>().future, () => after(1, 'backup'));
    expect(result, 'backup');
  });

  test('a refused address moves to the backup without waiting', () async {
    final watch = Stopwatch()..start();
    final result = await firstToConnect(
        () => failAfter(1, 'refused'), () => after(1, 'backup'),
        headStart: const Duration(seconds: 5), discard: (_) {});
    expect(result, 'backup');
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a slow normal address still wins when the backup fails', () async {
    expect(
        await race(() => after(100, 'normal'), () => failAfter(1, 'no route')),
        'normal');
  });

  test('offline reports the first error', () async {
    await expectLater(
      race(() => failAfter(1, 'offline'), () => failAfter(1, 'also offline')),
      throwsA(isA<SocketException>()
          .having((e) => e.message, 'message', 'offline')),
    );
  });

  test('the connection that comes second is closed', () async {
    final discarded = <String>[];
    await race(() => after(90, 'normal'), () => after(1, 'backup'),
        discarded: discarded);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(discarded, ['normal']);
  });

  test('only a secure Render address has a backup', () {
    expect(hasBackupRoute(Uri.parse('https://aura.onrender.com/x')), isTrue);
    expect(hasBackupRoute(Uri.parse('http://aura.onrender.com/x')), isFalse);
    expect(hasBackupRoute(Uri.parse('http://10.0.2.2:3000/x')), isFalse);
    expect(hasBackupRoute(Uri.parse('https://onrender.com.evil.com')), isFalse);
  });
}
