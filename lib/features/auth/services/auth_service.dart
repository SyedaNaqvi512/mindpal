import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_messages.dart';
import '../../account/models/user_profile.dart';
import '../../../core/user_scope.dart';
import 'google_sign_in_service.dart';

class AuthException implements Exception {
  AuthException(this.message, {this.code});
  final String message;

  /// Stable error code from the server (for example `invalid_code`).
  final String? code;

  @override
  String toString() => message;
}

class SessionExpiredException extends AuthException {
  SessionExpiredException()
    : super(AppMessages.sessionExpired, code: 'invalid_token');
}

/// Login was refused only because the email is not verified yet.
class EmailNotVerifiedException extends AuthException {
  EmailNotVerifiedException(this.email)
    : super(AppMessages.forCode('email_not_verified')!,
          code: 'email_not_verified');
  final String email;
}

class RegisterResult {
  const RegisterResult({
    required this.verificationRequired,
    required this.email,
  });
  final bool verificationRequired;
  final String email;
}

Map<String, dynamic> decodeJson(String body) {
  try {
    final value = jsonDecode(body);
    return value is Map<String, dynamic> ? value : {};
  } catch (_) {
    return {};
  }
}

/// The first field-level message the server named, if any.
String? fieldError(Map<String, dynamic> d) {
  final errors = d['errors'];
  if (errors is Map && errors.isNotEmpty) {
    final first = errors.values.first;
    if (first is List && first.isNotEmpty) return first.first.toString();
  }
  return null;
}

/// Turns the server's error format (RFC 9457) into one clear sentence.
String problemMessage(Map<String, dynamic> d, [int? status]) =>
    AppMessages.resolve(
      code: d['code'] as String?,
      status: status,
      fieldError: fieldError(d),
    );

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:5141',
  );
  static const _json = {'Content-Type': 'application/json'};
  static const _kAccess = 'mindpal_access_token';
  static const _kRefresh = 'mindpal_refresh_token';
  static const networkCode = 'network';

  // resetOnError: false, so a read error never wipes the other stored secrets.
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  final http.Client _client = http.Client();
  String? _access;

  /// Where Google ID tokens come from. Tests replace this with a fake.
  GoogleIdTokenSource googleSource = PhoneGoogleSignIn();

  /// Whether this build can sign in with Google (it has a client id).
  bool get googleAvailable => googleSource.available;

  Future<bool> isSignedIn() async {
    try {
      final t = await _storage.read(key: _kRefresh);
      return t != null && t.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  // ---- public (no token) calls -------------------------------------------

  Future<RegisterResult> register({
    required String name,
    required String email,
    required String password,
    required String gender,
  }) async {
    final r = await _post('/auth/register', {
      'displayName': name.trim(),
      'email': email.trim(),
      'password': password,
      'gender': gender,
    });
    final data = decodeJson(r.body);
    if (r.statusCode != 200 && r.statusCode != 201) throw _error(data, r.statusCode);
    final auth = data['auth'];
    final required = (data['verificationRequired'] as bool?) ?? false;
    if (!required && auth is Map<String, dynamic>) await _saveSession(auth);
    return RegisterResult(
      verificationRequired: required,
      email: (data['email'] as String?) ?? email.trim(),
    );
  }

  Future<void> login(String email, String password) async {
    final r = await _post('/auth/login', {
      'email': email.trim(),
      'password': password,
    });
    final data = decodeJson(r.body);
    if (r.statusCode == 200) {
      await _saveSession(data);
      return;
    }
    if (data['code'] == 'email_not_verified') {
      throw EmailNotVerifiedException(email.trim());
    }
    throw _error(data, r.statusCode);
  }

  /// Sign in (or create the account) with Google. Returns false when the person
  /// closed Google's sheet. The server checks the token itself; Google has
  /// already verified the e-mail, so no code is needed.
  Future<bool> loginWithGoogle() async {
    final idToken = await googleSource.getIdToken();
    if (idToken == null) return false;
    final r = await _post('/auth/google', {'idToken': idToken});
    final data = decodeJson(r.body);
    if (r.statusCode == 200) {
      await _saveSession(data);
      await _checkGenderPrompt(data);
      return true;
    }
    throw _error(data, r.statusCode);
  }

  // ---- gender question after Google sign-in ------------------------------
  // Google does not tell us the gender, so a Google account starts as
  // "prefer not to say". The person is asked once (and can skip). The answer
  // is remembered per account on the phone.

  static const _kGenderAsked = 'gender_asked';

  /// True when the app should ask for the gender right after this sign-in.
  bool genderPromptPending = false;

  Future<void> _checkGenderPrompt(Map<String, dynamic> data) async {
    genderPromptPending = false;
    try {
      final user = data['user'];
      final gender = user is Map ? user['gender'] as String? : null;
      if (gender != 'unspecified') return;
      final prefs = await SharedPreferences.getInstance();
      genderPromptPending = !(prefs.getBool(UserScope.key(_kGenderAsked)) ?? false);
    } catch (_) {
      genderPromptPending = false;
    }
  }

  /// The question was answered or skipped: do not ask again for this account.
  Future<void> markGenderAsked() async {
    genderPromptPending = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(UserScope.key(_kGenderAsked), true);
    } catch (_) {}
  }

  /// A fresh Google token to confirm a sensitive step (deleting the account)
  /// for an account that has no password. Null when the person closed the sheet.
  Future<String?> googleIdTokenForConfirm() => googleSource.getIdToken();

  /// Checks the emailed code. On success the user is signed in.
  Future<void> verifyEmail(String email, String code) async {
    final r = await _post('/auth/verify-email', {
      'email': email.trim(),
      'code': code.trim(),
    });
    final data = decodeJson(r.body);
    if (r.statusCode != 200) throw _error(data, r.statusCode);
    await _saveSession(data);
  }

  Future<void> resendVerification(String email) async {
    final r = await _post('/auth/resend-verification', {'email': email.trim()});
    if (r.statusCode != 202 && r.statusCode != 200) {
      throw _error(decodeJson(r.body), r.statusCode);
    }
  }

  Future<void> forgotPassword(String email) async {
    final r = await _post('/auth/forgot-password', {'email': email.trim()});
    if (r.statusCode != 202 && r.statusCode != 200) {
      throw _error(decodeJson(r.body), r.statusCode);
    }
  }

  Future<void> resetPassword(
    String email,
    String code,
    String newPassword,
  ) async {
    final r = await _post('/auth/reset-password', {
      'email': email.trim(),
      'code': code.trim(),
      'newPassword': newPassword,
    });
    if (r.statusCode != 204 && r.statusCode != 200) {
      throw _error(decodeJson(r.body), r.statusCode);
    }
  }

  // ---- signed-in calls ---------------------------------------------------

  Future<UserProfile> fetchProfile() async {
    final r = await authorizedGet('/me');
    if (r.statusCode != 200) throw _error(decodeJson(r.body), r.statusCode);
    return UserProfile.fromJson(decodeJson(r.body));
  }

  Future<UserProfile> updateProfile({
    String? displayName,
    int? avatarId,
    String? gender,
  }) async {
    final r = await authorizedRequest('PATCH', '/me', {
      'displayName': ?displayName?.trim(),
      'avatarId': ?avatarId,
      'gender': ?gender,
    });

    if (r.statusCode != 200) throw _error(decodeJson(r.body), r.statusCode);

    return UserProfile.fromJson(decodeJson(r.body));
  }

  /// The server signs out every other device and returns fresh tokens for this one.
  Future<void> changePassword(String current, String next) async {
    final r = await authorizedPost('/me/password', {
      'currentPassword': current,
      'newPassword': next,
    });
    final data = decodeJson(r.body);
    if (r.statusCode != 200) throw _error(data, r.statusCode);
    await _saveSession(data);
  }

  // ---- plumbing ----------------------------------------------------------

  AuthException _error(Map<String, dynamic> d, [int? status]) {
    final code = d['code'] as String?;
    return AuthException(
      AppMessages.resolve(
        code: code,
        status: status,
        fieldError: fieldError(d),
      ),
      code: code,
    );
  }

  Future<http.Response> _post(String path, Map<String, dynamic> body) async {
    try {
      return await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: _json,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 70));
    } catch (e) {
      throw AuthException(await AppMessages.forNetworkError(e),
          code: networkCode);
    }
  }

  Future<void> _saveSession(Map<String, dynamic> d) async {
    final access = d['accessToken'] as String;
    final refresh = d['refreshToken'] as String;
    await _storage.write(key: _kAccess, value: access);
    await _storage.write(key: _kRefresh, value: refresh);
    _access = access;

    // Open this account's own space on the phone (its journal, PIN and
    // reminders). Nothing happens if it is already open.
    final user = d['user'];
    final id = (user is Map ? user['id'] as String? : null) ?? jwtSubject(access);
    if (id == null) throw AuthException(AppMessages.generic);
    await UserScope.enter(id);
  }

  /// The account named by the saved login, for phones that were signed in
  /// before accounts had their own space. Null when signed out.
  Future<String?> savedUserId() async {
    try {
      final t = await _storage.read(key: _kAccess) ?? await _storage.read(key: _kRefresh);
      return t == null ? null : jwtSubject(t);
    } catch (_) {
      return null;
    }
  }

  /// Request with the access token. On 401 it refreshes the tokens once and retries.
  Future<http.Response> authorizedRequest(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) => _withRefresh(() => _send(method, path, body));

  /// Like [authorizedRequest] but the body is raw bytes (the encrypted backup),
  /// with its own headers and a longer wait for slow connections.
  Future<http.Response> authorizedBytes(
    String method,
    String path, {
    List<int>? bytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 90),
  }) => _withRefresh(
    () => _sendBytes(method, path, bytes, headers, timeout),
  );

  Future<http.Response> _withRefresh(
    Future<http.Response> Function() send,
  ) async {
    _access ??= await _storage.read(key: _kAccess);
    http.Response r;
    try {
      r = await send();
      if (r.statusCode == 401) {
        if (!await _refresh()) {
          await _clear();
          throw SessionExpiredException();
        }
        r = await send();
        if (r.statusCode == 401) {
          await _clear();
          throw SessionExpiredException();
        }
      }
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(await AppMessages.forNetworkError(e),
          code: networkCode);
    }
    return r;
  }

  Future<http.Response> authorizedPost(
    String path,
    Map<String, dynamic> body,
  ) => authorizedRequest('POST', path, body);

  Future<http.Response> authorizedGet(String path) =>
      authorizedRequest('GET', path);

  Future<http.Response> authorizedPut(String path, Map<String, dynamic> body) =>
      authorizedRequest('PUT', path, body);

  Future<http.Response> authorizedDelete(String path) =>
      authorizedRequest('DELETE', path);

  Future<http.Response> _send(
    String method,
    String path,
    Map<String, dynamic>? body,
  ) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers.addAll({
      ..._json,
      if (_access != null) 'Authorization': 'Bearer $_access',
    });
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 20));
    return http.Response.fromStream(streamed);
  }

  Future<http.Response> _sendBytes(
    String method,
    String path,
    List<int>? bytes,
    Map<String, String> headers,
    Duration timeout,
  ) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers.addAll({
      ..._json,
      if (_access != null) 'Authorization': 'Bearer $_access',
      ...headers,
    });
    if (bytes != null) request.bodyBytes = bytes;
    final streamed = await _client.send(request).timeout(timeout);
    return http.Response.fromStream(streamed);
  }

  /// true = new tokens saved, false = server rejected the refresh token.
  /// Network problems are thrown, so a bad connection never signs the user out.
  Future<bool> _refresh() async {
    final rt = await _storage.read(key: _kRefresh);
    if (rt == null) return false;
    final r = await _client
        .post(
          Uri.parse('$baseUrl/auth/refresh'),
          headers: _json,
          body: jsonEncode({'refreshToken': rt}),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode == 401 || r.statusCode == 400) return false;
    if (r.statusCode != 200) throw Exception('Refresh failed');
    await _saveSession(decodeJson(r.body));
    return true;
  }

  Future<void> logout() async {
    try {
      final rt = await _storage.read(key: _kRefresh);
      if (rt != null) {
        await _client
            .post(
              Uri.parse('$baseUrl/auth/logout'),
              headers: _json,
              body: jsonEncode({'refreshToken': rt}),
            )
            .timeout(const Duration(seconds: 10));
      }
    } catch (_) {}
    await googleSource.signOut();
    await _clear();
  }

  Future<void> _clear() async {
    // Close this account's space (nothing is deleted; signing in again opens it).
    await UserScope.leave();
    _access = null;
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
  }
}

/// The "sub" (account id) inside a JWT, or null when it cannot be read. The
/// token is not checked here: the server does that. This only names the account
/// whose local data to open.
String? jwtSubject(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
    final sub = (jsonDecode(payload) as Map)['sub'];
    return sub is String && UserScope.isValidId(sub) ? sub : null;
  } catch (_) {
    return null;
  }
}
