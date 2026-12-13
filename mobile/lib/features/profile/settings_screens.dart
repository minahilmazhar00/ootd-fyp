import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';
import '../../state/app_state.dart';
import '../../state/wardrobe_state.dart';

/// Style preferences: favourite moods + whether the stylist learns from feedback.
class StylePreferencesScreen extends ConsumerWidget {
  const StylePreferencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Scaffold(
      body: ScreenBody(
        children: [
          const PageHeader(
            eyebrow: 'Profile / Preferences',
            title: 'Style preferences',
            subtitle: 'Moods you reach for most. Your stylist starts here.',
            showBack: true,
          ),
          const SizedBox(height: AppSpace.xl),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: AppSpace.md,
            crossAxisSpacing: AppSpace.md,
            childAspectRatio: 1.9,
            children: [
              for (final m in moods)
                Pressable(
                  onTap: () => notifier.update((x) {
                    final set = {...x.favouriteMoods};
                    set.contains(m.key) ? set.remove(m.key) : set.add(m.key);
                    return x.copyWith(favouriteMoods: set);
                  }),
                  semanticLabel: m.label,
                  child: AnimatedContainer(
                    duration: AppMotion.medium,
                    padding: const EdgeInsets.all(AppSpace.md),
                    decoration: BoxDecoration(
                      color: m.color,
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                      border: Border.all(
                        color: s.favouriteMoods.contains(m.key)
                            ? AppColors.cocoa
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.label, style: AppText.cardTitle),
                              Text(
                                m.tagline,
                                style: AppText.meta.copyWith(fontSize: 12),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (s.favouriteMoods.contains(m.key))
                          const Icon(
                            Icons.favorite_rounded,
                            color: AppColors.cocoa,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          SettingsTile(
            title: 'Learn from my feedback',
            subtitle: 'Likes, passes and saves fine-tune future looks',
            trailing: Switch(
              value: s.learnFromFeedback,
              onChanged: (v) =>
                  notifier.update((x) => x.copyWith(learnFromFeedback: v)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Colour palette: colours to favour or avoid in suggestions.
class ColourPaletteScreen extends ConsumerWidget {
  const ColourPaletteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    void cycle(String c) => notifier.update((x) {
      final love = {...x.lovedColours}, avoid = {...x.avoidColours};
      if (love.contains(c)) {
        love.remove(c);
        avoid.add(c);
      } else if (avoid.contains(c)) {
        avoid.remove(c);
      } else {
        love.add(c);
      }
      return x.copyWith(lovedColours: love, avoidColours: avoid);
    });

    return Scaffold(
      body: ScreenBody(
        children: [
          const PageHeader(
            eyebrow: 'Profile / Palette',
            title: 'Colour palette',
            subtitle:
                'Tap once to love a colour, twice to avoid it, again to reset.',
            showBack: true,
          ),
          const SizedBox(height: AppSpace.xl),
          Wrap(
            spacing: AppSpace.md,
            runSpacing: AppSpace.lg,
            children: [
              for (final c in namedColours.keys)
                Pressable(
                  onTap: () => cycle(c),
                  semanticLabel:
                      '$c${s.lovedColours.contains(c)
                          ? ', loved'
                          : s.avoidColours.contains(c)
                          ? ', avoided'
                          : ''}',
                  child: SizedBox(
                    width: 68,
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            AnimatedContainer(
                              duration: AppMotion.medium,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: s.lovedColours.contains(c)
                                      ? AppColors.cocoa
                                      : s.avoidColours.contains(c)
                                      ? AppColors.error
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: ColourDot(c, size: 44),
                            ),
                            if (s.lovedColours.contains(c))
                              const Icon(
                                Icons.favorite_rounded,
                                color: AppColors.white,
                                size: 18,
                              ),
                            if (s.avoidColours.contains(c))
                              const Icon(
                                Icons.block_rounded,
                                color: AppColors.white,
                                size: 18,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          capitalise(c),
                          style: AppText.meta.copyWith(fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          Text(
            '${s.lovedColours.length} loved · ${s.avoidColours.length} avoided',
            style: AppText.meta,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return Scaffold(
      body: ScreenBody(
        children: [
          const PageHeader(
            eyebrow: 'Profile / Notifications',
            title: 'Notifications',
            showBack: true,
          ),
          const SizedBox(height: AppSpace.xl),
          SettingsTile(
            title: 'Morning outfit idea',
            subtitle: "A fresh look from your closet at 8 am",
            trailing: Switch(
              value: s.notifyDailyOutfit,
              onChanged: (v) =>
                  n.update((x) => x.copyWith(notifyDailyOutfit: v)),
            ),
          ),
          SettingsTile(
            title: 'Rediscover nudges',
            subtitle: "When a piece hasn't been worn in 21 days",
            trailing: Switch(
              value: s.notifyRediscover,
              onChanged: (v) =>
                  n.update((x) => x.copyWith(notifyRediscover: v)),
            ),
          ),
          SettingsTile(
            title: 'Planner reminders',
            subtitle: "The night before a planned look",
            trailing: Switch(
              value: s.notifyPlanner,
              onChanged: (v) => n.update((x) => x.copyWith(notifyPlanner: v)),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            'Preferences are saved now; push delivery arrives with the cloud backend.',
            style: AppText.meta,
          ),
        ],
      ),
    );
  }
}

/// Privacy & settings: server address and data resets.
class PrivacySettingsScreen extends ConsumerStatefulWidget {
  const PrivacySettingsScreen({super.key});

  @override
  ConsumerState<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends ConsumerState<PrivacySettingsScreen> {
  late final _url = TextEditingController(
    text: ref.read(settingsProvider).serverUrl,
  );
  bool _testing = false;
  String? _testResult;
  bool? _testOk;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final url = _url.text.trim().replaceAll(RegExp(r'/+$'), '');
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final r = await http
          .get(Uri.parse('$url/status'))
          .timeout(const Duration(seconds: 6));
      final ok = r.statusCode == 200;
      setState(() {
        _testOk = ok;
        _testResult = ok
            ? (r.body.contains('"tagger_ready":true')
                  ? 'Connected. AI model ready.'
                  : 'Connected. AI model still loading.')
            : 'Server answered with ${r.statusCode}.';
      });
      if (ok) {
        await ref
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(serverUrl: url));
        ref.invalidate(closetProvider);
        ref.invalidate(savedLooksProvider);
      }
    } catch (_) {
      setState(() {
        _testOk = false;
        _testResult = "Couldn't reach $url";
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ScreenBody(
        children: [
          const PageHeader(
            eyebrow: 'Profile / Settings',
            title: 'Privacy & settings',
            showBack: true,
          ),
          const SizedBox(height: AppSpace.xl),
          const SectionTitle('Wardrobe data'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OotdTextField(
                label: 'OOTD server address',
                hint: 'http://10.0.2.2:8000',
                controller: _url,
                keyboardType: TextInputType.url,
              ),
              OotdButton.secondary(
                'Test & connect',
                loading: _testing,
                onPressed: _test,
              ),
              if (_testResult != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Text(
                    _testResult!,
                    style: AppText.meta.copyWith(
                      color: _testOk == true
                          ? AppColors.success
                          : AppColors.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          const SectionTitle('Privacy'),
          SettingsTile(
            title: 'Reset style learning',
            subtitle:
                'Forget likes, passes and saves used to personalise looks',
            onTap: () async {
              final ok = await confirmDialog(
                context,
                title: 'Reset style learning?',
                message: 'Your stylist will start fresh.',
                confirmLabel: 'Reset',
              );
              if (!ok) return;
              try {
                await ref.read(tasteProvider.notifier).reset();
                if (context.mounted) showToast(context, 'Style learning reset');
              } catch (e) {
                if (context.mounted) {
                  showToast(context, '$e', icon: Icons.error_outline_rounded);
                }
              }
            },
          ),
          SettingsTile(
            title: 'Clear wear history',
            subtitle: 'Used for "Rediscover" suggestions',
            onTap: () async {
              final ok = await confirmDialog(
                context,
                title: 'Clear wear history?',
                message: 'Last-worn dates will be forgotten.',
                confirmLabel: 'Clear',
              );
              if (!ok) return;
              try {
                await ref.read(wearLogProvider.notifier).clear();
                if (context.mounted) showToast(context, 'Wear history cleared');
              } catch (e) {
                if (context.mounted) {
                  showToast(context, '$e', icon: Icons.error_outline_rounded);
                }
              }
            },
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            'Your photos and wardrobe are stored on your OOTD server under your account. Only you can see them.',
            style: AppText.meta,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
