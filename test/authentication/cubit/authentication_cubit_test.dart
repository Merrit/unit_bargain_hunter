import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/googleapis_auth.dart';
import 'package:mocktail/mocktail.dart';
import 'package:unit_bargain_hunter/authentication/authentication.dart';
import 'package:unit_bargain_hunter/logs/logs.dart';
import 'package:unit_bargain_hunter/storage/storage_service.dart';

class MockAuthClient extends Mock implements AuthClient {}

class MockGoogleAuth extends Mock implements GoogleAuth {}

class MockStorageService extends Mock implements StorageService {}

void main() {
  final credentials = AccessCredentials(
    AccessToken('Bearer', 'token', DateTime.utc(2030)),
    null,
    GoogleAuth.scopes,
  );

  const signedOut = AuthenticationState(
    accessCredentials: null,
    signedIn: false,
    waitingForUserToSignIn: false,
  );
  final waiting = signedOut.copyWith(waitingForUserToSignIn: true);

  late MockGoogleAuth googleAuth;
  late MockStorageService storageService;

  Future<AuthenticationCubit> createCubit() => AuthenticationCubit.initialize(
    googleAuth: googleAuth,
    storageService: storageService,
  );

  setUpAll(() => LoggingManager.initialize(verbose: false));

  setUp(() {
    googleAuth = MockGoogleAuth();
    when(() => googleAuth.isSupported).thenReturn(true);
    when(() => googleAuth.getAuthClient())
        .thenAnswer((_) async => MockAuthClient());

    storageService = MockStorageService();
    when(() => storageService.getValue(any())).thenAnswer((_) async => null);
    when(() => storageService.deleteValue(any())).thenAnswer((_) async {});
    when(
      () => storageService.saveValue(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((_) async {});
  });

  group('AuthenticationCubit:', () {
    test('successful sign in saves credentials', () async {
      when(() => googleAuth.signin()).thenAnswer((_) async => credentials);
      final cubit = await createCubit();
      final states = expectLater(
        cubit.stream,
        emitsInOrder([
          waiting,
          AuthenticationState(
            accessCredentials: credentials,
            signedIn: true,
            waitingForUserToSignIn: false,
          ),
        ]),
      );

      expect(await cubit.signIn(), SignInResult.success);
      await states;
      verify(
        () => storageService.saveValue(
          key: 'accessCredentials',
          value: jsonEncode(credentials.toJson()),
        ),
      ).called(1);
    });

    test('canceled sign in stops waiting', () async {
      when(() => googleAuth.signin()).thenAnswer((_) async => null);
      final cubit = await createCubit();
      final states = expectLater(
        cubit.stream,
        emitsInOrder([waiting, signedOut]),
      );

      expect(await cubit.signIn(), SignInResult.canceled);
      await states;
    });

    test('failed sign in stops waiting', () async {
      when(() => googleAuth.signin()).thenThrow(Exception('nope'));
      final cubit = await createCubit();
      final states = expectLater(
        cubit.stream,
        emitsInOrder([waiting, signedOut]),
      );

      expect(await cubit.signIn(), SignInResult.failed);
      await states;
    });

    test('sign in fails if no client is available', () async {
      when(() => googleAuth.signin()).thenAnswer((_) async => credentials);
      when(() => googleAuth.getAuthClient()).thenAnswer((_) async => null);
      final cubit = await createCubit();

      expect(await cubit.signIn(), SignInResult.failed);
      expect(cubit.state, signedOut);
      verify(() => storageService.deleteValue('accessCredentials')).called(1);
    });

    group('with saved credentials', () {
      setUp(() {
        when(() => storageService.getValue('accessCredentials'))
            .thenAnswer((_) async => jsonEncode(credentials.toJson()));
      });

      test('starts signed in', () async {
        expect((await createCubit()).state.signedIn, true);
      });

      test('starts signed out if they can not be refreshed', () async {
        when(() => googleAuth.getAuthClient()).thenAnswer((_) async => null);
        expect((await createCubit()).state, signedOut);
      });

      test('ignores them if signing in is not supported', () async {
        when(() => googleAuth.isSupported).thenReturn(false);
        expect((await createCubit()).state, signedOut);
        verifyNever(() => googleAuth.getAuthClient());
      });
    });
  });
}
