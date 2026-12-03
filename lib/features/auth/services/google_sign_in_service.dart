import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/errors/app_messages.dart';
import 'auth_service.dart';

/// Where the Google ID token comes from. The phone version below uses Google's
/// own sign-in sheet; tests use a fake.
abstract class GoogleIdTokenSource {
  /// False when this build has no Google client id, so the button is hidden and
  /// the app works as it did before.
  bool get available;

  /// Opens Google's account sheet and returns an ID token for MindPal's
  /// server, or null when the person closed the sheet.
  Future<String?> getIdToken();

  /// Forgets the chosen Google account on this phone (so the next sign-in shows
  /// the account list again). Never throws.
  Future<void> signOut();
}

/// The real thing, on the phone.
///
/// Build with `--dart-define=GOOGLE_SERVER_CLIENT_ID=<Web client id>`. That is
/// the OAuth client of type "Web application"; the server checks that the
/// token was made for it. Nothing secret is involved: a client id is public.
class PhoneGoogleSignIn implements GoogleIdTokenSource {
  static const String serverClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  bool _ready = false;

  @override
  bool get available => serverClientId.isNotEmpty;

  Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize(serverClientId: serverClientId);
    _ready = true;
  }

  @override
  Future<String?> getIdToken() async {
    try {
      await _init();
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw AuthException(AppMessages.googleFailed, code: 'google_failed');
      }
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw AuthException(AppMessages.googleFailed, code: 'google_failed');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      if (!available) return;
      await _init();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Nothing to forget, or Google is not reachable. Either way we are done.
    }
  }
}
