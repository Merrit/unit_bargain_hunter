import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:unit_bargain_hunter/authentication/authentication.dart';
import 'package:unit_bargain_hunter/logs/logs.dart';

class MockGoogleSignInPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements GoogleSignInPlatform {}

void main() {
  late MockGoogleSignInPlatform platform;

  /// Answers requests for access, depending on whether the user is prompted.
  void mockAuthorization({required String? silent, String? prompted}) {
    when(() => platform.clientAuthorizationTokensForScopes(any()))
        .thenAnswer((invocation) async {
          final params =
              invocation.positionalArguments.single
                  as ClientAuthorizationTokensForScopesParameters;
          final token = params.request.promptIfUnauthorized ? prompted : silent;
          return token == null
              ? null
              : ClientAuthorizationTokenData(accessToken: token);
        });
  }

  setUpAll(() async {
    await LoggingManager.initialize(verbose: false);
    registerFallbackValue(const InitParameters());
    registerFallbackValue(const AuthenticateParameters());
    registerFallbackValue(const AttemptLightweightAuthenticationParameters());
    registerFallbackValue(
      const ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: [],
          userId: null,
          email: null,
          promptIfUnauthorized: false,
        ),
      ),
    );
  });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    platform = MockGoogleSignInPlatform();
    GoogleSignInPlatform.instance = platform;
    when(() => platform.init(any())).thenAnswer((_) async {});
    when(() => platform.authenticationEvents).thenReturn(null);
    when(() => platform.authenticate(any())).thenAnswer(
      (_) async => const AuthenticationResults(
        user: GoogleSignInUserData(email: 'user@example.com', id: '1'),
        authenticationTokens: AuthenticationTokenData(idToken: 'id'),
      ),
    );
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('GoogleAuth on Android:', () {
    test('uses access that was granted before', () async {
      mockAuthorization(silent: 'silent');
      final credentials = await GoogleAuth().signin();
      expect(credentials?.accessToken.data, 'silent');
    });

    test('asks for access if not granted before', () async {
      mockAuthorization(silent: null, prompted: 'prompted');
      final credentials = await GoogleAuth().signin();
      expect(credentials?.accessToken.data, 'prompted');
    });

    test('returns null if the user cancels', () async {
      when(() => platform.authenticate(any())).thenThrow(
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
      );
      expect(await GoogleAuth().signin(), null);
    });

    test('throws if Android reports a failure as canceled', () async {
      when(() => platform.authenticate(any())).thenThrow(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: '[16] Account reauth failed.',
        ),
      );
      expect(GoogleAuth().signin(), throwsA(isA<GoogleSignInException>()));
    });

    test('throws on other errors', () async {
      when(() => platform.authenticate(any())).thenThrow(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.clientConfigurationError,
        ),
      );
      expect(GoogleAuth().signin(), throwsA(isA<GoogleSignInException>()));
    });

    test('refreshing never prompts the user', () async {
      when(() => platform.attemptLightweightAuthentication(any()))
          .thenAnswer((_) async => null);
      expect(await GoogleAuth.refreshAuthClient(), null);
      verifyNever(() => platform.authenticate(any()));
    });
  });
}
