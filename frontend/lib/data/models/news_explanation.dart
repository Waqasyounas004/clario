/// Reading levels for the AI explanation (POST /explain).
enum ExplainLevel {
  beginner('beginner', 'Beginner', 'Very simple words'),
  intermediate('intermediate', 'Intermediate', 'Clear and complete'),
  expert('expert', 'Expert', 'Deep analysis');

  const ExplainLevel(this.apiValue, this.label, this.hint);

  final String apiValue; // sent to the backend
  final String label;
  final String hint;

  /// From the API / database value; unknown -> beginner.
  static ExplainLevel fromApi(Object? value) =>
      ExplainLevel.values.firstWhere((l) => l.apiValue == value, orElse: () => ExplainLevel.beginner);
}

class HardWord {
  const HardWord({required this.word, required this.meaning});

  final String word;
  final String meaning;

  factory HardWord.fromJson(Map<String, dynamic> json) => HardWord(
        word: (json['word'] ?? '').toString(),
        meaning: (json['meaning'] ?? '').toString(),
      );
}

/// AI explanation of one article at one level.
class NewsExplanation {
  const NewsExplanation({
    required this.level,
    required this.summary,
    required this.keyPoints,
    required this.hardWords,
    required this.whyItMatters,
    required this.basedOnFullArticle,
    this.tldr = '',
    this.promptVersion,
    this.quality,
    this.impact = const {},
  });

  /// The 4 impact areas, in display order (prompt version 4).
  static const impactAreas = ['political', 'economic', 'social', 'environmental'];

  /// Possible impact per area (political, economic, social, environmental). Empty from older
  /// servers / cached rows without it, so the app simply hides the section.
  final Map<String, String> impact;

  /// One-sentence headline summary (Step 8; empty from older servers).
  final String tldr;

  /// Version of the server's explain prompts (null from older servers).
  final int? promptVersion;

  /// "ok" or "flagged" (failed the server's automatic checks); null from older servers.
  final String? quality;

  final ExplainLevel level;
  final String summary;
  final List<String> keyPoints;
  final List<HardWord> hardWords;
  final String whyItMatters;

  /// true = the AI read the whole article page; false = only the headline and summary.
  final bool basedOnFullArticle;

  factory NewsExplanation.fromJson(Map<String, dynamic> json) => NewsExplanation(
        level: ExplainLevel.fromApi(json['level']),
        summary: (json['summary'] ?? '').toString(),
        keyPoints: (json['key_points'] as List? ?? const []).map((e) => e.toString()).toList(),
        hardWords:
            (json['hard_words'] as List? ?? const []).whereType<Map<String, dynamic>>().map(HardWord.fromJson).toList(),
        whyItMatters: (json['why_it_matters'] ?? '').toString(),
        basedOnFullArticle: json['based_on'] == 'full_article',
        tldr: (json['tldr'] ?? '').toString().trim(),
        promptVersion: json['prompt_version'] is int ? json['prompt_version'] as int : null,
        quality: json['quality'] is String ? json['quality'] as String : null,
        impact: _impactFromJson(json['impact']),
      );

  static Map<String, String> _impactFromJson(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final area in impactAreas)
        if (raw[area] is String && (raw[area] as String).trim().isNotEmpty) area: (raw[area] as String).trim(),
    };
  }
}
