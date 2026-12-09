import '../config.dart';

/// One item in the Digital Vault, as returned by the backend.
class Item {
  final int id;
  final String imageUrl;
  final String? category;
  final String? slot;
  final double? confidence;
  final String? colour;
  final String? tone;
  final String? material;
  final List<String> moodTags;

  Item({
    required this.id,
    required this.imageUrl,
    this.category,
    this.slot,
    this.confidence,
    this.colour,
    this.tone,
    this.material,
    this.moodTags = const [],
  });

  factory Item.fromJson(Map<String, dynamic> json) => Item(
        id: json['id'] as int,
        imageUrl: '$apiBaseUrl${json['image_url']}',
        category: json['category'] as String?,
        slot: json['slot'] as String?,
        confidence: (json['confidence'] as num?)?.toDouble(),
        colour: json['colour'] as String?,
        tone: json['tone'] as String?,
        material: json['material'] as String?,
        moodTags: (json['mood_tags'] as List<dynamic>? ?? []).cast<String>(),
      );

  /// Short label such as "maroon kurta".
  String get label {
    final text = [colour, category].whereType<String>().join(' ');
    return text.isEmpty ? 'Not tagged yet' : text;
  }
}

class Mood {
  final String key;
  final String label;
  Mood(this.key, this.label);
}

class Outfit {
  final double score;
  final Map<String, double> breakdown;
  final String reason;
  final Map<String, Item> items; // slot -> item

  Outfit({
    required this.score,
    required this.breakdown,
    required this.reason,
    required this.items,
  });

  factory Outfit.fromJson(Map<String, dynamic> json) => Outfit(
        score: (json['score'] as num).toDouble(),
        breakdown: (json['breakdown'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
        reason: json['reason'] as String,
        items: (json['items'] as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, Item.fromJson(v as Map<String, dynamic>))),
      );
}

class OutfitResult {
  final String moodLabel;
  final List<Outfit> outfits;
  final String? message;

  OutfitResult(this.moodLabel, this.outfits, this.message);
}
