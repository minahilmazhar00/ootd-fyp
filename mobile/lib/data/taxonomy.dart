import 'package:material_ui/material_ui.dart';

import '../core/theme/tokens.dart';

/// Mirrors backend/app/taxonomy.py, colour.py and stylesense.py so the app can show friendly labels
/// and score looks on the device (mannequin preview).

const slotOrder = ['top', 'bottom', 'one_piece', 'layer', 'shoes', 'jewellery', 'bag'];
const mainSlots = {'top', 'bottom', 'one_piece', 'layer'};

const Map<String, String> categorySlots = {
  't-shirt': 'top',
  'shirt': 'top',
  'blouse': 'top',
  'sweater': 'top',
  'kurta': 'top',
  'kameez': 'top',
  'jeans': 'bottom',
  'trousers': 'bottom',
  'skirt': 'bottom',
  'shorts': 'bottom',
  'shalwar': 'bottom',
  'sharara': 'bottom',
  'lehenga': 'bottom',
  'dress': 'one_piece',
  'jumpsuit': 'one_piece',
  'jacket': 'layer',
  'dupatta': 'layer',
  'shawl': 'layer',
  'sneakers': 'shoes',
  'heels': 'shoes',
  'sandals': 'shoes',
  'boots': 'shoes',
  'khussa': 'shoes',
  'jhumka': 'jewellery',
  'earrings': 'jewellery',
  'necklace': 'jewellery',
  'bangles': 'jewellery',
  'ring': 'jewellery',
  'watch': 'jewellery',
  'handbag': 'bag',
};

String? slotOf(String? category) => category == null ? null : categorySlots[category];

String slotLabel(String slot) =>
    const {
      'top': 'Tops',
      'bottom': 'Bottoms',
      'one_piece': 'Dresses',
      'layer': 'Layers',
      'shoes': 'Shoes',
      'jewellery': 'Jewellery',
      'bag': 'Bags',
    }[slot] ??
    slot;

/// Named colours from backend/app/colour.py (name -> RGB).
const Map<String, Color> namedColours = {
  'black': Color(0xFF141414),
  'charcoal': Color(0xFF37373C),
  'white': Color(0xFFF5F5F5),
  'off-white': Color(0xFFF0EBDC),
  'grey': Color(0xFF8C8C8C),
  'beige': Color(0xFFD7C3A0),
  'brown': Color(0xFF784B2D),
  'maroon': Color(0xFF781E32),
  'red': Color(0xFFC81E28),
  'pink': Color(0xFFF0A0B4),
  'peach': Color(0xFFF5BE9B),
  'orange': Color(0xFFEB7828),
  'mustard': Color(0xFFD2A01E),
  'yellow': Color(0xFFF5DC3C),
  'gold': Color(0xFFC8A046),
  'olive': Color(0xFF6E732D),
  'lime': Color(0xFFA0C846),
  'green': Color(0xFF288C3C),
  'mint': Color(0xFFAADCBE),
  'teal': Color(0xFF1E8282),
  'sky blue': Color(0xFF8CC3EB),
  'blue': Color(0xFF2850B4),
  'denim': Color(0xFF465F82),
  'navy': Color(0xFF192350),
  'purple': Color(0xFF6E328C),
  'lavender': Color(0xFFC8B4E6),
  'lilac': Color(0xFFC8AFD7),
  'silver': Color(0xFFC0C0C8),
};

const neutralColours = {'black', 'charcoal', 'white', 'off-white', 'grey', 'beige', 'silver', 'navy', 'denim'};
const warmColours = {'brown', 'maroon', 'red', 'pink', 'peach', 'orange', 'mustard', 'yellow', 'gold', 'olive', 'lime'};

String toneOf(String colour) => neutralColours.contains(colour)
    ? 'neutral'
    : warmColours.contains(colour)
    ? 'warm'
    : 'cool';

const materials = [
  'cotton',
  'lawn',
  'chiffon',
  'silk',
  'denim',
  'wool',
  'linen',
  'velvet',
  'khaddar',
  'polyester',
  'leather',
  'canvas',
  'rubber',
  'embroidered fabric',
  'metal',
  'glass',
  'beads',
  'stone',
];

/// The six moods from the proposal (keys match the backend's StyleSense moods).
class MoodInfo {
  final String key;
  final String label;
  final String tagline;
  final Color color;
  final List<String> keywords; // for the stylist's simple intent parser
  const MoodInfo(this.key, this.label, this.tagline, this.color, this.keywords);
}

const moods = [
  MoodInfo('desi', 'Desi', 'Kurta, khussa & jhumkas', AppColors.peach, [
    'desi',
    'eid',
    'mehndi',
    'wedding',
    'shaadi',
    'dholki',
    'kurta',
    'traditional',
    'eastern',
  ]),
  MoodInfo('chic', 'Chic', 'Polished & put together', AppColors.lilac, [
    'chic',
    'elegant',
    'classy',
    'office',
    'meeting',
    'work',
    'formal',
    'interview',
    'presentation',
  ]),
  MoodInfo('modern', 'Modern', 'Clean lines, easy fits', AppColors.sky, [
    'modern',
    'casual',
    'campus',
    'uni',
    'university',
    'class',
    'street',
    'everyday',
  ]),
  MoodInfo('clean_girl', 'Clean girl', 'Effortless & fresh', AppColors.mint, [
    'clean',
    'minimal',
    'simple',
    'fresh',
    'coffee',
    'brunch',
    'errands',
  ]),
  MoodInfo('vintage', 'Vintage', 'Old-soul charm', AppColors.peach, [
    'vintage',
    'retro',
    'old',
    'classic',
    'museum',
    'library',
  ]),
  MoodInfo('cutesy', 'Cutesy', 'Pastel & pretty', AppColors.lilac, [
    'cute',
    'cutesy',
    'pastel',
    'pretty',
    'soft',
    'date',
    'picnic',
    'birthday',
    'party',
  ]),
];

MoodInfo moodByKey(String key) => moods.firstWhere((m) => m.key == key, orElse: () => moods.first);

/// Occasions ("Where are you headed?") and the mood each one leans towards.
const occasions = {
  'Campus': 'modern',
  'Coffee': 'clean_girl',
  'Dinner': 'chic',
  'Work': 'chic',
  'Mehndi': 'desi',
  'Date': 'cutesy',
};

const occasionColours = [AppColors.lilac, AppColors.mint, AppColors.peach, AppColors.sky];
