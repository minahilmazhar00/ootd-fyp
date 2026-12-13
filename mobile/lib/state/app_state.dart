import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/api_repository.dart';
import '../data/local_store.dart';
import '../data/repository.dart';
import 'session.dart';

/// Provided in main() once SharedPreferences has loaded.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

final storeProvider = Provider<LocalStore>((ref) => LocalStore(ref.watch(prefsProvider)));

/// Device settings (onboarding, data source, server address) plus the user's style preferences.
/// Preferences are also saved on the account (users.preferences), so they follow the user.
class AppSettings {
  final bool onboarded;
  final String serverUrl;
  final Set<String> favouriteMoods;
  final Set<String> lovedColours;
  final Set<String> avoidColours;
  final bool notifyDailyOutfit;
  final bool notifyRediscover;
  final bool notifyPlanner;
  final bool learnFromFeedback;

  const AppSettings({
    this.onboarded = false,
    this.serverUrl = apiBaseUrl,
    this.favouriteMoods = const {},
    this.lovedColours = const {},
    this.avoidColours = const {},
    this.notifyDailyOutfit = true,
    this.notifyRediscover = true,
    this.notifyPlanner = false,
    this.learnFromFeedback = true,
  });

  AppSettings copyWith({
    bool? onboarded,
    String? serverUrl,
    Set<String>? favouriteMoods,
    Set<String>? lovedColours,
    Set<String>? avoidColours,
    bool? notifyDailyOutfit,
    bool? notifyRediscover,
    bool? notifyPlanner,
    bool? learnFromFeedback,
  }) =>
      AppSettings(
        onboarded: onboarded ?? this.onboarded,
        serverUrl: serverUrl ?? this.serverUrl,
        favouriteMoods: favouriteMoods ?? this.favouriteMoods,
        lovedColours: lovedColours ?? this.lovedColours,
        avoidColours: avoidColours ?? this.avoidColours,
        notifyDailyOutfit: notifyDailyOutfit ?? this.notifyDailyOutfit,
        notifyRediscover: notifyRediscover ?? this.notifyRediscover,
        notifyPlanner: notifyPlanner ?? this.notifyPlanner,
        learnFromFeedback: learnFromFeedback ?? this.learnFromFeedback,
      );

  Map<String, dynamic> toJson() => {
        'onboarded': onboarded,
        'serverUrl': serverUrl,
        ...preferencesJson(),
      };

  /// The part saved on the account.
  Map<String, dynamic> preferencesJson() => {
        'favouriteMoods': favouriteMoods.toList(),
        'lovedColours': lovedColours.toList(),
        'avoidColours': avoidColours.toList(),
        'notifyDailyOutfit': notifyDailyOutfit,
        'notifyRediscover': notifyRediscover,
        'notifyPlanner': notifyPlanner,
        'learnFromFeedback': learnFromFeedback,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    Set<String> set(String k) => ((j[k] as List<dynamic>?) ?? []).cast<String>().toSet();
    return AppSettings(
      onboarded: j['onboarded'] as bool? ?? false,
      serverUrl: usableServerUrl(j['serverUrl'] as String?),
      favouriteMoods: set('favouriteMoods'),
      lovedColours: set('lovedColours'),
      avoidColours: set('avoidColours'),
      notifyDailyOutfit: j['notifyDailyOutfit'] as bool? ?? true,
      notifyRediscover: j['notifyRediscover'] as bool? ?? true,
      notifyPlanner: j['notifyPlanner'] as bool? ?? false,
      learnFromFeedback: j['learnFromFeedback'] as bool? ?? true,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'settings';

  @override
  AppSettings build() {
    final json = ref.read(storeProvider).readJson<Map<String, dynamic>>(_key);
    return json == null ? AppSettings(serverUrl: defaultServerUrl) : AppSettings.fromJson(json);
  }

  /// Changes settings; style preferences are also saved on the signed-in account.
  Future<void> update(AppSettings Function(AppSettings) change) async {
    final before = state.preferencesJson();
    state = change(state);
    await ref.read(storeProvider).writeJson(_key, state.toJson());
    final after = state.preferencesJson();
    if (jsonEncode(before) != jsonEncode(after) && ref.read(sessionProvider) != null) {
      try {
        await ref.read(sessionProvider.notifier).saveProfile(preferences: after);
      } catch (_) {
        // Kept on the phone; the full set is sent again with the next successful change.
      }
    }
  }

  /// Takes the preferences stored on the account (after sign-in).
  void loadPreferences(Map<String, dynamic> prefs) {
    if (prefs.isEmpty) return;
    final device = state.toJson()..removeWhere((k, _) => prefs.containsKey(k));
    state = AppSettings.fromJson({...device, ...prefs});
    ref.read(storeProvider).writeJson(_key, state.toJson());
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// The data source: always the OOTD server, as the signed-in user.
final repositoryProvider = Provider<WardrobeRepository>((ref) {
  final url = ref.watch(settingsProvider.select((s) => s.serverUrl));
  final token = ref.watch(sessionProvider.select((s) => s?.token));
  return ApiRepository(url, token, onUnauthorised: () => ref.read(sessionProvider.notifier).expire());
});
