import 'package:material_ui/material_ui.dart';

import '../../core/widgets/fields.dart';
import '../../core/widgets/wardrobe_widgets.dart';
import '../../data/models.dart';
import '../../data/taxonomy.dart';

/// Shared pickers for correcting the AI's tags.
Future<String?> pickCategory(BuildContext context, String? current) => showChoiceSheet<String>(
      context,
      title: 'Category',
      options: (categorySlots.keys.toList()..sort((a, b) {
        final s = slotOrder.indexOf(categorySlots[a]!).compareTo(slotOrder.indexOf(categorySlots[b]!));
        return s != 0 ? s : a.compareTo(b);
      })),
      labelOf: capitalise,
      groupOf: (c) => slotLabel(categorySlots[c]!),
      selected: current,
    );

Future<String?> pickColour(BuildContext context, String? current) => showChoiceSheet<String>(
      context,
      title: 'Colour',
      options: namedColours.keys.toList(),
      labelOf: capitalise,
      leadingOf: (c) => ColourDot(c),
      selected: current,
    );

Future<String?> pickMaterial(BuildContext context, String? current) => showChoiceSheet<String>(
      context,
      title: 'Material',
      options: materials,
      labelOf: capitalise,
      selected: current,
    );
