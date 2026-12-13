import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/api_repository.dart';
import '../data/demo_repository.dart';
import '../data/local_store.dart';
import '../data/repository.dart';

/// Provided in main() once SharedPreferences has loaded.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

final storeProvider = Provider<LocalStore>((ref) => LocalStore(ref.watch(prefsProvider)));

/// User session, preferences and app settings (all stored on the phone).
class AppSettings {
  final bool onboarded;
  final bool signedIn;
  final String userName;
  final String email;
  final bool demoMode;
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
    this.signedIn = false,
    this.userName = '',
    this.email = '',
    this.demoMode = false,
    this.serverUrl = apiBaseUrl,
    this.favouriteMoods = const {},
    this.lovedColours = const {},
    this.avoidColours = const {},
    this.notifyDailyOutfit = true,
    this.notifyRediscover = true,
    this.notifyPlanner = false,
    this.learnFromFeedback = true,
  });

  String get firstName => userName.trim().isEmpty ? 'lovely' : userName.trim().split(' ').first;
  String get initial => userName.trim().isEmpty ? 'O' : userName.trim()[0].toUpperCase();

  AppSettings copyWith({
    bool? onboarded,
    bool? signedIn,
    String? userName,
    String? email,
    bool? demoMode,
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
        signedIn: signedIn ?? this.signedIn,
        userName: userName ?? this.userName,
        email: email ?? this.email,
        demoMode: demoMode ?? this.demoMode,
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
        'signedIn': signedIn,
        'userName': userName,
        'email': email,
        'demoMode': demoMode,
        'serverUrl': serverUrl,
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
      signedIn: j['signedIn'] as bool? ?? false,
      userName: j['userName'] as String? ?? '',
      email: j['email'] as String? ?? '',
      demoMode: j['demoMode'] as bool? ?? false,
      serverUrl: j['serverUrl'] as String? ?? apiBaseUrl,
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
    return json == null ? const AppSettings() : AppSettings.fromJson(json);
  }

  Future<void> update(AppSettings Function(AppSettings) change) async {
    state = change(state);
    await ref.read(storeProvider).writeJson(_key, state.toJson());
  }

  Future<void> signIn({required String email, String? name}) =>
      update((s) => s.copyWith(signedIn: true, email: email, userName: name ?? s.userName));

  Future<void> signOut() => update((s) => s.copyWith(signedIn: false));

  /// Accounts are local in this prototype (real authentication is planned for FYP-2):
  /// we remember registered emails, never passwords.
  bool isRegistered(String email) =>
      (ref.read(storeProvider).readJson<List<dynamic>>('accounts') ?? []).contains(email.toLowerCase());

  Future<void> register(String email) async {
    final store = ref.read(storeProvider);
    final list = (store.readJson<List<dynamic>>('accounts') ?? []).cast<String>();
    await store.writeJson('accounts', {...list, email.toLowerCase()}.toList());
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// The active data source: the real backend, or the offline demo wardrobe.
final repositoryProvider = Provider<WardrobeRepository>((ref) {
  final demo = ref.watch(settingsProvider.select((s) => s.demoMode));
  final url = ref.watch(settingsProvider.select((s) => s.serverUrl));
  final store = ref.watch(storeProvider);
  return demo ? DemoRepository(store) : ApiRepository(url, store);
});
