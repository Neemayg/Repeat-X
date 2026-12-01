import '../ai/prompts.dart';
import '../models/question.dart';
import '../models/syllabus.dart';
import 'paper_generator.dart';
import 'topic_ranking.dart';

/// A question Gemini wrote for a gap. Always shown and printed as an AI draft.
class DraftQuestion {
  const DraftQuestion({required this.text, this.topic});
  final String text;
  final String? topic;
}

/// One printed part of a question: the whole question, or (i)/(ii) of a split one.
class PrintedPart {
  const PrintedPart({required this.text, required this.marks, this.label, this.isDraft = false});
  final String text;
  final int marks;

  /// "i" / "ii" for split questions.
  final String? label;
  final bool isDraft;
}

/// What actually gets printed for one alternative, with drafts filled in.
/// Returns an empty list for a gap with no draft yet.
List<PrintedPart> printedParts(PaperAlternative a, int slotNumber, Map<String, DraftQuestion> drafts) {
  if (a.needsDraft) {
    final d = drafts[a.id(slotNumber)];
    return d == null ? const [] : [PrintedPart(text: d.text, marks: a.marks, isDraft: true)];
  }
  if (!a.isSplit) return [PrintedPart(text: a.cluster!.canonicalText, marks: a.marks)];
  final m = a.partMarks;
  return [
    PrintedPart(text: a.cluster!.canonicalText, marks: m[0], label: 'i'),
    PrintedPart(text: a.second!.canonicalText, marks: m[1], label: 'ii'),
  ];
}

/// Gaps that need a draft, with each unit's least-asked syllabus topics first.
List<DraftRequest> draftRequests(GeneratedPaper paper, {Syllabus? syllabus, required List<Question> questions}) {
  final out = <DraftRequest>[];
  for (final section in paper.sections) {
    for (final slot in section.slots) {
      for (final a in slot.alternatives.where((a) => a.needsDraft)) {
        final unit = syllabus?.units.where((u) => u.number == a.unit).firstOrNull;
        final inUnit = questions.where((q) => q.unit == a.unit).toList();
        final never = unit == null ? const <String>[] : neverAskedTopics(unit.topics, inUnit);
        out.add(DraftRequest(
          id: a.id(slot.number),
          unit: a.unit,
          marks: a.marks,
          unitTitle: unit?.title,
          topics: [...never, ...?unit?.topics.where((t) => !never.contains(t))],
        ));
      }
    }
  }
  return out;
}

/// Past questions per unit to show Gemini the style, strongest first.
Map<int, List<String>> styleExamples(List<QuestionCluster> clusters, Iterable<int?> units, int currentYear) {
  final out = <int, List<String>>{};
  for (final u in units.whereType<int>().toSet()) {
    final inUnit = clusters.where((c) => c.unit == u).toList()
      ..sort((a, b) => b.score(currentYear).compareTo(a.score(currentYear)));
    out[u] = [for (final c in inUnit.take(8)) '[${c.typicalMarks} marks] ${c.canonicalText}'];
  }
  return out;
}

/// Parses Gemini's drafts, keeping only ids that were asked for.
Map<String, DraftQuestion> parseDrafts(Map<String, Object?> json, Iterable<String> askedIds) {
  final asked = askedIds.toSet();
  return {
    for (final d in (json['drafts'] as List? ?? const []).cast<Map<String, Object?>>())
      if (asked.contains(d['id']) && ((d['text'] as String?) ?? '').trim().isNotEmpty)
        d['id'] as String: DraftQuestion(text: (d['text'] as String).trim(), topic: d['topic'] as String?),
  };
}
