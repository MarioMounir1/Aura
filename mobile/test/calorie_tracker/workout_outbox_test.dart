import 'package:aura/features/calorie_tracker/data/services/workout_outbox.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers with [status], or fails like a phone with no connection if null.
class _FakeServer implements HttpClientAdapter {
  int? status = 200;
  final requests = <String>[];
  void Function()? onRequest;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (status == null) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'offline');
    }
    requests.add('${options.method} ${options.path}');
    onRequest?.call();
    return ResponseBody.fromString(
        '{"success":true,"data":{"summaryNote":"Nice"}}', status!,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _FakeServer server;
  late WorkoutOutbox outbox;
  late String user;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _FakeServer();
    user = 'anna';
    outbox = WorkoutOutbox(
        dio: Dio()..httpClientAdapter = server, userId: () async => user);
  });

  test('ids are what the server accepts, and different each time', () {
    final ids = List.generate(50, (_) => WorkoutOutbox.newId());
    expect(ids.toSet(), hasLength(50));
    for (final id in ids) {
      expect(
          id,
          matches(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));
    }
  });

  test('a finished workout is sent once', () async {
    await outbox.save('w1', {'name': 'Push'});
    expect((await outbox.flush())['w1'], {'summaryNote': 'Nice'});
    await outbox.flush();
    expect(server.requests, ['PUT /workouts/session/w1']);
  });

  test('offline, it waits and is sent later', () async {
    server.status = null;
    await outbox.save('w1', {'name': 'Push'});
    expect(await outbox.flush(), isEmpty);

    server.status = 200;
    expect(await outbox.flush(), contains('w1'));
  });

  test('a server error keeps it, a refusal drops it', () async {
    server.status = 500;
    await outbox.save('w1', {'name': 'Push'});
    await outbox.flush();
    server.status = 400;
    await outbox.flush();
    await outbox.flush();
    expect(server.requests, hasLength(2));
  });

  test('discarding removes it from the server and replaces a waiting save',
      () async {
    await outbox.save('w1', {'name': 'Push'});
    await outbox.discard('w1');
    await outbox.flush();
    expect(server.requests, ['DELETE /workouts/session/w1']);
  });

  test("one person's workouts are never sent from another account", () async {
    await outbox.save('w1', {'name': 'Push'});
    await outbox.save('w2', {'name': 'Pull'});
    server.onRequest = () => user = 'ben';
    await outbox.flush();
    await outbox.flush();
    expect(server.requests, ['PUT /workouts/session/w1']);

    server.onRequest = null;
    user = 'anna';
    await outbox.flush();
    expect(server.requests.last, 'PUT /workouts/session/w2');
  });
}
