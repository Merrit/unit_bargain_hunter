import 'package:window_manager/window_manager.dart';

import '../logs/logs.dart';

/// Manages the application window on desktop platforms.
class AppWindow {
  final Window _window;

  AppWindow._(this._window);

  /// The application window.
  ///
  /// Is null on platforms other than desktop, or if the window wasn't found.
  static AppWindow? instance;

  static void initialize() {
    log.i('Initializing desktop application window.');

    final window = WindowManager.instance.getCurrent();
    if (window == null) {
      log.e('Unable to find the application window.');
      return;
    }

    window.title = 'Unit Bargain Hunter';
    instance = AppWindow._(window);
  }

  /// Whether the application is currently exiting.
  ///
  /// This is used to prevent the application from running the exit logic
  /// multiple times while the window is closing.
  bool _exitingApp = false;

  /// Whether the exit logic is done, and the window can really close.
  bool _readyToClose = false;

  /// When the user closes the window, hide it and run [beforeExit] before the
  /// application is exited.
  void runBeforeExit(Future<void> Function() beforeExit) {
    _window.addListener((event) async {
      if (event is! WindowCloseRequestedEvent || _readyToClose) return;

      event.request.cancel();
      if (_exitingApp) return;
      _exitingApp = true;

      log.t('Caught window close event. Hiding window before exiting.');
      _window.hide();
      try {
        await beforeExit();
      } catch (e, s) {
        log.e('Error while preparing to exit', error: e, stackTrace: s);
      }

      log.t('Exiting application.');
      _readyToClose = true;
      _window.close();
    });
  }
}
