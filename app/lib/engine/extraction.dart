import '../models/paper.dart';
import '../models/question.dart';

/// Turns Gemini's paper-extraction JSON (see `ai/prompts.dart`) into a [Paper],
/// then checks it against the paper's own printed rules so the Review screen
/// can show exactly what needs a human look.
Paper parsePaperExtraction(
  Map<String, Object?> json, {
  required String paperId,
  required String subjectId,
  String? sourceFileName,
}) {
  final exam = json['examType'] as String? ?? 'OTHER';
  final source = switch (exam) {
    'END_SEM' => SourceKind.endSem,
    'MST1' => SourceKind.mst1,
    'MST2' => SourceKind.mst2,
    _ => SourceKind.other,
  };
  final sections = ((json['sections'] as List?) ?? const [])
      .cast<Map<String, Object?>>()
      .map((s) => PrintedSection(
            name: (s['name'] as String?)?.trim() ?? '',
            printedCount: _int(s['printedCount']) ?? 0,
            marksEach: _int(s['marksEach']) ?? 0,
            choice: s['choice'] as String? ?? 'none',
            answerCount: _int(s['answerCount']),
          ))
      .toList();
  final questions = ((json['questions'] as List?) ?? const [])
      .cast<Map<String, Object?>>()
      .map((q) => ExtractedQuestion(
            section: (q['section'] as String?)?.trim() ?? '',
            number: (q['number'] as String?)?.trim().replaceAll(RegExp(r'[\s\.\)]'), '') ?? '?',
            choiceGroup: q['choiceGroup'] as String?,
            marks: _int(q['marks']) ?? 0,
            split: ((q['split'] as List?) ?? const []).map(_int).whereType<int>().toList(),
            type: _type(q['type'] as String?),
            text: (q['text'] as String? ?? '').trim(),
            confidence: (q['confidence'] as num?)?.toDouble() ?? 0.5,
            unit: _int(q['unit']),
            topic: q['topic'] as String?,
          ))
      .toList();
  return Paper(
    id: paperId,
    subjectId: subjectId,
    source: source,
    year: _int(json['year']),
    month: _int(json['month']),
    subjectCode: json['subjectCode'] as String?,
    durationMinutes: _int(json['durationMinutes']),
    maxMarks: _int(json['maxMarks']),
    sections: sections,
    questions: questions,
    sourceFileName: sourceFileName,
    modelWarnings: ((json['warnings'] as List?) ?? const []).cast<String>(),
  );
}

int? _int(Object? v) => switch (v) {
      int i => i,
      num n => n.round(),
      String s => int.tryParse(s.trim()),
      _ => null,
    };

QuestionType _type(String? t) => switch (t) {
      'numerical' => QuestionType.numerical,
      'mixed' => QuestionType.mixed,
      'mcq' => QuestionType.mcq,
      'fillBlank' => QuestionType.fillBlank,
      'match' => QuestionType.match,
      _ => QuestionType.theory,
    };

enum IssueLevel { info, check }

class ReviewIssue {
  const ReviewIssue(this.level, this.message, {this.questionNumber});
  final IssueLevel level;
  final String message;

  /// Null for paper-level issues.
  final String? questionNumber;

  @override
  String toString() => '${questionNumber ?? 'paper'}: $message';
}

/// Rule checks built from what real papers look like. They never change the
/// data; they only say where to look.
List<ReviewIssue> validatePaper(Paper paper, {double lowConfidence = 0.7}) {
  final issues = <ReviewIssue>[];

  if (paper.year == null) {
    issues.add(const ReviewIssue(IssueLevel.check, 'Year isn’t printed or couldn’t be read — add it.'));
  }
  for (final w in paper.modelWarnings) {
    issues.add(ReviewIssue(IssueLevel.check, w));
  }

  // Printed format vs printed max marks.
  if (paper.sections.isNotEmpty && paper.maxMarks != null) {
    final total = paper.sections.fold(0, (s, x) => s + x.attemptableMarks);
    if (total != paper.maxMarks) {
      issues.add(ReviewIssue(IssueLevel.check,
          'Parts add up to $total marks but the paper says ${paper.maxMarks}.'));
    }
  }

  // Each section: did we find as many questions as it prints, at its marks?
  for (final s in paper.sections) {
    final inSection = paper.questions.where((q) => _sameSection(q.section, s.name)).toList();
    final expected = s.choice == 'internalOr' ? s.printedCount * 2 : s.printedCount;
    if (inSection.length < expected) {
      issues.add(ReviewIssue(IssueLevel.check,
          '${s.name}: found ${inSection.length} of $expected questions — some may be cut off or missed.'));
    }
    for (final q in inSection) {
      if (s.marksEach > 0 && q.marks != s.marksEach) {
        issues.add(ReviewIssue(IssueLevel.check,
            'Marked ${q.marks}, but ${s.name} questions are worth ${s.marksEach}.',
            questionNumber: q.number));
      }
    }
    if (s.choice == 'internalOr') {
      final groups = <String, int>{};
      for (final q in inSection) {
        final g = q.choiceGroup ?? q.number.replaceAll(RegExp(r'[a-zA-Z]+$'), '');
        groups[g] = (groups[g] ?? 0) + 1;
      }
      groups.forEach((g, n) {
        if (n != 2) {
          issues.add(ReviewIssue(IssueLevel.check, 'Q$g should have an (a) and a (b); found $n.',
              questionNumber: g));
        }
      });
    }
  }

  for (final q in paper.questions) {
    if (q.split.isNotEmpty) {
      final sum = q.split.fold(0, (a, b) => a + b);
      if (sum != q.marks) {
        issues.add(ReviewIssue(IssueLevel.check, 'Sub-parts add up to $sum, not ${q.marks}.',
            questionNumber: q.number));
      }
    }
    if (q.confidence < lowConfidence || q.text.contains('[unclear]')) {
      issues.add(ReviewIssue(IssueLevel.check, 'Hard to read — compare with the photo.',
          questionNumber: q.number));
    }
    if (q.unit == null) {
      issues.add(ReviewIssue(IssueLevel.info, 'No unit yet.', questionNumber: q.number));
    }
  }

  // End Sem convention: Q11–Q15 follow Units 1–5. A mismatch is a hint, not an error.
  if (paper.source == SourceKind.endSem) {
    for (final q in paper.questions) {
      final n = int.tryParse(q.number.replaceAll(RegExp(r'[^0-9]'), ''));
      if (n != null && n >= 11 && n <= 15 && q.unit != null && q.unit != n - 10) {
        issues.add(ReviewIssue(IssueLevel.info,
            'Q$n usually covers Unit ${n - 10}; this was mapped to Unit ${q.unit}.',
            questionNumber: q.number));
      }
    }
  }
  return issues;
}

bool _sameSection(String a, String b) {
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'part|section|[^a-z0-9]'), '');
  return norm(a) == norm(b);
}

/// Two photos of the same paper (real case: "CAO Mst-1.pdf" vs "MST-1 pyq 23.pdf")
/// must count once. Compares exam/year and the overlap of question wording.
bool looksLikeSamePaper(Paper a, Paper b, {double threshold = 0.7}) {
  if (a.source != b.source) return false;
  if (a.year != null && b.year != null && a.year != b.year) return false;
  Set<String> words(Paper p) => p.questions
      .expand((q) => q.text.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
      .where((w) => w.length > 3)
      .toSet();
  final wa = words(a), wb = words(b);
  if (wa.isEmpty || wb.isEmpty) return false;
  final jaccard = wa.intersection(wb).length / wa.union(wb).length;
  return jaccard >= threshold;
}
