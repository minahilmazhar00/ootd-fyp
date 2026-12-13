import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'buttons.dart';

/// The design's bottom navigation: white bar, text labels, selected tab in a lilac pill.
class OotdNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  static const labels = ['Home', 'Closet', 'Stylist', 'Saved'];

  const OotdNavBar({super.key, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.fromLTRB(8, 10, 8, 10 + MediaQuery.paddingOf(context).bottom),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Pressable(
                onTap: () => onChanged(i),
                semanticLabel: '${labels[i]} tab',
                child: AnimatedContainer(
                  duration: AppMotion.medium,
                  curve: AppMotion.curve,
                  height: 38,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == index ? AppColors.lilac : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Text(
                    labels[i],
                    style: AppText.nav.copyWith(
                      color: i == index ? AppColors.ink : AppColors.muted,
                      fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
