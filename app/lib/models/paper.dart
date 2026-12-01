import 'question.dart';

/// One real exam paper, as printed (its own format, which may differ from
/// today's — CAO MST-1 2023 was 50 marks, today's MSTs are 30).
class Paper {
  const Paper({
    required this.id,
    required this.subjectId,
    required this.source,
    required this.sections,
    required this.questions,
    this.year,
    this.month,
    this.subjectCode,
    this.durationMinutes,
    this.maxMarks,
    this.sourceFileName,
    this.modelWarnings = const [],
  });

  final String id;
  final String subjectId;
  final SourceKind source;
  final int? year;
  final int? month;
  final String? subjectCode;
  final int? durationMinutes;
  final int? maxMarks;
  final List<PrintedSection> sections;
  final List<ExtractedQuestion> questions;
  final String? sourceFileName;

  /// Contradictions the model itself reported ("Part B says 3*5 but note says any five").
  final List<String> modelWarnings;

  Paper copyWith({List<ExtractedQuestion>? questions, int? year}) => Paper(
        id: id,
        subjectId: subjectId,
        source: source,
        sections: sections,
        questions: questions ?? this.questions,
        year: year ?? this.year,
        month: month,
        subjectCode: subjectCode,
        durationMinutes: durationMinutes,
        maxMarks: maxMarks,
        sourceFileName: sourceFileName,
        modelWarnings: modelWarnings,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'subjectId': subjectId,
        'source': source.name,
        'year': year,
        'month': month,
        'subjectCode': subjectCode,
        'durationMinutes': durationMinutes,
        'maxMarks': maxMarks,
        'sourceFileName': sourceFileName,
        'modelWarnings': modelWarnings,
        'sections': sections.map((s) => s.toJson()).toList(),
        'questions': questions.map((q) => q.toJson()).toList(),
      };

  factory Paper.fromJson(Map<String, Object?> j) => Paper(
        id: j['id'] as String,
        subjectId: j['subjectId'] as String,
        source: SourceKind.values.byName(j['source'] as String),
        year: j['year'] as int?,
        month: j['month'] as int?,
        subjectCode: j['subjectCode'] as String?,
        durationMinutes: j['durationMinutes'] as int?,
        maxMarks: j['maxMarks'] as int?,
        sourceFileName: j['sourceFileName'] as String?,
        modelWarnings: ((j['modelWarnings'] as List?) ?? const []).cast<String>(),
        sections: ((j['sections'] as List?) ?? const [])
            .map((s) => PrintedSection.fromJson((s as Map).cast<String, Object?>()))
            .toList(),
        questions: ((j['questions'] as List?) ?? const [])
            .map((q) => ExtractedQuestion.fromJson((q as Map).cast<String, Object?>()))
            .toList(),
      );

  String get title {
    final exam = switch (source) {
      SourceKind.endSem => 'End Sem',
      SourceKind.mst1 => 'MST-1',
      SourceKind.mst2 => 'MST-2',
      _ => 'Paper',
    };
    return year == null ? exam : '$exam $year';
  }
}

class PrintedSection {
  const PrintedSection({
    required this.name,
    required this.printedCount,
    required this.marksEach,
    required this.choice,
    this.answerCount,
  });
  final String name;
  final int printedCount;
  final int marksEach;

  /// none | internalOr | anyOf
  final String choice;
  final int? answerCount;

  int get attemptableMarks =>
      choice == 'anyOf' ? (answerCount ?? printedCount) * marksEach : printedCount * marksEach;

  Map<String, Object?> toJson() => {
        'name': name,
        'printedCount': printedCount,
        'marksEach': marksEach,
        'choice': choice,
        'answerCount': answerCount,
      };

  factory PrintedSection.fromJson(Map<String, Object?> j) => PrintedSection(
        name: j['name'] as String,
        printedCount: j['printedCount'] as int,
        marksEach: j['marksEach'] as int,
        choice: j['choice'] as String? ?? 'none',
        answerCount: j['answerCount'] as int?,
      );
}

/// A question as the model read it, before the student confirms it.
class ExtractedQuestion {
  const ExtractedQuestion({
    required this.section,
    required this.number,
    required this.marks,
    required this.text,
    required this.type,
    required this.confidence,
    this.choiceGroup,
    this.split = const [],
    this.unit,
    this.topic,
  });

  final String section;
  final String number;
  final String? choiceGroup;
  final int marks;
  final List<int> split;
  final QuestionType type;
  final String text;
  final double confidence;
  final int? unit;
  final String? topic;

  ExtractedQuestion copyWith({int? marks, int? unit, String? topic, String? text}) => ExtractedQuestion(
        section: section,
        number: number,
        choiceGroup: choiceGroup,
        marks: marks ?? this.marks,
        split: split,
        type: type,
        text: text ?? this.text,
        confidence: confidence,
        unit: unit ?? this.unit,
        topic: topic ?? this.topic,
      );

  Map<String, Object?> toJson() => {
        'section': section,
        'number': number,
        'choiceGroup': choiceGroup,
        'marks': marks,
        'split': split,
        'type': type.name,
        'text': text,
        'confidence': confidence,
        'unit': unit,
        'topic': topic,
      };

  factory ExtractedQuestion.fromJson(Map<String, Object?> j) => ExtractedQuestion(
        section: j['section'] as String? ?? '',
        number: j['number'] as String,
        choiceGroup: j['choiceGroup'] as String?,
        marks: j['marks'] as int,
        split: ((j['split'] as List?) ?? const []).cast<int>(),
        type: QuestionType.values.byName(j['type'] as String? ?? 'theory'),
        text: j['text'] as String,
        confidence: (j['confidence'] as num?)?.toDouble() ?? 1.0,
        unit: j['unit'] as int?,
        topic: j['topic'] as String?,
      );

  Question toQuestion({required Paper paper, String? groupKey}) => Question(
        id: '${paper.id}/$number',
        paperId: paper.id,
        source: paper.source,
        number: number,
        marks: marks,
        text: text,
        year: paper.year,
        unit: unit,
        topic: topic,
        type: type,
        split: split,
        groupKey: groupKey,
      );
}
