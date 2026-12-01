import 'package:flutter/material.dart';

import '../engine/topic_ranking.dart';
import '../models/question.dart';
import '../models/syllabus.dart';
import '../theme.dart';
import '../widgets/evidence.dart';
import 'questions_screen.dart';

/// One unit: its mark mix, its topics ranked by how often they were asked,
/// and the syllabus topics never asked so far.
class UnitScreen extends StatelessWidget {
  const UnitScreen({super.key, required this.unit, required this.questions, required this.subjectId, this.syllabusUnit});
  final String subjectId;
  final int unit;
  final List<Question> questions;
  final SyllabusUnit? syllabusUnit;

  @override
  Widget build(BuildContext context) {
    final inUnit = questions.where((q) => q.unit == unit).toList();
    final clusters = clusterByKey(inUnit);
    final ranking = rankTopics(inUnit, currentYear: DateTime.now().year);
    final missing = neverAskedTopics(syllabusUnit?.topics ?? const [], inUnit);
    final papers = inUnit.map((q) => q.paperId).toSet().length;
    int mix(bool Function(int) f) => clusters.where((c) => f(c.typicalMarks)).length;

    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 28), children: [
        Text('UNIT $unit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.7, color: RX.heat(5))),
        const SizedBox(height: 4),
        Text(syllabusUnit?.title ?? 'Unit $unit', style: RX.serif(30)),
        const SizedBox(height: 4),
        Text('${clusters.length} distinct questions from $papers sources',
            style: const TextStyle(fontSize: 12.5, color: RX.fg2)),
        const SizedBox(height: 16),
        Row(children: [
          _Tile(value: mix((m) => m > 0 && m <= 2), label: '2-markers'),
          const SizedBox(width: 8),
          _Tile(value: mix((m) => m > 2 && m < 10), label: '5-markers'),
          const SizedBox(width: 8),
          _Tile(value: mix((m) => m >= 10), label: 'long (10–16)'),
        ]),
        const SizedBox(height: 22),
        const Text('TOPICS, MOST ASKED FIRST',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: RX.fg3)),
        const SizedBox(height: 6),
        for (final t in ranking)
          InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => QuestionsScreen(questions: inUnit, subjectId: subjectId, topic: t.topic, title: t.topic),
            )),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222838)))),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(width: 4, decoration: BoxDecoration(color: RX.heat(t.paperCount), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(t.topic, style: RX.serif(17))),
                        Text('${t.paperCount} source${t.paperCount == 1 ? '' : 's'}',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: RX.heat(t.paperCount))),
                      ]),
                      const SizedBox(height: 6),
                      Wrap(spacing: 5, runSpacing: 4, children: [for (final c in t.chips.take(5)) SourceChip(c)]),
                      const SizedBox(height: 5),
                      Text('${t.questionCount} question${t.questionCount == 1 ? '' : 's'} · usually ${t.usualMarks} marks',
                          style: const TextStyle(fontSize: 12, color: RX.fg2)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFF2A1D14),
              border: Border.all(color: const Color(0xFF5A3A22)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('DON’T MISS · NEVER ASKED YET',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1, color: RX.warn)),
              const SizedBox(height: 6),
              Text(missing.join(' · '), style: const TextStyle(fontSize: 13, height: 1.5, color: Color(0xFFF0D9C0))),
            ]),
          ),
        ],
        const SizedBox(height: 18),
        OutlinedButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => QuestionsScreen(questions: questions, subjectId: subjectId, initialUnit: unit),
          )),
          child: const Text('All questions in this unit'),
        ),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.label});
  final int value;
  final String label;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: RX.surface,
            border: Border.all(color: RX.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$value', style: RX.serif(24)),
            Text(label, style: const TextStyle(fontSize: 12, color: RX.fg2)),
          ]),
        ),
      );
}
