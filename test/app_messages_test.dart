import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/errors/app_messages.dart';

void main() {
  late InternetProbe original;
  setUp(() => original = AppMessages.probe);
  tearDown(() => AppMessages.probe = original);

  group('forNetworkError', () {
    test('a timeout says the server is slow, without probing the internet',
        () async {
      var probed = false;
      AppMessages.probe = () async {
        probed = true;
        return true;
      };
      final m = await AppMessages.forNetworkError(TimeoutException('slow'));
      expect(m, AppMessages.timeout);
      expect(probed, isFalse);
    });

    test('no internet when the probe fails', () async {
      AppMessages.probe = () async => false;
      expect(await AppMessages.forNetworkError(Exception('x')),
          AppMessages.noInternet);
    });

    test('server unreachable when the internet works', () async {
      AppMessages.probe = () async => true;
      expect(await AppMessages.forNetworkError(Exception('x')),
          AppMessages.serverUnreachable);
    });
  });

  group('forCode', () {
    test('null and unknown codes give null', () {
      expect(AppMessages.forCode(null), isNull);
      expect(AppMessages.forCode('no_such_code'), isNull);
    });

    test('known codes give a readable message', () {
      expect(AppMessages.forCode('invalid_credentials'),
          contains('email or password'));
      expect(AppMessages.forCode('invalid_token'), AppMessages.sessionExpired);
      expect(AppMessages.forCode('rate_limited'), AppMessages.tooManyRequests);
    });
  });

  group('forStatus', () {
    test('maps each status class', () {
      expect(AppMessages.forStatus(null), AppMessages.generic);
      expect(AppMessages.forStatus(429), AppMessages.tooManyRequests);
      expect(AppMessages.forStatus(401), AppMessages.sessionExpired);
      expect(AppMessages.forStatus(500), AppMessages.serverError);
      expect(AppMessages.forStatus(503), AppMessages.serverError);
      expect(AppMessages.forStatus(400), AppMessages.checkDetails);
      expect(AppMessages.forStatus(404), AppMessages.generic);
    });
  });

  group('resolve', () {
    test('validation_failed prefers the field error', () {
      expect(
          AppMessages.resolve(
              code: 'validation_failed', fieldError: 'Name is too long'),
          'Name is too long');
      expect(AppMessages.resolve(code: 'validation_failed'),
          AppMessages.checkDetails);
    });

    test('a known code wins over the field error and status', () {
      expect(
          AppMessages.resolve(
              code: 'same_password', status: 400, fieldError: 'x'),
          AppMessages.forCode('same_password'));
    });

    test('falls back to the field error, then the status', () {
      expect(AppMessages.resolve(code: 'other', fieldError: 'Bad value'),
          'Bad value');
      expect(AppMessages.resolve(status: 500), AppMessages.serverError);
      expect(AppMessages.resolve(), AppMessages.generic);
    });
  });
}
