import 'package:flutter/material.dart';

import '../models/question.dart';
import '../theme.dart';
import '../ui/components.dart';
import '../widgets/evidence.dart';
import 'question_detail_screen.dart';

enum MarksFilter { all, two, five, long }

enum ExamFilter { all, endSem, mst, teacher }

/// Every distinct question, most asked first, with unit / marks / exam filters.
class QuestionList extends StatefulWidget {
  const QuestionList({super.key, required this.questions, required this.subjectId, this.initialUnit, this.topic});
  final List<Question> questions;
  final String subjectId;
  final int? initialUnit;

  /// Only this syllabus topic (opened from a unit's topic list).
  final String? topic;

  @override
  State<QuestionList> createState() => _QuestionListState();
}

class _QuestionListState extends State<QuestionList> {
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
    final rx = context.rx;
    final year = DateTime.now().year;
    final units = widget.questions.map((q) => q.unit).whereType<int>().toSet().toList()..sort();
    final pool = widget.questions.where((q) =>
        (_unit == null || q.unit == _unit) &&
        (widget.topic == null || q.topic?.toLowerCase() == widget.topic!.toLowerCase()) &&
        _examOk(q));
    final clusters = clusterByKey(pool).where(_marksOk).toList()
      ..sort((a, b) => b.score(year).compareTo(a.score(year)));

    Widget pill(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(right: 7),
          child: FilterPill(label: label, selected: on, onTap: tap),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 38,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            if (widget.topic == null) ...[
              pill('All units', _unit == null, () => setState(() => _unit = null)),
              for (final u in units) pill('Unit $u', _unit == u, () => setState(() => _unit = _unit == u ? null : u)),
              const SizedBox(width: 8),
            ],
            for (final (f, label) in const [(MarksFilter.two, '2 marks'), (MarksFilter.five, '5 marks'), (MarksFilter.long, '10–16')])
              pill(label, _marks == f, () => setState(() => _marks = _marks == f ? MarksFilter.all : f)),
            const SizedBox(width: 8),
            for (final (f, label) in const [(ExamFilter.endSem, 'End Sem'), (ExamFilter.mst, 'MSTs'), (ExamFilter.teacher, 'IMP / bank')])
              pill(label, _exam == f, () => setState(() => _exam = _exam == f ? ExamFilter.all : f)),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
        child: Text(
          '${clusters.length} question${clusters.length == 1 ? '' : 's'} · ${clusters.where((c) => c.paperCount > 1).length} repeat',
          style: TextStyle(fontSize: 13, color: rx.fg3),
        ),
      ),
      AnimatedSwitcher(
        duration: Motion.medium,
        switchInCurve: Motion.curve,
        child: clusters.isEmpty
            ? Padding(
                key: const ValueKey('empty'),
                padding: const EdgeInsets.all(30),
                child: Center(child: Text('Nothing matches these filters.', style: TextStyle(color: rx.fg3))),
              )
            : Padding(
                key: ValueKey('$_unit$_marks$_exam'),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: RXCard(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (final (i, c) in clusters.indexed) ...[
                      if (i > 0) Padding(padding: const EdgeInsets.only(left: 32), child: Divider(color: rx.separator)),
                      ClusterRow(
                        cluster: c,
                        onTap: () => pushPage(context, QuestionDetailScreen(cluster: c, subjectId: widget.subjectId)),
                      ),
                    ],
                  ]),
                ),
              ),
      ),
    ]);
  }
}

/// The question list as its own page (from a unit or topic).
class QuestionsScreen extends StatelessWidget {
  const QuestionsScreen({
    super.key,
    required this.questions,
    required this.subjectId,
    this.initialUnit,
    this.topic,
    this.title,
    this.previousTitle,
  });
  final List<Question> questions;
  final String subjectId;
  final int? initialUnit;
  final String? topic;
  final String? title;
  final String? previousTitle;

  @override
  Widget build(BuildContext context) => LargeTitlePage(
        title: title ?? 'Questions',
        previousTitle: previousTitle,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          SliverToBoxAdapter(
            child: QuestionList(questions: questions, subjectId: subjectId, initialUnit: initialUnit, topic: topic),
          ),
        ],
      );
}

