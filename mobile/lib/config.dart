import 'package:flutter/foundation.dart' show kIsWeb;

/// Address of the FastAPI backend.
///
/// - Android emulator: http://10.0.2.2:8000 (the emulator's name for your laptop) - the default.
/// - Web (Chrome): the same computer that serves the page, port 8000 - picked automatically.
/// - Real phone: your laptop's Wi-Fi IP from `ipconfig`, e.g. http://192.168.1.5:8000
///   The phone and laptop must be on the same Wi-Fi.
///
/// You can also set it without editing this file:
///   flutter run --dart-define=API_URL=http://192.168.1.5:8000
/// or in the app: Sign in > Server settings.
const String _definedUrl = String.fromEnvironment('API_URL');
const String apiBaseUrl = _definedUrl == '' ? 'http://10.0.2.2:8000' : _definedUrl;

/// The emulator-only address can never work in a desktop browser.
const String _emulatorUrl = 'http://10.0.2.2:8000';

/// Default server for this platform.
String get defaultServerUrl =>
    kIsWeb && _definedUrl == '' ? 'http://${Uri.base.host.isEmpty ? 'localhost' : Uri.base.host}:8000' : apiBaseUrl;

/// Fixes a saved address that can't work here (the emulator address in a browser).
String usableServerUrl(String? saved) =>
    saved == null || saved.isEmpty || (kIsWeb && saved == _emulatorUrl) ? defaultServerUrl : saved;
