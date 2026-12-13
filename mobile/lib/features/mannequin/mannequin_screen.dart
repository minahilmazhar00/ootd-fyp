import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/fields.dart';
import '../../core/widgets/layout.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/stylesense_lite.dart';
import '../../data/taxonomy.dart';
import '../../state/wardrobe_state.dart';

/// Entry-level mannequin preview (proposal phase IV): drag pieces from the closet onto a model.
class MannequinScreen extends ConsumerStatefulWidget {
  final List<Item>? initial;
  const MannequinScreen({super.key, this.initial});

  @override
  ConsumerState<MannequinScreen> createState() => _MannequinScreenState();
}

/// Where each slot sits on the model: centre (fraction of stage) and size (fraction of height).
const _placement = <String, (double, double, double)>{
  'layer': (0.30, 0.36, 0.20),
  'one_piece': (0.5, 0.47, 0.44),
  'bottom': (0.5, 0.62, 0.27),
  'top': (0.5, 0.31, 0.22),
  'jewellery': (0.5, 0.185, 0.09),
  'shoes': (0.5, 0.91, 0.13),
  'bag': (0.80, 0.52, 0.16),
};

class _MannequinScreenState extends ConsumerState<MannequinScreen> {
  final Map<String, Item> _worn = {};
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    for (final i in widget.initial ?? <Item>[]) {
      _wear(i, notify: false);
    }
  }

  void _wear(Item item, {bool notify = true}) {
    final slot = item.slot;
    if (slot == null) return;
    void apply() {
      if (slot == 'one_piece') {
        _worn.remove('top');
        _worn.remove('bottom');
      } else if (slot == 'top' || slot == 'bottom') {
        _worn.remove('one_piece');
      }
      _worn[slot] = item;
    }

    notify ? setState(apply) : apply();
  }

  bool get _complete => _worn.containsKey('one_piece') || (_worn.containsKey('top') && _worn.containsKey('bottom'));

  Future<void> _save() async {
    final mood = await showChoiceSheet<MoodInfo>(
      context,
      title: 'Which mood is this?',
      options: moods,
      labelOf: (m) => m.label,
      leadingOf: (m) => CircleAvatar(radius: 12, backgroundColor: m.color),
    );
    if (mood == null || !mounted) return;
    final items = _worn.values.toList();
    final score = items.map((i) => itemScore(i, mood.key)).reduce((a, b) => a + b) / items.length;
    final look = Look(
      items: Map.of(_worn),
      score: score,
      breakdown: const {},
      reason: 'Styled by you on the mannequin: ${items.map((i) => i.displayName.toLowerCase()).join(', ')}.',
      moodKey: mood.key,
    );
    try {
      await ref.read(savedLooksProvider.notifier).save(look, 'My ${mood.label.toLowerCase()} mix');
      await ref.read(tasteProvider.notifier).feedback(look, 1.5);
      if (mounted) showToast(context, 'Saved to your lookbook');
    } catch (e) {
      if (mounted) showToast(context, '$e', icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final closet = ref.watch(closetProvider).value ?? [];
    return Scaffold(
      body: ScreenBody(
        bottom: OotdButton.primary(
          _complete ? 'Save as a look' : 'Add a top & bottom, or a dress',
          onPressed: _complete ? _save : null,
        ),
        children: [
          PageHeader(
            eyebrow: 'Try it on',
            title: 'Mannequin preview',
            subtitle: 'Drag pieces onto the model, or tap them. Tap a piece on the model to take it off.',
            showBack: true,
            trailing: _worn.isEmpty ? null : SmallPillButton(label: 'Clear', onTap: () => setState(_worn.clear)),
          ),
          const SizedBox(height: AppSpace.lg),
          DragTarget<Item>(
            onWillAcceptWithDetails: (d) {
              setState(() => _hovering = true);
              return d.data.slot != null;
            },
            onLeave: (_) => setState(() => _hovering = false),
            onAcceptWithDetails: (d) {
              _hovering = false;
              _wear(d.data);
            },
            builder: (context, _, _) => AnimatedContainer(
              duration: AppMotion.medium,
              height: 430,
              decoration: BoxDecoration(
                color: _hovering ? AppColors.lilac : AppColors.imageWell,
                borderRadius: BorderRadius.circular(AppRadii.xl),
              ),
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth, h = c.maxHeight;
                return Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _MannequinPainter())),
                  for (final slot in _placement.keys)
                    if (_worn[slot] != null)
                      Builder(builder: (context) {
                        final (cx, cy, size) = _placement[slot]!;
                        final s = size * h;
                        return AnimatedPositioned(
                          duration: AppMotion.medium,
                          left: cx * w - s / 2,
                          top: cy * h - s / 2,
                          width: s,
                          height: s,
                          child: Pressable(
                            onTap: () => setState(() => _worn.remove(slot)),
                            semanticLabel: 'Take off ${_worn[slot]!.displayName}',
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(AppRadii.md),
                                boxShadow: [BoxShadow(color: AppColors.cocoa.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 4))],
                              ),
                              child: ItemImage(item: _worn[slot]!, radius: AppRadii.md),
                            ),
                          ),
                        );
                      }),
                  if (_worn.isEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 16,
                      child: Text('Drop pieces here', style: AppText.script(24), textAlign: TextAlign.center),
                    ),
                ]);
              }),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Text('Your closet', style: AppText.label),
          const SizedBox(height: AppSpace.sm),
          SizedBox(
            height: 96,
            child: closet.isEmpty
                ? Center(child: Text('Add pieces to your closet to try them on.', style: AppText.meta))
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: closet.length,
                    separatorBuilder: (_, _) => const SizedBox(width: AppSpace.sm),
                    itemBuilder: (context, i) {
                      final item = closet[i];
                      final tile = SizedBox(width: 96, height: 96, child: ItemImage(item: item, radius: AppRadii.md));
                      return LongPressDraggable<Item>(
                        data: item,
                        delay: const Duration(milliseconds: 120),
                        feedback: Opacity(opacity: 0.85, child: Material(color: Colors.transparent, child: tile)),
                        childWhenDragging: Opacity(opacity: 0.35, child: tile),
                        child: Pressable(
                          onTap: () => _wear(item),
                          semanticLabel: 'Put on ${item.displayName}',
                          child: Stack(children: [
                            tile,
                            if (_worn.values.contains(item))
                              const Positioned(
                                right: 6,
                                top: 6,
                                child: CircleAvatar(
                                  radius: 10,
                                  backgroundColor: AppColors.cocoa,
                                  child: Icon(Icons.check_rounded, size: 13, color: AppColors.white),
                                ),
                              ),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// A soft, faceless dress-form figure drawn in the brand palette.
class _MannequinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..color = AppColors.white;
    final line = Paint()
      ..color = AppColors.lilac
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final cx = w / 2;

    void both(Path p) {
      canvas.drawPath(p, fill);
      canvas.drawPath(p, line);
    }

    // head + neck
    canvas.drawCircle(Offset(cx, h * 0.10), h * 0.055, fill);
    canvas.drawCircle(Offset(cx, h * 0.10), h * 0.055, line);
    both(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, h * 0.175), width: h * 0.04, height: h * 0.05), const Radius.circular(6))));
    // torso
    both(Path()
      ..moveTo(cx - h * 0.11, h * 0.205)
      ..quadraticBezierTo(cx, h * 0.19, cx + h * 0.11, h * 0.205)
      ..lineTo(cx + h * 0.085, h * 0.40)
      ..quadraticBezierTo(cx + h * 0.10, h * 0.47, cx + h * 0.10, h * 0.50)
      ..lineTo(cx - h * 0.10, h * 0.50)
      ..quadraticBezierTo(cx - h * 0.10, h * 0.47, cx - h * 0.085, h * 0.40)
      ..close());
    // arms
    for (final side in [-1.0, 1.0]) {
      both(Path()
        ..moveTo(cx + side * h * 0.11, h * 0.21)
        ..quadraticBezierTo(cx + side * h * 0.16, h * 0.30, cx + side * h * 0.15, h * 0.47)
        ..lineTo(cx + side * h * 0.125, h * 0.47)
        ..quadraticBezierTo(cx + side * h * 0.13, h * 0.31, cx + side * h * 0.095, h * 0.25)
        ..close());
      // legs
      both(Path()
        ..moveTo(cx + side * h * 0.005, h * 0.50)
        ..lineTo(cx + side * h * 0.10, h * 0.50)
        ..lineTo(cx + side * h * 0.065, h * 0.88)
        ..lineTo(cx + side * h * 0.025, h * 0.88)
        ..close());
    }
    // stand
    final stand = Paint()..color = AppColors.lilac;
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, h * 0.965), width: h * 0.22, height: 6), const Radius.circular(3)),
        stand);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
