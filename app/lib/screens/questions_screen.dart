import 'package:flutter/material.dart';

import '../models/question.dart';
import '../theme.dart';
import '../widgets/evidence.dart';
import 'question_detail_screen.dart';

enum MarksFilter { all, two, five, long }

enum ExamFilter { all, endSem, mst, teacher }

/// The question bank: every distinct question, most asked first.
class QuestionsScreen extends StatefulWidget {
  const QuestionsScreen({
    super.key,
    required this.questions,
    required this.subjectId,
    this.initialUnit,
    this.topic,
    this.title,
    this.embedded = false,
  });
  final List<Question> questions;
  final String subjectId;

  /// True inside the subject's Questions tab (no own app bar).
  final bool embedded;
  final int? initialUnit;

  /// When set, shows only this syllabus topic (opened from a unit's topic list).
  final String? topic;
  final String? title;

  @override
  State<QuestionsScreen> createState() => _QuestionsScreenState();
}

class _QuestionsScreenState extends State<QuestionsScreen> {
  late int? _unit = widget.initialUnit;
  MarksFilter _marks = MarksFilter.all;
  ExamFilter _exam = ExamFilter.all;

  bool _examOk(Question q) => switch (_exam) {
        ExamFilter.all => true,
        ExamFilter.endSem => q.source == SourceKind.endSem,
        ExamFilter.mst => q.source == SourceKind.mst1 || q.source == SourceKind.mst2,
        ExamFilter.teacher => q.source == SourceKind.teacherImp || q.source == SourceKind.questionBank,
      };

  bool _marksOk(QuestionCluster c) => switch (_marks) {
        MarksFilter.all => true,
        MarksFilter.two => c.marksHistogram.keys.any((m) => m > 0 && m <= 2),
        MarksFilter.five => c.marksHistogram.keys.any((m) => m > 2 && m < 10),
        MarksFilter.long => c.marksHistogram.keys.any((m) => m >= 10),
      };

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    final units = widget.questions.map((q) => q.unit).whereType<int>().toSet().toList()..sort();
    final pool = widget.questions.where((q) =>
        (_unit == null || q.unit == _unit) &&
        (widget.topic == null || q.topic?.toLowerCase() == widget.topic!.toLowerCase()) &&
        _examOk(q));
    final clusters = clusterByKey(pool).where(_marksOk).toList()
      ..sort((a, b) => b.score(year).compareTo(a.score(year)));

    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(22, widget.embedded ? 16 : 0, 22, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Text(widget.title ?? 'Questions', style: RX.serif(28))),
            Text('${clusters.length}', style: const TextStyle(fontSize: 12.5, color: RX.fg2)),
          ]),
        ),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 22), children: [
            if (widget.topic == null) ...[
              _chip('All units', _unit == null, () => setState(() => _unit = null)),
              for (final u in units) _chip('Unit $u', _unit == u, () => setState(() => _unit = _unit == u ? null : u)),
              const SizedBox(width: 10),
            ],
            for (final (f, label) in const [
              (MarksFilter.two, '2m'),
              (MarksFilter.five, '5m'),
              (MarksFilter.long, '10–16m'),
            ])
              _chip(label, _marks == f, () => setState(() => _marks = _marks == f ? MarksFilter.all : f)),
            const SizedBox(width: 10),
            for (final (f, label) in const [
              (ExamFilter.endSem, 'End Sem'),
              (ExamFilter.mst, 'MSTs'),
              (ExamFilter.teacher, 'IMP / bank'),
            ])
              _chip(label, _exam == f, () => setState(() => _exam = _exam == f ? ExamFilter.all : f)),
          ]),
        ),
        const Divider(height: 18, color: RX.line),
        Expanded(
          child: clusters.isEmpty
              ? const Center(child: Text('Nothing matches these filters.', style: TextStyle(color: RX.fg3)))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  itemCount: clusters.length,
                  itemBuilder: (context, i) => ClusterRow(
                    cluster: clusters[i],
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => QuestionDetailScreen(cluster: clusters[i], subjectId: widget.subjectId),
                    )),
                  ),
                ),
        ),
      ]);
    return widget.embedded ? body : Scaffold(appBar: AppBar(), body: body);
  }

  Widget _chip(String label, bool active, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 7),
        child: ChoiceChip(
          label: Text(label),
          selected: active,
          onSelected: (_) => onTap(),
          showCheckmark: false,
          selectedColor: RX.paper,
          backgroundColor: RX.raised,
          labelStyle: TextStyle(fontSize: 12.5, color: active ? RX.paperInk : RX.fg2),
          side: BorderSide(color: active ? Colors.transparent : RX.line),
        ),
      );
}

/// The question bank as a tab body.
class QuestionsScreenBody extends StatelessWidget {
  const QuestionsScreenBody({super.key, required this.questions, required this.subjectId});
  final List<Question> questions;
  final String subjectId;
  @override
  Widget build(BuildContext context) => QuestionsScreen(questions: questions, subjectId: subjectId, embedded: true);
}
