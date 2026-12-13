import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../state/app_state.dart';

/// Screens 01-03: "Your wardrobe, reimagined" / "Dress for your mood" / "Make it yours".
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _Page {
  final List<String> images;
  final String tag;
  final String title;
  final String body;
  const _Page(this.images, this.tag, this.title, this.body);
}

const _pages = [
  _Page(
    ['jeans', 'lilac_tee', 'mint_dress', 'cream_sneakers'],
    'Your closet',
    'Your wardrobe,\nreimagined',
    'Turn the clothes you already love into fresh everyday looks.',
  ),
  _Page(
    ['lilac_tee', 'jeans'],
    'AI-led styling',
    'Dress for your mood',
    'From coffee dates to relaxed weekends, start with how you feel.',
  ),
  _Page(
    ['mint_dress', 'cream_sneakers'],
    'Style, your way',
    'Make it yours',
    'Save outfits, plan your week, and rediscover pieces you already own.',
  ),
];

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  void _finish() => ref
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(onboarded: true));

  void _next() {
    if (_page == _pages.length - 1) return _finish();
    _controller.nextPage(duration: AppMotion.medium, curve: AppMotion.curve);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: AppSpace.screen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpace.lg),
              Row(
                children: [
                  Text('ootd.', style: AppText.script(44)),
                  const Spacer(),
                  SmallPillButton(label: 'Skip', onTap: _finish),
                ],
              ),
              const SizedBox(height: AppSpace.lg),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (p) => setState(() => _page = p),
                  itemBuilder: (context, i) => _PageView(page: _pages[i]),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    AnimatedContainer(
                      duration: AppMotion.medium,
                      margin: const EdgeInsets.only(right: 6),
                      width: i == _page ? 18 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? AppColors.cocoa : AppColors.lilac,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.xl),
              OotdButton.primary(
                _page == _pages.length - 1 ? "Let's get started" : 'Continue',
                onPressed: _next,
              ),
              const SizedBox(height: AppSpace.lg),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageView extends StatelessWidget {
  final _Page page;
  const _PageView({required this.page});

  @override
  Widget build(BuildContext context) {
    Widget img(String name) =>
        Image.asset('assets/images/demo/$name.jpg', fit: BoxFit.cover);
    final grid = page.images.length == 4;
    return LayoutBuilder(
      builder: (context, c) {
        final wellHeight = (c.maxHeight * 0.55).clamp(160.0, 360.0);
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.xl),
                child: Container(
                  height: wellHeight,
                  color: AppColors.imageWell,
                  alignment: Alignment.center,
                  child: grid
                      ? Column(
                          children:
                              [
                                    for (final row in [
                                      page.images.sublist(0, 2),
                                      page.images.sublist(2),
                                    ])
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: SizedBox.expand(
                                                child: img(row[0]),
                                              ),
                                            ),
                                            const SizedBox(width: 2),
                                            Expanded(
                                              child: SizedBox.expand(
                                                child: img(row[1]),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ]
                                  .expand((w) => [w, const SizedBox(height: 2)])
                                  .toList()
                                ..removeLast(),
                        )
                      : Row(
                          children: [
                            for (final name in page.images) ...[
                              Expanded(
                                child: AspectRatio(
                                  aspectRatio: 1,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.md,
                                    ),
                                    child: img(name),
                                  ),
                                ),
                              ),
                              if (name != page.images.last)
                                const SizedBox(width: AppSpace.sm),
                            ],
                          ],
                        ),
                ),
              ),
              const SizedBox(height: AppSpace.xl),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.mint,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Text(
                  page.tag.toUpperCase(),
                  style: AppText.chip.copyWith(
                    fontSize: 14,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              Text(page.title, style: AppText.script(46)),
              const SizedBox(height: AppSpace.sm),
              Text(page.body, style: AppText.body),
            ],
          ),
        );
      },
    );
  }
}
