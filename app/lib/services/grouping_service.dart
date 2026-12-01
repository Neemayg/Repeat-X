import '../ai/gemini_client.dart';
import '../data/database.dart';
import '../engine/repeat_finder.dart';
import '../models/question.dart';
import '../models/syllabus.dart';

/// Finds repeats for a whole subject, one unit at a time (questions in
/// different units are never the same question), and saves the group keys.
class GroupingService {
  GroupingService(this.db);
  final AppDatabase db;

  /// Uses Gemini when a client is given, falling back to the offline method
  /// for any unit where the call fails. Returns how many questions repeat.
  Future<GroupingResult> run(String subjectId, {GeminiClient? gemini}) async {
    final questions = await db.questions(subjectId);
    final syllabus = await db.syllabus(subjectId);
    final byUnit = <int?, List<Question>>{};
    for (final q in questions) {
      byUnit.putIfAbsent(q.unit, () => []).add(q);
    }

    final out = <Question>[];
    var usedModel = false;
    String? note;
    for (final entry in byUnit.entries) {
      final unitQs = entry.value;
      if (unitQs.length < 2) {
        out.addAll(unitQs.map((q) => q.withGroup('g:${q.id}')));
        continue;
      }
      if (gemini != null && entry.key != null) {
        try {
          out.addAll(await _withModel(gemini, unitQs, _unitTitle(syllabus, entry.key!)));
          usedModel = true;
          continue;
        } on GeminiException catch (e) {
          note = e.message;
        } catch (_) {
          note = 'Gemini grouping failed for a unit; used the offline method there.';
        }
      }
      out.addAll(groupOffline(unitQs));
    }
    await db.saveQuestions(subjectId, out);
    final clusters = clusterByKey(out);
    return GroupingResult(
      repeatedQuestions: clusters.where((c) => c.paperCount > 1).length,
      usedModel: usedModel,
      note: note,
    );
  }

  Future<List<Question>> _withModel(GeminiClient gemini, List<Question> qs, String unitTitle) async {
    // Short ids keep the prompt small and stop the model echoing long ones wrongly.
    final shortIds = {for (var i = 0; i < qs.length; i++) 'q${i + 1}': qs[i].id};
    final listing = [
      for (var i = 0; i < qs.length; i++)
        'q${i + 1} | ${qs[i].marks == 0 ? '?' : qs[i].marks} marks | ${qs[i].text}',
    ].join('\n');
    final json = await gemini.generateJson(
      prompt: '${repeatGroupingPrompt(unitTitle)}\nQuestions (id | marks | text):\n$listing',
      schema: repeatGroupingSchema,
    );
    final groups = [
      for (final g in (json['groups'] as List? ?? const []))
        [for (final id in (g as List)) shortIds['$id']].whereType<String>().toList(),
    ];
    return applyModelGroups(qs, {'groups': groups});
  }

  String _unitTitle(Syllabus? s, int unit) =>
      s?.units.where((u) => u.number == unit).firstOrNull?.title ?? 'Unit $unit';
}

class GroupingResult {
  const GroupingResult({required this.repeatedQuestions, required this.usedModel, this.note});
  final int repeatedQuestions;
  final bool usedModel;
  final String? note;
}
