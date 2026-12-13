import 'dart:math' as math;

import 'models.dart';
import 'taxonomy.dart';

/// On-device copy of the backend's StyleSense v0 rules (backend/app/stylesense.py), used by the
/// mannequin preview to score a look as pieces are dragged on. Same formulas:
///   item score   = 0.55 * category fit + 0.30 * colour fit + 0.15 * tone fit
///   outfit score = 0.60 * main pieces + 0.25 * colour harmony + 0.15 * accessories
const _moodRules = <String, ({Map<String, double> cats, Set<String> colours, String? tone})>{
  'desi': (
    cats: {
      'kurta': 1,
      'kameez': 1,
      'shalwar': 1,
      'sharara': 1,
      'lehenga': 1,
      'dupatta': 1,
      'shawl': .7,
      'khussa': 1,
      'jhumka': 1,
      'bangles': 1,
      'trousers': .5,
      'sandals': .6,
      'heels': .6,
      'necklace': .6,
      'earrings': .6,
      'ring': .5,
      'handbag': .5,
    },
    colours: {'maroon', 'mustard', 'gold', 'red', 'green', 'peach', 'pink', 'off-white', 'teal', 'orange'},
    tone: 'warm',
  ),
  'chic': (
    cats: {
      'blouse': 1,
      'shirt': .8,
      'trousers': 1,
      'skirt': .8,
      'dress': 1,
      'jacket': 1,
      'heels': 1,
      'handbag': 1,
      'necklace': .8,
      'earrings': .8,
      'watch': .8,
      'boots': .6,
      'jeans': .5,
      'ring': .6,
    },
    colours: {'black', 'white', 'beige', 'navy', 'grey', 'off-white', 'red'},
    tone: 'neutral',
  ),
  'vintage': (
    cats: {
      'blouse': 1,
      'skirt': 1,
      'dress': 1,
      'sweater': .8,
      'trousers': .7,
      'boots': .8,
      'heels': .7,
      'necklace': .7,
      'earrings': .7,
      'watch': .6,
      'handbag': .7,
      'shirt': .6,
      'jacket': .6,
      'shawl': .6,
    },
    colours: {'maroon', 'mustard', 'brown', 'olive', 'beige', 'off-white', 'navy', 'peach'},
    tone: 'warm',
  ),
  'modern': (
    cats: {
      't-shirt': .8,
      'shirt': .9,
      'jeans': 1,
      'trousers': .9,
      'jacket': 1,
      'jumpsuit': 1,
      'dress': .7,
      'sneakers': 1,
      'boots': .8,
      'watch': .8,
      'handbag': .7,
      'earrings': .6,
    },
    colours: {'black', 'white', 'grey', 'navy', 'blue', 'olive', 'beige'},
    tone: 'neutral',
  ),
  'clean_girl': (
    cats: {
      'blouse': .9,
      't-shirt': .9,
      'shirt': .8,
      'trousers': 1,
      'jeans': .8,
      'skirt': .7,
      'dress': .8,
      'sandals': .8,
      'sneakers': .8,
      'heels': .6,
      'earrings': 1,
      'necklace': .8,
      'ring': .8,
      'bangles': .6,
      'handbag': .7,
    },
    colours: {'white', 'off-white', 'beige', 'grey', 'mint', 'sky blue', 'peach', 'gold'},
    tone: 'neutral',
  ),
  'cutesy': (
    cats: {
      't-shirt': .8,
      'blouse': 1,
      'skirt': 1,
      'dress': 1,
      'shorts': .8,
      'sweater': .8,
      'sneakers': .9,
      'sandals': .8,
      'earrings': .8,
      'bangles': .6,
      'ring': .6,
      'handbag': .7,
    },
    colours: {'pink', 'peach', 'lavender', 'lilac', 'mint', 'sky blue', 'white', 'yellow'},
    tone: null,
  ),
};

double itemScore(Item item, String moodKey) {
  final rules = _moodRules[moodKey]!;
  final cat = rules.cats[item.category] ?? 0.2;
  final colour = rules.colours.contains(item.colour)
      ? 1.0
      : neutralColours.contains(item.colour)
      ? 0.5
      : 0.2;
  final tone = rules.tone == null
      ? 0.7
      : item.tone == rules.tone
      ? 1.0
      : item.tone == 'neutral'
      ? 0.6
      : 0.3;
  return 0.55 * cat + 0.30 * colour + 0.15 * tone;
}

List<String> suitedMoods(Item item) => [
  for (final m in moods)
    if (itemScore(item, m.key) >= 0.6) m.key,
];

double _hue(String? c) {
  final col = namedColours[c];
  if (col == null) return 0;
  final r = col.r, g = col.g, b = col.b;
  final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
  if (mx == mn) return 0;
  final d = mx - mn;
  double h;
  if (mx == r) {
    h = ((g - b) / d) % 6;
  } else if (mx == g) {
    h = (b - r) / d + 2;
  } else {
    h = (r - g) / d + 4;
  }
  return (h * 60 + 360) % 360;
}

double harmony(String? a, String? b) {
  if (a == null || b == null) return 0.5;
  if (neutralColours.contains(a) || neutralColours.contains(b)) return 1.0;
  if (a == b) return 0.8;
  var diff = (_hue(a) - _hue(b)).abs();
  diff = math.min(diff, 360 - diff);
  if (diff <= 40) return 0.9;
  if (diff >= 150) return 0.8;
  return 0.5;
}

List<Look> recommendLocally(List<Item> items, String moodKey, {int? anchorId, int limit = 3}) {
  Iterable<Item> inSlot(String s) => items.where((i) => i.slot == s);
  final anchor = anchorId == null ? null : items.where((i) => i.id == anchorId).firstOrNull;

  final mains = <List<Item>>[
    for (final t in inSlot('top'))
      for (final b in inSlot('bottom')) [t, b],
    for (final o in inSlot('one_piece')) [o],
  ].where((m) => anchor == null || !const {'top', 'bottom', 'one_piece'}.contains(anchor.slot) || m.contains(anchor));

  final looks = <Look>[];
  for (final main in mains) {
    final mainScore = main.map((i) => itemScore(i, moodKey)).reduce((a, b) => a + b) / main.length;
    final h = main.length == 2 ? harmony(main[0].colour, main[1].colour) : 1.0;
    final chosen = <String, Item>{for (final i in main) i.slot!: i};
    final extras = <double>[];
    for (final s in ['layer', 'shoes', 'jewellery', 'bag']) {
      final candidates = inSlot(s).toList();
      if (anchor != null && anchor.slot == s) {
        candidates
          ..clear()
          ..add(anchor);
      }
      if (candidates.isEmpty) continue;
      candidates.sort(
        (a, b) => (0.7 * itemScore(b, moodKey) + 0.3 * harmony(b.colour, main.first.colour)).compareTo(
          0.7 * itemScore(a, moodKey) + 0.3 * harmony(a.colour, main.first.colour),
        ),
      );
      final best = candidates.first;
      if (s == 'shoes' || itemScore(best, moodKey) >= 0.5 || best == anchor) {
        chosen[s] = best;
        extras.add(itemScore(best, moodKey));
      }
    }
    final acc = extras.isEmpty ? 0.5 : extras.reduce((a, b) => a + b) / extras.length;
    final score = 0.6 * mainScore + 0.25 * h + 0.15 * acc;
    final mood = moodByKey(moodKey);
    final names = main.map((i) => i.displayName.toLowerCase()).join(' with ');
    final touches = chosen.values.where((i) => !main.contains(i)).map((i) => i.displayName.toLowerCase()).toList();
    looks.add(
      Look(
        items: chosen,
        score: double.parse(score.toStringAsFixed(3)),
        breakdown: {'mood_fit': mainScore, 'colour_harmony': h, 'accessories': acc},
        reason:
            '${mood.label} look: $names. '
            '${h >= 0.9
                ? 'The colours sit beautifully together. '
                : h >= 0.8
                ? 'A confident colour pairing. '
                : ''}'
            '${touches.isEmpty ? '' : 'Finished with ${touches.join(', ')}.'}',
        moodKey: moodKey,
      ),
    );
  }
  looks.sort((a, b) => b.score.compareTo(a.score));
  return looks.take(limit).toList();
}
