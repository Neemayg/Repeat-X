class SyllabusUnit {
  const SyllabusUnit({required this.number, required this.title, required this.topics});
  final int number;
  final String title;
  final List<String> topics;

  Map<String, Object?> toJson() => {'number': number, 'title': title, 'topics': topics};

  factory SyllabusUnit.fromJson(Map<String, Object?> j) => SyllabusUnit(
        number: (j['number'] as num).toInt(),
        title: (j['title'] as String? ?? '').trim(),
        topics: ((j['topics'] as List?) ?? const []).map((t) => '$t'.trim()).where((t) => t.isNotEmpty).toList(),
      );
}

/// The backbone every question is mapped onto.
class Syllabus {
  const Syllabus({required this.units});
  final List<SyllabusUnit> units;

  /// Compact text handed to Gemini so it can tag each question's unit and topic.
  String toPromptText() => units
      .map((u) => 'Unit ${u.number} — ${u.title}: ${u.topics.join('; ')}')
      .join('\n');

  Map<String, Object?> toJson() => {'units': units.map((u) => u.toJson()).toList()};

  factory Syllabus.fromJson(Map<String, Object?> j) => Syllabus(
        units: ((j['units'] as List?) ?? const [])
            .map((u) => SyllabusUnit.fromJson((u as Map).cast<String, Object?>()))
            .toList()
          ..sort((a, b) => a.number.compareTo(b.number)),
      );
}
