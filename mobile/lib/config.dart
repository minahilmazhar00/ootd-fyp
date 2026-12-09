/// Address of the FastAPI backend.
///
/// - Android emulator: use http://10.0.2.2:8000 (the emulator's name for your laptop).
/// - Real phone: use your laptop's Wi-Fi IP from `ipconfig`, e.g. http://192.168.1.5:8000
///   The phone and laptop must be on the same Wi-Fi.
///
/// You can also set it without editing this file:
///   flutter run --dart-define=API_URL=http://192.168.1.5:8000
const String apiBaseUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8000',
);
