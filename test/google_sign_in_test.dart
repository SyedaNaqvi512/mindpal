import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/errors/app_messages.dart';
import 'package:mindpal/features/account/models/user_profile.dart';
import 'package:mindpal/features/account/screens/change_password_screen.dart';
import 'package:mindpal/features/account/services/profile_store.dart';
import 'package:mindpal/features/auth/services/auth_service.dart';
import 'package:mindpal/features/auth/services/google_sign_in_service.dart';
import 'package:mindpal/features/auth/widgets/google_sign_in_button.dart';

Widget host(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

class FakeSource implements GoogleIdTokenSource {
  FakeSource({this.token = 'tok', this.available = true});
  String? token;
  @override
  bool available;
  int signOuts = 0;
  @override
  Future<String?> getIdToken() async => token;
  @override
  Future<void> signOut() async => signOuts++;
}

void main() {
  group('GoogleSignInButton', () {
    testWidgets('shows nothing when this build has no Google client id', (
      t,
    ) async {
      await t.pumpWidget(
        host(GoogleSignInButton(onSignedIn: () {}, available: false)),
      );
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('or'), findsNothing);
    });

    testWidgets('shows the button and the "or" divider when available', (
      t,
    ) async {
      await t.pumpWidget(
        host(GoogleSignInButton(onSignedIn: () {}, available: true)),
      );
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('or'), findsOneWidget);
    });

    testWidgets('a successful sign-in tells the screen', (t) async {
      var done = 0;
      await t.pumpWidget(
        host(
          GoogleSignInButton(
            available: true,
            signIn: () async => true,
            onSignedIn: () => done++,
          ),
        ),
      );
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(done, 1);
    });

    testWidgets('closing the Google sheet does nothing and shows no error', (
      t,
    ) async {
      var done = 0;
      await t.pumpWidget(
        host(
          GoogleSignInButton(
            available: true,
            signIn: () async => false,
            onSignedIn: () => done++,
          ),
        ),
      );
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(done, 0);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.textContaining('did not work'), findsNothing);
    });

    testWidgets('a server message is shown under "or"', (t) async {
      var done = 0;
      await t.pumpWidget(
        host(
          GoogleSignInButton(
            available: true,
            signIn: () async =>
                throw AuthException(AppMessages.forCode('google_conflict')!),
            onSignedIn: () => done++,
          ),
        ),
      );
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(done, 0);
      expect(
        find.textContaining('linked to a different Google'),
        findsOneWidget,
      );
    });

    testWidgets('any other failure shows a plain message', (t) async {
      await t.pumpWidget(
        host(
          GoogleSignInButton(
            available: true,
            signIn: () async => throw StateError('boom'),
            onSignedIn: () {},
          ),
        ),
      );
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(
        find.text('Google sign-in did not work. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('it cannot be tapped twice while it is working', (t) async {
      final gate = Completer<bool>();
      var calls = 0;
      await t.pumpWidget(
        host(
          GoogleSignInButton(
            available: true,
            signIn: () {
              calls++;
              return gate.future;
            },
            onSignedIn: () {},
          ),
        ),
      );
      await t.tap(find.text('Continue with Google'));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.byType(OutlinedButton), warnIfMissed: false);
      await t.pump();
      expect(calls, 1);
      gate.complete(false);
      await t.pumpAndSettle();
    });

    testWidgets('it is disabled while the screen is busy', (t) async {
      var calls = 0;
      await t.pumpWidget(
        host(
          GoogleSignInButton(
            available: true,
            enabled: false,
            signIn: () async {
              calls++;
              return true;
            },
            onSignedIn: () {},
          ),
        ),
      );
      await t.tap(find.byType(OutlinedButton), warnIfMissed: false);
      await t.pump();
      expect(calls, 0);
    });
  });

  group('AuthService and Google', () {
    late AuthService svc;
    late GoogleIdTokenSource original;

    setUp(() {
      svc = AuthService.instance;
      original = svc.googleSource;
    });

    tearDown(() {
      svc.googleSource = original;
    });
    test('availability follows the token source', () {
      svc.googleSource = FakeSource(available: false);
      expect(svc.googleAvailable, isFalse);
      svc.googleSource = FakeSource(available: true);
      expect(svc.googleAvailable, isTrue);
    });

    test(
      'closing the Google sheet returns false without calling the server',
      () async {
        svc.googleSource = FakeSource(token: null);
        expect(await svc.loginWithGoogle(), isFalse);
      },
    );

    test('a confirmation token is passed through', () async {
      svc.googleSource = FakeSource(token: 'abc');
      expect(await svc.googleIdTokenForConfirm(), 'abc');
      svc.googleSource = FakeSource(token: null);
      expect(await svc.googleIdTokenForConfirm(), isNull);
    });

    test('the real source is hidden in a build without a client id', () {
      // No --dart-define in tests, so Google sign-in is off and the app is as before.
      expect(PhoneGoogleSignIn.serverClientId, isEmpty);
      expect(PhoneGoogleSignIn().available, isFalse);
    });

    test('signing out of Google never throws when it is not set up', () async {
      await PhoneGoogleSignIn().signOut();
    });
  });

  group('messages', () {
    test('every new server code has a clear message', () {
      for (final c in [
        'invalid_google_token',
        'google_email_not_verified',
        'google_conflict',
        'google_not_configured',
        'no_password_set',
      ]) {
        final m = AppMessages.forCode(c);
        expect(m, isNotNull, reason: c);
        expect(m!.length, greaterThan(20), reason: c);
      }
    });

    test('the Google failure message tells the person what to do', () {
      expect(AppMessages.googleFailed, contains('try again'));
    });
  });

  group('profile', () {
    test('hasPassword is true unless the server says otherwise', () {
      final base = {
        'id': '1',
        'displayName': 'Ann',
        'email': 'a@b.co',
        'gender': 'female',
        'avatarId': 1,
        'emailVerified': true,
      };
      expect(UserProfile.fromJson(base).hasPassword, isTrue);
      expect(
        UserProfile.fromJson({...base, 'hasPassword': false}).hasPassword,
        isFalse,
      );
      expect(
        UserProfile.fromJson({...base, 'hasPassword': true}).hasPassword,
        isTrue,
      );
    });

    testWidgets('an account made with Google sees an explanation, not a form', (
      t,
    ) async {
      ProfileStore.instance.set(
        const UserProfile(
          id: '1',
          displayName: 'Ann',
          email: 'a@b.co',
          gender: 'female',
          avatarId: 1,
          emailVerified: true,
          hasPassword: false,
        ),
      );
      addTearDown(ProfileStore.instance.clear);
      await t.pumpWidget(const MaterialApp(home: ChangePasswordScreen()));
      expect(find.textContaining('sign in with Google'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
    });

    testWidgets('an account with a password still sees the form', (t) async {
      ProfileStore.instance.clear();
      await t.pumpWidget(const MaterialApp(home: ChangePasswordScreen()));
      expect(find.byType(TextFormField), findsWidgets);
    });
  });
}
