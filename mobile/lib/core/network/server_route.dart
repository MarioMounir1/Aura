// lib/core/network/server_route.dart
// Aura — reaches the server when a network blocks its usual addresses

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Some internet providers drop traffic to the addresses Render gives
/// `*.onrender.com`. This one, which Render documents for customers' own
/// domains, serves the same apps.
const _backupAddress = '216.24.57.1';

/// How long the usual address gets before the backup is tried as well.
const _headStart = Duration(milliseconds: 2500);

const _connectTimeout = Duration(seconds: 30);

/// The backup worked last time, so it goes first until the app is restarted.
bool _backupFirst = false;

bool hasBackupRoute(Uri uri) =>
    uri.isScheme('https') && uri.host.endsWith('.onrender.com');

/// Makes [dio] fall back to the backup address. The certificate is still
/// checked against the server's own name, whichever address answers.
void useServerRoute(Dio dio) {
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () => HttpClient()
      ..connectionFactory = (uri, proxyHost, proxyPort) {
        if (proxyHost != null) {
          return Socket.startConnect(proxyHost, proxyPort!);
        }
        if (!uri.isScheme('https')) {
          return Socket.startConnect(uri.host, uri.port);
        }
        if (!hasBackupRoute(uri)) {
          return SecureSocket.startConnect(uri.host, uri.port);
        }
        return Future.value(
            ConnectionTask.fromSocket(_connectEitherWay(uri), () {}));
      },
  );
}

Future<Socket> _connectEitherWay(Uri uri) {
  Future<Socket> usual() async {
    final socket = await SecureSocket.connect(uri.host, uri.port,
        timeout: _connectTimeout);
    _backupFirst = false;
    return socket;
  }

  Future<Socket> backup() async {
    final plain = await Socket.connect(_backupAddress, uri.port,
        timeout: _connectTimeout);
    try {
      final socket = await SecureSocket.secure(plain, host: uri.host);
      _backupFirst = true;
      return socket;
    } catch (_) {
      plain.destroy();
      rethrow;
    }
  }

  return firstToConnect<Socket>(
    _backupFirst ? backup : usual,
    _backupFirst ? usual : backup,
    headStart: _headStart,
    discard: (socket) => socket.destroy(),
  );
}

/// Starts [first], then [second] once [first] fails or [headStart] is over.
/// Gives whichever connects first; a late one goes to [discard]. When both
/// fail, the error is the one from [first].
Future<T> firstToConnect<T>(
  Future<T> Function() first,
  Future<T> Function() second, {
  required Duration headStart,
  required void Function(T) discard,
}) {
  final result = Completer<T>();
  Object? firstError;
  StackTrace? firstStack;
  var secondStarted = false;
  var secondFailed = false;

  void connected(T value) =>
      result.isCompleted ? discard(value) : result.complete(value);

  void failIfBothDid() {
    if (firstError != null && secondFailed && !result.isCompleted) {
      result.completeError(firstError!, firstStack);
    }
  }

  void startSecond() {
    if (secondStarted || result.isCompleted) return;
    secondStarted = true;
    second().then(connected, onError: (Object _) {
      secondFailed = true;
      failIfBothDid();
    });
  }

  final timer = Timer(headStart, startSecond);
  first().then((value) {
    timer.cancel();
    connected(value);
  }, onError: (Object error, StackTrace stack) {
    timer.cancel();
    firstError = error;
    firstStack = stack;
    startSecond();
    failIfBothDid();
  });
  return result.future;
}
