import 'dart:convert';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart';
import 'package:http/io_client.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;

import '../logs/logs.dart';
import '../storage/storage_service.dart';

abstract class GoogleAuthIds {
  static const String desktopClientIdString =
      '489801959946-a4f66p59bl7lbhcdan9qgs0kroplc2b9.apps.googleusercontent.com';
  static const String desktopClientSecret =
      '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';
  static final ClientId desktopClientId = ClientId(
    desktopClientIdString,
    desktopClientSecret,
  );

  static const String androidClientIdString =
      '489801959946-jhunhbd9fogdu0qnh6lh2vse1cg87voo.apps.googleusercontent.com';
  static final ClientId androidClientId = ClientId(androidClientIdString);

  /// Used on Android, which requires the ID of a web client to sign in.
  static const String webClientId =
      '489801959946-smgnr4n23vt0ab658jdbf8q1pfefht23.apps.googleusercontent.com';

  static ClientId get clientId {
    switch (defaultTargetPlatform) {
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return desktopClientId;
      case TargetPlatform.android:
        return androidClientId;
      default:
        return ClientId('', '');
    }
  }
}

class GoogleAuth {
  static final scopes = [DriveApi.driveFileScope];

  /// Whether signing in is supported on this platform.
  bool get isSupported => !kIsWeb;

  static Future<void>? _googleSignInInitialization;

  /// Initializes the `google_sign_in` package, which must happen only once.
  static Future<void> _initializeGoogleSignIn() async {
    final initialization = _googleSignInInitialization ??= GoogleSignIn.instance
        .initialize(serverClientId: GoogleAuthIds.webClientId);

    try {
      await initialization;
    } catch (_) {
      // Allow trying again.
      _googleSignInInitialization = null;
      rethrow;
    }
  }

  /// Interactively sign in.
  ///
  /// Returns null if the user canceled. Throws if signing in failed.
  Future<AccessCredentials?> signin() async {
    if (!isSupported) {
      throw UnsupportedError('Signing in is not supported on this platform.');
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        return await _googleSignInAuth();
      default:
        return await _googleApisAuth();
    }
  }

  /// Authenticates via the `googleapis_auth` package.
  ///
  /// Supports all platforms, but is not as stable or nice to use as the
  /// `google_sign_in` package.
  Future<AccessCredentials?> _googleApisAuth() async {
    final AutoRefreshingAuthClient client = await clientViaUserConsent(
      GoogleAuthIds.clientId,
      scopes,
      launchAuthUrl,
    );

    return client.credentials;
  }

  /// Authenticates via the `google_sign_in` package.
  ///
  /// Used on Android & iOS.
  Future<AccessCredentials?> _googleSignInAuth() async {
    try {
      await _initializeGoogleSignIn();
      final account = await GoogleSignIn.instance.authenticate();
      final authorizationClient = account.authorizationClient;

      // Only ask the user for access if they haven't granted it before.
      final authorization =
          await authorizationClient.authorizationForScopes(scopes) ??
          await authorizationClient.authorizeScopes(scopes);

      return authorization.authClient(scopes: scopes).credentials;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled &&
          !_isMisreportedFailure(e)) {
        log.i('Sign in was canceled.');
        return null;
      }

      rethrow;
    }
  }

  /// Whether [e] is a failure that Android reports as the user canceling.
  ///
  /// Happens after choosing an account if Google doesn't recognize the app, for
  /// example because it is signed with a key that isn't registered. Only the
  /// description tells it apart: "[16] Account reauth failed."
  static bool _isMisreportedFailure(GoogleSignInException e) {
    return e.description?.toLowerCase().contains('reauth failed') ?? false;
  }

  /// google_sign_in doesn't provide us with a refresh token, so this is a
  /// workaround to refresh authentication for platforms that use google_sign_in
  ///
  /// Never prompts the user. Returns null if they need to sign in again.
  static Future<AuthClient?> refreshAuthClient() async {
    try {
      await _initializeGoogleSignIn();
      final account = await GoogleSignIn.instance
          .attemptLightweightAuthentication();
      final authorization = await account?.authorizationClient
          .authorizationForScopes(scopes);

      return authorization?.authClient(scopes: scopes);
    } on GoogleSignInException catch (e) {
      log.w('Unable to refresh authentication', error: e);
      return null;
    }
  }

  Future<bool> launchAuthUrl(String url) async {
    final uri = Uri.tryParse(url);

    if (uri == null) {
      log.e('Unable to parse url: $url');
      return false;
    }

    try {
      return await url_launcher.launchUrl(uri);
    } on PlatformException catch (e) {
      log.e('Could not launch url: $url', error: e);
      return false;
    }
  }

  /// Returns an `AuthClient` that can be used to make authenticated requests.
  Future<AuthClient?> getAuthClient() async {
    final clientId = GoogleAuthIds.clientId;
    final credentials = await StorageService.instance?.getValue(
      'accessCredentials',
    );

    if (credentials == null) return null;

    final accessCredentials = AccessCredentials.fromJson(
      json.decode(credentials),
    );

    AuthClient? client;
    // `google_sign_in` can't get us a refresh token, so.
    if (accessCredentials.refreshToken != null) {
      client = autoRefreshingClient(
        clientId,
        accessCredentials,
        Client(),
      );
    } else {
      client = await GoogleAuth.refreshAuthClient();
    }

    return client;
  }

  Future<void> signOut() async {
    // Specific signout only seems needed for the google_sign_in package.
    if (defaultTargetPlatform != TargetPlatform.android) return;

    try {
      await _initializeGoogleSignIn();
      await GoogleSignIn.instance.disconnect();
    } on GoogleSignInException catch (e) {
      log.w('Unable to disconnect the Google account', error: e);
    }
  }
}

class GoogleHttpClient extends IOClient {
  final Map<String, String> _headers;

  GoogleHttpClient(this._headers);

  @override
  Future<IOStreamedResponse> send(BaseRequest request) =>
      super.send(request..headers.addAll(_headers));
}
