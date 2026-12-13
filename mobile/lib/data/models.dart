import 'taxonomy.dart';

/// Where an item's photo comes from.
sealed class ImageRef {
  const ImageRef();
  Map<String, dynamic> toJson();
  static ImageRef fromJson(Map<String, dynamic> j) => switch (j['type']) {
    'asset' => AssetImageRef(j['path'] as String),
    'file' => FileImageRef(j['path'] as String),
    _ => NetworkImageRef(j['path'] as String),
  };
}

class NetworkImageRef extends ImageRef {
  final String url;
  const NetworkImageRef(this.url);
  @override
  Map<String, dynamic> toJson() => {'type': 'network', 'path': url};
}

class AssetImageRef extends ImageRef {
  final String path;
  const AssetImageRef(this.path);
  @override
  Map<String, dynamic> toJson() => {'type': 'asset', 'path': path};
}

class FileImageRef extends ImageRef {
  final String path;
  const FileImageRef(this.path);
  @override
  Map<String, dynamic> toJson() => {'type': 'file', 'path': path};
}

/// The AI's guess for a category, with its probability.
class CategoryGuess {
  final String category;
  final double probability;
  const CategoryGuess(this.category, this.probability);
}

/// One piece in the Digital Vault (clothing, shoes, jewellery or bag).
class Item {
  final int id;
  final String? name; // user's own name ("Straight jeans"); stored on the phone
  final ImageRef image;
  final String? category;
  final double? confidence; // AI certainty about the category (1.0 = confirmed by user)
  final String? colour;
  final String? tone;
  final String? material;
  final List<String> moodTags;
  final List<CategoryGuess> alternatives;
  final DateTime? lastWorn; // from the wear log; drives Rediscover
  final DateTime createdAt;

  const Item({
    required this.id,
    required this.image,
    required this.createdAt,
    this.name,
    this.category,
    this.confidence,
    this.colour,
    this.tone,
    this.material,
    this.moodTags = const [],
    this.alternatives = const [],
    this.lastWorn,
  });

  String? get slot => slotOf(category);

  /// "Straight jeans" if named, otherwise "Blue jeans", otherwise "New piece".
  String get displayName {
    if (name != null && name!.trim().isNotEmpty) return name!.trim();
    final words = [colour, category].whereType<String>().join(' ');
    return words.isEmpty ? 'New piece' : capitalise(words);
  }

  /// "Denim · Blue" style meta line from the closet card.
  String get meta {
    final parts = [if (slot != null) slotLabel(slot!), if (colour != null) capitalise(colour!)];
    return parts.isEmpty ? 'Not tagged yet' : parts.join(' · ');
  }

  bool get aiUnsure => confidence != null && confidence! < 0.5;

  Item copyWith({
    String? name,
    String? category,
    double? confidence,
    String? colour,
    String? tone,
    String? material,
    List<String>? moodTags,
    DateTime? lastWorn,
    bool clearLastWorn = false,
  }) => Item(
    id: id,
    image: image,
    createdAt: createdAt,
    name: name ?? this.name,
    category: category ?? this.category,
    confidence: confidence ?? this.confidence,
    colour: colour ?? this.colour,
    tone: tone ?? this.tone,
    material: material ?? this.material,
    moodTags: moodTags ?? this.moodTags,
    alternatives: alternatives,
    lastWorn: clearLastWorn ? null : lastWorn ?? this.lastWorn,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'image': image.toJson(),
    'category': category,
    'confidence': confidence,
    'colour': colour,
    'tone': tone,
    'material': material,
    'mood_tags': moodTags,
    'last_worn': lastWorn?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
  };

  factory Item.fromLocalJson(Map<String, dynamic> j) => Item(
    id: j['id'] as int,
    name: j['name'] as String?,
    image: ImageRef.fromJson(j['image'] as Map<String, dynamic>),
    category: j['category'] as String?,
    confidence: (j['confidence'] as num?)?.toDouble(),
    colour: j['colour'] as String?,
    tone: j['tone'] as String?,
    material: j['material'] as String?,
    moodTags: (j['mood_tags'] as List<dynamic>? ?? []).cast<String>(),
    lastWorn: DateTime.tryParse(j['last_worn'] as String? ?? ''),
    createdAt: DateTime.parse(j['created_at'] as String),
  );

  /// Parses an item from the FastAPI backend.
  factory Item.fromApi(Map<String, dynamic> j, String baseUrl) => Item(
    id: j['id'] as int,
    name: j['name'] as String?,
    lastWorn: DateTime.tryParse(j['last_worn'] as String? ?? ''),
    image: NetworkImageRef('$baseUrl${j['image_url']}'),
    category: j['category'] as String?,
    confidence: (j['confidence'] as num?)?.toDouble(),
    colour: j['colour'] as String?,
    tone: j['tone'] as String?,
    material: j['material'] as String?,
    moodTags: (j['mood_tags'] as List<dynamic>? ?? []).cast<String>(),
    alternatives: (j['alternatives'] as List<dynamic>? ?? [])
        .map((a) => a as Map<String, dynamic>)
        .map((a) => CategoryGuess(a['category'] as String, (a['probability'] as num).toDouble()))
        .toList(),
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
  );
}

/// A complete outfit suggested by StyleSense.
class Look {
  final Map<String, Item> items; // slot -> item
  final double score;
  final Map<String, double> breakdown; // mood_fit, colour_harmony, accessories
  final String reason;
  final String moodKey;
  final bool personalised; // re-ranked using the user's feedback history
  final int? recommendationId; // server id of this suggestion; null for looks built on the phone

  const Look({
    required this.items,
    required this.score,
    required this.breakdown,
    required this.reason,
    required this.moodKey,
    this.personalised = false,
    this.recommendationId,
  });

  /// Main pieces (top/bottom/one-piece/layer) first, then shoes and accessories.
  List<Item> get orderedItems => [
    for (final s in slotOrder)
      if (items[s] != null) items[s]!,
  ];

  List<Item> get mainItems => orderedItems.where((i) => mainSlots.contains(i.slot)).toList();
  List<Item> get finishingTouches => orderedItems.where((i) => !mainSlots.contains(i.slot)).toList();

  Look copyWith({double? score, bool? personalised}) => Look(
    items: items,
    score: score ?? this.score,
    breakdown: breakdown,
    reason: reason,
    moodKey: moodKey,
    personalised: personalised ?? this.personalised,
    recommendationId: recommendationId,
  );
}

/// StyleSense's answer: the looks, or (when there are none) the server's reason why.
class LookResults {
  final List<Look> looks;
  final String? message;

  const LookResults(this.looks, {this.message});
}

/// A look the user saved to their lookbook.
class SavedLook {
  final int id;
  final String name;
  final String moodKey;
  final List<Item> items;
  final double? score;
  final String? reason;
  final DateTime savedAt;

  const SavedLook({
    required this.id,
    required this.name,
    required this.moodKey,
    required this.items,
    required this.savedAt,
    this.score,
    this.reason,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mood': moodKey,
    'items': items.map((i) => i.toJson()).toList(),
    'score': score,
    'reason': reason,
    'saved_at': savedAt.toIso8601String(),
  };

  factory SavedLook.fromLocalJson(Map<String, dynamic> j) => SavedLook(
    id: j['id'] as int,
    name: j['name'] as String,
    moodKey: j['mood'] as String,
    items: (j['items'] as List<dynamic>).map((e) => Item.fromLocalJson(e as Map<String, dynamic>)).toList(),
    score: (j['score'] as num?)?.toDouble(),
    reason: j['reason'] as String?,
    savedAt: DateTime.parse(j['saved_at'] as String),
  );
}

String capitalise(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
