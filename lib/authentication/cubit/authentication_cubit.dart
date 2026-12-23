import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:googleapis_auth/googleapis_auth.dart';

import '../../logs/logs.dart';
import '../../storage/storage_service.dart';
import '../../sync/sync.dart';
import '../google_auth.dart';

part 'authentication_state.dart';

/// The outcome of the user trying to sign in.
enum SignInResult { success, canceled, failed }

class AuthenticationCubit extends Cubit<AuthenticationState> {
  final GoogleAuth _googleAuth;
  final StorageService _storageService;

  AuthenticationCubit._(
    this._googleAuth,
    this._storageService, {
    required AuthenticationState initialState,
  }) : super(initialState);

  static Future<AuthenticationCubit> initialize({
    required GoogleAuth googleAuth,
    required StorageService storageService,
  }) async {
    final String? savedCredentials = await storageService.getValue(
      'accessCredentials',
    );

    AccessCredentials? credentials;
    if (savedCredentials != null && googleAuth.isSupported) {
      final authClient = await googleAuth.getAuthClient();
      // Without a client the user has to sign in again before we can sync.
      if (authClient != null) {
        credentials = AccessCredentials.fromJson(jsonDecode(savedCredentials));
        final syncRepository = await SyncRepository.initialize(authClient);
        await SyncService.initialize(
          storageService: storageService,
          syncRepository: syncRepository,
        );
      }
    }

    return AuthenticationCubit._(
      googleAuth,
      storageService,
      initialState: AuthenticationState(
        accessCredentials: credentials,
        signedIn: (credentials != null),
        waitingForUserToSignIn: false,
      ),
    );
  }

  Future<SignInResult> signIn() async {
    assert(!state.signedIn);

    emit(state.copyWith(waitingForUserToSignIn: true));

    try {
      final accessCredentials = await _googleAuth.signin();
      if (accessCredentials == null) {
        emit(state.copyWith(waitingForUserToSignIn: false));
        return SignInResult.canceled;
      }

      await _storageService.saveValue(
        key: 'accessCredentials',
        value: jsonEncode(accessCredentials.toJson()),
      );

      if (!await _initSyncService()) {
        await _storageService.deleteValue('accessCredentials');
        emit(state.copyWith(waitingForUserToSignIn: false));
        return SignInResult.failed;
      }

      emit(
        state.copyWith(
          accessCredentials: accessCredentials,
          signedIn: true,
          waitingForUserToSignIn: false,
        ),
      );
      return SignInResult.success;
    } catch (e, s) {
      log.w('Unable to sign in', error: e, stackTrace: s);
      emit(state.copyWith(waitingForUserToSignIn: false));
      return SignInResult.failed;
    }
  }

  /// Initialize the sync service once the user has signed in.
  ///
  /// Returns `true` if the sync service was initialized successfully.
  /// Returns `false` if the user is not signed in.
  Future<bool> _initSyncService() async {
    final authClient = await _googleAuth.getAuthClient();
    if (authClient == null) return false;

    final syncRepository = await SyncRepository.initialize(authClient);
    await SyncService.initialize(
      storageService: _storageService,
      syncRepository: syncRepository,
    );

    return true;
  }

  /// Cancel the sign in process.
  Future<void> cancelSignIn() async {
    emit(state.copyWith(signedIn: false, waitingForUserToSignIn: false));
  }

  Future<void> signOut() async {
    await _googleAuth.signOut();
    await _storageService.deleteValue('accessCredentials');

    emit(
      state.copyWith(
        accessCredentials: null,
        signedIn: false,
      ),
    );
  }
}
